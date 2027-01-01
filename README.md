# Wallnetic

> **Free, open-source live video wallpapers for macOS** — bring your own video, no library, no subscription.

[![macOS](https://img.shields.io/badge/macOS-13.0+-black.svg?style=flat&logo=apple)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-5.9+-F05138.svg?style=flat&logo=swift&logoColor=white)](https://swift.org/)
[![SwiftUI](https://img.shields.io/badge/SwiftUI-blue.svg?style=flat&logo=swift&logoColor=white)](https://developer.apple.com/xcode/swiftui/)
[![Metal](https://img.shields.io/badge/Metal-GPU-8E8E93.svg?style=flat&logo=apple)](https://developer.apple.com/metal/)
[![App Store](https://img.shields.io/badge/App%20Store-Download-blue.svg?style=flat&logo=app-store&logoColor=white)](https://apps.apple.com/app/apple-store/id6760347328?pt=119283143&ct=github-readme&mt=8)
[![CI](https://img.shields.io/github/actions/workflow/status/fatihkan/wallnetic/ci.yml?branch=main&label=CI)](https://github.com/fatihkan/wallnetic/actions)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Version](https://img.shields.io/badge/Version-1.6.1-blue.svg)](https://github.com/fatihkan/wallnetic/releases/latest)

<p align="center">
  <video src="https://github.com/user-attachments/assets/2ce4a8d2-d8ce-40f6-91e4-336af4ff9880" width="800" autoplay loop muted playsinline>
  </video>
</p>

## What is Wallnetic?

**Wallnetic is a free, open-source live wallpaper app for macOS.** It plays video as your desktop
background — any file you own, or anything you find on the wallpaper sites it can browse in-app.
It requires no account, has no subscription and no paid tier, collects no analytics, and is
released under the MIT license. Requires macOS 13 or later; universal binary for Apple Silicon
and Intel.

Unlike most apps in this category, Wallnetic ships **no large built-in catalogue**. You supply
the content: drag in a local file, browse eight sources from inside the app, or download optional
free wallpaper packs made for Wallnetic. That means the library is as good as you want it to be,
and the app carries none of the content liability that comes with hosting a third-party catalogue.

*Last updated: December 2026 · Current version: 1.6.1*

### Is there a Wallpaper Engine for Mac?

No — Valve has permanently declined a macOS port of Wallpaper Engine, so Workshop `.scene` files
cannot run natively on a Mac. **Wallnetic does not render Wallpaper Engine scenes.** What it does
is play standard video files (MP4, MOV, M4V, WebM, GIF) as your wallpaper, which covers the large
share of Workshop items that are plain video, once you have the file locally.

## Wallnetic vs other macOS live wallpaper apps

| | **Wallnetic** | Backdrop | Wallper | Wallspace | Vivid Walls |
|---|---|---|---|---|---|
| **Price** | **Free** | $1.99/mo · $29.99 lifetime | $14.99 one-time | Free · $12.99 Pro | Free · $9.99 |
| **Open source** | **Yes (MIT)** | No | No | No | No |
| **Account required** | **No** | No | No | No | No |
| **Bring your own video** | Yes | Yes | Yes | Yes | Yes |
| **Built-in library** | **Optional free packs** | Yes | 4,000+ | Yes | Via Wallpaper Engine |
| **In-app source browsing** | **8 sources** | Community library | Own library | Own library | — |
| **Per-display wallpaper** | Yes | Yes | Yes | Yes | Yes |
| **Per-Space wallpaper** | Manual recovery choices¹ | — | — | — | — |
| **Photo slideshow generator** | **Yes** | — | — | — | — |
| **Renders WE `.scene` files** | No | No | No | No | **Yes** |
| **Distribution** | Mac App Store | Direct | Direct | Direct · Homebrew | Direct |

*Competitor pricing and features as published on their own sites, September 2026. Corrections
welcome via issue or PR.*

¹ Since 1.5.0, Space selections are saved for manual recovery. Automatic per-Space switching is disabled because reliable desktop identity is unavailable; applying a choice affects all displays and Spaces. See [Space recovery](docs/SPACE_RECOVERY.md).

## Frequently asked questions

**Is Wallnetic really free?**
Yes. There is no paid tier, no subscription and no in-app purchase. The source is MIT-licensed, so
the current version cannot be taken away from you regardless of what happens later.

**Does it slow my Mac down?**
Wallnetic suspends video decoding when the Mac is locked, the screen saver is running, the display
is asleep, another user is switched in, or Low Power Mode is on. By default it also pauses every
display while a fullscreen app is in front. It can pause on battery power, and Calm Mode,
thermal-aware playback and Pause After can hold wallpaper motion. Ordinary windows covering the
desktop do not pause playback. We deliberately publish no single CPU percentage, because the figure
varies widely with clip resolution, frame rate and state — measure it yourself in Activity Monitor,
or follow the [benchmark protocol](docs/PLAYBACK_BENCHMARKS.md).

**Where do the wallpapers come from?**
From you. Drag in any video you own, or use the in-app browser to search Pexels, Pixabay,
Wallhaven, MyLiveWallpapers, DesktopHut, MoeWalls and MotionBGs.

**Can it play video on the lock screen?**
Wallnetic does not provide live lock-screen playback in either distribution. It can apply a
still frame from your current video as the system wallpaper; macOS controls its appearance
on the lock screen and in Mission Control. A screen saver is a separate integration.
See the [screen saver and lock-screen feasibility findings](docs/SCREENSAVER_FEASIBILITY.md).

**Does it work on Intel Macs?**
Yes. Wallnetic ships a universal binary supporting both Apple Silicon and Intel, on macOS 13 or
later.

<p align="center">
  <img src="docs/assets/1.6/1-home.jpg" width="49%" alt="Home shows what each display is playing: your videos, alive on your desktop">
  <img src="docs/assets/1.6/2-library.jpg" width="49%" alt="The Library: import your videos, then filter by length, resolution and color">
</p>
<p align="center">
  <img src="docs/assets/1.6/3-preview.jpg" width="49%" alt="Preview a wallpaper on any display before you apply it">
  <img src="docs/assets/1.6/4-fit.jpg" width="49%" alt="Fit with Blurred Backdrop fills the screen around portrait and narrow videos">
</p>
<p align="center">
  <img src="docs/assets/1.6/5-rules.jpg" width="49%" alt="Playback Rules: pause for chosen apps, when the Mac is idle, or on low battery">
  <img src="docs/assets/1.6/6-desktop.jpg" width="49%" alt="An optional Desktop Clock and a walking cat, drawn over your wallpaper">
</p>

<a href="https://buymeacoffee.com/fatihkan" target="_blank">
  <img src="https://cdn.buymeacoffee.com/buttons/v2/default-yellow.png" alt="Buy Me A Coffee" height="50">
</a>

---

## Features

### Netflix-Style Interface
- Home, Explore, Popular, and Discover tabs
- Full-screen hero banner with auto-rotating showcase
- Horizontal carousel sections with hover previews
- Dark theme optimized for media browsing

### Discover Wallpaper Sources
- Browse 8 wallpaper sources: Pixabay, Pexels, Wallhaven, MyLiveWallpapers, DesktopHut, MoeWalls, MotionBGs, Steam Workshop
- Optional [wallpaper packs](docs/WALLPAPER_PACKS.md) in Discover > Browse Packs, downloaded from this repository only when you choose
- In-app browser with automatic video download detection
- Scan any page to find and download all videos
- Progress tracking with auto-import to library

### Live Video Wallpapers
- Play any video file (MP4, MOV, M4V, GIF, WebM) as your desktop background
- Seamless looping with zero stuttering
- [Trim](docs/LOOP_RANGE.md): loop only part of a Library video, set frame
  by frame, without modifying or re-encoding the original
- [Framing](docs/SCALING.md#framing-zoom-and-position-419): zoom in and choose which part of the
  picture stays on screen, saved per wallpaper
- [Optimized copies](docs/OPTIMIZED_VIDEO_COPIES.md): an optional, separate copy of a heavy video;
  the original is never changed
- [Storage settings](docs/LIBRARY_STORAGE.md): see how much space the Library uses and clear unused caches
- [A bundled sample](docs/ONBOARDING_SAMPLE.md) in the welcome tour that works offline
- Drag & drop or file picker import

### Space Selection Recovery
- Preserve previous Space wallpaper choices after relaunch or display changes
- Name, edit and manually apply saved choices without reimporting Library media
- Settings > Spaces, or right-click a wallpaper > "Save for Space Recovery"
- Automatic Space matching is unavailable. Applying a saved choice affects all displays and Spaces, without binding it to an individual desktop. [Behavior and limits](docs/SPACE_RECOVERY.md)

### System Wallpaper Still-Frame Sync
- Apply a still frame of the selected video to the system wallpaper
- Settings > Spaces > "Sync video frame to system wallpaper"
- Disabling sync attempts to restore the previously recorded image for each connected display
- Live lock-screen playback and an installable Wallnetic screen saver have not shipped.
  A separate [screen saver development candidate](docs/STANDALONE_SCREEN_SAVER.md)
  uses bundled original videos; system-host and signed distribution checks remain open.

### Multi-Monitor Support
- Set different wallpapers for each display
- Same wallpaper across all monitors option
- Automatic display detection and hot-plug support

### Wallpaper Effects
- Brightness, contrast, saturation, blur, tint, and vignette
- 8 presets: None, Dim, Vivid, Moody, Film, B&W, Dreamy, Focus
- Real-time CIFilter effects on video layer
- [Desktop clock](docs/DESKTOP_CLOCK.md): an optional clock and date on
  each display's wallpaper, below desktop icons, in English with your region's
  date and time format, with glass text as a choice on macOS 26
- [Desktop companion](docs/DESKTOP_COMPANIONS.md): an optional cat on each
  display's wallpaper, with no extra permission. One looks over the bottom
  edge and follows the pointer with its eyes; the other walks along it, stops
  to look at the pointer and sits down now and then

### Daily Schedule
- [Daily wallpaper schedule](docs/WALLPAPER_SCHEDULE.md) on a timeline in Settings > Schedule,
  replacing the four fixed time-of-day slots; earlier slot settings carry over
- Per-item durations for playlist wallpapers

### Notification Center Widget
- Glassmorphism clock widget with wallpaper background
- Play/pause and next wallpaper controls
- Favorites quick-switch thumbnails
- Small, Medium, and Large sizes

### Dynamic Island
- Floating control pill at the top of your screen
- Compact mode: wallpaper thumbnail + play/pause
- Expanded mode: full controls, rename, shuffle, favorite
- Notch-aware layout &mdash; wraps around MacBook Pro notch
- Auto-collapse after 5 seconds

### Wallpaper Rename
- Right-click any wallpaper > Rename
- Custom display titles without changing file names
- Available on all screens: Home, Explore, Popular, Library
- Reset to original name anytime

### Dock Icon Hiding
- Settings > General > "Hide Dock icon"
- Run as menu bar-only app
- Access via menu bar icon or Dynamic Island

### Striking UI Effects
- Glow cards with hover effects
- Neon navigation tabs
- Glass morphism backgrounds
- Staggered entrance animations
- Animated gradient backgrounds

### Audio Visualizer
- Disabled since 1.3.1 and not reachable in the app: it no longer captures
  microphone or system audio, and no audio permission is requested.

### Smart Power Management
- [Calm Mode and thermal-aware playback](docs/CALM_MODE.md): hold wallpaper motion
  from the menu bar or Shortcuts, with optional pausing during sustained heat.
  Manual pauses, power restrictions and expired playback timers remain effective.
- Optional [Pause After](docs/PAUSE_AFTER.md): global or per-wallpaper intervals,
  a retained still frame after expiry, and optional desktop-clear replay
- Auto-pause on battery power with opt-in prompt
- "Always play on battery" toggle in Settings for users who prefer live playback
- "Bir daha sorma" / remember-choice checkbox in the prompt
- Pause when fullscreen apps are active
- Automatic resume when conditions change
- `CGWindowListCopyWindowInfo` runs off the main thread (no UI stalls)

### Apple Shortcuts & Siri
- Set Wallpaper, Next Wallpaper, Toggle Playback, Random Wallpaper, Toggle Calm Mode, Set Calm Mode
- Siri: "Change wallpaper in Wallnetic"
- macOS 14+ required

### Performance
- **Metal GPU acceleration** for smooth playback
- 3 performance modes: Quality (up to 60 FPS), Balanced (30 FPS), Battery Saver (15 FPS)
- Frame-rate limits apply to Metal presentation at normal video speed; AVPlayer
  retains the video's original frame rate. See [playback profiles](docs/PLAYBACK_PROFILES.md)
  for engine policies and validation limits.
- Stops decoding when the Mac is locked, the screen saver is running, the
  display is asleep or Low Power Mode is on, and by default while a fullscreen
  app is in front. Ordinary windows covering the desktop do not pause playback.
- Async image caching

### Languages
- English, German, French, Japanese and Simplified Chinese, from version 1.6.
- Spanish, Italian, Brazilian Portuguese, Russian and Korean, from version
  1.6.1.
- Wallnetic follows your Mac's language. To choose another one, use
  Settings > General > Language.
- **The translations are open to revision.** They were made with AI
  assistance and not every line has been read by a native speaker. If
  something reads wrong, is cut off or was left in English, open a
  [Translation Correction](https://github.com/fatihkan/wallnetic/issues/new?template=translation.md)
  issue, or correct it yourself: see [Translations](CONTRIBUTING.md#translations).

---

## Installation

### Requirements

| Component | Requirement |
|-----------|-------------|
| macOS | 13.0 (Ventura) or later |
| Processor | Apple Silicon (M1/M2/M3/M4) or Intel |
| RAM | 4 GB minimum |
| Storage | 50 MB + your video files |

### Mac App Store

<a href="https://apps.apple.com/app/apple-store/id6760347328?pt=119283143&amp;ct=github-readme&amp;mt=8">
  <img src="https://toolbox.marketingtools.apple.com/api/v2/badges/download-on-the-mac-app-store/black/en-us" alt="Download on the Mac App Store" height="50">
</a>

### Direct Download

| Platform | Download |
|----------|----------|
| macOS (Apple Silicon) | [Wallnetic_1.6.1_arm64.dmg](https://github.com/fatihkan/wallnetic/releases/download/v1.6.1/Wallnetic_1.6.1_arm64.dmg) |
| macOS (Intel) | [Wallnetic_1.6.1_x86_64.dmg](https://github.com/fatihkan/wallnetic/releases/download/v1.6.1/Wallnetic_1.6.1_x86_64.dmg) |

The DMGs use the same application source and version **1.6.1 (15)** as the App Store release.
They are ad-hoc signed and not notarized. [SHA-256 checksums](https://github.com/fatihkan/wallnetic/releases/download/v1.6.1/SHA256SUMS.txt) are included with the release.

> **"Wallnetic is damaged and can't be opened"** &mdash; This happens because the DMG is not notarized by Apple. Run this command in Terminal after dragging Wallnetic to Applications:
> ```bash
> xattr -cr /Applications/Wallnetic.app
> ```
> Then open the app normally. Alternatively, right-click > Open > Open, or go to System Settings > Privacy & Security > Open Anyway.

### Build from Source

```bash
git clone https://github.com/fatihkan/wallnetic.git
cd wallnetic/src/Wallnetic
brew install xcodegen
xcodegen generate
open Wallnetic.xcodeproj
# Build and run (Cmd + R)
```

> Requires Xcode 15.0+ and macOS 13.0+

---

## Tech Stack

| Component | Technology |
|-----------|------------|
| Language | Swift 5.9 |
| UI | SwiftUI |
| Video Engine | AVFoundation + AVPlayerLooper |
| GPU Rendering | Metal |
| Architecture | MVVM + Services |
| Widget | WidgetKit |
| In-App Purchase | StoreKit 2 |
| Project Gen | XcodeGen |

---

## Keyboard Shortcuts

### In-App
| Shortcut | Action |
|----------|--------|
| `Cmd + I` | Import videos |
| `Cmd + P` | Toggle play/pause |
| `Cmd + Shift + M` | Toggle Calm Mode (while Wallnetic is active) |
| `Cmd + N` | Next wallpaper |
| `Cmd + F` | Search |
| `Cmd + O` | Open main window |
| `Cmd + ,` | Settings |

### Global (System-Wide)
| Shortcut | Action |
|----------|--------|
| `Cmd + Shift + →` | Next wallpaper |
| `Cmd + Shift + ←` | Previous wallpaper |
| `Cmd + Shift + P` | Toggle play/pause |
| `Cmd + Shift + R` | Random wallpaper |

> Global hotkeys work from any app. Enable them in `Settings → General → Global hotkeys`.

---

## Roadmap

### v1.0 &mdash; Core
- [x] Video playback engine with seamless looping
- [x] Multi-monitor support
- [x] Library management with collections and favorites
- [x] Smart power management
- [x] Metal GPU rendering
- [x] Notification Center widget
- [x] Menu bar controls

### v1.1
- [x] Netflix-style UI redesign
- [x] Discover wallpaper sources (Pixabay, Pexels, web browser)
- [x] Space wallpaper selections (manual recovery since 1.5.0; automatic matching is unavailable)
- [x] System wallpaper still-frame sync (live lock-screen playback is unavailable)
- [x] Wallpaper effects (blur, brightness, tint, vignette)
- [x] Time-of-day auto switch
- [x] Apple Shortcuts & Siri integration
- [x] GIF/WebM/WebP format support
- [x] Crossfade transitions (removed in 1.4.2)
- [x] Performance modes

### v1.2
- [x] Dynamic Island &mdash; floating control pill at screen top (notch-aware)
- [x] Wallpaper rename &mdash; custom display titles via right-click > Rename
- [x] Dock icon hiding &mdash; run as menu bar-only app
- [x] Striking UI effects &mdash; glow cards, neon navigation, glass morphism, staggered animations
- [x] Code review bug fixes &mdash; Equatable/Hashable contract, import file copy, force-unwrap safety

### v1.3
- [x] Audio Visualizer overlay on desktop (#129) &mdash; 64-column FFT burst with color gradient
- [x] Global hotkeys &mdash; `Cmd+Shift+←/→/P/R` for previous, next, play/pause, random
- [x] Battery-mode prompt with "Always play on battery" Settings toggle (#172)
- [x] FFT hot-path optimizations &mdash; pre-allocated vDSP buffers, pointer arithmetic (#163)
- [x] PowerManager off-main-thread fullscreen detection (#168)
- [x] WallpaperManager decomposition &mdash; Library / MetadataStore / WidgetSync services (#149)
- [x] Notification → delegate refactor for direct playback calls (#170)
- [x] 37 unit tests for Wallpaper, URL helpers, async init (#140)
- [x] Privacy Manifest (`PrivacyInfo.xcprivacy`) for App Store compliance (#164)
- [x] MRMediaRemote private framework gated to `#if DEBUG` for store builds (#165)
- [x] Centralized `os.log` logging — 93 `print`/`NSLog` → `Log.*` registry across 31 categories (#169)
- [x] Audio Visualizer customization &mdash; sensitivity slider, 3 styles (Bars/Waveform/Dots), 6 corner positions, S/M/L sizes (#159, #160, #161, #162)
- [x] Photos slideshow generator &mdash; create wallpapers from your Apple Photos library with Ken Burns and crossfade transitions (#137)

### v1.3.1 &mdash; Hardening
- [x] Unlock/wake crash fix (#206) &mdash; NSPanel/NSWindow over-release on close under ARC
- [x] OverlayWindowFactory &mdash; centralized window creation, prevents the over-release bug class (#214)
- [x] Deep-link consolidation &mdash; single `DeepLinkHandler` entry point, HTTPS-only gated import (#214)
- [x] Security/privacy sweep &mdash; Spotify SSRF block, Content-Disposition fix, PII → Keychain (#207)
- [x] Crash/hang & data-race fixes &mdash; AIService, Photos, DownloadManager, AudioVisualizer (#208, #210)
- [x] Wake/power main-thread hardening (#211)

### v1.4.0 &mdash; Reliability & Rotation
- [x] Playlist / Shuffle &mdash; auto-rotate wallpapers on an interval (library, favorites, or a collection)
- [x] System wallpaper sync &mdash; lock screen & Mission Control show a still frame of your video
- [x] Playback watchdog &mdash; detects and recovers frozen wallpapers automatically
- [x] In-app App Store rating prompt
- [x] macOS 26 Tahoe fix &mdash; invisible window close/minimize buttons (#228)

### v1.4.1 &mdash; Power
- [x] Pauses decoding while the desktop is fully covered, per display (removed in 1.4.2: it caused hitching)
- [x] Pauses on screen lock and fast user switching
- [x] Screen-saver pausing fixed &mdash; the observers could never fire before
- [x] Watchdog no longer restarts a deliberately suspended renderer

### v1.4.2 &mdash; Reliability
- [x] More reliable wallpaper loading, switching and looping, with aspect-fill playback
- [x] Ordinary windows no longer pause and restart the wallpaper decoder
- [x] User-requested pauses stay paused across power and session events
- [x] Native title bars for the main and Settings windows

### v1.5.0 &mdash; Motion Control
- [x] Trim: loop a chosen part of a video without changing the original
- [x] Optional desktop clock and date on each display's wallpaper
- [x] Pause After, Calm Mode, playback profiles and optional thermal-aware playback
- [x] Per-display playback status and pause reasons in the menu bar
- [x] Daily schedule timeline and per-item playlist durations
- [x] Welcome-tour sample, Storage settings, optimized copies and optional wallpaper packs
- [x] Saved Space choices replace automatic per-Space switching
- [x] HDR, widget clock and Metal aspect-ratio fixes

### v1.6.0 &mdash; New Look and Playback Rules
- [x] Home shows each display's wallpaper and status; toolbar tabs; Liquid Glass on macOS 26
- [x] Preview a wallpaper before applying it
- [x] Fit with Blurred Backdrop scaling
- [x] Playback Rules for chosen apps, idle time, low battery and the display in use
- [x] Optional Desktop Companion cat and a Glass style for the Desktop Clock
- [x] The interface in German, French, Japanese and Simplified Chinese

### v1.6.1 &mdash; Ten Languages (current)
- [x] The interface in Spanish, Italian, Brazilian Portuguese, Russian and Korean
- [x] Settings and Home fixes for labels that were cut off or left in English

### v2.0 &mdash; Planned
- [ ] AI video generation from text prompts
- [ ] 3D perspective wallpaper carousel
- [ ] Wallpaper marketplace
- [ ] Music reactive mode
- [ ] iCloud library sync

---

## Changelog

Release notes live in [CHANGELOG.md](CHANGELOG.md), formatted to
[Keep a Changelog](https://keepachangelog.com/) and [SemVer](https://semver.org/).

Latest: **[1.6.1](CHANGELOG.md#161--2026-12-26)** — the interface in Spanish,
Italian, Brazilian Portuguese, Russian and Korean, which makes ten languages,
and fixes for labels that were cut off or left in English.

---

## Contributing

Contributions are welcome! Please feel free to submit a Pull Request.

1. Fork the repository
2. Create your feature branch (`git checkout -b feature/amazing-feature`)
3. Commit your changes (`git commit -m 'Add amazing feature'`)
4. Push to the branch (`git push origin feature/amazing-feature`)
5. Open a Pull Request

---

## Author

**Fatih Kan**

- Website: [wallnetic.app](https://wallnetic.app)
- GitHub: [@fatihkan](https://github.com/fatihkan)
- Twitter: [@KanFatih](https://twitter.com/KanFatih)

---

## License

This project is licensed under the MIT License &mdash; see the [LICENSE](LICENSE) file for details.

## Privacy

Wallnetic does not collect any personal data. All wallpapers are stored locally on your Mac. See [PRIVACY.md](PRIVACY.md) for details.

---

<p align="center">
  Made with care for Mac users who deserve better wallpapers.
</p>
