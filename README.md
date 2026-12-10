# Continent

A macOS menu bar utility that lives in the notch. On displays without a notch it draws its own island at the top of the screen.

Full feature list and phases: [docs/ROADMAP.md](docs/ROADMAP.md).

## Phase 1 (current)

- The island opens when you rest the pointer on the notch, click it, or drag files to it. It closes when the pointer leaves or you click elsewhere.
- **File tray:** drop files on the island to hold them, and drag them back out into any app. The tray keeps a reference to each file and never copies it, and the tray is kept across relaunches.
- **Pinned folders:** pin a folder to keep it in the tray. Files dropped on a pinned folder are copied into it, and name clashes get numbered names, never overwrites.
- One island per display. Displays without a notch can be turned off in settings.
- Menu bar icon with Show tray, Settings, Clear tray, and Quit.
- Settings: open at login, hover delay, islands on displays without a notch, pinned folders.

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

- `Sources/ContinentCore`: notch geometry, tray state, file copying, settings. No UI, fully unit tested.
- `Sources/Continent`: the AppKit and SwiftUI app. `IslandStyle.swift` holds every tunable size, color, and animation value.
- `Tests/ContinentCoreTests`: Swift Testing suites.

## Stack

- Swift, SwiftUI + AppKit, Swift Package Manager
- macOS 14+
