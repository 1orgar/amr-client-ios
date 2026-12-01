<div align="center">
  <img src="https://raw.githubusercontent.com/1orgar/amr-client-ios/main/docs/images/amr-client-ios-social-preview.png" alt="AMR Remote iOS & iPadOS 1.0.0" width="100%">
</div>

# AMR Remote for iOS & iPadOS 1.0.0

> *Native SwiftUI & Liquid Glass mobile companion for [Audio & Music Remote (`1orgar/amr`)](https://github.com/1orgar/amr).*

**v1.0.0** is the inaugural public release of **AMR Remote** (`AMRClientApp`), engineered from the ground up in **Swift 6.0 Strict Concurrency** for **iOS 26.0+ and iPadOS 26.0+** with **zero external dependencies**. Synchronized with [**`1orgar/amr v3.0.0 ("Wagner")`**](https://github.com/1orgar/amr/releases/tag/v3.0.0), it brings full desktop-grade control of your Mac audio server to iPhone and iPad with Pure OLED contrast, Liquid Glass navigation, live Signal Path telemetry, StandBy TV Mode, Digital Booklets, and interactive Live Activities.

🌐 **Website:** [https://amraudio.app](https://amraudio.app) · 🖥 **Mac Server:** [`1orgar/amr`](https://github.com/1orgar/amr)

---

## 🖤 1. Pure OLED & Liquid Glass Design (`iPhone` & `iPadOS Split-View`)
* **Zero-Bezel `#000000` OLED Canvas (`OLEDTheme`)**:
  * Dynamic ambient edge glow sampled directly from album artwork (`AmbientBackdropView`), layered behind translucent **Liquid Glass** tab bars, transport capsules, and high-contrast audiophile metadata badges (`Hi-Res 24/192`, `DR14`, `Verified True Hi-Res`).
* **Adaptive iPadOS Landscape Split-View (`NowPlayingPaneView`)**:
  * Keeps the interactive artwork, 50 FPS jitter-filtered playback scrubber (`ScrubberClockEngine`), repeat/shuffle/favorite transport, and hardware/external amplifier volume slider persistently anchored alongside Home, Playlists, Library, Queue, Search, and **Inline Digital Booklets**.

---

## 🎛 2. Bit-Perfect Signal Path, 64-Bit DSP & Spectral Verifier
* **End-to-End Chain Telemetry**:
  * Inspect every hop from **Source** (`ALAC Lossless`, sample rate, bit depth, bitrate, Dynamic Range) through **AMR CoreAudio Engine** (`Hog Mode`, `Integer`, CPU & buffer load) to **Output DAC** (`Switch Output Device` live) and **Amplifier** (`TCP volume control`).
* **Real-Time Mastering & Room Acoustics**:
  * Toggle 64-bit DSP presets (`Bit-Perfect Passthrough`, `HQ PCM NOS`, `DSD64–DSD256 DoP`), **De-Clipper Restoration**, **Weiss De-Esser**, and **Late-Night DRC** directly from mobile.
  * On iPadOS, view a dedicated two-column inspector displaying **Room FR Auto-PEQ** curves, live **`vDSP` FFT Spectral Verification**, and **`EBU R128` (`Integrated/Short-Term LUFS`, `LRA`, `True Peak`, `Stereo Phase Correlation`)**.

---

## 📺 3. StandBy / TV Mode & 60 FPS 32-Band RTA
* **Couch & Rack-Ready Fullscreen Mode**:
  * Transforms iPad or iPhone into a high-visibility bedside/listening-room controller with wake lock (`ScreenWakeLockModifier`), distance-readable typography, capsule hardware/amp volume slider, quick `AI Mood` / `Queue` / `Library` drawers, and a live **60 FPS 32-band RTA spectrum (`SpectralRTAView`)**.

---

## 🧠 4. Neural AI Curator, Sonic Bridge & Library Browse
* **On-Mac Apple Neural Engine Integration**:
  * Trigger 1-tap `Track Radio`, `AI Vibe Mix`, and semantic mixes right from Home or Search, plus **`Sonic Bridge`** to generate smooth **512-D SLERP Geodesic** playlists between any two artists, moods, or tracks.
* **Complete Library, Queue History & Booklets**:
  * Navigate `Artists`, `Albums` (including partial-library awareness and inline **Apple Digital Booklets**), `Playlists`, and the split **Queue** (`Now Playing` history + `Playing Next` index jumping, swipe deletion, clear, and save-to-playlist).

---

## 🔐 5. Zero-Config LAN Pairing, Live Activities & App Store Readiness
* **Bonjour, QR Invite & Keychain Isolation**:
  * Discovers Macs automatically over local Wi-Fi or via camera QR scanning (`amr://` and LAN HTTP invites via `QRInviteParser`), persisting host tokens cleanly in `KeychainIdentityStore` and offline snapshots in `LibraryCacheStore`.
* **Live Activities, Home Screen Widgets & Interactive Demo Mode**:
  * Includes **`AMRWidgets`** for Lock Screen / Dynamic Island now-playing controls, localized **English & Russian** UI and system prompts (`Localizable.xcstrings`, `InfoPlist.xcstrings`), **`PrivacyInfo.xcprivacy`**, an offline **Demo Mode** (`--demo`), and **29 automated Swift Testing unit tests** across 4 suites in `AMRKitTests`.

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
