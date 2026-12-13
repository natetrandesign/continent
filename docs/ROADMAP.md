# Continent roadmap

Goal: a personal macOS notch utility with feature parity to Droppy (getdroppy.app), built from scratch for my own Mac and for learning Swift and macOS.

## Ground rules

- **Copy features, not the product.** Features are ideas and fair game. Droppy's code, name, icons, artwork, screenshots and marketing copy are not. Nothing is decompiled or lifted from their app bundle.
- **Source of truth for features:** the public pages on getdroppy.app, read 2026-12-10. Anything that page doesn't describe gets designed fresh.
- **Personal use first.** No App Store, no licensing, no sales. If this ever becomes a product, revisit naming, signing, notarization and differentiation.
- **Ship in phases.** Each phase ends with a working app on my Mac. No phase over about two weeks.

## Build setup

- Swift 6.3 via Command Line Tools, Swift Package Manager. Xcode is not installed.
- An `.app` bundle is produced by a script around `swift build` (Info.plist, `LSUIElement`, ad-hoc codesign).
- macOS 14+ target. Dev machine runs macOS 27.

## Feature inventory

Everything Droppy's site lists, grouped by phase. Difficulty notes are my estimates, not verified yet.

### Phase 1: the island (core)

- Notch-anchored panel that expands on hover, collapses on exit
- Floating island on Macs and displays without a notch
- Multi-display support (island on each display)
- File Tray: drop files into the island, drag them back out
- Pinned folders in the tray
- Basic settings window, launch at login

### Phase 2: media and live activities

Shipped (2026-12-10):

- Now Playing for Music and Spotify: album art, play/pause/skip, waveform beside the camera
- Volume heads-up (shown alongside the system HUD, not replacing it)
- Battery low alerts at 20/10/5% and a charging heads-up
- Download-finished heads-up (file, size, folder)

How it works: Music and Spotify post distributed notifications on every track and play-state change, so there is no polling. AppleScript reads the track at launch, fetches artwork and sends controls, and only talks to apps that are already running. Volume uses CoreAudio property listeners, battery uses IOKit power-source notifications, and downloads use a file-system watcher on ~/Downloads with a short settle delay.

Deferred:

- Replacing the system volume and brightness HUD (needs Accessibility access to swallow media keys)
- Brightness (no public API for built-in display brightness changes)
- AirPods battery ring (Bluetooth battery reads are private API)
- Output device picker
- Waveform driven by real audio levels (needs audio capture permission; today it is decorative)
- Two activities at once (side bubbles)
- Now Playing for browsers and other apps (the system-wide Now Playing API is private)

### Phase 3: shelf and widgets

Shipped (2026-12-10):

- Shelf page in the open island, with a Tray/Shelf switch and a Control-Option-V shortcut
- Shelf editor in Settings: add, remove and reorder widgets
- Clipboard history (text, last 20, memory only, skips password managers)
- Calendar and Reminders through EventKit: next events and due reminders for today and tomorrow
- Weather from Open-Meteo for a city picked by name, with a refresh setting
- System stats: CPU with a graph, memory, free disk, network up and down
- Focus timer (25/5) and Stay awake (1 hour, 3 hours, until off)

How it works: each widget's service runs only while that widget is on the shelf. The shortcut uses the Carbon hot key API, which needs no Accessibility permission. CPU and network come from Mach host statistics and interface counters, sampled every 2 seconds. Stay awake holds a display-sleep assertion, the same one `caffeinate -d` uses.

Deferred:

- Resizing widgets and widget folders
- GPU load and temperatures (need private IOKit/SMC calls)
- Apple Notes sync (AppleScript only, fragile) and Google Calendar
- Images and files in clipboard history, and keeping history across relaunches
- Timer lengths you can change, and a timer heads-up in the closed island

### Phase 4: file actions

Shipped (2026-12-10):

- Tracked folders: new files in a watched folder appear in the tray
- Rename, zip, unzip, make images and PDFs smaller, convert images (JPEG, PNG, HEIC), from a tile's right-click menu
- Reorder the tray by dragging a tile back onto it

How it works: zip and unzip run `/usr/bin/ditto`, as Finder does. Images go through ImageIO, keeping metadata. PDFs are re-saved through PDFKit with macOS's "Reduce File Size" Quartz filter; PDFKit's own JPEG and screen-optimize write options produced a byte-identical file in testing, so they aren't used. Every result is written under a hidden name and moved into place when complete, so folder watchers never pick up a half-written file.

Deferred:

- Screenshot and screen recording capture with a quick editor (needs Screen Recording permission)
- Share by link (storage service not chosen yet)
- Acting on several tray files at once (zip together, convert all)

### Agent widgets (pulled forward from Phase 5)

Shipped (2026-12-10):

- AI usage widget: plan limit left for Claude and ChatGPT (5-hour and weekly), with reset times and each service's colors
- Murmur widget: recent dictations, click to copy, plus a searchable history window

How it works: Claude's numbers come from the usage endpoint Claude Code's `/usage` reads, with Claude Code's own token from the Keychain item "Claude Code-credentials", read through `/usr/bin/security`. Claude Code rewrites that item with the same tool whenever it renews its sign-in, which resets the item's access list to Apple's tools; reading it directly would ask for the login password every few hours. ChatGPT's come from the usage endpoint Codex reads, with Codex's token from `~/.codex/auth.json`; Continent never renews either token: when one expires, the owning tool renews it the next time it runs. Murmur's history is its SQLite file, opened query-only (SQLite refuses any change to the data) and re-read when its modification stamp changes. It isn't opened with SQLite's read-only flag: Murmur keeps the file in WAL mode and removes the -wal and -shm files after each write, and a read-only connection can't recreate them.

Both response formats were checked live on 2026-12-10: Claude's (`five_hour` and `seven_day`, each with `utilization` and `resets_at`) and ChatGPT's. Claude's meter needs Claude Code's command-line sign-in (`claude auth login`); signing in to the Claude desktop app doesn't write that Keychain item.

Deferred:

- More providers (Cursor, Gemini, OpenRouter)
- The rest of Droppy's Agents feature: live tool-call timeline, task launcher, inline approvals

### v1 scope (built 2026-12-11)

- [x] Two activities at once, primary left of the camera, secondary right; hover pauses expiry
- [x] Download progress ring (Safari totals from the bundle's Info.plist, unverified key names; Chrome and Firefox indeterminate)
- [x] Battery full heads-up and the Batteries shelf card
- [x] AirPods and Bluetooth headphone battery on connect and when low
- [x] Track-change title card, paused art lingers 10 seconds, scrub bar
- [x] Weather hourly and five-day, cached offline
- [x] Notes: Markdown files, shelf card, editor, Control-Option-N
- Messages: built, then removed 2026-12-11 at Nathan's request
- [x] Claude Code sessions and approvals through command hooks
- [ ] Real-audio visualizer (needs a system audio tap and permission)
- [ ] AirPlay output picker
- [ ] Rich Markdown rendering in notes
- [ ] Codex sessions

### Phase 5: the Droplets (plug-in modules)

Droppy ships 56. Each becomes an optional module that can be turned on or off.

- **Productivity:** Action Ring, Thunderstorm (search + act), DropClip (act on selected text), Quick Translate, Calculator, Emoji Picker, Notes, Teleprompter, Meetings, Window Snap, Finder Services, Keys, KeyWipe, Magnify, Text Capture (OCR), Voice Transcribe, Element Capture, Remove Background, Camera (mirror)
- **Media:** Apple Music Controls, Spotify, Lyrics (synced), Audio Control (per-app volume: hard, needs an audio driver or private API)
- **System:** System Stats, Batteries, Cleaner (app uninstaller), Notifications (reply in island: hard, no public API), Lid Fold, Breather, Stay Awake, Fringe, LiquidMouse
- **Developer and AI:** Agents (watch Claude Code, Codex, Cursor tool calls), AI Stats, OpenRouter Usage, MCP, Xcode Builds, Termi-Notch (terminal in the notch), Devly
- **Integrations with other apps:** Alfred Workflow, Obsidian, Things 3, Plane Tasks, LocalSend, DockDoor, Thaw, Kaset, CleanMyMac, Mechey, Pixpaw
- **Data:** Weather, Calendar, Stocks & Crypto, Sales, Pomodoro
- **Cloud:** Droppy Cloud equivalent (see Phase 7)

Several names are other people's apps. Those modules talk to the app if it's installed; they don't reimplement it.

### Phase 6: lock screen and floating player

- Lock screen Now Playing with full-bleed art, clock, lyrics, queue, artist page
- Floating mini player at high refresh rate
- **Risk:** macOS gives third-party apps no supported way to draw on the lock screen. Droppy may use private APIs or a window-level trick. Needs a spike before committing.

### Phase 7: phone companion and sync

- iPhone and Android companion apps (clipboard, files, some modules)
- Beam: send photos, files and text phone to Mac, end-to-end encrypted
- Sync service with per-user keys
- These are separate projects with their own repos. Out of scope until Phases 1 to 4 are done.

### Polish (ongoing)

- Liquid Glass styling, low-battery visual mode, pause work while locked or asleep
- Localization (Droppy ships 28 languages; English first)

## Non-goals for now

- Selling it, licensing, trials
- Matching Droppy's visual design pixel for pixel
- Phone apps before the Mac app is useful daily
