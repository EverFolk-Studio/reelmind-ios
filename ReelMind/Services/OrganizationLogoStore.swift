import Foundation
import UIKit

/// Persists a small, locally cached JPEG per organization so the badge avatar can be
/// rendered without hitting the network or the base64 payload on every redraw.
///
/// Files live in the shared App Group container (`ReelMind/org_logos/<safeOrgId>.jpg`),
/// falling back to Application Support when the group is unavailable (e.g. unsigned builds).
/// An in-memory `NSCache` ensures that SwiftUI re-renders never trigger disk I/O after the
/// first load, keeping scroll performance smooth even with many organizations.
private final class ThreadSafeLogoCache: @unchecked Sendable {
    let cache = NSCache<NSString, NSData>()
}

private final class ThreadSafeLogoImageCache: @unchecked Sendable {
    let cache = NSCache<NSString, UIImage>()

    init() {
        cache.countLimit = 64
    }
}

public final class OrganizationLogoStore: Sendable {
    public static let shared = OrganizationLogoStore()

    private let appGroupIdentifiers = [
        "group.es.everfolkstudio.ReelMind"
    ]
    private let subdirectory = "ReelMind/org_logos"
    private let jpegQuality: CGFloat = 0.82

    // In-memory cache: safeOrgId -> NSData. Avoids disk I/O on SwiftUI re-renders.
    private let memoryCacheBox = ThreadSafeLogoCache()
    private var memoryCache: NSCache<NSString, NSData> { memoryCacheBox.cache }
    // Decoded image cache avoids re-running UIImage(data:) on every SwiftUI body pass.
    private let imageCacheBox = ThreadSafeLogoImageCache()
    private var imageCache: NSCache<NSString, UIImage> { imageCacheBox.cache }

    public init() {}

    // MARK: - Paths

    private var logosDirectory: URL {
        let base: URL
        if let container = appGroupIdentifiers.lazy.compactMap({
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }).first {
            base = container
        } else if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            base = support
        } else {
            base = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        }

        let directory = base.appendingPathComponent(subdirectory, isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        return directory
    }

    /// Keeps the on-disk filename safe regardless of the backend identifier format.
    private func safeOrgId(_ orgId: String) -> String {
        orgId.replacingOccurrences(
            of: "[^a-zA-Z0-9_-]",
            with: "_",
            options: .regularExpression
        )
    }

    private func fileURL(for orgId: String) -> URL {
        let name = orgId.isEmpty ? "_" : safeOrgId(orgId)
        return logosDirectory.appendingPathComponent("\(name).jpg")
    }

    // MARK: - Image Processing

    /// Downscales `rawData` to at most `maxDimension` points on its longest side and
    /// re-encodes it as a compressed JPEG. Returns `nil` when the data is not an image.
    public func resizedLogoData(from rawData: Data, maxDimension: CGFloat = 160) -> Data? {
        guard let image = UIImage(data: rawData) else { return nil }

        let longestSide = max(image.size.width, image.size.height)
        let targetScale: CGFloat = longestSide > 0
            ? min(1, maxDimension / longestSide)
            : 1
        let targetSize = CGSize(
            width: max(1, (image.size.width * targetScale).rounded()),
            height: max(1, (image.size.height * targetScale).rounded())
        )

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true

        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }

        return resized.jpegData(compressionQuality: jpegQuality)
    }

    /// Off-main variant of `resizedLogoData(from:maxDimension:)`.
    ///
    /// Decoding, downscaling and JPEG compression can take several milliseconds for
    /// large photos. Running them on a detached, user-initiated task keeps `@MainActor`
    /// free so picking an organization logo never stalls scrolling or animations.
    public func resizedLogoDataOffMain(from rawData: Data, maxDimension: CGFloat = 160) async -> Data? {
        let store = self
        return await Task.detached(priority: .userInitiated) {
            store.resizedLogoData(from: rawData, maxDimension: maxDimension)
        }.value
    }

    // MARK: - Persistence

    /// Off-main variant of `saveLogo(_:for:)` so disk writes never block the UI thread.
    public func saveLogoOffMain(_ data: Data, for orgId: String) async {
        let store = self
        await Task.detached(priority: .userInitiated) {
            store.saveLogo(data, for: orgId)
        }.value
    }

    public func saveLogo(_ data: Data, for orgId: String) {
        guard !orgId.isEmpty, !data.isEmpty else { return }

        // Invalidate memory caches so the next render fetches the fresh data
        memoryCache.removeObject(forKey: orgId as NSString)
        imageCache.removeObject(forKey: orgId as NSString)

        let url = fileURL(for: orgId)
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
        } catch {
            // File protection can fail on unprotected volumes; retry without it.
            try? data.write(to: url, options: .atomic)
        }
    }

    public func removeLogo(for orgId: String) {
        guard !orgId.isEmpty else { return }
        memoryCache.removeObject(forKey: orgId as NSString)
        imageCache.removeObject(forKey: orgId as NSString)
        try? FileManager.default.removeItem(at: fileURL(for: orgId))
    }

    public func purgeAllLogos() {
        memoryCache.removeAllObjects()
        imageCache.removeAllObjects()
        let directory = logosDirectory
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ) else { return }
        for url in contents {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Loading

    /// Returns the locally cached logo, falling back to the base64 payload in `org.logoData`
    /// (caching it on disk for subsequent renders). Checks memory cache first to avoid disk I/O
    /// during SwiftUI re-renders.
    public func loadLogoData(for org: Organization?) -> Data? {
        guard let org else { return nil }

        // Check memory cache first (thread-safe NSCache; no @unchecked Sendable wrapper needed)
        let key = org.id as NSString
        if let cached = memoryCache.object(forKey: key) {
            return cached as Data
        }

        let url = fileURL(for: org.id)
        if let data = try? Data(contentsOf: url), !data.isEmpty {
            // Populate memory cache for future re-renders
            memoryCache.setObject(data as NSData, forKey: key)
            return data
        }

        guard let data = Self.decodeBase64Payload(org.logoData) else { return nil }
        saveLogo(data, for: org.id)
        return data
    }

    public func loadLogoImage(for org: Organization?) -> UIImage? {
        guard let org else { return nil }
        let key = org.id as NSString
        if let cached = imageCache.object(forKey: key) {
            return cached
        }
        guard let data = loadLogoData(for: org), let image = UIImage(data: data) else { return nil }
        imageCache.setObject(image, forKey: key)
        return image
    }

    // MARK: - Helpers

    /// Accepts both raw base64 strings and full data URLs (`data:image/png;base64,...`).
    static func decodeBase64Payload(_ raw: String?) -> Data? {
        guard var payload = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !payload.isEmpty else {
            return nil
        }
        if payload.hasPrefix("data:"), let commaIndex = payload.firstIndex(of: ",") {
            payload = String(payload[payload.index(after: commaIndex)...])
        }
        return Data(base64Encoded: payload, options: .ignoreUnknownCharacters)
    }
}