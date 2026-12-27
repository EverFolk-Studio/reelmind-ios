import Foundation

/// Central access to the support/moderation contact configured through
/// `SUPPORT_EMAIL` (Info.plist <- `Local.xcconfig`). Falls back to a neutral
/// placeholder so no real address is hardcoded in source.
public enum SupportContact {
    public static let fallbackEmail = "support@example.com"

    public static var email: String {
        let configured = (Bundle.main.object(forInfoDictionaryKey: "SUPPORT_EMAIL") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if configured.isEmpty || configured.hasPrefix("$(") {
            return fallbackEmail
        }
        return configured
    }

    /// Builds a `mailto:` URL with properly percent-encoded subject and body.
    public static func mailtoURL(subject: String, body: String = "") -> URL? {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = email
        var items = [URLQueryItem(name: "subject", value: subject)]
        if !body.isEmpty {
            items.append(URLQueryItem(name: "body", value: body))
        }
        components.queryItems = items
        return components.url
    }

    /// Pre-filled moderation report email for a reported reel.
    public static func reportContentURL(for reel: Reel) -> URL? {
        var body = "Reel ID: \(reel.id)\nTitle: \(reel.title)\nURL: \(reel.url)\nPlatform: \(reel.platform)\n"
        if let author = reel.author, !author.isEmpty {
            body += "Author: @\(author)\n"
        }
        body += "\nReason for report:\n"
        return mailtoURL(subject: "ReelMind - Reportar contenido", body: body)
    }
}
