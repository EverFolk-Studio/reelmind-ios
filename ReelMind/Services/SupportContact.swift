import Foundation

/// Central access to the support/moderation contact and canonical legal links.
///
/// `SUPPORT_EMAIL` is configured through Info.plist (`Local.xcconfig`) and falls
/// back to a neutral placeholder so no real address is hardcoded in source.
/// Every screen must reference these URLs instead of duplicating literals.
public enum SupportContact {
    public static let fallbackEmail = "support@example.com"

    /// Canonical privacy policy document.
    public static let privacyPolicyURL = URL(string: "https://github.com/EverFolk-Studio/reelmind-ios/blob/main/PrivacyPolicy.md")!

    /// Canonical terms of service document.
    public static let termsOfServiceURL = URL(string: "https://github.com/EverFolk-Studio/reelmind-ios/blob/main/TERMS.md")!

    /// Canonical support / issue tracker destination.
    public static let supportURL = URL(string: "https://github.com/EverFolk-Studio/reelmind-ios/issues")!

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

    /// Pre-filled feedback / bug report email including app, build, and iOS versions.
    public static func feedbackURL(
        appVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.9.9",
        buildVersion: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1",
        iosVersion: String
    ) -> URL? {
        let subject = "ReelMind Feedback - v\(appVersion) (\(buildVersion))"
        let body = "App: ReelMind \(appVersion) (\(buildVersion))\niOS: \(iosVersion)\n\nFeedback / Bug:\n"
        return mailtoURL(subject: subject, body: body)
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
