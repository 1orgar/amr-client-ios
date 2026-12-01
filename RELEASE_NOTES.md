<div align="center">
  <img src="https://raw.githubusercontent.com/1orgar/amr-client-ios/main/docs/images/amr-client-ios-social-preview.png" alt="AMR Client iOS & iPadOS 1.0.0" width="100%">
</div>

# AMR Client for iOS & iPadOS 1.0.0

> *Native SwiftUI & Liquid Glass mobile companion for [Audio & Music Remote (`1orgar/amr`)](https://github.com/1orgar/amr).*

**v1.0.0** is the inaugural public release of **AMR Client** (`AMRClientApp`), engineered from the ground up in **Swift 6.0 Strict Concurrency** for **iOS 26.0+ and iPadOS 26.0+** with **zero external dependencies**. Synchronized with [**`1orgar/amr v3.0.0 ("Wagner")`**](https://github.com/1orgar/amr/releases/tag/v3.0.0), it brings full desktop-grade control of your Mac audio server to iPhone and iPad with Pure OLED contrast, Liquid Glass navigation, live Signal Path telemetry, StandBy TV Mode, Digital Booklets, and Live Activities.

🌐 **Website:** [https://amraudio.app](https://amraudio.app) · 🖥 **Mac Server:** [`1orgar/amr`](https://github.com/1orgar/amr)

---

## 🖤 1. Pure OLED, Motion Artwork & Liquid Glass Design (`iPhone` & `iPadOS Split-View`)
* **Zero-Bezel `#000000` OLED Canvas (`OLEDTheme`) & Animated Motion Artwork**:
  * Loops Apple Music animated album artwork (`MotionArtworkOverlayView` / `AVPlayerLooper`) over dynamic ambient edge glow (`AmbientBackdropView`), layered behind translucent **Liquid Glass** tab bars, transport capsules, swipe track gestures, and audiophile badges (`Hi-Res 24/192`, `DR14`, `Verified True Hi-Res`).
* **Adaptive iPadOS Landscape Split-View (`NowPlayingPaneView`)**:
  * Keeps the interactive artwork, 50 FPS jitter-filtered playback scrubber (`ScrubberClockEngine`), repeat/shuffle/favorite transport, `✨ AI Vibe` trigger, and `60 ms` live-throttled hardware/amplifier volume slider persistently anchored alongside Home, Playlists, Library, Queue, Search, and **Inline Digital Booklets**.

---

## 🎛 2. Bit-Perfect Signal Path, Live Room Auto-PEQ Calibration & WLED
* **End-to-End Chain Telemetry**:
  * Inspect every hop from **Source** (`ALAC Lossless`, sample rate, bit depth, bitrate, Dynamic Range) through **AMR CoreAudio Engine** (`Hog Mode`, `Integer`, CPU & buffer load) to **Output DAC** (`Switch Output Device`, `100% Volume Lock`, `DAC Muting Guard`, `BluOS/DLNA Discovery`, `Local UPnP DMR`), **Amplifier** (`TCP volume` & `SoundCheck` dB), and **WLED Ambilight**.
* **Live Room Acoustics Calibration (`RoomAcousticDSPAnalyzer` + `AVAudioEngine`)**:
  * Measure your room directly from iPhone/iPad (or external USB measurement microphones) using an 8192-point Accelerate `vDSP` 31-band ISO 1/3-octave pink-noise analyzer, upload recorded sweep files (`WAV`/`AIFF`/`M4A`), or switch/rename/delete Auto-PEQ profiles alongside 64-bit PCM/DSD presets, **De-Clipper**, **Weiss De-Esser**, and **Late-Night DRC**.
  * Inspect live **`vDSP` FFT Spectral Verification** and **`EBU R128` (`Integrated/Short-Term LUFS`, `LRA`, `True Peak`, `ISP`, `Stereo Width %`, `L/R Balance`, `Phase Correlation`)**.

---

## 📺 3. StandBy / TV Mode & 60 FPS 32-Band RTA
* **Couch & Rack-Ready Fullscreen Mode**:
  * Transforms iPad or iPhone into a high-visibility listening-room display with Motion Artwork, wake lock (`ScreenWakeLockModifier`), capsule hardware/amp volume slider, WLED lighting selector, quick `AI Mood` / `Queue` / `tv_library_config` `Library` drawers, and a live **60 FPS 32-band RTA spectrum (`SpectralRTAView`)**.

---

## 🧠 4. Explore Shelves, Neural AI Curator, Sonic Bridge & PDF Booklets
* **Rich Explore Home & On-Mac Apple Neural Engine**:
  * Browse `Hero Cards`, `Personal Mixes`, `Personal Recommendations`, `Heavy Rotation`, `Recently Played`, `New Releases`, `Top Albums`, and `Genres`, or trigger `Track Radio`, `AI Vibe Mix`, and **`Sonic Bridge`** **512-D SLERP Geodesic** routes.
* **Complete Library CRUD, Queue History & Original PDF Booklets**:
  * Add or remove tracks, albums, playlists, and artists (with system-playlist protection), jump across **Queue** history/upcoming indices, and view **Original PDF Digital Booklets (`PDFKit`)**, `APPLE DIGITAL MASTER` badges, and complete studio track credits (`composers`, `vocals`, `instruments`, `producers`, `studios`, `samples`, `ISRC`).

---

## 🔐 5. Zero-Config LAN Pairing, Interactive Live Activities & English-First Localization
* **Bonjour, QR Invite, Guest QR Sharing & Keychain Isolation**:
  * Discovers Macs over local Wi-Fi or camera QR scanning (`QRInviteParser`), generates **Guest Access QR** invites (`ShareLink`) right from *System & Device*, and persists host tokens in `KeychainIdentityStore`.
* **Interactive Live Activities, Remote Commands & Automated Testing**:
  * Includes **`AMRWidgets`** with interactive `LiveActivityIntent` transport buttons (`Play/Pause`, `Previous`, `Next`, `Favorite`), `MPNowPlayingInfoCenter` / `MPRemoteCommandCenter` integration, **English (`en`) primary localization** + Russian (`ru`) with instant in-app switching, `PrivacyInfo.xcprivacy`, offline **Demo Mode**, and **38 automated Swift Testing unit tests** across 5 suites in `AMRKitTests`.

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
