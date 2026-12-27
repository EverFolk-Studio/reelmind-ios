import Foundation

public final class APIClient: Sendable {
    public static let shared = APIClient()

    private let session: URLSession

    private init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 300
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpShouldSetCookies = false
        self.session = URLSession(configuration: configuration)
    }

    private var currentBaseURL: String {
        UserDefaults.migrateSharedKeysIfNeeded()
        return UserDefaults.appGroup.string(forKey: "reelmind_server_url") ?? ""
    }

    private var currentToken: String {
        KeychainService.shared.migrateFromUserDefaultsIfNeeded(key: "reelmind_api_token")
        return KeychainService.shared.get(key: "reelmind_api_token") ?? ""
    }

    private func makeURL(path: String, queryItems: [URLQueryItem] = []) throws -> URL {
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

    private func encodedPathSegment(_ raw: String) throws -> String {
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

    private func applyHeaders(to request: inout URLRequest) {
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let token = currentToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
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

    // MARK: - Reels Endpoints

    public func fetchReels(folderId: String? = nil, status: String? = nil, orgId: String? = nil, limit: Int? = nil, offset: Int? = nil) async throws -> [Reel] {
        var queryItems: [URLQueryItem] = []
        if let folderId = folderId, !folderId.isEmpty {
            queryItems.append(URLQueryItem(name: "folder_id", value: folderId))
        }
        if let status = status, !status.isEmpty {
            queryItems.append(URLQueryItem(name: "status", value: status))
        }
        if let orgId = orgId, !orgId.isEmpty {
            queryItems.append(URLQueryItem(name: "org_id", value: orgId))
        }
        if let limit = limit {
            queryItems.append(URLQueryItem(name: "limit", value: "\(limit)"))
        }
        if let offset = offset {
            queryItems.append(URLQueryItem(name: "offset", value: "\(offset)"))
        }

        let url = try makeURL(path: "/api/reels", queryItems: queryItems)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        applyHeaders(to: &request)

        let (data, response) = try await executeData(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ReelMindError.invalidResponse(statusCode: -1)
        }

        if httpResponse.statusCode == 401 {
            throw ReelMindError.unauthorized
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            throw ReelMindError.invalidResponse(statusCode: httpResponse.statusCode)
        }

        do {
            let decoder = JSONDecoder()
            return try decoder.decode([Reel].self, from: data)
        } catch {
            throw ReelMindError.decodingError(message: error.localizedDescription)
        }
    }

    public func analyzeReel(url rawUrl: String, folderId: String? = nil, orgId: String? = nil) async throws -> Reel {
        let endpoint = try makeURL(path: "/api/reels/analyze")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        applyHeaders(to: &request)

        let body = ReelAnalyzeRequest(url: rawUrl, folderId: folderId, orgId: orgId)
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await executeData(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ReelMindError.invalidResponse(statusCode: -1)
        }

        if httpResponse.statusCode == 401 {
            throw ReelMindError.unauthorized
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            if let errorObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let detail = errorObj["detail"] as? String {
                throw ReelMindError.serverError(message: detail)
            }
            throw ReelMindError.invalidResponse(statusCode: httpResponse.statusCode)
        }

        do {
            let decoder = JSONDecoder()
            return try decoder.decode(Reel.self, from: data)
        } catch {
            throw ReelMindError.decodingError(message: error.localizedDescription)
        }
    }

    public func updateReel(id: String, update: ReelUpdateRequest) async throws -> Reel {
        let safeId = try encodedPathSegment(id)
        let endpoint = try makeURL(path: "/api/reels/\(safeId)")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "PATCH"
        applyHeaders(to: &request)
        request.httpBody = try JSONEncoder().encode(update)

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)

        return try JSONDecoder().decode(Reel.self, from: data)
    }

    public func deleteReel(id: String) async throws {
        let safeId = try encodedPathSegment(id)
        let endpoint = try makeURL(path: "/api/reels/\(safeId)")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "DELETE"
        applyHeaders(to: &request)

        let (_, response) = try await executeData(for: request)
        try validateResponse(response)
    }

    public func copyReel(id: String, toOrganization targetOrgId: String?) async throws -> Reel {
        let safeId = try encodedPathSegment(id)
        let endpoint = try makeURL(path: "/api/reels/\(safeId)/copy")
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        applyHeaders(to: &request)
        struct Body: Encodable { let target_org_id: String? }
        request.httpBody = try JSONEncoder().encode(Body(target_org_id: targetOrgId))

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)
        return try JSONDecoder().decode(Reel.self, from: data)
    }

    // MARK: - Folders Endpoints

    public func fetchFolders(mediaType: String? = nil, orgId: String? = nil) async throws -> [Folder] {
        var queryItems: [URLQueryItem] = []
        if let mediaType = mediaType, !mediaType.isEmpty {
            queryItems.append(URLQueryItem(name: "media_type", value: mediaType))
        }
        if let orgId = orgId, !orgId.isEmpty {
            queryItems.append(URLQueryItem(name: "org_id", value: orgId))
        }

        let url = try makeURL(path: "/api/folders", queryItems: queryItems)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        applyHeaders(to: &request)

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)

        return try JSONDecoder().decode([Folder].self, from: data)
    }

    public func createFolder(request folderReq: FolderCreateRequest) async throws -> Folder {
        let url = try makeURL(path: "/api/folders")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyHeaders(to: &request)
        request.httpBody = try JSONEncoder().encode(folderReq)

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)

        return try JSONDecoder().decode(Folder.self, from: data)
    }

    public func updateFolder(id: String, name: String) async throws {
        let safeId = try encodedPathSegment(id)
        let url = try makeURL(path: "/api/folders/\(safeId)")
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        applyHeaders(to: &request)
        request.httpBody = try JSONEncoder().encode(["name": name.trimmingCharacters(in: .whitespacesAndNewlines)])

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)
    }

    public func deleteFolder(id: String) async throws {
        let safeId = try encodedPathSegment(id)
        let url = try makeURL(path: "/api/folders/\(safeId)")
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        applyHeaders(to: &request)

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)
    }

    // MARK: - Organizations Endpoints (GitHub-style shared workspaces)

    public func fetchOrganizations() async throws -> [Organization] {
        let url = try makeURL(path: "/api/orgs")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        applyHeaders(to: &request)

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)

        return try JSONDecoder().decode([Organization].self, from: data)
    }

    public func createOrganization(name: String, description: String = "") async throws -> Organization {
        let url = try makeURL(path: "/api/orgs")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyHeaders(to: &request)

        let payload: [String: Any] = [
            "name": name.trimmingCharacters(in: .whitespacesAndNewlines),
            "description": description.trimmingCharacters(in: .whitespacesAndNewlines)
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)

        return try JSONDecoder().decode(Organization.self, from: data)
    }

    public func updateOrganization(id: String, name: String?, logoData: String?) async throws -> Organization {
        var payload: [String: Any] = [:]

        if let name {
            let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedName.isEmpty else {
                throw ReelMindError.serverError(message: "El nombre de la organización no puede estar vacío.")
            }
            payload["name"] = trimmedName
        }

        if let logoData {
            payload["logo_data"] = logoData
        }

        guard !payload.isEmpty else {
            throw ReelMindError.serverError(message: "No hay cambios que guardar en la organización.")
        }

        let safeId = try encodedPathSegment(id)
        let url = try makeURL(path: "/api/orgs/\(safeId)")
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        applyHeaders(to: &request)
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)

        return try JSONDecoder().decode(Organization.self, from: data)
    }

    public func fetchOrganizationDetail(orgId: String) async throws -> OrganizationDetail {
        let safeOrgId = try encodedPathSegment(orgId)
        let url = try makeURL(path: "/api/orgs/\(safeOrgId)")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        applyHeaders(to: &request)

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)

        return try JSONDecoder().decode(OrganizationDetail.self, from: data)
    }

    public func addOrganizationMember(orgId: String, username: String, role: String = "member") async throws -> OrganizationMember {
        let safeOrgId = try encodedPathSegment(orgId)
        let url = try makeURL(path: "/api/orgs/\(safeOrgId)/members")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyHeaders(to: &request)

        let payload = ["username": username.trimmingCharacters(in: .whitespacesAndNewlines), "role": role]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)

        return try JSONDecoder().decode(OrganizationMember.self, from: data)
    }

    public func removeOrganizationMember(orgId: String, userId: String) async throws -> Bool {
        let safeOrgId = try encodedPathSegment(orgId)
        let safeUserId = try encodedPathSegment(userId)
        let url = try makeURL(path: "/api/orgs/\(safeOrgId)/members/\(safeUserId)")
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        applyHeaders(to: &request)

        let (_, response) = try await executeData(for: request)
        try validateResponse(response)

        return true
    }

    // MARK: - Prompt Studio & Ask Vault

    public func optimizePrompt(request optReq: PromptOptimizeRequest) async throws -> PromptOptimizeResponse {
        let url = try makeURL(path: "/api/prompts/optimize")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyHeaders(to: &request)
        request.httpBody = try JSONEncoder().encode(optReq)

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)

        return try JSONDecoder().decode(PromptOptimizeResponse.self, from: data)
    }

    public func askVault(question: String, orgId: String? = nil) async throws -> VaultAskResponse {
        var queryItems: [URLQueryItem] = []
        if let orgId = orgId, !orgId.isEmpty {
            queryItems.append(URLQueryItem(name: "org_id", value: orgId))
        }

        let url = try makeURL(path: "/api/vault/ask", queryItems: queryItems)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyHeaders(to: &request)
        request.httpBody = try JSONEncoder().encode(VaultAskRequest(question: question))

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)

        return try JSONDecoder().decode(VaultAskResponse.self, from: data)
    }

    // MARK: - Saved Prompts Endpoints (Personal & Organization Sync)

    public func fetchSavedPrompts(orgId: String? = nil, limit: Int? = nil, offset: Int? = nil) async throws -> [SavedPrompt] {
        var queryItems: [URLQueryItem] = []
        if let orgId = orgId, !orgId.isEmpty {
            queryItems.append(URLQueryItem(name: "org_id", value: orgId))
        }
        if let limit = limit {
            queryItems.append(URLQueryItem(name: "limit", value: "\(limit)"))
        }
        if let offset = offset {
            queryItems.append(URLQueryItem(name: "offset", value: "\(offset)"))
        }
        let url = try makeURL(path: "/api/saved-prompts", queryItems: queryItems)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        applyHeaders(to: &request)

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)
        return try JSONDecoder().decode([SavedPrompt].self, from: data)
    }

    public func createSavedPrompt(_ prompt: SavedPrompt) async throws -> SavedPrompt {
        let url = try makeURL(path: "/api/saved-prompts")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyHeaders(to: &request)

        struct CreateBody: Encodable {
            let title: String
            let content: String
            let english_content: String
            let target_model: String
            let category: String
            let tags: [String]
            let is_favorite: Bool
            let org_id: String?
        }
        request.httpBody = try JSONEncoder().encode(
            CreateBody(
                title: prompt.title,
                content: prompt.content,
                english_content: prompt.englishContent,
                target_model: prompt.targetModel,
                category: prompt.category,
                tags: prompt.tags,
                is_favorite: prompt.isFavorite,
                org_id: prompt.orgId
            )
        )

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)
        return try JSONDecoder().decode(SavedPrompt.self, from: data)
    }

    public func updateSavedPrompt(id: String, prompt: SavedPrompt) async throws -> SavedPrompt {
        let safeId = try encodedPathSegment(id)
        let url = try makeURL(path: "/api/saved-prompts/\(safeId)")
        var request = URLRequest(url: url)
        request.httpMethod = "PATCH"
        applyHeaders(to: &request)

        struct UpdateBody: Encodable {
            let title: String
            let content: String
            let english_content: String
            let target_model: String
            let category: String
            let tags: [String]
            let is_favorite: Bool
        }
        request.httpBody = try JSONEncoder().encode(
            UpdateBody(
                title: prompt.title,
                content: prompt.content,
                english_content: prompt.englishContent,
                target_model: prompt.targetModel,
                category: prompt.category,
                tags: prompt.tags,
                is_favorite: prompt.isFavorite
            )
        )

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)
        return try JSONDecoder().decode(SavedPrompt.self, from: data)
    }

    public func deleteSavedPrompt(id: String) async throws {
        let safeId = try encodedPathSegment(id)
        let url = try makeURL(path: "/api/saved-prompts/\(safeId)")
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        applyHeaders(to: &request)

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)
    }

    public func analyzeAndTranslateSavedPrompt(_ text: String, categories: [String]) async throws -> GeminiService.PromptAutoMetadata {
        let url = try makeURL(path: "/api/saved-prompts/translate")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        applyHeaders(to: &request)
        struct Req: Encodable {
            let text: String
            let categories: [String]
        }
        request.httpBody = try JSONEncoder().encode(Req(text: text, categories: categories))

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)
        return try JSONDecoder().decode(GeminiService.PromptAutoMetadata.self, from: data)
    }

    // MARK: - Authentication & Status

    public func registerUser(username: String, pin: String, acceptedTerms: Bool = false) async throws -> Bool {
        let url = try makeURL(path: "/api/auth/register")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any] = [
            "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
            "pin": pin.trimmingCharacters(in: .whitespacesAndNewlines),
            "accepted_terms": acceptedTerms
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await executeData(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ReelMindError.invalidResponse(statusCode: -1)
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            if let errorObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let detail = errorObj["detail"] as? String {
                throw ReelMindError.serverError(message: detail)
            }
            throw ReelMindError.invalidResponse(statusCode: httpResponse.statusCode)
        }

        struct LoginRes: Codable {
            let success: Bool
            let token: String?
            let message: String?
        }

        let decoded = try JSONDecoder().decode(LoginRes.self, from: data)
        if let token = decoded.token, !token.isEmpty {
            KeychainService.shared.save(key: "reelmind_api_token", value: token)
            return true
        }
        return decoded.success
    }

    public func loginWithPIN(pin: String, username: String? = nil) async throws -> Bool {
        let url = try makeURL(path: "/api/auth/login")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var payload: [String: Any] = ["pin": pin.trimmingCharacters(in: .whitespacesAndNewlines)]
        if let username = username?.trimmingCharacters(in: .whitespacesAndNewlines), !username.isEmpty {
            payload["username"] = username
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await executeData(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ReelMindError.invalidResponse(statusCode: -1)
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            if let errorObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let detail = errorObj["detail"] as? String {
                throw ReelMindError.serverError(message: detail)
            }
            throw ReelMindError.invalidResponse(statusCode: httpResponse.statusCode)
        }

        struct LoginRes: Codable {
            let success: Bool
            let token: String?
            let message: String?
        }

        let decoded = try JSONDecoder().decode(LoginRes.self, from: data)
        if let token = decoded.token, !token.isEmpty {
            KeychainService.shared.save(key: "reelmind_api_token", value: token)
            return true
        }
        return decoded.success
    }

    public func checkAuthStatus() async throws -> AuthStatusResponse {
        let url = try makeURL(path: "/api/auth/status")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        applyHeaders(to: &request)

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)

        return try JSONDecoder().decode(AuthStatusResponse.self, from: data)
    }

    public func deleteAccount() async throws {
        let url = try makeURL(path: "/api/auth/account")
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        applyHeaders(to: &request)

        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)
        KeychainService.shared.delete(key: "reelmind_api_token")
    }

    // MARK: - OAuth Endpoints

    public func authenticateWithApple(identityToken: String, authorizationCode: String? = nil, fullName: String? = nil, email: String? = nil) async throws -> Bool {
        let url = try makeURL(path: "/api/auth/oauth/apple")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any] = [
            "identity_token": identityToken,
            "authorization_code": authorizationCode ?? "",
            "full_name": fullName ?? "",
            "email": email ?? ""
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await executeData(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw ReelMindError.invalidResponse(statusCode: -1)
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            if let errorObj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let detail = errorObj["detail"] as? String {
                throw ReelMindError.serverError(message: detail)
            }
            throw ReelMindError.invalidResponse(statusCode: httpResponse.statusCode)
        }

        struct AppleAuthResponse: Codable {
            let success: Bool
            let token: String?
            let message: String?
        }

        let decoded = try JSONDecoder().decode(AppleAuthResponse.self, from: data)
        if let token = decoded.token, !token.isEmpty {
            KeychainService.shared.save(key: "reelmind_api_token", value: token)
            return true
        }
        return decoded.success
    }

    public func buildOAuthStartURL(provider: String) throws -> URL {
        let base = currentBaseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !base.isEmpty,
              let baseURL = URL(string: base) else {
            throw ReelMindError.invalidURL
        }
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)!
        components.path = "/api/auth/oauth/\(provider)/start"
        components.queryItems = [URLQueryItem(name: "redirect_uri", value: "reelmind://oauth-callback")]
        guard let url = components.url else {
            throw ReelMindError.invalidURL
        }
        return url
    }

    public func verifyCloudSubscription(signedTransactionJWS: String) async throws -> Bool {
        let url = try makeURL(path: "/api/auth/subscription/verify")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token = KeychainService.shared.get(key: "reelmind_api_token"), !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: ["signed_transaction_jws": signedTransactionJWS])
        let (data, response) = try await executeData(for: request)
        try validateResponse(response, data: data)
        struct VerifyRes: Codable { let success: Bool }
        let decoded = try JSONDecoder().decode(VerifyRes.self, from: data)
        return decoded.success
    }
}
