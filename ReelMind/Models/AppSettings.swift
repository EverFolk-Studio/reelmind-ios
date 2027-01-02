import Foundation

public struct AppSettings: Codable, Sendable {
    public var serverURL: String
    public var apiToken: String
    public var geminiModel: String

    public init(
        serverURL: String = "",
        apiToken: String = "",
        geminiModel: String = "gemini-3.5-flash-lite"
    ) {
        self.serverURL = serverURL
        self.apiToken = apiToken
        self.geminiModel = geminiModel
    }
}

public struct LoginResponse: Codable, Sendable {
    public let success: Bool
    public let token: String?
    public let message: String?
}

public struct AuthStatusResponse: Codable, Sendable {
    public let authRequired: Bool
    public let isAuthenticated: Bool
    public let username: String?
    public let userId: String?
    public let isAdmin: Bool

    enum CodingKeys: String, CodingKey {
        case authRequired = "auth_required"
        case isAuthenticated = "is_authenticated"
        case username
        case userId = "user_id"
        case isAdmin = "is_admin"
    }

    public init(
        authRequired: Bool = false,
        isAuthenticated: Bool = false,
        username: String? = nil,
        userId: String? = nil,
        isAdmin: Bool = false
    ) {
        self.authRequired = authRequired
        self.isAuthenticated = isAuthenticated
        self.username = username
        self.userId = userId
        self.isAdmin = isAdmin
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.authRequired = try container.decodeIfPresent(Bool.self, forKey: .authRequired) ?? false
        self.isAuthenticated = try container.decodeIfPresent(Bool.self, forKey: .isAuthenticated) ?? false
        self.username = try container.decodeIfPresent(String.self, forKey: .username)
        if let stringId = try? container.decodeIfPresent(String.self, forKey: .userId) {
            self.userId = stringId
        } else if let intId = try? container.decodeIfPresent(Int.self, forKey: .userId) {
            self.userId = String(intId)
        } else {
            self.userId = nil
        }
        self.isAdmin = try container.decodeIfPresent(Bool.self, forKey: .isAdmin) ?? false
    }
}

public struct VaultStats: Codable, Sendable {
    public let totalReels: Int
    public let totalFolders: Int
    public let uniqueTools: [String]

    enum CodingKeys: String, CodingKey {
        case totalReels = "total_reels"
        case totalFolders = "total_folders"
        case uniqueTools = "unique_tools"
    }

    public init(totalReels: Int = 0, totalFolders: Int = 0, uniqueTools: [String] = []) {
        self.totalReels = totalReels
        self.totalFolders = totalFolders
        self.uniqueTools = uniqueTools
    }
}
