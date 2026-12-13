# Privacy Policy — ReelMind

**Last Updated:** December 13, 2026  
**Data Controller:** `EverFolk Studio`  
**Privacy Contact:** `contact@everfolkstudio.es`

ReelMind is built with a privacy-first, local-first architecture.

## 1. Data Minimization & Storage
- **What we store locally:** Only the links, titles, notes, folders, and prompts you explicitly save are stored on your device inside the iOS sandbox and App Group container (`completeFileProtectionUnlessOpen`).
- **Credentials:** Optional Google Gemini API keys or server session tokens are stored exclusively in the encrypted Apple Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
- **Optional Self-Hosted Account:** If you register on a self-hosted server, only your chosen username, hashed PIN, and explicit Terms acceptance timestamp (`terms_accepted_at`) are stored.

## 2. Subprocessors & AI Data Usage
- **Google Gemini API (Optional):** When you provide your own Gemini API key (or use a self-hosted server configured with Gemini), prompts and URLs you submit are sent over HTTPS to Google LLC for inference. ReelMind never trains AI models on your data.
- **Self-Hosted Server (Optional):** Disabled by default. Only used when you explicitly configure a server URL in Settings.
- **Third-Party Analytics / Trackers:** None. ReelMind and its static documentation site load zero third-party analytics, ad networks, or tracking SDKs.

## 3. Data Retention & User Rights
- **Retention:** Local data remains on your device until you delete items, clear your vault, or uninstall the app. Self-hosted server data remains until you delete your account.
- **Export & Deletion:** You can export your entire vault as Markdown or JSON, or permanently delete your account and associated data directly from **Settings** inside the app, or by contacting **`contact@everfolkstudio.es`**.

## 4. Biometric Lock
- Optional Face ID / Touch ID locking uses Apple's `LocalAuthentication` framework. Biometric data never leaves your device's Secure Enclave.

## 5. Children's Privacy
- ReelMind is not directed to children under 13 (or the applicable minimum age in `Spain`). We do not knowingly collect personal data from children without verifiable parental consent.
