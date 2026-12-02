<div align="center">
  <img src="https://raw.githubusercontent.com/1orgar/amr-client-ios/main/docs/images/amr-client-ios-social-preview.png" alt="AMR Client iOS & iPadOS 1.0.0" width="100%">
</div>

# AMR Client for iOS & iPadOS 1.0.0

> *Native SwiftUI & Liquid Glass mobile companion for [Audio & Music Remote (`1orgar/amr`)](https://github.com/1orgar/amr).*

**v1.0.0** is the inaugural public release of **AMR Client** (`AMRClientApp`), engineered from the ground up in **Swift 6.0 Strict Concurrency** for **iOS 26.0+ and iPadOS 26.0+** with **zero external dependencies**. Synchronized with [**`1orgar/amr v3.0.0 ("Wagner")`**](https://github.com/1orgar/amr/releases/tag/v3.0.0), it brings full desktop-grade control of your Mac audio server to iPhone and iPad with Pure OLED contrast, Liquid Glass navigation and Lock Screen controls, 10 vector Animated Plaques, live Signal Path telemetry, StandBy TV Mode, Digital Booklets, Home Screen & Control Center Widgets, and Siri Shortcuts.

🌐 **Website:** [https://amraudio.app](https://amraudio.app) · 🖥 **Mac Server:** [`1orgar/amr`](https://github.com/1orgar/amr)

---

## 🖤 1. Pure OLED, Motion Artwork, Vector Plaques & Liquid Glass (`iPhone` & `iPadOS Split-View`)
* **Zero-Bezel `#000000` OLED Canvas (`OLEDTheme`) & Seamless Motion Artwork**:
  * Loops Apple Music animated album covers (`.mp4` & HLS `.m3u8` via `MotionArtworkOverlayView`) over AI-extracted dynamic ambient edge glow (`AmbientBackdropView`), paired with full-width Now Playing cover geometry, `64pt` tactile Play/Pause transport, `DR` & bit-perfect format badges, and interactive swipe gestures.
* **10 Procedural Vector Animated Plaques (`AnimatedPlaqueView`)**:
  * Renders crisp 60 FPS native vector animations for `My Station`, `Discovery Station`, `Favorites Mix`, `Heavy Rotation Mix`, `New Music Mix`, `Chill Mix`, `Get Up! Mix`, `Friends Mix`, `Artist Station`, and live radio genres.
* **Adaptive iPadOS Landscape Split-View (`NowPlayingPaneView`)**:
  * Keeps interactive artwork, PLL jitter-filtered playback scrubber (`ScrubberClockEngine`), repeat/shuffle/favorite transport, and `60 ms` live-throttled hardware/amplifier volume slider persistently anchored alongside Home, Playlists, Library, Queue, Search, and **Inline Digital Booklets**.

---

## 🎛 2. Bit-Perfect Signal Path, Live Room Auto-PEQ Calibration, Ducking & WLED
* **End-to-End Chain Telemetry**:
  * Inspect every hop from **Source** (`ALAC Lossless`, sample rate, bit depth, bitrate, Dynamic Range) through **AMR CoreAudio Engine** (`Hog Mode`, `Integer`, CPU & buffer load) to **Output DAC** (`Switch Output Device`, `Disconnect DLNA → Local Mac DAC`, `Instant Voice Ducking -80%`, `100% Volume Lock`, `DAC Muting Guard`, `BluOS/DLNA Discovery`, `Local UPnP DMR`), **Amplifier** (`TCP volume` & `SoundCheck` dB), and **WLED DDP Ambilight** (with live cover-art RGB palette sync).
* **Live Room Acoustics Calibration (`RoomAcousticDSPAnalyzer` + `AVAudioEngine`)**:
  * Measure your room directly from iPhone/iPad (or external USB measurement microphones) using an 8192-point Accelerate `vDSP` 31-band ISO 1/3-octave pink-noise analyzer, upload recorded sweep files (`WAV`/`AIFF`/`M4A`), or switch/rename/delete Auto-PEQ profiles alongside 64-bit PCM/DSD presets, **De-Clipper**, **Weiss De-Esser**, and **Late-Night DRC**.
  * Inspect live **`vDSP` FFT Spectral Verification** and **`EBU R128` (`Integrated/Short-Term LUFS`, `LRA`, `True Peak`, `ISP`, `Stereo Width %`, `L/R Balance`, `Phase Correlation`)**.

---

## 📺 3. StandBy / TV Mode, Tile Configurator & 60 FPS 32-Band RTA
* **Couch & Rack-Ready Fullscreen Mode**:
  * Transforms iPad or iPhone into a high-visibility listening-room display with `✦ LIVE ARTWORK` Motion Covers, wake lock (`ScreenWakeLockModifier`), hardware/amp volume slider, WLED lighting selector, `AI Mood` / `Queue` / `Library` drawers with interactive **StandBy Tile Configurator (`set_tv_library_config`)**, and a live **60 FPS 32-band RTA spectrum (`SpectralRTAView`)**.

---

## 🧠 4. Explore Shelves, Top Charts, Neural AI Curator, Sonic Bridge & PDF Booklets
* **Rich Explore Home, Top Charts & On-Mac Apple Neural Engine**:
  * Browse `Top Picks`, `Weekly Mixes`, `New Releases & Albums`, `On Repeat`, `Personal Recommendations`, 2-column `Stations for You`, `Recently Played`, `Genres & Categories`, and `Apple Music Top Charts`, or trigger `Track Radio`, `AI Vibe Mix`, and **`Sonic Bridge`** **512-D SLERP Geodesic** routes with 1-tap `+ To Queue` batch appending.
* **Complete Library CRUD, Queue History & Original PDF Booklets**:
  * Add or remove tracks, full/partial albums, playlists, and artists across every screen (with system-playlist protection and completeness badges), jump across **Queue** history/upcoming indices, and view **Original PDF Digital Booklets (`PDFKit`)**, `APPLE DIGITAL MASTER` badges, and complete studio track credits (`composers`, `vocals`, `instruments`, `producers`, `studios`, `samples`, `ISRC`).

---

## 🔐 5. Liquid Glass Lock Screen, Control Center Widgets, Siri Shortcuts & Zero-Config Pairing
* **Bonjour, QR Invite, Guest QR Sharing, Cloud Sync & Keychain Isolation**:
  * Discovers Macs over local Wi-Fi or camera QR scanning (`QRInviteParser`), triggers manual **Cloud Settings Sync**, generates **Guest Access QR** invites (`ShareLink`) right from *System & Device*, and isolates host secrets in `KeychainIdentityStore`.
* **Native iOS Ecosystem Integration (`AMRWidgets` + `AppIntents`)**:
  * **Liquid Glass Lock Screen & Dynamic Island Live Activity**: Translucent ambient-tinted glass platter with live-ticking progress & countdown timers, centered `Lossless` / `Hi-Res` badge, sharp album cover, and borderless `Favorite`, `Previous`, `Play/Pause`, and `Next` controls.
  * **Control Center, Action Button & Home Screen Widgets**: Includes 3 `ControlWidget`s (`Play / Pause`, `My Station`, `Late Night DRC`) plus `SystemSmall` & `SystemMedium` **AMR Quick Remote** Home Screen widgets.
  * **Siri & Shortcuts (`AMRAppShortcutsProvider`)**: Ready-to-use voice phrases and Shortcuts automations, **English (`en`) primary localization** + Russian (`ru`) with instant in-app switching, offline **Demo Mode**, and **39 automated Swift Testing unit tests** across 5 suites in `AMRKitTests`.

---

## 🛠 Building from Source (`iOS / iPadOS 26.0+`)

Requires macOS with Xcode (iOS 26.0+ SDK) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`):

```bash
git clone https://github.com/1orgar/amr-client-ios.git
cd amr-client-ios
./build_app.sh all
```

- Run `./build_app.sh devices` to inspect connected iPhones/iPads, then `./build_app.sh run` to sign and deploy directly to your device (updating `DEVELOPMENT_TEAM` in `project.yml` with your Apple Team ID if building with a different developer account).
- Companion Mac server required for live playback: [**Audio & Music Remote (`1orgar/amr` v3.0.0+)**](https://github.com/1orgar/amr/releases/latest).
