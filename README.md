# StageDope

Apple Watch stage timer + dope cards for PRS-style matches, with an iPhone app to set them up.
No ballistic solver: enter the elevation/windage your Kestrel gives you.

## iPhone app
- Matches → stages → targets. Each stage has a timer (par time, start delay, random delay,
  haptic alerts at chosen seconds-left marks, final-seconds countdown taps), a wind call
  (speed, gust, clock direction, notes), round count, brief, and a dope card of targets
  (name, distance, size, elevation U/D, windage L/R, optional per-target wind, shots, position, notes).
- Per-match units (MIL/MOA, yd/m, mph/m/s) and a rifle profile with a general dope table.
- The starred match is sent to the watch automatically (WatchConnectivity); edits sync within a second.

## Watch app
- Stage list for the active match, plus Quick Timer (Digital Crown sets par) and Rifle Dope.
- Each stage pages vertically: **Timer → Dope card → Brief**. Tap a target for a full-screen,
  one-target-per-page view with big numbers.
- Timer: Start (or double-tap on Series 9+/Ultra 2) → standby countdown → start haptic →
  alerts → time-up taps. Flag button records splits. Keeps running with the wrist down.

## Building (no Mac needed)
GitHub Actions (`.github/workflows/build.yml`) generates the Xcode project with XcodeGen,
registers the bundle IDs and creates App Store profiles via the App Store Connect API,
archives, and uploads to TestFlight. Secrets are listed at the top of the workflow.
Before the first upload, create the app in App Store Connect with bundle ID `com.wscanaday.stagedope`.
