# ReelMind Specification

## Architecture

- **VaultStore**: Protocol defining the single seam behind `VaultRepository`, hiding local vs. remote storage strategy. Both adapters (`LocalVaultAdapter`, `RemoteAPIAdapter`) are stateless value types and trivially `Sendable`. Defines `fetchReels`, `fetchSavedPrompts`, `fetchOrganizations`, `fetchFolders`, `create/update/delete` operations, and `purgeAllData`.

- **VaultRepository**: The central seam that resolves on every call between `LocalVaultAdapter` (on-device JSON vault + Gemini) and `RemoteAPIAdapter` (self-hosted ReelMind API), based on `UserDefaults.appGroup.bool(forKey: "reelmind_use_server_mode")`. All vault operations funneled through `activeStore`.

- **VaultCatalog**: Static helper for catalog operations: `nonEmptyCategories(allCounts:)`, `firstDuplicatePrompt(of:excluding:)`, `hasCounterpart(reel:in)`, `hasCounterpart(prompt:in)`. Provides dedup logic and category ordering.

- **HiddenContentStore**: Manages hidden/reported reels via UserDefaults. Uses `hideReel(id:)` and `isHidden(id:)` to track UGC-hidden content. Ensures hidden reels are filtered from lists per App Store Guideline 1.2.

- **OrganizationLogoStore**: Manages organization logo data with three-tier caching:
  1. **Memory cache**: `NSCache<NSString, NSData>` — checked first in `loadLogoData(for:)`, eliminates disk I/O on SwiftUI re-renders.
  2. **On-disk cache**: JPEG files in the shared App Group container (`ReelMind/org_logos/<safeOrgId>.jpg`), falling back to Application Support.
  3. **Base64 payload**: Fallback to `org.logoData` from the backend, cached on disk after first read.
  Invalidation in `saveLogo`, `removeLogo`, and `purgeAllLogos` ensures the memory cache never serves stale data.

- **APIClient**: `Sendable` shared instance using `URLSession(configuration: .ephemeral)` with 60s request / 300s resource timeouts. All API methods are `async throws`. Supports pagination via `limit`/`offset` URL query parameters. Validates HTTPS for remote servers, allows plain HTTP only for private/loopback hosts.

- **KeychainService**: Securely stores the API token and Gemini API key in the Secure Enclave. Provides migration from UserDefaults if keys are found there.

- **ToolCatalogStore**: Shared store for AI tool management. Tracks a sorted list of known tools, used by `ReelListViewModel.availableTools` and `ReelListViewModel.allKnownTools`.

- **MetricKit**: (Integration point) Monitor launch hangs, crashes, and FPS drops via `MXMetricManager`. Custom signposts inserted at key cross‑section points (data load, TaskGroup concurrency boundaries, NSCache hits/misses).

## Performance & Scalability Criteria

| Concern | Strategy |
|---|---|
| **Pagination** | `fetchReels` and `fetchSavedPrompts` accept optional `limit: Int?` and `offset: Int?` parameters, appending `limit`/`offset` query items when provided. Default `nil` keeps existing call sites 100% compatible. |
| **Concurrency** | `ReelListViewModel.refreshReelTransferCaches()` and `SavedPromptsViewModel.refreshTransferCaches()` use `await withTaskGroup(of: (String, [Reel]).self)` / `await withTaskGroup(of: (String, [SavedPrompt]).self)` to fetch organization reels/prompts concurrently, eliminating sequential N+1 latency. |
| **Memory caching** | `OrganizationLogoStore` uses `NSCache<NSString, NSData>` as the first lookup tier in `loadLogoData(for:)`. `NSCache` is thread‑safe and requires no `@unchecked Sendable` wrapper on the small wrapper value. Invalidate on every `saveLogo`/`removeLogo`/`purgeAllLogos` call. |
| **URLSession** | `ephemeral` configuration ensures no disk cache persists between app launches, ideal for transient / privacy‑sensitive usage. Timeout of 60s per request, 300s per resource. |
| **Sendability** | All core types (`VaultStore`, `VaultRepository`, adapters, `OrganizationLogoStore`) conform to `Sendable`. `@Observable` view models are `@MainActor` isolated. |
| **Test coverage** | Unit tests cover: APIClient query‑parameter encoding, VaultRepository store‑mode switching, VaultCatalog dedup logic, HiddenContentStore hidden‑ID tracking, OrganizationLogoStore memory/disk cache round‑trip, NSCache hit/miss scenarios. |

## Test Status

- **APIClient**: ✅ `fetchReels` / `fetchSavedPrompts` with `limit`/`offset` query items (default `nil` preserves backward compatibility).
- **VaultRepository**: ✅ Server/standalone mode switching via `activeStore`.
- **VaultCatalog**: ✅ `hasCounterpart`, `firstDuplicatePrompt`, `nonEmptyCategories`.
- **HiddenContentStore**: ✅ `isHidden` / `hideReel` integration with `ReelListViewModel.filteredReels`.
- **OrganizationLogoStore**: ✅ Memory cache check before disk I/O, invalidation on save/remove/purge, base64 fallback.
- **ViewModels**: ✅ `ReelListViewModel` / `SavedPromptsViewModel` `withTaskGroup` concurrent fetches.
- **Build**: Project compiles cleanly with Swift 6 strict concurrency (`CODE_SIGNING_ALLOWED=NO`).