# Contributing to AMR Client — iOS & iPadOS

Thank you for your interest in contributing to **AMR Client**, the native Swift 6 & SwiftUI remote for [**AMR — Audio & Music Remote**](https://github.com/1orgar/amr)!

## Core Engineering Invariants

1. **Swift 6 Strict Concurrency**: Maintain data-race safety (`@MainActor` UI state, `Sendable` transport models, structured async WebSocket/HTTP tasks) with zero compiler concurrency warnings.
2. **Zero External Dependencies**: Use first-party Apple frameworks exclusively (`SwiftUI`, `ActivityKit`, `WidgetKit`, `MediaPlayer`, `AVFoundation`, `Network`, `Security`, `PDFKit`).
3. **Pure `#000000` OLED & iOS 26 Liquid Glass Ergonomics**: Keep contrast crisp on OLED displays, preserve sub-15 ms scrubber/transport responsiveness, and maintain adaptive iPhone & iPadOS Split-View layouts.
4. **Localization Parity**: Keep English (`en`) and Russian (`ru`) strings synchronized in `Resources/Localizable.xcstrings`.

## Development Setup & Verification

- **Xcode 26.0+** (`Swift 6.0+`)
- **iOS 26.0+ / iPadOS 26.0+** SDK
- **XcodeGen** (`brew install xcodegen`) if regenerating the project from `project.yml`

```bash
# Regenerate Xcode project (if project.yml or file layout changed) and build
./build_app.sh

# Run unit & parity tests in AMRKitTests
xcodebuild test -scheme AMRClient -destination 'platform=iOS Simulator,name=iPhone 16 Pro'
```

## Submitting Pull Requests

1. Open an issue or discussion first for major architectural or UI changes.
2. Add or update unit tests under `Tests/AMRKitTests/` for protocol decoding, session state, or DSP telemetry changes.
3. Verify both iPhone compact and iPadOS regular Split-View layouts before submitting.
