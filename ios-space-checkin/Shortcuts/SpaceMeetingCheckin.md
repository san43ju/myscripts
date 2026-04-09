# Apple Shortcuts approach for Appspace check-in

If you don't want to build the SwiftUI app in `../SpaceCheckin/`, you can
get most of the value out of the iOS **Shortcuts** app by chaining a few
built-in actions. This will *launch* Appspace at the right moment;
whether it can also tap the **Check In** button depends on whether the
Appspace iOS client exposes Shortcut actions or a URL scheme.

As of writing, the Appspace iOS app does **not** export App Intents, so
the Shortcuts approach can only deep-link you to the reservations screen
— you'll still need to tap "Check In" yourself. The SwiftUI app in
`../SpaceCheckin/` is required if you want a fully hands-free check-in,
because it loads the Appspace web console inside its own WKWebView and
clicks the button via JavaScript.

## Shortcut 1 — "Check in to Appspace" (manual)

A one-tap launcher you can put on the home screen / lock screen / Apple
Watch / Siri.

Actions:

1. **Open URL** → `https://app16.cloud.appspace.com/console/#!/browse/reservations`
   *(replace `app16` with your tenant's cloud shard — `app1`, `app2`, …)*
2. **Show Notification** → "Tap **Check In** on your reservation card."

If you prefer the native Appspace iOS app:

1. **Open App** → choose `Appspace`.
2. **Wait** → 2 seconds (gives the app time to land on the home screen).
3. **Show Notification** → "Tap **Reservations → Check In**."

Save the shortcut, then long-press it in the Shortcuts app and pick
**Add to Home Screen** to fire it with a single tap.

## Shortcut 2 — automatic trigger from a Calendar event

iOS Shortcuts supports **Personal Automations** that run when a calendar
event starts. As of iOS 16+ these can run *without* asking you first if
you toggle "Run Immediately" off in the automation settings.

1. Open **Shortcuts** → **Automation** tab → **+** (top-right).
2. Choose **Event** → set:
   - **Calendar:** the calendar your room/desk reservations live on
   - **When:** `Event Starts`
   - **Title contains:** *(optional)* `Reservation`, `Desk`, `Room`, etc.
3. Tap **Next**, then add the actions from Shortcut 1 above.
4. Tap **Next** again, then **disable** *Ask Before Running* and *Notify
   When Run* if you want it to be silent.
5. Done. Next time a matching event starts, iOS will launch the Appspace
   reservations page automatically.

> ⚠️ Some iOS versions still require you to tap a banner notification
> before the shortcut runs, even with "Ask Before Running" off. This is an
> Apple-imposed restriction; the SwiftUI app sidesteps it by running the
> click inside its own WKWebView instead of relying on Shortcuts to drive
> a third-party app.

## Shortcut 3 — Watch / Siri trigger

Add the shortcut from #1 to your Apple Watch (Shortcuts → ⓘ → "Show on
Apple Watch") so you can say *"Hey Siri, check in to Appspace"* from your
wrist while you're walking up to the desk or meeting room.

## Why Shortcuts can't do the click for you

iOS apps run in tight sandboxes. Unless an app explicitly publishes an
**App Intent** (the new SiriKit / Shortcuts API) or registers a custom
URL scheme, no external automation can press its buttons. As of the
current Appspace Workplace iOS client there are no published intents for
"Check In to reservation", so the SwiftUI app's WKWebView approach (which
drives the *web* console) is the only fully-automated path on iOS that
doesn't require jailbreaking.
