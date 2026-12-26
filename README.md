<div align="center">

<img src="docs/images/amr-client-ios-social-preview.png" alt="AMR Client — Native iOS &amp; iPadOS Liquid Glass Remote for Audio &amp; Music Remote" width="100%">

<br>

# AMR Client — iOS, iPadOS &amp; watchOS

**Your Mac’s Hi-Fi audio server in your pocket — and on your wrist.**  
<sub>Native Swift 6 / SwiftUI &amp; Liquid Glass Remote for [AMR — Audio &amp; Music Remote](https://github.com/1orgar/amr)</sub>

[![Release](https://img.shields.io/github/v/release/1orgar/amr-client-ios?color=10b981&label=release)](https://github.com/1orgar/amr-client-ios/releases)
[![Platform](https://img.shields.io/badge/Platform-iOS%2026%2B%20%7C%20iPadOS%2026%2B%20%7C%20watchOS%2026%2B-000000?logo=apple)](https://developer.apple.com/ios/)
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

### Apple Watch (watchOS 26 Companion)

<table>
  <tr>
    <td width="25%" valign="top">
      <a href="docs/images/screen-watch-now-playing.png">
        <img src="docs/images/screen-watch-now-playing.png" alt="Apple Watch Now Playing with Digital Crown Volume" width="100%">
      </a>
      <p align="center"><sub><b>Now Playing &amp; Digital Crown</b> — Ambient artwork glow, lossless/DSD badge, live progress &amp; Crown volume.</sub></p>
    </td>
    <td width="25%" valign="top">
      <a href="docs/images/screen-watch-queue.png">
        <img src="docs/images/screen-watch-queue.png" alt="Apple Watch Queue and Shuffle/Repeat" width="100%">
      </a>
      <p align="center"><sub><b>Queue Control</b> — Shuffle/Repeat toggles and 1-tap jump to any upcoming track.</sub></p>
    </td>
    <td width="25%" valign="top">
      <a href="docs/images/screen-watch-library.png">
        <img src="docs/images/screen-watch-library.png" alt="Apple Watch Stations and Playlists" width="100%">
      </a>
      <p align="center"><sub><b>Stations &amp; Playlists</b> — Launch personal radio stations and playlists straight from your wrist.</sub></p>
    </td>
    <td width="25%" valign="top">
      <a href="docs/images/screen-watch-audio.png">
        <img src="docs/images/screen-watch-audio.png" alt="Apple Watch Audio Hub, Amp and DSP Presets" width="100%">
      </a>
      <p align="center"><sub><b>Audio &amp; DSP Hub</b> — Amp Power/Mute, Late Night DRC, Voice Ducking, Stop After Track &amp; DSP presets.</sub></p>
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
* **3-Tab Bit-Perfect &amp; Per-DAC Signal Path Inspector (`Path & Output` · `DSP & Room` · `Analysis`)**: Inspect real-time source format (`ALAC 24-bit / 192 kHz`), True Hi-Res FFT status, Dynamic Range (`DR`), `LUFS`, Stereo Width &amp; L/R Balance, Mac-configured per-DAC custom stages (`DDC`, `Reclocker`, `Preamp`, `Power Amp`, `Speakers`) with live stream rates, hardware DAC clock rate, `AMRHiResBridge`, and Hog / Integer / Direct ALSA DMA buffer telemetry — with **Instant DSP/PEQ A/B &amp; Blind Test** and flicker-free native UIKit dropdown menus immune to 20 Hz FFT/RTA updates.
* **Live Room Auto-PEQ Microphone Calibration**: Measure your listening room directly from iPhone/iPad (or external USB calibration mics like UMIK-1) via an 8192-point Accelerate `vDSP` 31-band ISO 1/3-octave pink-noise analyzer, import WAV/AIFF/M4A sweeps, or manage room profiles.
* **Full Remote 64-Bit DSP, `SDM-Link v1` / `UPnP Native DSD512` &amp; Ambilight Control**: Switch Bit-Perfect Passthrough vs. `DSD512 Dynamic 7EC` (`Radix-4 Viterbi Trellis`) and `20/24-bit R2R NOS` (`LNS15`/`NS9` + `ZOH sinc⁻¹`) presets across USB DACs, `SDM-Link v1` (`UDP-ISO` / `TCP` Direct ALSA DMA) endpoints, and `UPnP Native DSD512` (`.dff`/`.dsf`) renderers; control Mastering De-Clipper, Weiss-Style De-Esser, Late-Night DRC, **WLED Ambilight** modes, and remote **AMR Mac OTA Server Updates**.
* **10-Brand TCP Hardware Attenuator &amp; Button Bridge**: Control external TCP preamplifiers and integrated amplifiers (Power/Standby, warm-up countdown, optional `±1%` micro-stepping, SoundCheck dB readout, and offline TCP recovery) or Mac output via `60 ms` live-throttled sliders and optional hardware volume stepping.

### 📺 StandBy / TV Mode, 🌙 Sleep Timer &amp; 📖 Original PDF / Editorial Booklets
* **Fullscreen Living Room Mode**: Dedicated landscape / StandBy canvas featuring Motion Artwork, Hi-Res &amp; DR badges, 60 fps 32-band logarithmic RTA spectrum bars, combined Display / WLED / **Tandem OLED Shield** menu with auto-hiding top bar, quick AI Mood / Queue / configurable Library drawers (`set_tv_library_config` tile configurator), and playback-gated screen wake-lock.
* **Audiophile Sleep Timer**: 15–60 min countdowns, **End of Current Track**, or **End of Current Album** with optional 30-second gentle volume fade-out (with restore) and automatic external amplifier Standby.
* **Digital Booklets (`PDFKit` + Studio Credits)**: View original Apple Digital Booklet PDFs (`PDFView`), `APPLE DIGITAL MASTER` badges, liner notes, and full track-by-track studio credits (`composers`, `vocals`, `instruments`, `producers`, `studios`, `samples`, `ISRC`) via a modal sheet on iPhone or an inline side-panel workspace on iPad.

### 🪄 Explore Home, Library CRUD, AI Curator, Widgets &amp; Siri Shortcuts
* **Full AMR Protocol Parity**: Browse rich Explore shelves (`Top Picks`, `Weekly Mixes`, `New Releases & Albums`, `On Repeat`, `Personal Recommendations`, `Stations for You`, `Recently Played`, `Genres`, `Apple Music Top Charts`) with 10 procedural vector **Animated Plaques**, compact PWA-proportioned Album/Playlist/Artist headers, swipe-to-queue &amp; long-press context menus, Playlists &amp; Library CRUD with real-time push sync, Queue (`History`, `Now Playing`, `Playing Next`, `Save Queue`, 120Hz Drag-and-Drop reorder), Search, Neural AI Curator, geodesic **Sonic Bridge**, and **iPad Magic Keyboard** shortcuts.
* **Native Lock Screen Player, Control Center, Home &amp; Watch Widgets &amp; Siri**: `MPNowPlayingInfoCenter` / `MPRemoteCommandCenter` Lock Screen &amp; Dynamic Island media controls with hardware `+/-` volume stepping, 7 iOS Control Center / Action Button `ControlWidget`s (`Play / Pause`, `My Station`, `Late Night DRC`, `Voice Ducking`, `Stop After Track`, `Amp Power`, `Cycle DSP Preset`), live-snapshot `SystemSmall` &amp; `SystemMedium` Home Screen **Quick Remote** widgets, Apple Watch **Complications** (`AMRWatchWidgets`) + **Double Tap** Play/Pause, and parameterized EN/RU Siri &amp; Shortcuts (`AMRAppShortcutsProvider`).
* **Frictionless Pairing, Cloud Sync &amp; Guest QR Sharing**: Automatic Bonjour (`_amr._tcp`) discovery, QR invite scanner (`?invite=...` / `amr://`), manual Cloud Settings Sync (`Sync Cloud`), in-app **Guest Access QR** generator (`ShareLink`), and all 5 per-device capability permissions (`DAC`, `DSP`, `Room EQ`, `Late-Night`, `Library`).

---

## 🏛 Architecture

All networking, state synchronization, keychain identity, artwork caching, and App Intents live inside **`AMRKit`**, cleanly decoupled from SwiftUI views (**`AMRClientApp`**, **`AMRWatchApp`**) and WidgetKit extensions (**`AMRWidgets`**, **`AMRWatchWidgets`**) with **zero third-party dependencies**:

```text
  Sources/AMRClientApp    ──► SwiftUI & Liquid Glass UI (iPhone Tabs, iPad Split-View, StandBy TV, Booklets, Sleep Timer, Siri Shortcuts)
         │
         ▼
  Sources/AMRKit          ──► @Observable AMRSessionStore + PLL ScrubberClock + Bonjour & QR Pairing
         │                    ├── AMRWebSocketClient (RPC request/waiter & push events over LAN)
         │                    ├── AMRHTTPClient, ArtworkCacheManager & AMRWidgetSnapshotStore
         │                    ├── KeychainIdentityStore, HostProfileStore & LibraryCacheStore
         │                    └── DemoAMRTransport (complete offline fixture implementation)
         │
         ├──► Sources/AMRWatchApp     ──► Native Apple Watch Companion App (Digital Crown, Double Tap, Queue, Stations, DSP & WatchConnectivity)
         ├──► Sources/AMRWatchWidgets ──► Apple Watch WidgetKit Complications (Corner, Circular, Rectangular, Inline)
         ├──► Sources/AMRWidgets      ──► 7 Control Center / Action Button Controls & Live Home Screen Quick Remote Widgets
         ├──► Tests/AMRKitTests       ──► 97 Swift Testing unit tests across 10 suites (91.17% line coverage of AMRKit)
         └──► Tests/AMRClientUITests  ──► 7 automated XCUITest UI/UX end-to-end verification tests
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

> **Language Support:** Automatic system language detection — **Russian (`ru`)** is selected automatically when the device language is Russian, and **English (`en`)** is used for all other system languages (full bilingual catalog bundled in [Localizable.xcstrings](Resources/Localizable.xcstrings)).

---

## 📄 License

Licensed under the [MIT License](LICENSE).
