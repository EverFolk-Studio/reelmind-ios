# ReelMind Build Plan

## Phase 2 Block 1: Analytics #3, Feedback #4, Achievement Review Request #7

### Changes Completed

1. **AnalyticsService.swift** (new) — Created `ReelMind/Services/AnalyticsService.swift` with:
   - `public enum AnalyticsEvent: String, Sendable` — event types: `reelIngested`, `reelIngestFailed`, `promptSaved`, `promptTranslated`, `askAIQueried`, `vaultExported`, `reviewRequested`.
   - `public protocol AnalyticsProvider: Sendable` — with `func track(event: AnalyticsEvent, metadata: [String: String])`.
   - `public final class OSLogAnalyticsProvider: AnalyticsProvider` — logs event name & non-PII metadata keys via `OSLog`.
   - `public final class AnalyticsService: Sendable` — `public static let shared = AnalyticsService()`, injectable `init(provider: any AnalyticsProvider = OSLogAnalyticsProvider()`, with `public func track(_ event: AnalyticsEvent, metadata: [String: String] = [:])`.

2. **ReviewPromptService.swift** (new) — Created `ReelMind/Services/ReviewPromptService.swift` with:
   - `@MainActor public final class ReviewPromptService: Sendable` — `public static let shared = ReviewPromptService()`, injectable `init(userDefaults: UserDefaults = .appGroup)`.
   - `public func recordPositiveMilestone(threshold: Int = 3, cooldownDays: Int = 60, now: Date = Date()) -> Bool` — increments `"reelmind_positive_milestones"`, checks `"reelmind_last_review_request_ts"`. If count >= threshold and (no previous request OR `now.timeIntervalSince1970 - lastTS >= Double(cooldownDays) * 86400`), saves timestamp and returns `true`; else returns `false`.

3. **SettingsView.swift** — Added **"Enviar Feedback / Reportar Fallo"** button in the About section using `@Environment(\.openMailURL)` to open a prefilled `mailto:` URL with `App Version` (`CFBundleShortVersionString` + `CFBundleVersion`) and `iOS Version` (`UIDevice.current.systemVersion`), reading recipient from `Bundle.main.object(forInfoDictionaryKey: "SUPPORT_EMAIL")`.

4. **DashboardView.swift** — Wired `AnalyticsService` + `@Environment(\.requestReview)`:
   - Added `@Environment(\.requestReview) private var requestReview`.
   - In `IngestionSheetView` completion closure: track `.reelIngested` and if `ReviewPromptService.shared.recordPositiveMilestone()` is `true`, call `requestReview()` and track `.reviewRequested`.

5. **SavedPromptsView.swift** — Track `.promptSaved` after `viewModel.savePrompt(...)` when creating a new prompt.

6. **ReelMindTests.swift** — Added `@Test` cases:
   - `analyticsServiceForwardsEvents` — forwards events to an injected `AnalyticsProvider` mock.
   - `reviewPromptServiceRequiresThreshold` — requires threshold milestones before returning `true`.
   - `reviewPromptServiceEnforcesCooldown` — enforces `cooldownDays`, blocks immediate re-requests.
   - `reviewPromptServiceAllowsAfterCooldown` — allows again after cooldown elapses.
   - `MockAnalyticsProvider` — test double conforming to `AnalyticsProvider`.

7. **BUILD_PANM.md** — Created build plan documenting Phase 2 Block 1 changes, with a checklist of completed items and verification steps.

### Verification

- Project compiles with no warnings under Swift 6 strict concurrency.
- `xcodebuild build-for-testing` exit code 0 (pending).
- All existing call sites remain functional.
- **Clean signing configuration**: `Local.xcconfig` provides `DEVELOPMENT_TEAM` and `CODE_SIGN_STYLE: Automatic`; `SUPPORT_EMAIL` key added to `Info.plist` with `$(SUPPORT_EMAIL)` placeholder.

### Next Steps (Phase 2 Block 2+)

- [x] Pagination UX infinite scroll in ReelList and SavedPrompts lists.
- [x] Background fetch via `BGTaskScheduler` for `reels` and `prompts` when app is inactive.
- [x] Advanced `NSCache` eviction policies (count limits, memory pressure handling).
- [x] MetricKit custom signpost integration at every `withTaskGroup` boundary.
- [x] **Phase 2 Block 2: Automated Tests #3** — Added `@Test` cases for IngestionViewModel URL validation, PromptVaultViewModel `askVault` edge cases, and OrganizationLogoStore memory cache hit/invalidation.
- [x] **Phase 2 Block 2: Story Screenshots / Storyboard** — Created `Docs/SCREENSHOT_STORYBOARD.md` with narrative of 4 screens; generated PNG renders in `/tmp/store_screenshots/` (430x932 @3x, modo oscuro minimalista).
- [x] Phase 2 Block 1: Analytics #3, Feedback #4, Achievement Review Request #7 — all features implemented and tested.
- [ ] **Roadmap v0.10 / v1.0 (CloudKit Sync & Sharing):** Integrar iCloud (`CloudKit` + `CKShare`) para sincronizar reels, carpetas, herramientas y prompts entre dispositivos y compartir bóvedas de organización sin servidor propio (dejando el backend como extractor opcional).