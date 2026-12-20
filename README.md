# NotchStation

A MacBook notch companion for the things you reach for between windows. Retrieve a copied snippet, preview a screenshot, start a focus timer or let a small duck close distracting tabs.

<p align="center"><img src="docs/duck-walk.svg" alt="The focus duck walking across the notch" width="100%"></p>

[Build from source](#building-from-source) · [Focus controls](docs/focus.md) · [Permissions](#permissions-and-file-handling) · [License and credits](#license--attribution)

This GPL-3.0 fork builds on [Boring Notch](https://github.com/TheBoredTeam/boring.notch) by [TheBoredTeam](https://github.com/TheBoredTeam). It retains the upstream media controls, calendar, reminders, AirDrop shelf, webcam mirror and system indicators.

## What's new here

| Tool | Try it |
| --- | --- |
| [Clipboard history](boringNotch/components/Clipboard/) | Copy two snippets, open the clipboard tab and find the first one again. Monitoring starts at launch. |
| [Screenshots](boringNotch/components/Screenshots/) | Press Space to preview. Command-click to select multiple items. Check the file-handling note below before dragging. |
| [Pomodoro timer](docs/focus.md#pomodoro-timer) | Click the stopwatch. Choose Work or Rest, edit the duration, and close the notch to see the countdown. |
| [Anti-doomscroll duck](docs/focus.md#anti-doomscroll-duck) | Choose a site or app, set a time allowance and enable the master switch. Only foreground time counts. |

## Permissions and file handling

- **Screenshots.** A completed drag out of the tray can move the original to Trash. Try the gesture with a disposable screenshot first.
- **Clipboard.** History starts automatically. Consider what you copy when sharing your screen.
- **Focus limits.** Automation lets the duck read and close matching browser tabs. Screen Recording helps locate the tab’s close button and save window snapshots for the local log. When a rule expires it can close multiple matching tabs or request that an app quit. The master switch stops enforcement.

See the [focus guide](docs/focus.md) for supported browsers, timing, logs, notifications and limitations.

## Installation

This fork is distributed as source. The project targets macOS 14 or later. Building requires a Mac running macOS 15.6 or later with Xcode 26 or newer. Signed releases of the original app are available from [Boring Notch](https://github.com/TheBoredTeam/boring.notch/releases/latest).

## Building from source

```sh
git clone https://github.com/CodeOfDuty007/NotchStation.git
cd NotchStation
open boringNotch.xcodeproj
```

Choose the **boringNotch** scheme and press Command-R. The Xcode project keeps its upstream name. Hover over the notch to open it and use the menu bar icon to adjust settings.

The separate [Swift package](Package.swift) tests the screenshot drag lifecycle, foreground time tracking, and how the duck locates the close button. Run `swift test` from the repository root on a Mac to exercise that logic. Build the full application in Xcode.

## Contributing

Read [the contribution guide](CONTRIBUTING.md) and [the architecture notes](CLAUDE.md). Include the macOS version and the steps you used to check any change to drag behavior or permissions.

## License & Attribution

This project is a **modified version of [Boring Notch](https://github.com/TheBoredTeam/boring.notch)**,
copyright © TheBoredTeam, licensed under the **GNU General Public License v3.0** (see [LICENSE](./LICENSE)).
As required by GPL-3.0 §5(a), this notice records that modifications were made:

> Modified by [@CodeOfDuty007](https://github.com/CodeOfDuty007), 2026: added a Clipboard History tab (auto-capture, launch-time monitoring)
> a Screenshots tray (multi-select, hover-delete, Space preview, drag-to-trash), and a Pomodoro timer tab
> (work/rest timers, scroll-wheel and typed time entry, mute/visual alarm, closed-notch countdown bar), and an
> Anti-Doomscroll tab (per-site/app time limits counted on the active tab only, with a desktop duck that closes
> tabs through browser scripting); disabled Sparkle's
> automatic update checks and removed the upstream appcast feed URL, since this fork doesn't publish its
> own releases; reworked repository docs and CI to fit a personal fork rather than the upstream project.

This project remains licensed under GPL-3.0, same as upstream. All rights and obligations of that license
apply to this repository and any further redistribution of it.

### Upstream acknowledgments

Carried over from the original project — full credit belongs to these authors and projects, not to this
fork:

- **[MediaRemoteAdapter](https://github.com/ungive/mediaremote-adapter)** — enables the Now Playing source
  on macOS 15.4+.
- **[NotchDrop](https://github.com/Lakr233/NotchDrop)** — instrumental in the original "Shelf" feature.
- Icon credits: [@maxtron95](https://github.com/maxtron95)
- Website credits: [@himanshhhhuv](https://github.com/himanshhhhuv)

For the full list of third-party licenses, see [THIRD_PARTY_LICENSES](./THIRD_PARTY_LICENSES).

If you'd like to support the original Boring Notch team directly, see their
[Ko-fi](https://www.ko-fi.com/alexander5015) and [Discord](https://discord.gg/GvYcYpAKTu).
