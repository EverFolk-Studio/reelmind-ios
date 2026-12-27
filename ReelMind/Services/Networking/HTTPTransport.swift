import Foundation

public enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case patch = "PATCH"
    case put = "PUT"
    case delete = "DELETE"
}

/// Low-level HTTP transport shared by all domain adapters.
///
/// Owns server URL construction and validation (HTTPS enforcement, path-segment
/// sanitisation), Keychain Bearer token injection/storage, `URLSession`
/// execution, HTTP status validation, server error-detail extraction, and
/// JSON encoding/decoding with `ReelMindError` mapping.
public struct HTTPTransport: Sendable {
    public static let shared = HTTPTransport()
    public static let tokenKeychainKey = "reelmind_api_token"

    private let session: URLSession

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 300
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpShouldSetCookies = false
        self.session = URLSession(configuration: configuration)
    }

    /// Test seam allowing an isolated `URLSession` to be injected.
    init(session: URLSession) {
        self.session = session
    }

    // MARK: - Configuration & Credentials

    public var currentBaseURL: String {
        UserDefaults.migrateSharedKeysIfNeeded()
        return UserDefaults.appGroup.string(forKey: "reelmind_server_url") ?? ""
    }

    private var currentToken: String {
        KeychainService.shared.migrateFromUserDefaultsIfNeeded(key: Self.tokenKeychainKey)
        return KeychainService.shared.get(key: Self.tokenKeychainKey) ?? ""
    }

    public func saveToken(_ token: String) {
        KeychainService.shared.save(key: Self.tokenKeychainKey, value: token)
    }

    public func clearToken() {
        KeychainService.shared.delete(key: Self.tokenKeychainKey)
    }

    // MARK: - Resource ID Sanitisation

    /// Validates and sanitises a resource ID (e.g. `orgId`, `folderId`) intended for
    /// use in query parameters or request bodies.  Rejects path‑traversal or
    /// injection characters so that a value like `"../admin"` or `"org?x=1"` cannot
    /// reach the URL builder.
    ///
    /// - Parameter raw: The raw string provided by the caller.
    /// - Returns: A sanitised, trimmed string safe for inclusion in a URL.
    /// - Throws: `ReelMindError.invalidURL` if the input is empty, contains
    ///   control characters, or any of: `/`, `\`, `..`, `?`, `#`, or leading/trailing whitespace.
    public static func sanitizePathSegment(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ReelMindError.invalidURL
        }
        // Reject exact "." or ".." (path traversal)
        guard trimmed != "." && trimmed != ".." else {
            throw ReelMindError.invalidURL
        }
        // Reject characters that could break out of the query parameter / body context
        guard !trimmed.contains("/") else {
            throw ReelMindError.invalidURL
        }
        guard !trimmed.contains("\\") else {
            throw ReelMindError.invalidURL
        }
        guard !trimmed.contains("?") else {
            throw ReelMindError.invalidURL
        }
        guard !trimmed.contains("#") else {
            throw ReelMindError.invalidURL
        }
        // Reject control characters / lone whitespace
        guard trimmed.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw ReelMindError.invalidURL
        }
        guard !trimmed.isEmpty else {
            throw ReelMindError.invalidURL
        }
        return trimmed
    }

    // MARK: - URL Building

    public func makeURL(path: String, queryItems: [URLQueryItem] = []) throws -> URL {
        let trimmedBase = currentBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !trimmedBase.isEmpty else {
            throw ReelMindError.serverNotConfigured
        }
        guard var components = URLComponents(string: "\(trimmedBase)\(path)"),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(),
              !host.isEmpty else {
            throw ReelMindError.invalidURL
        }
        // Require HTTPS for remote servers; allow plain HTTP only for local/LAN hosts
        guard scheme == "https" || (scheme == "http" && URLValidator.isPrivateOrLoopbackHost(host)) else {
            SecurityAuditLogger.shared.log(event: "Blocked insecure non-HTTPS remote server URL.", severity: .critical)
            throw ReelMindError.invalidURL
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else {
            throw ReelMindError.invalidURL
        }
        return url
    }

    public func encodedPathSegment(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != ".",
              trimmed != "..",
              !trimmed.contains("/"),
              !trimmed.contains("\\"),
              !trimmed.contains("?"),
              !trimmed.contains("#"),
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) else {
            throw ReelMindError.invalidURL
        }
        return encoded
    }

    // MARK: - Request Execution

    public func send<T: Decodable>(
        _ method: HTTPMethod,
        path: String,
        queryItems: [URLQueryItem] = [],
        body: (any Encodable)? = nil,
        includesAuthorization: Bool = true,
        as type: T.Type = T.self
    ) async throws -> T {
        let data = try await execute(
            method,
            path: path,
            queryItems: queryItems,
            body: body,
            includesAuthorization: includesAuthorization
        )
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw ReelMindError.decodingError(message: error.localizedDescription)
        }
    }

    public func sendVoid(
        _ method: HTTPMethod,
        path: String,
        queryItems: [URLQueryItem] = [],
        body: (any Encodable)? = nil,
        includesAuthorization: Bool = true
    ) async throws {
        _ = try await execute(
            method,
            path: path,
            queryItems: queryItems,
            body: body,
            includesAuthorization: includesAuthorization
        )
    }

    private func execute(
        _ method: HTTPMethod,
        path: String,
        queryItems: [URLQueryItem],
        body: (any Encodable)?,
        includesAuthorization: Bool
    ) async throws -> Data {
        let request = try buildRequest(
            method: method,
            path: path,
            queryItems: queryItems,
            body: body,
            includesAuthorization: includesAuthorization
        )
        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)
        return data
    }

    private func buildRequest(
        method: HTTPMethod,
        path: String,
        queryItems: [URLQueryItem],
        body: (any Encodable)?,
        includesAuthorization: Bool
    ) throws -> URLRequest {
        let url = try makeURL(path: path, queryItems: queryItems)
        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if includesAuthorization {
            let token = currentToken.trimmingCharacters(in: .whitespacesAndNewlines)
            if !token.isEmpty {
                request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
        }
        if let body {
            request.httpBody = try JSONEncoder().encode(body)
        }
        return request
    }

    private func validateResponse(_ response: URLResponse, data: Data? = nil) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ReelMindError.invalidResponse(statusCode: -1)
        }
        if httpResponse.statusCode == 401 {
            throw ReelMindError.unauthorized
        }
        guard (200...299).contains(httpResponse.statusCode) else {
            if let data,
               let errorObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let detail = errorObj["detail"] as? String {
                throw ReelMindError.serverError(message: detail)
            }
            throw ReelMindError.invalidResponse(statusCode: httpResponse.statusCode)
        }
    }

    private func executeData(for request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch let urlError as URLError {
            if urlError.code == .cannotConnectToHost || urlError.code == .timedOut || urlError.code == .networkConnectionLost || urlError.code == .cannotFindHost {
                let msg = Locale.current.language.languageCode?.identifier == "es"
                    ? "No se puede conectar con tu servidor ReelMind. Comprueba que está encendido y que la URL es accesible."
                    : "Cannot reach your ReelMind server. Please verify your server is running and reachable."
                throw ReelMindError.serverError(message: msg)
            }
            throw urlError
        }
    }
}
