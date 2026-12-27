# ReelMind Specification

## Architecture

- **Vault**: Single consolidated deep module in `ReelMind/Services/VaultRepository.swift`. `VaultRepository` is the sole public Vault interface, resolving on every call between `LocalVaultAdapter` (on-device JSON vault + Gemini) and `RemoteAPIAdapter` (self-hosted ReelMind API) based on `UserDefaults.appGroup.bool(forKey: "reelmind_use_server_mode")`. `VaultStore` is the internal strategy protocol behind it; both adapters are stateless value types and trivially `Sendable`. All vault operations funnel through `activeStore`.

- **VaultCatalog**: Static helper for catalog operations: `nonEmptyCategories(allCounts:)`, `firstDuplicatePrompt(of:excluding:)`, `hasCounterpart(reel:in)`, `hasCounterpart(prompt:in)`. Also exposes O(1) lookup indexes: `PromptKeyIndex` (normalized content/English/title/bilingual `Set` keys) and `ReelURLIndex` (normalized URL `Set`), rebuilt in O(n) and queried per row without rescanning lists. Provides dedup logic and category ordering.

- **HiddenContentStore**: Manages hidden/reported reels via UserDefaults. Uses `hideReel(id:)` and `isHidden(id:)` to track UGC-hidden content. Ensures hidden reels are filtered from lists per App Store Guideline 1.2.

- **OrganizationLogoStore**: Manages organization logo data with three-tier caching:
  1. **Memory cache**: `NSCache<NSString, NSData>` — checked first in `loadLogoData(for:)`, eliminates disk I/O on SwiftUI re-renders, plus a decoded `UIImage` `NSCache` (count limit 64) so `loadLogoImage(for:)` never re-decodes on every body pass.
  2. **On-disk cache**: JPEG files in the shared App Group container (`ReelMind/org_logos/<safeOrgId>.jpg`), falling back to Application Support.
  3. **Base64 payload**: Fallback to `org.logoData` from the backend, cached on disk after first read.
  Invalidation in `saveLogo`, `removeLogo`, and `purgeAllLogos` ensures the memory cache never serves stale data. Heavy decode/downscale/JPEG compression and disk persistence are also exposed as off-main helpers: `resizedLogoDataOffMain(from:maxDimension:)` and `saveLogoOffMain(_:for:)`, both executing via `Task.detached(priority: .userInitiated)` so picking a logo never stalls `@MainActor`.

- **APIClient**: `Sendable` shared instance using `URLSession(configuration: .ephemeral)` with 60s request / 300s resource timeouts. All API methods are `async throws`. Supports pagination via `limit`/`offset` URL query parameters. Validates HTTPS for remote servers, allows plain HTTP only for private/loopback hosts.

- **KeychainService**: Securely stores the API token and Gemini API key in the Secure Enclave. Provides migration from UserDefaults if keys are found there.

- **ToolCatalogStore**: Shared store for AI tool management. Tracks a sorted list of known tools, used by `ReelListViewModel.availableTools` and `ReelListViewModel.allKnownTools`.

- **MetricKit**: (Integration point) Monitor launch hangs, crashes, and FPS drops via `MXMetricManager`. Custom signposts inserted at key cross‑section points (data load, TaskGroup concurrency boundaries, NSCache hits/misses).

## Performance & Scalability Criteria

| Concern | Strategy |
|---|---|
| **Pagination (end-to-end)** | `VaultRepository.fetchReels` / `fetchSavedPrompts` accept `limit: Int?` and `offset: Int?`; `LocalVaultAdapter` sorts deterministically and slices with defensive 0-based bounds (non-positive limit returns empty, out-of-range offset returns empty), while `RemoteAPIAdapter` -> `APIClient` appends `limit`/`offset` query items. Default `nil` preserves existing full-fetch call sites. Both `ReelListViewModel` and `SavedPromptsViewModel` default to 50-item pages (`defaultPageSize = 50`) and load incrementally via `loadMoreReelsIfNeeded(currentItem:)` / `loadMorePromptsIfNeeded(currentItem:)` when within 5 items of the end, deduplicating appended items by `id` and maintaining `hasMoreReels` / `hasMorePrompts`. |
| **O(1) indexing** | `VaultCatalog.PromptKeyIndex` and `VaultCatalog.ReelURLIndex` are `Set`-backed indexes built once per vault and reused for every row's counterpart check (`isPrompt(_:alreadyInOrganization:)`, `isReel(_:alreadyInOrganization:)`). `ReelListViewModel.folderNamesById` is a `Dictionary` for O(1) folder-name lookup. `LocalVaultService.mergeRemoteReels` / `mergeRemoteFolders` / `mergeRemotePrompts` deduplicate by `id` with a `Set` in O(n + m). Batch update results are applied through an `id -> index` `Dictionary` built after the awaits (`applyReelUpdates` / `applyPromptUpdates`). |
| **Concurrency (single-pass)** | `ReelListViewModel.refreshReelTransferCaches()` and `SavedPromptsViewModel.refreshTransferCaches()` use `withTaskGroup` to fetch every organization's reels/prompts concurrently and consume the collected results directly (single pass, no sequential re-fetch). Batch mutations (`renameTool` / `deleteTool`, `renameCategory` / `deleteCategory`) also fan out via `withTaskGroup` and apply results once back on `@MainActor`, with a fixed timestamp captured before the group. |
| **Background image work** | `OrganizationLogoStore.resizedLogoDataOffMain(from:maxDimension:)` and `saveLogoOffMain(_:for:)` run decode/downscale/JPEG compression and disk writes on `Task.detached(priority: .userInitiated)`. `DashboardView` tracks the logo pipeline in `orgLogoProcessingTask`, cancelling the previous task on every new pick and on disappear so a stale logo cannot overwrite the latest selection. |
| **In-flight cancellation / request generation** | `ReelListViewModel.loadData()` and `SavedPromptsViewModel.loadPrompts()` cancel `inFlightLoadTask`, bump a monotonic `loadGeneration` token, and create a new `@MainActor` load task. Every response checks `generation == loadGeneration`, `!Task.isCancelled` and the captured scope (`orgId`/`folderId`) before mutating state; stale responses and stale errors are dropped, `CancellationError` exits silently without setting `errorMessage`, and only the latest generation owns `isLoading`. `loadMore*` uses the same generation guard. |
| **Memory caching** | `OrganizationLogoStore` uses `NSCache<NSString, NSData>` as the first lookup tier in `loadLogoData(for:)` plus a decoded `UIImage` `NSCache` for `loadLogoImage(for:)`. Both caches are invalidated on every `saveLogo`/`removeLogo`/`purgeAllLogos` call. |
| **URLSession** | `ephemeral` configuration ensures no disk cache persists between app launches, ideal for transient / privacy‑sensitive usage. Timeout of 60s per request, 300s per resource. |
| **Sendability** | All core types (`VaultStore`, `VaultRepository`, adapters, `OrganizationLogoStore`) conform to `Sendable`. `@Observable` view models are `@MainActor` isolated. |
| **Test coverage** | Unit tests cover: APIClient query‑parameter encoding, VaultRepository store‑mode switching, VaultCatalog dedup logic and O(1) indexes, HiddenContentStore tracking, OrganizationLogoStore memory/disk cache and off-main resize, LocalVaultAdapter pagination bounds, LocalVaultService O(n+m) merge dedup, incremental VM pagination, single-pass `withTaskGroup` cache fetches, request-generation cancellation, and concurrent batch updates. |

## Test Status

Verified with the full suite on `iPhone 17` Simulator (`xcodebuild -project ReelMind.xcodeproj -scheme ReelMind -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO test`): **63 tests in 2 suites passed, 0 failures (`** TEST SUCCEEDED **`)**.

- **APIClient**: ✅ `fetchReels` / `fetchSavedPrompts` with `limit`/`offset` query items (default `nil` preserves backward compatibility).
- **VaultRepository**: ✅ Server/standalone mode switching via `activeStore`.
- **VaultCatalog**: ✅ `hasCounterpart`, `firstDuplicatePrompt`, `nonEmptyCategories`, and `PromptKeyIndex`/`ReelURLIndex` parity with counterpart checks.
- **HiddenContentStore**: ✅ `isHidden` / `hideReel` integration with `ReelListViewModel.filteredReels`.
- **OrganizationLogoStore**: ✅ Memory cache check before disk I/O, invalidation on save/remove/purge, base64 fallback, sync resize, and off-main `resizedLogoDataOffMain`.
- **Pagination & indexing**: ✅ `LocalVaultAdapter` sorted pagination with defensive bounds, `ReelListViewModel` / `SavedPromptsViewModel` incremental 50-item paging, `LocalVaultService.mergeRemoteReels/Folders/Prompts` id dedup.
- **Concurrency & cancellation**: ✅ Single-pass `withTaskGroup` transfer caches, stale-load cancellation via `loadGeneration` (stale response/error ignored, cancelled load leaves `errorMessage` nil), and concurrent `renameTool`/`deleteTool`/`renameCategory`/`deleteCategory` batch updates (proven via overlap probe).
- **Build**: Project compiles cleanly with Swift 6 strict concurrency (`CODE_SIGNING_ALLOWED=NO`).