import Foundation

public enum ReelMindError: LocalizedError, Sendable, Equatable {
    case serverNotConfigured
    case invalidURL
    case unauthorized
    case invalidResponse(statusCode: Int)
    case serverError(message: String)
    case decodingError(message: String)
    case networkUnavailable
    case cloudKitError(message: String)
    case tooManyAttempts(retryAfter: TimeInterval)

    public var errorDescription: String? {
        let isSpanish = Locale.current.language.languageCode?.identifier == "es"
        switch self {
        case .serverNotConfigured:
            return isSpanish
                ? "Por favor, configura la URL de tu servidor en la pestaña Ajustes."
                : "Please configure your ReelMind server URL in the Settings tab."
        case .invalidURL:
            return isSpanish
                ? "La dirección URL del servidor no es válida."
                : "The server URL provided is invalid."
        case .unauthorized:
            return isSpanish
                ? "Autenticación no autorizada. Por favor, comprueba tu PIN o usuario en Ajustes."
                : "Authentication failed. Please verify your PIN or username in Settings."
        case .invalidResponse(let statusCode):
            if statusCode == 404 {
                return isSpanish ? "Recurso no encontrado (404)." : "Resource not found (404)."
            } else if statusCode == 502 || statusCode == 503 {
                return isSpanish ? "El servidor no responde o está reiniciándose (HTTP \(statusCode))." : "Server unavailable (HTTP \(statusCode))."
            }
            return isSpanish ? "El servidor devolvió un código inesperado: HTTP \(statusCode)." : "Server returned an unexpected HTTP status: \(statusCode)."
        case .serverError(let message):
            if message.contains("empty media response") || (message.contains("[Instagram]") && message.contains("cookies")) {
                return isSpanish
                    ? "Instagram requiere inicio de sesión para acceder a este reel. El contenido pertenece a una cuenta privada, tiene restricción de edad o Meta ha bloqueado temporalmente el acceso público anónimo."
                    : "Instagram requires login to view this reel. The content is private, age-restricted, or Meta has restricted anonymous access."
            }
            if message.contains("extractor") || message.contains("ERROR:") {
                var cleaned = message.replacingOccurrences(of: #"ERROR:\s*\[[^\]]+\]\s*[^:]*:\s*"#, with: "", options: .regularExpression)
                if let idx = cleaned.range(of: "Check if this post is accessible") {
                    cleaned = String(cleaned[..<idx.lowerBound])
                }
                if let idx = cleaned.range(of: "See https://") {
                    cleaned = String(cleaned[..<idx.lowerBound])
                }
                let trimmed = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
            return message
        case .decodingError(let message):
            return isSpanish
                ? "Error al procesar la respuesta del servidor."
                : "Failed to parse server response: \(message)"
        case .networkUnavailable:
            return isSpanish
                ? "Sin conexión a internet. Comprueba tu red Wi-Fi o datos móviles."
                : "Network connection unavailable. Please check your connectivity."
        case .cloudKitError(let message):
            return isSpanish ? "Error de CloudKit: \(message)" : "CloudKit Error: \(message)"
        case .tooManyAttempts(let retryAfter):
            let seconds = max(1, Int(ceil(retryAfter)))
            return isSpanish
                ? "Demasiados intentos fallidos. Espera \(seconds) segundos antes de volver a intentarlo."
                : "Too many failed login attempts. Please wait \(seconds) seconds before trying again."
        }
    }
}

public enum URLValidator {
    public static let maxURLLength: Int = 2048

    /// Validates external URLs for ingestion, blocking non-HTTP(S) schemes and private/loopback SSRF targets.
    public static func validateIngestionURL(_ string: String) -> String? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return "Please enter or paste a valid link from Instagram, TikTok, YouTube or X."
        }
        guard trimmed.count <= maxURLLength else {
            SecurityAuditLogger.shared.log(event: "Blocked oversized ingestion input: \(trimmed.count) characters.", severity: .warning)
            return "URL exceeds maximum allowed length (2048 characters)."
        }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            SecurityAuditLogger.shared.log(event: "Malformed URL rejected.", severity: .info)
            return "Please enter a valid web URL."
        }
        guard scheme == "https" || scheme == "http" else {
            SecurityAuditLogger.shared.log(event: "Dangerous URL scheme blocked: \(scheme)", severity: .critical)
            return "Only HTTP/HTTPS links are supported."
        }
        if isPrivateOrLoopbackHost(host) {
            SecurityAuditLogger.shared.log(event: "Blocked internal network SSRF attempt.", severity: .critical)
            return "Local and internal network addresses are not allowed."
        }
        return nil
    }

    public static func isPrivateOrLoopbackHost(_ host: String) -> Bool {
        let cleaned = host.lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if cleaned == "localhost" || cleaned == "0.0.0.0" || cleaned == "::1" || cleaned.hasSuffix(".local") {
            return true
        }
        if cleaned.starts(with: "127.") || cleaned.starts(with: "192.168.") || cleaned.starts(with: "10.") || cleaned.starts(with: "169.254.") {
            return true
        }
        if cleaned.starts(with: "172.") {
            let parts = cleaned.split(separator: ".")
            if parts.count >= 2, let second = Int(parts[1]), (16...31).contains(second) {
                return true
            }
        }
        if cleaned.starts(with: "100.") {
            let parts = cleaned.split(separator: ".")
            if parts.count >= 2, let second = Int(parts[1]), (64...127).contains(second) {
                return true
            }
        }
        if cleaned.starts(with: "::ffff:") || cleaned.starts(with: "fe80:") || cleaned.starts(with: "fc") || cleaned.starts(with: "fd") {
            return true
        }
        return false
    }

    /// Normalizes a web URL for duplicate comparison (strips www., trailing slash, and tracking query params).
    public static func normalizedURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed) else {
            return trimmed.lowercased()
        }
        if let host = components.host?.lowercased(), host.hasPrefix("www.") {
            components.host = String(host.dropFirst(4))
        } else {
            components.host = components.host?.lowercased()
        }
        components.scheme = components.scheme?.lowercased()
        let trackingKeys: Set<String> = ["igsh", "igshid", "utm_source", "utm_medium", "utm_campaign", "fbclid", "si", "s", "t"]
        if let items = components.queryItems {
            let filtered = items.filter { !trackingKeys.contains($0.name.lowercased()) }
            components.queryItems = filtered.isEmpty ? nil : filtered
        }
        var result = components.string ?? trimmed
        while result.hasSuffix("/") {
            result.removeLast()
        }
        return result.lowercased()
    }
}