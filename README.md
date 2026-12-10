# Continent

A macOS menu bar utility that lives in the notch. On displays without a notch it draws its own island at the top of the screen.

Full feature list and phases: [docs/ROADMAP.md](docs/ROADMAP.md).

## Phase 1: the island and file tray

- The island opens when you rest the pointer on the notch, click it, or drag files to it. It closes when the pointer leaves or you click elsewhere.
- **File tray:** drop files on the island to hold them, and drag them back out into any app. The tray keeps a reference to each file and never copies it, and the tray is kept across relaunches. Files on an external disk that's unplugged stay in the tray, dimmed.
- **Photos, Mail and other apps that drag "promised" files:** the file is saved to ~/Downloads and added to the tray, or saved straight into a pinned folder if you drop it on one. Name clashes get numbered names, never overwrites.
- **Pinned folders:** pin a folder to keep it in the tray. Files dropped on a pinned folder are copied into it, and name clashes get numbered names, never overwrites.
- One island per display. Displays without a notch can be turned off in settings.
- Menu bar icon with Show tray, Settings, Clear tray, and Quit.
- Settings: open at login, hover delay, islands on displays without a notch, pinned folders.

## Phase 2: live activities

- **Now Playing:** while Music or Spotify plays, album art sits left of the camera and a moving waveform sits right of it. Open the island for a player card with previous, play/pause and next. Continent never launches a music app; controls only reach apps already open.
- **Volume:** a short heads-up card shows the level when the output volume or mute changes.
- **Battery:** a heads-up at 20%, 10% and 5% while on battery, and a short "Charging" card when you plug in.
- **Downloads:** a heads-up when a file finishes arriving in ~/Downloads. Partial browser files (`.crdownload`, `.download`, `.part`) are ignored.
- Heads-ups take over the island for a few seconds, then it falls back to Now Playing. Each activity can be turned off in settings.
- macOS asks once for permission to control Music and Spotify (Automation) and to read the Downloads folder.

What Phase 2 does not do yet: replace the system volume HUD (needs Accessibility access), brightness, AirPods battery, an output device picker, a waveform that follows the real audio, or two activities at once. See the roadmap.

## Phase 3 (current): the shelf

Open the island and switch from **Tray** to **Shelf**, or press **Control-Option-V** from any app. Widgets sit side by side; add, remove and reorder them in Settings.

- **Clipboard:** the last 20 pieces of copied text. Click one to copy it again. Kept in memory only, and copies from password managers (anything marked concealed or transient) are skipped. Only watches the clipboard while the widget is on the shelf.
- **Calendar:** your next events and due reminders for today and tomorrow, from the Calendar and Reminders apps. Asks for access the first time you press Allow.
- **Weather:** current conditions and today's high and low from Open-Meteo for a city you choose in Settings. Continent never reads your location; only the city's coordinates are sent. Refreshes every 15 minutes to 3 hours.
- **System:** CPU (with a small graph), memory used as Activity Monitor counts it (app, wired and compressed memory; hover for the split), free disk space, and network speed.
- **Focus timer:** 25 minutes of focus, then a 5-minute break, with a chime at the end.
- **Stay awake:** keeps the display from sleeping for 1 hour, 3 hours, or until you turn it off.

## Build and run

Needs macOS 14+ and Swift 6 (the Command Line Tools are enough; Xcode is optional).

```bash
scripts/build-app.sh      # builds build/Continent.app (release)
open build/Continent.app
scripts/test.sh           # unit tests
```

For "Open at login" to stick, move `Continent.app` to `/Applications` first.

Debug builds can render the island to PNGs without showing it on screen, which is handy for design work:

```bash
swift build && .build/debug/Continent --render-previews /tmp/continent-previews
```

## Layout

- `Sources/ContinentCore`: notch geometry, tray state, file copying, settings, the activity queue, battery and download rules, and the shelf logic in `Shelf/` (layout, clipboard history, stats math, weather parsing, focus timer). No UI, fully unit tested.
- `Sources/Continent`: the AppKit and SwiftUI app. `IslandStyle.swift` holds every tunable size, color, and animation value. `Activities/` holds the Music, Spotify, CoreAudio, battery and Downloads watchers. `Shelf/` holds the widget services and views, and `HotKeys.swift` the Control-Option-V shortcut.
- `Tests/ContinentCoreTests`: Swift Testing suites.

## Stack

- Swift, SwiftUI + AppKit, Swift Package Manager
- macOS 14+
