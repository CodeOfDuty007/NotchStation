# Focus tools

[Back to NotchStation](../README.md) · [Timer source](../boringNotch/components/Pomodoro/) · [Duck source](../boringNotch/components/AntiDoomscroll/)

## Pomodoro timer

A work/rest timer built into the notch, opened from the stopwatch button on the right of the notch header
(next to the settings gear and battery, so it clears the physical notch).

- **Two timers — work and rest.** Tap the **WORK** or **REST** label to choose which one is active; the
  active one is highlighted in your accent color. Defaults are 25:00 work and 5:00 rest.
- **Set the time your way.** Tap a time to edit it: scroll the minute/second wheels (mouse wheel, trackpad,
  drag, or click a row) or just type it — `25` for minutes, or `25:30` for minutes and seconds. Wheels and
  typed text stay in sync, and invalid input is rejected with a red outline.
- **Mute / unmute button (bottom right).**
  - *Unmuted:* when time is up, a macOS alert sound loops at full app volume until you dismiss it (your
    Mac's system volume is never touched), and the notch opens once with a Dismiss button. A small
    music-note menu next to the button picks the sound.
  - *Muted:* no sound — instead the notch rapidly opens and closes, then stays open on a black screen
    with accent-colored waves until you dismiss it.
- **Countdown bar.** While a timer is running or paused, a small bar slides out of the left side of the
  closed notch showing the time left (work or rest, whichever is active) with a thin progress line, so you
  can check without opening the notch. Click it to jump to the Pomodoro tab.
- **Keeps running in the background.** The timer counts down from a fixed end time, so it stays accurate
  while the notch is closed, on another tab, or across sleep, and the alarm fires wherever you are.
- Controls on the ring: play/pause, reset, and skip to the other phase. Durations, mute state, and the
  chosen sound are remembered between launches.

## Anti-doomscroll duck

<p align="center"><img src="duck-walk.svg" alt="A tiny duck walking across the page" width="100%"></p>

An always-running guard for doomscrolling, opened from the duck button in the notch header (next to the
Pomodoro button). You list websites and apps, give each a time allowance, and flip one master switch. Once
you overspend, a small duck walks out onto your desktop and closes the offending tabs for you.

### Set a limit

1. Click the duck button, then **Add**.
2. Choose **Website** (type `instagram.com`, or a path such as `reddit.com/r/all`) or **App** (pick from
   everything installed on your Mac), and a limit in minutes.
3. Turn the slider on. macOS asks once per browser for **Automation** permission (to read and close tabs)
   and once for **Screen Recording** to locate tab buttons and save before/after screenshots. The duck can
   still close tabs without Screen Recording.

### How time is counted

- A website rule matches a base URL (`instagram.com` also covers `www.` and any subdomain, but never
  look-alikes such as `notinstagram.com`) or a URL path prefix (`reddit.com/r/all` covers that path and
  everything below it). Query strings, fragments, scheme and case are ignored.
- Time accrues **only while you are looking at it**: the active tab of the front window of the frontmost
  browser, or the frontmost app for app rules. Background tabs never run the clock.
- Closing the tab does **not** reset the clock. Each allowance renews 12 hours after it was first used.
  Deleting a rule and adding it back does not reset it either, and a target can only be listed once.

### What the duck does

- When a limit is spent it floats down from the top edge of the screen the browser is on, walks along the tab
  strip to the active tab's close button, extends its beak and pecks - and the tab closes.
- It closes **every** tab covered by a spent rule in a single outing - foreground and background, in every
  window of every supported browser that is running - visiting each in turn, and docks only when none are
  left. Tabs you open while it is walking home make it U-turn at once instead of docking first.
- It works across external displays and always returns to the Mac's built-in (notch) screen, walking slowly
  to the notch and fading away.
- App rules work the same way: the duck pecks the window's red close dot and asks the app to quit
  (never a force-quit, so unsaved-work prompts still appear); if the app refuses, it is hidden instead.

### Control and safety

- The **master slider is the only off switch.** Off means nothing is read, nothing is closed, and any duck in
  flight is sent home. There is no per-rule pause or reset button.
- Browsers are never launched by the app: scripts only run against a browser that is already open. The tab's
  address is re-verified right before every close, so a different page is never closed in its place.
- A failed close pauses retries for that tab or app for 3 minutes. Other targets remain eligible.
- Each close is logged to `DoomLog/log.txt` in the app's Application Support folder (outcome and, if it
  failed, the exact reason), with a screenshot of just that browser window before and after.

**Supported browsers:** Safari (and Technology Preview), Google Chrome (and Canary), Chromium, Brave,
Microsoft Edge, Arc, Vivaldi and Opera. Firefox exposes no tab scripting, so it can only be limited as a whole
app.

### Known limits

- Chrome can put the tab strip in a separate window in full screen. The duck checks the strip for the
  visible X. If Chrome hides the strip or Screen Recording is off, the duck estimates the position from the
  window, display and tab count. Arc's sidebar tabs and Safari are estimates too. The close action always
  uses the browser's scripting interface and checks the tab address.
- Moving the browser window to another display mid-trip leaves the duck at the old spot.
- Quitting an app from an app rule inside the macOS sandbox has not been verified; it falls back to hiding.

<details>
<summary>Where the code lives</summary>

| File (`boringNotch/components/AntiDoomscroll/`) | Role |
|---|---|
| `AntiDoomscrollManager.swift` | Always-on singleton: polling, time accounting, 12h renewal, enforcement queue and back-off |
| `DoomRule.swift` | Rule model, URL normalisation/matching, usage ledger |
| `DoomBrowser.swift` | Browser definitions and the AppleScript bridge (read front tab, list tabs, close one tab) |
| `DuckController.swift` | Click-through overlay window, multi-tab walk, home return |
| `Logic/` | Foreground time tracking, display and sprite geometry, tab close button detection |
| `DuckSpriteView.swift` | The duck, drawn in SwiftUI from the design schema |
| `DoomShot.swift` | Before/after window screenshots and the attempt log |
| `InstalledApps.swift` | Installed-app scan for the app picker |
| `Views/AntiDoomscrollView.swift` | The notch tab: switch, rule list, add form |

</details>
