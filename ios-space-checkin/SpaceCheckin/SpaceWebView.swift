import SwiftUI
import WebKit

enum SpaceWebBridge {
    static let messageName = "checkinBridge"
}

/// Stable controller owned by the parent view as a `@StateObject`. Holds the
/// WKWebView reference, publishes status text, and exposes the imperative
/// `checkIn(...)` entry point used by the toolbar button.
final class SpaceWebController: NSObject, ObservableObject, WKNavigationDelegate, WKScriptMessageHandler {
    @Published var status: String = "Idle"

    fileprivate weak var webView: WKWebView?
    private var lastPushedKeywords: [String] = []
    private var lastPushedAuto: Bool?
    private var lastPushedSelector: String?

    func attach(_ webView: WKWebView) {
        self.webView = webView
    }

    func checkIn(selector: String, keywords: [String]) {
        guard let webView else { return }
        let script = """
        (function() {
          var r = window.__spaceCheckinFindAndClick(\(jsString(selector)), \(jsArray(keywords)));
          try { window.webkit.messageHandlers.\(SpaceWebBridge.messageName).postMessage(r || 'no check-in button found'); } catch(e){}
          return r;
        })();
        """
        webView.evaluateJavaScript(script) { [weak self] _, error in
            guard let self, let error else { return }
            DispatchQueue.main.async {
                self.status = "JS error: \(error.localizedDescription)"
            }
        }
    }

    /// Pushes user-tunable settings into JS globals consumed by the auto-click
    /// loop. No-ops when nothing has changed since the last push.
    func applySettings(autoEnabled: Bool, keywords: [String], selector: String) {
        guard let webView else { return }
        if autoEnabled == lastPushedAuto
            && keywords == lastPushedKeywords
            && selector == lastPushedSelector {
            return
        }
        lastPushedAuto = autoEnabled
        lastPushedKeywords = keywords
        lastPushedSelector = selector

        let script = """
        window.__spaceCheckinAuto = \(autoEnabled ? "true" : "false");
        window.__spaceCheckinKeywords = \(jsArray(keywords));
        window.__spaceCheckinSelector = \(jsString(selector));
        """
        webView.evaluateJavaScript(script, completionHandler: nil)
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.async {
            self.status = "Loaded \(webView.url?.host ?? "page")"
        }
    }

    // MARK: WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController,
                                didReceive message: WKScriptMessage) {
        guard message.name == SpaceWebBridge.messageName,
              let body = message.body as? String else { return }
        DispatchQueue.main.async { self.status = body }
    }
}

struct SpaceWebView: UIViewRepresentable {
    @ObservedObject var controller: SpaceWebController
    @ObservedObject var settings: AppSettings

    func makeUIView(context: Context) -> WKWebView {
        let userContent = WKUserContentController()
        userContent.add(controller, name: SpaceWebBridge.messageName)
        userContent.addUserScript(WKUserScript(
            source: Self.helperJS,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false
        ))

        let config = WKWebViewConfiguration()
        config.userContentController = userContent
        config.websiteDataStore = .default()

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = controller
        webView.allowsBackForwardNavigationGestures = true

        if let url = URL(string: settings.spaceURL) {
            webView.load(URLRequest(url: url))
        }
        controller.attach(webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        controller.applySettings(
            autoEnabled: settings.autoCheckinEnabled,
            keywords: settings.keywordList,
            selector: settings.checkinSelector
        )
    }

    /// Single source of truth for click logic. Installed once at document end;
    /// `__spaceCheckinFindAndClick` is then reused by both the manual button
    /// path and the persistent MutationObserver loop.
    static let helperJS = """
    (function() {
      if (window.__spaceCheckinHelpersInstalled) return;
      window.__spaceCheckinHelpersInstalled = true;

      var BRIDGE = '\(SpaceWebBridge.messageName)';
      var SELECTORS = 'button, a, [role="button"], input[type="button"], input[type="submit"]';
      var THROTTLE_MS = 30000;
      var DEBOUNCE_MS = 500;

      function report(msg) {
        try { window.webkit.messageHandlers[BRIDGE].postMessage(msg); } catch(e){}
      }

      window.__spaceCheckinFindAndClick = function(selector, keywords) {
        if (selector) {
          try {
            var el = document.querySelector(selector);
            if (el) { el.click(); return 'clicked via selector'; }
          } catch(e) { return 'selector error: ' + e.message; }
        }
        if (!keywords || !keywords.length) return null;
        var nodes = document.querySelectorAll(SELECTORS);
        for (var i = 0; i < nodes.length; i++) {
          var node = nodes[i];
          var label = (node.innerText || node.value || node.getAttribute('aria-label') || '').trim().toLowerCase();
          if (!label) continue;
          for (var j = 0; j < keywords.length; j++) {
            var kw = (keywords[j] || '').toLowerCase();
            if (kw && label.indexOf(kw) !== -1) {
              node.click();
              return 'clicked: ' + label;
            }
          }
        }
        return null;
      };

      var debounceHandle = null;
      function tryAutoClick() {
        if (!window.__spaceCheckinAuto) return;
        // Throttle BEFORE the DOM scan, not after — otherwise every SPA mutation
        // pays for a full querySelectorAll just to be discarded.
        var now = Date.now();
        var last = parseInt(sessionStorage.getItem('spaceCheckinLastClickedAt') || '0', 10);
        if (now - last < THROTTLE_MS) return;
        var keywords = window.__spaceCheckinKeywords || [];
        var selector = window.__spaceCheckinSelector || '';
        var result = window.__spaceCheckinFindAndClick(selector, keywords);
        if (result && result.indexOf('clicked') === 0) {
          sessionStorage.setItem('spaceCheckinLastClickedAt', String(now));
          report('auto-' + result);
        }
      }

      function scheduleTry() {
        if (debounceHandle) return;
        debounceHandle = setTimeout(function() {
          debounceHandle = null;
          tryAutoClick();
        }, DEBOUNCE_MS);
      }

      var mo = new MutationObserver(scheduleTry);
      mo.observe(document.documentElement, { childList: true, subtree: true });
      // Safety net at the throttle interval — covers the rare case where the
      // SPA injects content without triggering a top-level mutation.
      setInterval(tryAutoClick, THROTTLE_MS);
    })();
    """
}

private func jsString(_ s: String) -> String {
    (try? JSONEncoder().encode(s))
        .flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
}

private func jsArray(_ items: [String]) -> String {
    (try? JSONEncoder().encode(items))
        .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
}
