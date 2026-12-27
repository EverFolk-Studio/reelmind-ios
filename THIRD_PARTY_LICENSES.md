# Third-Party Licenses

_Last reviewed: 2026-12-27_

## ReelMind iOS — Zero Third-Party Swift / SPM Runtime Dependencies

ReelMind iOS ships with **zero external Swift Package Manager (SPM) or third-party runtime dependencies**. The app is built exclusively with native Apple SDK frameworks, including:

- **SwiftUI** — declarative user interface
- **Foundation** — core data, file system and formatting utilities
- **Observation** — property observation and state management
- **LocalAuthentication** — Face ID / Touch ID app lock
- **Security** — Keychain access and cryptographic primitives
- **PhotosUI** — photo library picker
- **TipKit** — in-app feature discovery
- **UniformTypeIdentifiers** — file type identification
- **WidgetKit** — Home Screen and Lock Screen widgets
- **AuthenticationServices** — Sign in with Apple / web authentication
- **StoreKit 2** — in-app subscriptions and purchase verification

No third-party license obligations (attribution, copyleft, notice files, etc.) apply to the application binary beyond Apple's SDK and Xcode terms.

## Asset & Icon Origin

- **App icon and UI assets**: Original artwork created for **`[COMPANY_NAME]`**. All UI assets are proprietary to the project owner.
- **SF Symbols**: System symbols bundled with Xcode and the Apple SDKs, used under Apple's Xcode / SDK license terms. SF Symbols are not redistributed as standalone assets.

## Project License

The ReelMind source code in this repository is distributed under the **MIT License**. See [`LICENSE`](./LICENSE) for the full text.

## Support & Legal Contact

- Support / moderation contact: `[SUPPORT_EMAIL]` (configured per environment via `Local.xcconfig`; see `Local.xcconfig.example`).
- Legal entity: `[COMPANY_NAME]`.

## Legal Notice

⚠️ **Legal and licensing notices require final human review before App Store submission.** This document is a technical reference prepared for that review and is not legal advice. Consult legal counsel to confirm compliance with Apple's App Store Review Guidelines and all applicable third-party terms before release.
