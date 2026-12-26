<div align="center">
  <img src="https://raw.githubusercontent.com/1orgar/amr-client-ios/main/docs/images/amr-client-ios-social-preview.png" alt="AMR Client iOS & iPadOS 1.0.5" width="100%">
</div>

# AMR Client for iOS, iPadOS & watchOS 1.0.5

> *Native SwiftUI & Liquid Glass companion for [Audio & Music Remote (`1orgar/amr`)](https://github.com/1orgar/amr) on iPhone, iPad, and Apple Watch.*

**v1.0.5** (Build `14`) delivers a major **UI/UX refinement & audiophile workflow update** across iPhone, iPad, and Apple Watch: a decluttered pure-OLED interface with compact PWA-proportioned Album/Playlist/Artist headers, swipe-to-queue & long-press context menus, a full **Sleep Timer** with fade-out and automatic external amplifier Standby, a streamlined **3-tab Signal Path** with **Instant DSP/PEQ A/B & Blind Test**, jitter-free native UIKit dropdown menus immune to live FFT/RTA updates, expanded **Control Center**, **Home Screen**, **Siri Shortcuts**, **iPad Magic Keyboard**, and **Apple Watch Complications + Double Tap** integration — backed by **97 unit tests (91.17% `AMRKit` line coverage)** and automated **XCUITest UI/UX verification**.

🌐 **Website:** [https://amraudio.app](https://amraudio.app) · 🖥 **Mac Server:** [`1orgar/amr`](https://github.com/1orgar/amr)

---

## ✨ What's New in v1.0.5

### 🎨 1. Streamlined Pure-OLED UI/UX & iOS 26 Fluidity
* **Compact Magazine-Style Detail Headers (`Album`, `Playlist`, `Artist`)**: Enlarged square/circular artwork (`136×136 pt`) paired with full-height right-aligned metadata and PWA-proportioned icon-only **`▶` / `🔀`** pills, with quiet secondary chips (`Next`, `Queue`, `+ Library`, `Booklet` / `Radio`) tucked neatly below and deletion moved cleanly to list swipe & context menus.
* **Decluttered Lists, Toolbars & Track Actions**: Removed repetitive inline `🗑` / `⊕` / `✕` icons from track and queue rows (now driven by fluid left/right swipe actions and long-press context menus), consolidated the iPhone Queue toolbar into Sleep Timer (`🌙`) + native `•••` menu, redesigned **Track Actions** with a top quick-action tile bar and two tidy cards, folded **`DR`** into the Now Playing quality badge, moved external amplifier power strictly inside **Signal Path**, and removed the Stereo Master toggle from iOS Signal Path.
* **iOS 26 Zoom Transitions & Optional `− / +` Volume Setting**: Expanding the floating Mini-Player into full-screen Now Playing uses native iOS 26 `.zoom` transitions; fine `±1%` volume step buttons are now a clean local iOS client setting (**System & Device → Show Volume `− / +` Buttons**, off by default for a wider slider).
* **Refined StandBy / TV Mode**: Consolidated Visualization (`32-Band RTA` / `Minimal OLED`), WLED Ambilight, and **Tandem OLED Shield** (pixel orbit + 5-min auto-dim) into one display menu button, with 6-second top-bar auto-hide (pausing while menus are open) and no accidental tap-to-switch or mobile-landscape Signal Path popups.

### 🎛 2. 3-Tab Signal Path, Instant A/B & Blind Test, Zero-Flicker Native Menus
* **Structured 3-Tab Signal Path (`Path & Output` · `DSP & Room` · `Analysis`)**: Cleaner navigation with the primary **DSP Preset** selector first and progressive disclosure for **Mastering & Late Night DRC**, **Instant DSP A/B/Bypass + Blind Test**, and **Room Auto-PEQ A/B/Flat**.
* **Zero-Flicker Native UIKit Menus (`AMRStableNativeMenuButton`)**: Replaced SwiftUI `Menu` popups inside live telemetry screens (all 7 Signal Path pickers + StandBy Display/WLED menu) with equatable UIKit `UIButton` menus that never flicker, reset scroll, or swallow taps during 20 Hz FFT/RTA updates — and scoped live 20 Hz RTA polling strictly to the active `Analysis` tab / `32-Band RTA` mode.

### 🌙 3. Audiophile Sleep Timer, Gestures & Hardware Shortcuts
* **Sleep Timer (`SleepTimerSheetView`)**: Supports 15/30/45/60-minute countdowns, **End of Current Track**, and **End of Current Album**, with optional 30-second gentle volume fade-out (with automatic restore) and automatic **External Amplifier Standby**.
* **Scroll-Safe Swipe Actions & Long-Press Context Menus**: Swipe right to **Play Next / Add to Queue** or swipe left to **Add / Remove from Library** across lists and albums, plus rich long-press context menus on track and album cards (including bulk album **Play Next** / **Add to Queue**).
* **iPad Magic Keyboard Shortcuts**: `Space`, `⌘←/→`, `⌘↑/↓`, `⌘F`, `⌘T`, `⌘S`, `⌘B`, `⌘L`, `⌘D`, `Esc`.

### ⌚️ 4. Expanded System Integration: Watch Complications, Control Center & Siri Shortcuts
* **Apple Watch Complications (`AMRWatchWidgets`) & Double Tap**: New `watchOS` WidgetKit complications (Corner, Circular, Rectangular, Inline) plus native `.handGestureShortcut(.primaryAction)` Double Tap Play/Pause in `WatchNowPlayingView`.
* **Control Center, Live Home Widget & Parameterized Shortcuts**: Added 4 new Control Center toggles (Voice Ducking, Stop After Track, External Amp Power, Cycle DSP Preset), live-snapshot `AMRHomeQuickWidget`, and parameterized AppIntents (`Set Amplifier Power`, `Set Volume`, `Select DSP Preset`, `Play Playlist`) with full EN/RU Siri phrases.

### 🔒 5. Lock Screen & WatchConnectivity Fixes, Real-Time Library Sync & 91%+ Test Coverage
* **Lock Screen Play (`▶`) vs Stop (`■`) & Swift 6 Watch Sync Fixes**: Fixed paused/stopped playback showing a Stop square on the iOS Lock Screen by disabling `stopCommand`, separating audio session keepalive states, and setting `MPNowPlayingInfoCenter.playbackState` explicitly; isolated `WCSession.sendMessage` callbacks inside `nonisolated` `AMRWatchCompanionBridge.requestSyncPayloadFromPhone()` to prevent Swift 6 `@MainActor` runtime executor traps on paired Apple Watch launches.
* **Latest AMR Server / PWA Parity**: Real-time `track_added_to_library` and structured `library_changed` push synchronization with optimistic rollback, `BUILT-IN MAC AUDIO` DAC badge, adaptive 48 kHz DSD grid detection, `← Booklet` return navigation, and `CloudSyncStatus` provider/error diagnostics.
* **Verified Quality**: **97 Swift Testing unit tests** (**91.17%** `AMRKit` line coverage) + **7 automated `AMRClientUITests` UI/UX end-to-end tests**, zero Swift 6 compiler warnings across all 6 targets.

---

## ✨ Highlights from v1.0.4

### ⌚️ 1. Native Apple Watch Companion App (`AMRWatchApp`, watchOS 26.0+)
* **Zero-Touch iPhone Pairing (`WatchConnectivity`)**: Automatically syncs your active AMR Mac server, saved servers, and ephemeral single-use LAN invite tokens from iPhone — plus standalone Bonjour (`_amr._tcp`) discovery, manual IP entry, and built-in **Demo Mode** right on your wrist.
* **4-Screen Wrist Control**:
  * **Now Playing**: Dynamic ambient cover glow, lossless/DSD/SDM-Link quality pill, live scrubber, transport controls, Favorite (`★`), Mute, Late Night DRC indicator, and precision **Digital Crown** volume control (works for both Mac output and external TCP amplifiers).
  * **Queue**: Quick Shuffle/Repeat toggles and 1-tap jump to any upcoming track.
  * **Library**: Instant launch for personal & radio Stations and synced Playlists.
  * **Audio Hub**: External amplifier Power/Standby & TCP reconnect, `−2 / Mute / +2` stepping, Late Night DRC, Voice Ducking (`−80%`), Stop After Track, Signal Path summary, and live DSP preset switching.

### 🎛 2. 120Hz Drag-and-Drop Queue, Bulk Enqueue & Stop After Current Track
* **Live Queue Reordering (`AMRReorderableUpcomingStack` + `queue_move`)**: Grab the `≡` handle or long-press any upcoming track in both the main Queue and StandBy/TV Mode for instant 120Hz live displacement with optimistic revision tracking and zero snap-back.
* **Stop After Current Track (`set_stop_after_current`)**: Arm or cancel from the Queue header, StandBy Queue, Track Actions sheet, Apple Watch, or the amber pill directly in Now Playing.
* **Full Queue History & Bulk Actions**: Full chronological playback history without collapse limits, clickable artist links, and bulk **Play Next** / **Add to Queue** pills on Album and Playlist headers.

### ⚡️ 3. External Amplifier Lifecycle, Warm-Up & `±1%` Micro-Step Volume
* **Power, Warm-Up & TCP Recovery (`set_amp_power`, `reconnect_amp`, `step_volume`)**: Toggle amplifier Power/Standby from Now Playing, StandBy/TV, Signal Path, and Apple Watch; monitor live relay warm-up countdowns in Now Playing & Mini-Player; adjust volume in precise `±1%` steps (with automatic `set_volume` fallback on AMR 3.0.x servers); and recover dropped TCP links from the Home offline banner or Signal Path amp card.

### 🔊 4. Signal Path Telemetry, `SDM-Link v1` Direct ALSA DMA, UPnP Native DSD512 & R2R NOS
* **Per-DAC Signal Path Topology & Controlled Preamp Roles**: Renders physical stages (`before_dac`, `after_dac`, `after_amp`) with live stream sample/DSD rates, DAC display/input overrides, and configurable Controlled TCP Attenuator roles (`Preamplifier`, `Integrated Amplifier`, `AV Processor`, `Headphone Amplifier`, `Power Amplifier` + custom model & input label) configured in AMR Mac System Settings.
* **`SDM-Link v1` (`UDP-ISO` / `TCP`) & UPnP Native DSD512**: Unlocks Native 1-bit DSD64–DSD512 (`DSD_U32_BE`/`DSD_U32_LE`, `.dff`/`.dsf`), DoP (`DOP_S32_LE`), and HQ NOS PCM (`S32_LE`) across `SDM-Link v1` Direct ALSA DMA endpoints (with live ALSA buffer, `XRUN`, and `ARQ` retransmit telemetry) and Native-DSD UPnP renderers, alongside purple 64-bit DSP conversion badge coloring, adaptive Trellis branch/governor readouts, R2R 20-bit/24-bit NOS (`LNS15` / `NS9` + `ZOH sinc⁻¹`), Dolby Atmos downmix warnings with **Stereo Master Enforcement**, unselected USB DAC hints, and **AMR Hi-Res Driver** status banners.

### 🎨 5. Unified Artist Pages & Roon-Style Interactive Digital Booklets
* **Catalog & Library Artist Detail (`get_artist_detail`)**: Browse Top Songs, Albums & Releases, full Apple Music discography expansion, and one-tap Artist Radio from Now Playing, Queue, Albums, Search, and Track Actions (with automatic `get_library_artist_detail` fallback for AMR 3.0.x servers).
* **Interactive Booklet Credits Matrix (`BookletSheetView`)**: Aggregated 4-group Studio Credits Matrix (also shown beneath scanned PDFs) with clickable person, studio, label, and sample chips plus playable track titles.

### ⬆️ 6. Remote AMR Mac Server Update Notifications & 1-Tap Installation
* **Live Update Alerts (`software_update_status`)**: Emerald indicator dot on the AMR brand pill/logo, Home screen update notification plaque with live download/verification/restart progress bar, and full **Server Update** controls inside **System & Device** (`check_for_updates`, `install_software_update`) gated by Library & DAC permissions with seamless reconnect across server restarts.

### 🛡 7. Full Codebase Audit, Concurrency Hardening & 90%+ Test Coverage
* **Security & Stability**: Hardened QR/Cloud Relay fragment parsing, cross-origin HTTP redirect & POST auth header isolation, Swift 6 lock-protected 60 FPS RTA rendering, serialized `AVAudioSession` interruption/reset recovery, `PrivacyInfo.xcprivacy` file-timestamp API declaration (`C617.1`), localized watchOS Local Network prompt, and **85 Swift Testing unit tests** across 9 suites (**90.35%** line coverage of `AMRKit`, zero compiler warnings).

---

## ✨ Highlights from v1.0.2

### 📡 1. Cold-Launch Connection Verification & Session Grace Window (`AMRSessionStore` + `ReconnectOverlayView`)
* **Connect-First Cold Start & Seamless Warm Wake**:
  * Verifies live Mac server reachability on cold launch before presenting `MainShellView` (avoiding premature cached-UI flashes when offline while keeping a `140ms` LaunchScreen-matched handshake mask for instant home-LAN startup), and preserves a bounded `~2.5s` silent reconnect window during active sessions across screen sleep/wake.
  * Presents `ReconnectOverlayView` (*Connecting…* → *Connection Unavailable* / *Нет связи с сервером*) when your Mac server is offline or out of Wi‑Fi range, freezes the local PLL playback scrubber (`ScrubberClockEngine`), and provides non-flashing **Retry Now** and **Switch Mac** actions.
  * Updates `AMRBrandPillButton` to display emerald only during live `.connected` sessions (`amberWarn` during silent reconnect or Demo Mode).

### 🔒 2. Native `Music.app`-Grade Lock Screen, Hardware Volume & Battery-Aware Networking (`AMRRemoteMediaController` + `AMRWebSocketClient`)
* **Real-Time Lock Screen Session Continuity & Side `+/-` Volume**:
  * Drives `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter` directly from `AMRSessionStore` (`onSystemMediaSyncRequested`) backed by a demand-driven `.playback` keepalive session and track-end boundary watchdog—delivering instant locked-screen track transitions, interactive Lock Screen timeline scrubbing, full-screen Lock Screen album art, Favorite (`★`) toggling, and side `+/-` hardware volume stepping both in-app and on the Lock Screen (with automatic `MPVolumeView` edge unpinning and Bluetooth route-spike suppression).
  * Automatically deactivates the session and clears Lock Screen controls when stopped, paused beyond standby, or unreachable away from home.
* **Fast Cellular Handoff & Stable Idle Socket**:
  * Enforces a dedicated `4s` WebSocket handshake timer while preserving generous `300s` idle read timeouts, and extends background reconnect backoff up to `15s` away from home.

---

## ✨ Highlights from v1.0.1

### 🎵 1. Floating Mini-Player, Dedicated Now Playing Sheet & Split-View Proportions
* **Dedicated Expandable Now Playing Sheet (`NowPlayingSheetView` + `AMRAppleMusicMiniPlayerBar`)**:
  * Moves Now Playing out of the bottom tab bar on iPhone into an interactive full-screen sheet anchored above a persistent Liquid Glass mini-player bar (with live progress hairline) and a dedicated 5-tab navigation bar (`Home`, `Playlists`, `Library`, `Queue`, `Search`).
  * **Smart Playback Landing**: Automatically opens the Now Playing sheet when launching or resuming while music is playing (and opens `Home` when idle), as well as when starting playback.
* **Refined iPadOS Split-View & Player Geometry (`NowPlayingPaneView`)**:
  * Widened the left player column on landscape iPad to match the desktop/PWA console ratio without empty gaps.
  * Symmetrically balanced transport controls and volume slider spacing (including output modes without volume control), locked iPhone cover art dimensions when toggling the volume slider, and added smooth CoreAnimation marquee scrolling for long track titles.
  * Streamlined compact landscape StandBy badges and transport controls on iPhone while preserving navigation stacks across device rotations.

### ⚡️ 2. Instant Lock Screen Fast-Path, Native Live Activity & Seamless Wake
* **Stateless HTTP Fast-Path (`5–12 ms`)**:
  * Lock Screen Live Activity, Dynamic Island, Control Center, Home Screen Widget, and Siri Shortcut commands (`Play/Pause`, `Next`, `Previous`, `Voice Ducking`) now dispatch directly over `/api/media` HTTP on wake instead of waiting for sleeping TCP/WebSocket handshakes.
* **Zero-Banner Reconnection & Outbound Command Buffering (`AMRWebSocketClient`)**:
  * Immediate socket health probing on screen wake (`ensureHealthyConnectionOnWake`), outbound command queueing, and instant player status hydration eliminate intrusive reconnect banners.
* **System-Translucent Live Activity & Clean Lifecycle (`AMRLiveActivityWidget` + `AMRAppDelegate`)**:
  * Updated the Lock Screen Live Activity platter to native system translucent glass styling (removing unwanted green/black tinting), fixed Lock Screen controls persisting across sleep/wake cycles, and added a background grace window (`beginBackgroundTask`) so swiping the app closed cleanly dismisses Live Activities and `MPNowPlayingInfoCenter`.

### 🎛 3. 60–120 FPS RTA & Signal Path Optimization, WLED DDP & Keychain Persistence
* **Smooth Signal Path Scrolling & Isolated Canvas Rendering (`SpectralRTAView`, `SignalPathSheetView`)**:
  * Migrated the 32-band RTA spectrum analyzer and `vDSP` FFT verifier to isolated `TimelineView` + `Canvas` hosts with quantized telemetry updates, eliminating scroll hitches in Signal Path, landscape iPhone StandBy, and iPad StandBy TV Mode; fixed the `Phase Correlation` meter bar fill and removed false `TRUE HI-RES` badges when idle or playing standard-rate audio.
* **Synchronized WLED DDP Modes (`WLEDModeMenuButton`)**:
  * Matched WLED Ambilight presets 1:1 with AMR Server on Mac (`Audio Spectrum`, `Beat & Pulse`, `Warm Lounge`, `Cover Ambilight`, `Off`), stabilized menu scrolling without mid-list resets, and removed Mac-only server configuration toggles from the mobile Signal Path inspector.
* **Keychain Pairing Persistence Across Reinstalls (`KeychainIdentityStore`)**:
  * Persists per-host pairing secrets and host profile backups in Keychain with automatic `deviceId` rotation recovery so reinstalling the app reconnects without requiring manual device deletion on the Mac server.
* **Crisp Artwork, Booklets & Navigation Fixes**:
  * Fixed full-resolution artwork sizing on compact cards (`ArtworkImageView`), `1800px` `.fit` Digital Booklet rendering without duplicate editorial notes, StandBy Tile Configurator album selection (`recent` / `selected` / `none`), and `See All` / `Go to Album` navigation transitions.

---

## 🏛 Foundation Highlights (from v1.0.0)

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
  * **Music.app-Grade Lock Screen & Dynamic Island Player (`MPNowPlayingInfoCenter`)**: Full-screen Lock Screen album art, interactive timeline scrubbing, Favorite (`★`), Previous/Play-Pause/Next, and side `+/-` hardware volume stepping.
  * **Control Center, Action Button & Home Screen Widgets**: Includes 3 `ControlWidget`s (`Play / Pause`, `My Station`, `Late Night DRC`) plus `SystemSmall` & `SystemMedium` **AMR Quick Remote** Home Screen widgets (fully localized in EN & RU).
  * **Siri & Shortcuts (`AMRAppShortcutsProvider`)**: Ready-to-use localized EN/RU voice phrases and Shortcuts automations, automatic **Russian (`ru`) / English (`en`)** system language detection, offline **Demo Mode**, and **51 automated Swift Testing unit tests** across 5 suites in `AMRKitTests`.

---

## 🛠 Building from Source (`iOS / iPadOS 26.0+`)

Requires macOS with Xcode (iOS 26.0+ SDK) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`):

```bash
git clone https://github.com/1orgar/amr-client-ios.git
cd amr-client-ios
./build_app.sh all
```

- Run `./build_app.sh devices` to inspect connected iPhones/iPads, then `./build_app.sh run` to sign and deploy directly to your device (updating `DEVELOPMENT_TEAM` in `project.yml` with your Apple Team ID if building with a different developer account).
- Companion Mac server required for live playback: [**Audio & Music Remote (`1orgar/amr` v3.1.0+)**](https://github.com/1orgar/amr/releases/latest).
