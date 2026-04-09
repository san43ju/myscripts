# Space Checkin — Appspace meeting auto-check-in for iOS

Automates the "Check In" step on **Appspace** room/desk reservations from
an iOS device. Two approaches are included:

| Approach | Hands-free? | Effort to set up |
|---|---|---|
| **SwiftUI app** (`SpaceCheckin/`) — loads the Appspace web console in a WKWebView and clicks the button via JS | ✅ Yes | Build once in Xcode, install on device |
| **Apple Shortcut** (`Shortcuts/SpaceMeetingCheckin.md`) — calendar-triggered launcher | ⚠️ Launches Appspace, you tap | 5 minutes, no code |

## Why two approaches?

iOS sandboxes prevent one app from tapping buttons inside another
third-party app unless that app publishes [App Intents](https://developer.apple.com/documentation/appintents).
Appspace's iOS client currently doesn't, so the only fully-automated path
is to load Appspace's *web* console inside our own WKWebView and click
the button from injected JavaScript. That's what `SpaceCheckin/` does.

If you don't need full automation and just want a one-tap launcher, use
the Shortcut instead — see `Shortcuts/SpaceMeetingCheckin.md`.

## SwiftUI app — what it does

- Loads `https://app16.cloud.appspace.com/console/#!/browse/reservations`
  inside a WKWebView (URL is configurable per tenant).
- Injects a **persistent DOM observer** that watches for any button whose
  label matches `check in`, `confirm`, etc., and clicks it automatically
  whenever it appears (auto-mode toggle in Settings).
- Reads your **Calendar** with EventKit, lists upcoming meetings, and
  schedules a **local notification** N minutes before each one. Tap the
  notification to bring the app forward and have it auto-click for you.
- Lets you override the matching with an explicit **CSS selector** if
  Appspace ships a stable `data-testid` attribute on the button.
- Manual **Check In** button in the toolbar to fire the JS click on
  demand from the foreground.

### Files

```
SpaceCheckin/
├── SpaceCheckinApp.swift     # @main entry point + notification permission
├── AppSettings.swift         # UserDefaults-backed configuration
├── ContentView.swift         # Tab UI: Space / Meetings / Settings
├── SpaceWebView.swift        # WKWebView wrapper + JS injection
├── CalendarMonitor.swift     # EventKit watcher + UNUserNotification scheduling
└── Info.plist                # NSCalendarsUsageDescription, ATS, background modes
```

### Building it in Xcode

1. Open Xcode → **File → New → Project → iOS → App**.
2. Settings:
   - Product Name: `SpaceCheckin`
   - Interface: **SwiftUI**
   - Language: **Swift**
   - Storage: **None**
3. Once the empty project is created, **drag the six files** from
   `SpaceCheckin/` (this directory) into the Xcode project navigator.
   When prompted choose **Copy items if needed** and add them to the
   `SpaceCheckin` target.
4. Replace the auto-generated `Info.plist` with the one in this folder
   (or merge the keys — `NSCalendarsUsageDescription`,
   `NSCalendarsFullAccessUsageDescription`,
   `NSAppTransportSecurity > NSAllowsArbitraryLoadsInWebContent`,
   and `UIBackgroundModes > fetch, processing`).
5. In **Signing & Capabilities** of the target, add capabilities:
   - **Background Modes** → enable *Background fetch* and *Background
     processing*.
6. Set the deployment target to **iOS 16+** (the EventKit and SwiftUI
   APIs used here all require it).
7. Plug in an iPhone, pick it as the run destination, and **⌘R**.
8. On first launch grant Calendar and Notification permissions when
   prompted.
9. Open the **Settings** tab in the app and:
   - Set your tenant URL (replace `app16` with your shard).
   - Adjust check-in keywords if your tenant has been re-skinned.
   - Set the meeting keyword filter (e.g. `desk`, `room`) and lead-time.

> Tip: if your Appspace tenant uses SSO, sign in once inside the
> WKWebView. The session cookie persists in the default `WKWebsiteData­Store`,
> so subsequent launches stay signed in.

### Pinning the right CSS selector

The fallback keyword matcher works on most tenants, but if you'd rather
target a stable hook:

1. Open the Appspace reservations page in desktop Safari with the Web
   Inspector enabled.
2. Right-click the **Check In** button → **Inspect Element**.
3. Look for a `data-testid`, `id`, or unique `class` and copy a CSS
   selector for it (e.g. `[data-testid="reservation-checkin-btn"]`).
4. Paste it into the **CSS selector** field in the app's Settings tab.

The injected script tries the selector first and falls back to the
keyword scan only if the selector misses.

### How the auto-click survives client-side routing

Appspace's reservations page is a single-page app, so the Check In
button only appears after an XHR completes. The injected
`MutationObserver` in `SpaceWebView.domObserverJS` watches the entire
document subtree and re-runs the click logic whenever the DOM changes.
A `sessionStorage` throttle prevents the same button being clicked more
than once every 30 seconds, so you won't double-check-in.

## Apple Shortcut alternative

See `Shortcuts/SpaceMeetingCheckin.md` for the no-code path. It's the
right choice if:

- You're OK with iOS launching Appspace and *you* tapping Check In, or
- Your reservations sync to Apple Calendar and you just want a banner
  reminder to appear at the right moment.

## Limitations & honest caveats

- **No third-party UI automation on stock iOS.** Without jailbreaking,
  no app can tap buttons inside the Appspace *native* iOS app. The web
  console approach in this project is a deliberate workaround.
- **Background execution is best-effort.** iOS may suspend the app; the
  scheduled `UNCalendarNotificationTrigger` will still fire and the user
  can tap it to bring the app to the foreground where the JS click runs.
- **You must stay signed in to Appspace.** If your IdP forces a re-auth
  every N hours the WebView will land on the SSO page; the click logic
  will simply do nothing and the status bar will say "no check-in button
  found".
- **Tenant URL.** Confirm your shard before relying on the default
  `app16` — many tenants live on `app1`, `app2`, etc.

## License

Personal use. No warranty. Don't use this to defraud your employer's
attendance tracking — check in only when you're actually at the desk.
