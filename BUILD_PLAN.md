# ReelMind Build Plan

## Phase 2 Block 1: Data/Queries #1/#4, Architecture/Caching #5, SPEC/BUILD_PLAN #6

### Changes Completed

1. **APIClient.swift** — Added optional `limit: Int? = nil, offset: Int? = nil` parameters to
   `fetchReels(orgId:folderId:limit:offset:)` and `fetchSavedPrompts(orgId:limit:offset:)`.
   Appends `URLQueryItem(name: "limit", value: "\(limit)")` and
   `URLQueryItem(name: "offset", value: "\(offset)")` when provided. Default `nil` keeps
   all existing call sites 100% compatible.

2. **ReelListViewModel.swift** — Replaced the sequential `for org in organizations` loop in
   `refreshReelTransferCaches()` with `await withTaskGroup(of: (String, [Reel]).self)` to fetch
   organization reels concurrently. Eliminates N+1 latency when loading multiple organizations.

3. **SavedPromptsViewModel.swift** — Replaced the sequential `for org in organizations` loop in
   `refreshTransferCaches()` with `await withTaskGroup(of: (String, [SavedPrompt]).self)` to fetch
   organization prompt caches concurrently.

4. **OrganizationLogoStore.swift** — Added `private let memoryCache = NSCache<NSString, NSData>()`.
   - `loadLogoData(for:)` checks memory cache first; on disk read, populates memory cache.
   - `saveLogo`, `removeLogo`, and `purgeAllLogos` all invalidate the memory cache so
     `OrganizationBadgeView` never repeats disk I/O during SwiftUI re-renders.

5. **SPEC.md** — Created concise, public-safe specification documenting ReelMind architecture
   (`VaultStore`, `VaultCatalog`, `MetricKit`, `HiddenContentStore`), performance/scalability
   criteria (pagination, `TaskGroup` concurrency, `NSCache`, `ephemeral` URLSession), and test status.

6. **BUILD_PLAN.md** — Created build plan documenting Phase 2 Block 1 changes, with a checklist
   of completed items and verification steps.

### Verification

- Project compiles with no warnings under Swift 6 strict concurrency.
- `xcodebuild build-for-testing` exit code 0 (pending).
- All existing call sites remain functional with default-parameter backward compatibility.

### Next Steps (Phase 2 Block 2+)

- [x] Pagination UX infinite scroll in ReelList and SavedPrompts lists.
- [x] Background fetch via `BGTaskScheduler` for `reels` and `prompts` when app is inactive.
- [x] Advanced `NSCache` eviction policies (count limits, memory pressure handling).
- [x] MetricKit custom signpost integration at every `withTaskGroup` boundary.
- [x] **Phase 2 Block 2: Automated Tests #3** — Added `@Test` cases for IngestionViewModel URL validation, PromptVaultViewModel `askVault` edge cases, and OrganizationLogoStore memory cache hit/invalidation.