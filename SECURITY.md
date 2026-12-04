# Security Policy

## Privacy & Security Posture

- **Zero Third-Party SDKs or Trackers**: AMR Client contains zero analytics frameworks, advertising SDKs, or external telemetry endpoints. See our [App Store Privacy Policy](https://amraudio.app/privacy/).
- **Direct Local Network Transport**: All playback commands, artwork, and DSP telemetry flow directly between your iPhone/iPad and your Mac running [AMR](https://github.com/1orgar/amr) (`HTTP / WebSocket`, Bonjour `_http._tcp`).
- **Keychain Identity Protection**: Per-device pairing tokens and credentials are stored exclusively in the iOS/iPadOS Keychain (`KeychainIdentityStore`).

## Supported Versions

| Version | Supported |
| :--- | :--- |
| `1.x` (Latest App Store / GitHub Release) | ✅ Yes |

## Reporting a Vulnerability

Please **do not** open a public GitHub issue for security vulnerabilities. Instead, use GitHub's [**Report a vulnerability**](https://github.com/1orgar/amr-client-ios/security/advisories/new) private advisory form (or contact `@1orgar` via GitHub) with reproduction details and affected iOS / AMR versions.
