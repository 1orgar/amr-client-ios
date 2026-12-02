<div align="center">

<img src="docs/images/amr-client-ios-social-preview.png" alt="AMR Client — Native iOS &amp; iPadOS Liquid Glass Remote for Audio &amp; Music Remote" width="100%">

<br>

# AMR Client — iOS &amp; iPadOS

**Your Mac’s Hi-Fi audio server in your pocket.**  
<sub>Native Swift 6 / SwiftUI &amp; Liquid Glass Remote for [AMR — Audio &amp; Music Remote](https://github.com/1orgar/amr)</sub>

[![Release](https://img.shields.io/github/v/release/1orgar/amr-client-ios?color=10b981&label=release)](https://github.com/1orgar/amr-client-ios/releases)
[![Platform](https://img.shields.io/badge/Platform-iOS%2026.0%2B%20%7C%20iPadOS%2026.0%2B-000000?logo=apple)](https://developer.apple.com/ios/)
[![Swift](https://img.shields.io/badge/Swift-6.0%20Strict%20Concurrency-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Dependencies](https://img.shields.io/badge/Dependencies-Zero%20External%20SDKs-10b981)](#architecture)
[![Server](https://img.shields.io/badge/Companion-1orgar%2Famr-2563eb)](https://github.com/1orgar/amr)
[![License: MIT](https://img.shields.io/badge/License-MIT-f59e0b.svg)](LICENSE)

[**🌐 Website**](https://amraudio.app) · [**📦 Latest Release**](https://github.com/1orgar/amr-client-ios/releases) · [**🖥 Mac Server (`1orgar/amr`)**](https://github.com/1orgar/amr) · [**🖼 Screenshots**](#-visual-overview) · [**🏛 Architecture**](#-architecture) · [**🛠 Build &amp; Sideload**](#-building--sideloading-on-iphone)

</div>

---

## 🖼 Visual Overview

### iPhone (OLED &amp; Liquid Glass)

<table>
  <tr>
    <td width="33.3%" valign="top">
      <a href="docs/images/screen-iphone-now-playing.png">
        <img src="docs/images/screen-iphone-now-playing.png" alt="Pure OLED Now Playing with Liquid Glass Tab Bar" width="100%">
      </a>
      <p align="center"><sub><b>Pure OLED Now Playing</b> — Sample-rate &amp; DR badge, ambient artwork glow, scrubber, hardware/amp volume slider &amp; Liquid Glass tabs.</sub></p>
    </td>
    <td width="33.3%" valign="top">
      <a href="docs/images/screen-iphone-signal-path.png">
        <img src="docs/images/screen-iphone-signal-path.png" alt="Signal Path Inspector and DSP Control" width="100%">
      </a>
      <p align="center"><sub><b>Signal Path Inspector</b> — Bit-Perfect verification, ALAC stream telemetry, 64-bit DSP presets, De-Clipper, Weiss De-Esser &amp; Late-Night DRC.</sub></p>
    </td>
    <td width="33.3%" valign="top">
      <a href="docs/images/screen-iphone-queue.png">
        <img src="docs/images/screen-iphone-queue.png" alt="Queue History and Upcoming Tracks" width="100%">
      </a>
      <p align="center"><sub><b>Queue &amp; History Timeline</b> — Jump to previous history or upcoming queue indices, swipe to remove, clear, or save queue to playlists.</sub></p>
    </td>
  </tr>
  <tr>
    <td width="33.3%" valign="top">
      <a href="docs/images/screen-iphone-album-detail.png">
        <img src="docs/images/screen-iphone-album-detail.png" alt="Album Detail with Tracklist and Digital Booklet" width="100%">
      </a>
      <p align="center"><sub><b>Album Detail &amp; Booklet</b> — Play/Shuffle album tracks, inspect partial library state &amp; open Digital Booklets.</sub></p>
    </td>
    <td width="33.3%" valign="top">
      <a href="docs/images/screen-iphone-artist-detail.png">
        <img src="docs/images/screen-iphone-artist-detail.png" alt="Library Artist Detail" width="100%">
      </a>
      <p align="center"><sub><b>Artist Library Detail</b> — Browse artist albums and songs in your library, shuffle tracks, or launch Artist Radio.</sub></p>
    </td>
    <td width="33.3%" valign="top">
      <a href="docs/images/screen-iphone-ai-curator.png">
        <img src="docs/images/screen-iphone-ai-curator.png" alt="Neural AI Curator and Sonic Bridge" width="100%">
      </a>
      <p align="center"><sub><b>Neural AI Curator &amp; Sonic Bridge</b> — 512-D geodesic playlist routing between artists, moods, or tracks plus AI Vibe Mixes.</sub></p>
    </td>
  </tr>
</table>

### iPadOS (Split-View &amp; StandBy TV)

<table>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/images/screen-ipad-home.png">
        <img src="docs/images/screen-ipad-home.png" alt="iPadOS Split-View Home and AI Stations" width="100%">
      </a>
      <p align="center"><sub><b>iPadOS Split-View &amp; AI Stations</b> — Persistent Now Playing stage paired with Neural AI Curator chips, Sonic Bridge, stations, albums &amp; playlists.</sub></p>
    </td>
    <td width="50%" valign="top">
      <a href="docs/images/screen-ipad-standby-tv.png">
        <img src="docs/images/screen-ipad-standby-tv.png" alt="StandBy TV Mode with 32-Band RTA" width="100%">
      </a>
      <p align="center"><sub><b>StandBy / TV Mode</b> — 60 fps 32-band RTA spectrum, distance-readable typography, capsule volume &amp; wake lock.</sub></p>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <a href="docs/images/screen-ipad-signal-path.png">
        <img src="docs/images/screen-ipad-signal-path.png" alt="Two-Column Signal Path Inspector, Room EQ and vDSP FFT" width="100%">
      </a>
      <p align="center"><sub><b>2-Column Signal Path, Room EQ &amp; FFT</b> — End-to-end CoreAudio/DAC telemetry beside Room FR Auto-PEQ, vDSP ultrasonic verifier &amp; EBU R128 meters.</sub></p>
    </td>
    <td width="50%" valign="top">
      <a href="docs/images/screen-ipad-inline-booklet.png">
        <img src="docs/images/screen-ipad-inline-booklet.png" alt="Inline Digital Booklet beside Split-View Player" width="100%">
      </a>
      <p align="center"><sub><b>Inline Digital Booklets</b> — Read studio session notes, mastering provenance &amp; track credits right beside the Now Playing pane.</sub></p>
    </td>
  </tr>
</table>

---

## ✨ Key Capabilities

**AMR Client** is a pure control surface built specifically for macOS hosts running [**Audio & Music Remote (`AMRMac`)**](https://github.com/1orgar/amr) — audio always stays bit-perfect on your Mac’s USB DAC, TCP integrated amplifier, BluOS, or UPnP renderer while your iPhone or iPad controls every parameter over LAN.

### 🎨 Pure `#000000` OLED, Motion Artwork + iOS 26 Liquid Glass
* **Adaptive Phone &amp; Tablet Layouts**: One-handed Liquid Glass navigation and persistent mini-player (`tabViewBottomAccessory`) on iPhone; full 2-column Split-View on landscape iPad with docked Now Playing controls and right-pane browsing.
* **Animated Motion Artwork &amp; Ambient Glow**: Streams Apple Music animated album loops (`AVPlayerLooper`) with authenticated proxy headers alongside zero-banding `ambient_rgb` OLED backdrops.
* **Built-In Offline Demo Mode**: Explore every screen cleanly without a running Mac host (`Explore Demo Mode`).

### 🔬 Signal Path, Room Auto-PEQ Calibration, DSP &amp; WLED
* **Bit-Perfect &amp; Audio Engine Inspector**: Inspect real-time source format (`ALAC 24-bit / 192 kHz`), True Hi-Res FFT status, Dynamic Range (`DR`), `LUFS`, Stereo Width &amp; L/R Balance, hardware DAC clock rate, and Hog / Integer buffer telemetry.
* **Live Room Auto-PEQ Microphone Calibration**: Measure your listening room directly from iPhone/iPad (or external USB calibration mics like UMIK-1) via an 8192-point Accelerate `vDSP` 31-band ISO 1/3-octave pink-noise analyzer, import WAV/AIFF/M4A sweeps, or manage room profiles.
* **Full Remote DSP, Renderer &amp; Ambilight Control**: Switch Bit-Perfect Passthrough vs. Studio PCM/DSD presets, Mastering De-Clipper, Weiss-Style De-Esser, Late-Night DRC, Instant Voice / Call Ducking (`-80%`), DAC Muting Guard, `100% Volume Lock`, BluOS/DLNA Discovery (`Disconnect DLNA → Local Mac DAC`), Local UPnP DMR, and **WLED Ambilight** modes (with automatic RGB cover-art palette sync).
* **Direct Hardware Attenuator &amp; Button Bridge**: Control external TCP integrated amplifiers (with SoundCheck dB readout) or Mac output via `60 ms` live-throttled sliders and optional foreground hardware volume stepping.

### 📺 StandBy / TV Mode &amp; 📖 Original PDF / Editorial Booklets
* **Fullscreen Living Room Mode**: Dedicated landscape / StandBy canvas featuring Motion Artwork, Hi-Res &amp; DR badges, 60 fps 32-band logarithmic RTA spectrum bars, WLED presets, quick AI Mood / Queue / configurable Library drawers (`set_tv_library_config` tile configurator), and playback-gated screen wake-lock.
* **Digital Booklets (`PDFKit` + Studio Credits)**: View original Apple Digital Booklet PDFs (`PDFView`), `APPLE DIGITAL MASTER` badges, liner notes, and full track-by-track studio credits (`composers`, `vocals`, `instruments`, `producers`, `studios`, `samples`, `ISRC`) via a modal sheet on iPhone or an inline side-panel workspace on iPad.

### 🪄 Explore Home, Library CRUD, AI Curator, Widgets &amp; Siri Shortcuts
* **Full AMR Protocol Parity**: Browse rich Explore shelves (`Top Picks`, `Weekly Mixes`, `New Releases & Albums`, `On Repeat`, `Personal Recommendations`, `Stations for You`, `Recently Played`, `Genres`, `Apple Music Top Charts`) with 10 procedural vector **Animated Plaques**, Playlists &amp; Library CRUD (add/remove tracks, albums, playlists, and artists with system-playlist protection), Queue (`History`, `Now Playing`, `Playing Next`, `Save Queue`, 1-tap `+ To Queue`), Search, Neural AI Curator, and geodesic **Sonic Bridge**.
* **Liquid Glass Live Activity, Control Center, Home Screen Widgets &amp; Siri**: Native Liquid Glass Lock Screen &amp; Dynamic Island Live Activity (`LiveActivityIntent`), 3 iOS Control Center / Action Button `ControlWidget`s (`Play / Pause`, `My Station`, `Late Night DRC`), `SystemSmall` &amp; `SystemMedium` Home Screen **Quick Remote** widgets, Siri &amp; Shortcuts (`AMRAppShortcutsProvider`), plus `MPNowPlayingInfoCenter` / `MPRemoteCommandCenter` integration.
* **Frictionless Pairing, Cloud Sync &amp; Guest QR Sharing**: Automatic Bonjour (`_amr._tcp`) discovery, QR invite scanner (`?invite=...` / `amr://`), manual Cloud Settings Sync (`Sync Now`), in-app **Guest Access QR** generator (`ShareLink`), and all 5 per-device capability permissions (`DAC`, `DSP`, `Room EQ`, `Late-Night`, `Library`).

---

## 🏛 Architecture

All networking, state synchronization, keychain identity, artwork caching, and Live Activity attributes live inside **`AMRKit`**, cleanly decoupled from SwiftUI views (**`AMRClientApp`**) and WidgetKit extensions (**`AMRWidgets`**) with **zero third-party dependencies**:

```text
  Sources/AMRClientApp   ──► SwiftUI & Liquid Glass UI (iPhone Tabs, iPad Split-View, StandBy TV, Booklets, Siri Shortcuts)
         │
         ▼
  Sources/AMRKit         ──► @Observable AMRSessionStore + PLL ScrubberClock + Bonjour & QR Pairing
         │                   ├── AMRWebSocketClient (RPC request/waiter & push events over LAN)
         │                   ├── AMRHTTPClient & ArtworkCacheManager
         │                   ├── KeychainIdentityStore, HostProfileStore & LibraryCacheStore
         │                   └── DemoAMRTransport (complete offline fixture implementation)
         │
         ├──► Sources/AMRWidgets   ──► Liquid Glass Live Activity, Dynamic Island, Control Center & Home Screen Widgets
         └──► Tests/AMRKitTests    ──► 39 Swift Testing unit tests across 5 suites (contracts, vDSP FFT, stores, QR & Demo)
```

---

## 🛠 Building &amp; Sideloading on iPhone

### Requirements
* **Xcode 26+** (Swift 6.0 / iOS 26.0 SDK)
* [**XcodeGen**](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
* Companion macOS server: [**AMR — Audio &amp; Music Remote**](https://github.com/1orgar/amr) on the same LAN

### 1. Generate Project &amp; Run Unit Tests
```bash
git clone https://github.com/1orgar/amr-client-ios.git
cd amr-client-ios

# Generates AMRClient.xcodeproj via XcodeGen, builds iOS app & runs all Swift tests
./build_app.sh all
```

### 2. Sideload onto Your Physical iPhone or iPad
1. Open [project.yml](project.yml) (or open the generated `AMRClient.xcodeproj` in Xcode) and set `DEVELOPMENT_TEAM` to your Apple Developer Team ID (`Signing & Capabilities` → **Automatically manage signing**).  
   If using a personal Apple ID team, ensure bundle identifiers in [project.yml](project.yml) (`org.ksholokhov.amr.ios`, `.widgets`, `.kit`) are unique to your account.
2. Connect your iPhone / iPad via USB (with **Developer Mode** enabled in *Settings → Privacy & Security*) and verify detection:
   ```bash
   ./build_app.sh devices
   ```
3. Build, sign, install, and launch directly on device:
   ```bash
   ./build_app.sh run
   ```

> **Language Support:** **English (`en`)** is the primary development and default interface language, with full **Russian (`ru`)** localization bundled in [Localizable.xcstrings](Resources/Localizable.xcstrings) and an instant in-app **English / Русский / System** language selector inside *System & Device*.

---

## 📄 License

Licensed under the [MIT License](LICENSE).
