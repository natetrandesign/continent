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

## Phase 3: the shelf

Open the island and switch from **Tray** to **Shelf**, or press **Control-Option-V** from any app. Widgets sit side by side; add, remove and reorder them in Settings.

- **Clipboard:** the last 20 pieces of copied text. Click one to copy it again. Kept in memory only, and copies from password managers (anything marked concealed or transient) are skipped. Only watches the clipboard while the widget is on the shelf.
- **Calendar:** your next events and due reminders for today and tomorrow, from the Calendar and Reminders apps. Asks for access the first time you press Allow.
- **Weather:** current conditions and today's high and low from Open-Meteo for a city you choose in Settings. Continent never reads your location; only the city's coordinates are sent. Refreshes every 15 minutes to 3 hours.
- **System:** CPU (with a small graph), memory used as Activity Monitor counts it (app, wired and compressed memory; hover for the split), free disk space, and network speed.
- **Focus timer:** 25 minutes of focus, then a 5-minute break, with a chime at the end.
- **Stay awake:** keeps the display from sleeping for 1 hour, 3 hours, or until you turn it off.

## Phase 4 (current): file actions

Right-click a file in the tray:

- **Rename…** renames the file where it is, with the name before the extension selected. It never replaces another file.
- **Compress to ZIP** and **Unzip**, the same way Finder and Archive Utility do it: a folder zips under its own name, and an archive with one item inside unzips to that item, several to a folder.
- **Make image smaller** saves a lighter copy (JPEG and HEIC stay in their format; other images become JPEG, or HEIC when they have transparency). **Make PDF smaller** uses macOS's own Reduce File Size filter, the one Preview uses. If the result wouldn't be smaller, nothing is saved and you're told so.
- **Convert to** JPEG, PNG or HEIC.

Results are saved next to the original, which is never changed, and added to the front of the tray. Name clashes get numbered names. A tile shows what it's doing while an action runs.

- **Reorder** the tray by dragging a tile back onto it, where you want it.
- **Tracked folders** (Settings): new files arriving in a tracked folder are added to the tray, such as screenshots on the Desktop. New empty folders are skipped.

What Phase 4 does not do yet: screenshots and screen recording with an editor, sharing by link, and acting on several files at once.

## Agent widgets

Two more shelf widgets, added in Settings like the others:

- **AI usage:** how much of your Claude and ChatGPT plan limits is left, for the 5-hour and weekly windows, with when each resets. It uses the sign-ins Claude Code and Codex already keep on this Mac: Claude Code's from the login Keychain (macOS asks once; choose Always Allow), Codex's from `~/.codex/auth.json`. If either is signed out, the widget says how to sign in. For Claude that means `claude auth login` in Terminal; the Claude desktop app's sign-in is separate. Refreshes every 5 minutes, or with the refresh button. Neither usage endpoint is a public API.
- **Murmur:** your recent dictations from Murmur, your dictation app, read-only from its history file. Click one to copy it. **All** opens the full history in a window where you can search, read whole dictations, select text and copy.

## v1 scope

- **Two at once:** when two activities are live, the more important one sits left of the camera and the other right of it, each as an icon and one short value. Resting the pointer on the island pauses heads-ups from timing out.
- **Downloads with progress:** a ring fills while a browser download grows, with size, speed and time left on hover. Safari's total comes from its `.download` bundle; Chrome and Firefox don't record a total, so their ring spins. A check shows when the file lands. A cancelled download clears the ring.
- **Battery:** a "Fully charged" heads-up at 100% on the charger. The **Batteries** shelf card shows the Mac's time left, power source, Low Power Mode, and connected headphones.
- **Headphones:** a heads-up with left, right and case levels when AirPods or other Bluetooth headphones connect, and again if one drops to 10%. macOS asks once for Bluetooth access.
- **Now Playing:** a title card drops below the camera when the song changes. A paused song keeps its art beside the camera for 10 seconds. The open Music section has a scrub bar.
- **Weather:** the card shows the next 12 hours, or five days with the Days button. Offline, it shows the last forecast dimmed, with when it was fetched.
- **Notes:** plain-text Markdown files in a folder (default `~/Library/Application Support/Continent/Notes`). Open them from the **Notes** shelf card, the menu bar, or **Control-Option-N** for a new note. Saves as you type and picks up edits made in other apps.
- **Messages** (off by default): a heads-up with sender and preview when a message arrives, and a Messages tab with the last two messages, a reply field, Mute and Open in Messages. Reads the Messages database read-only, which needs Full Disk Access for Continent. Replies go through the Messages app. Contact names need Contacts access. Text is hidden on a locked screen, or always with **Hide message text**. A code in the latest message gets a copy button.
- **Coding agents:** Claude Code sessions in the Agents section, with what each is doing and lines changed, and permission requests you can approve or deny from the island. Settings, Coding agents, **Add Hooks** adds Continent's command hooks to `~/.claude/settings.json` after showing what changes, and backs the file up first. **Remove Hooks** takes them out. Unanswered approvals go back to the terminal after a minute.

Not built yet: a visualizer that follows the real audio, an AirPlay picker, rich Markdown in notes, Codex sessions, and hiding message text while screen sharing.

## Build and run

Choose **Show floating player** from the Continent menu bar icon to keep album art and
playback controls nearby. The player follows the same Music or Spotify track as the island.
Drag the player to move it, or close it from the player or the menu.
If Continent is already running, opening the app again also shows the player.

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

- `Sources/ContinentCore`: notch geometry, tray state, file copying, settings, the activity queue, battery and download rules, the shelf logic in `Shelf/` (layout, clipboard history, stats math, weather parsing, focus timer, AI usage parsing, Murmur history), and the file actions in `Files/`. No UI, fully unit tested.
- `Sources/Continent`: the AppKit and SwiftUI app. `IslandStyle.swift` holds every tunable size, color, and animation value. `Activities/` holds the Music, Spotify, CoreAudio, battery and Downloads watchers. `Shelf/` holds the widget services and views (`AgentWidgets.swift` for AI usage and Murmur), `HotKeys.swift` the Control-Option-V shortcut, `FileActionRunner.swift` runs file actions off the main thread, and `TrackedFolders.swift` watches tracked folders.
- `Tests/ContinentCoreTests`: Swift Testing suites.

## Stack

- Swift, SwiftUI + AppKit, Swift Package Manager
- macOS 14+
