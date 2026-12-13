import Foundation

public struct SavedPrompt: Codable, Identifiable, Sendable, Hashable {
    public let id: String
    public var title: String
    public var content: String
    public var englishContent: String
    public var targetModel: String
    public var category: String
    public var tags: [String]
    public var isFavorite: Bool
    public var orgId: String?
    public let createdAt: String
    public var updatedAt: String

    public init(
        id: String = UUID().uuidString,
        title: String,
        content: String,
        englishContent: String = "",
        targetModel: String = "Claude / ChatGPT",
        category: String = "General",
        tags: [String] = [],
        isFavorite: Bool = false,
        orgId: String? = nil,
        createdAt: String = ISO8601DateFormatter().string(from: Date()),
        updatedAt: String = ISO8601DateFormatter().string(from: Date())
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.englishContent = englishContent
        self.targetModel = targetModel
        self.category = category
        self.tags = tags
        self.isFavorite = isFavorite
        self.orgId = orgId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case id, title, content, category, tags
        case englishContent = "english_content"
        case targetModel = "target_model"
        case isFavorite = "is_favorite"
        case orgId = "org_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        // Legacy camelCase fallback for local JSON
        case legacyEnglishContent = "englishContent"
        case legacyTargetModel = "targetModel"
        case legacyIsFavorite = "isFavorite"
        case legacyOrgId = "orgId"
        case legacyCreatedAt = "createdAt"
        case legacyUpdatedAt = "updatedAt"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        content = try c.decode(String.self, forKey: .content)
        englishContent = try c.decodeIfPresent(String.self, forKey: .englishContent)
            ?? c.decodeIfPresent(String.self, forKey: .legacyEnglishContent)
            ?? ""
        targetModel = try c.decodeIfPresent(String.self, forKey: .targetModel)
            ?? c.decodeIfPresent(String.self, forKey: .legacyTargetModel)
            ?? "Claude / ChatGPT"
        category = try c.decodeIfPresent(String.self, forKey: .category) ?? "General"
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        isFavorite = try c.decodeIfPresent(Bool.self, forKey: .isFavorite)
            ?? c.decodeIfPresent(Bool.self, forKey: .legacyIsFavorite)
            ?? false
        orgId = try c.decodeIfPresent(String.self, forKey: .orgId)
            ?? c.decodeIfPresent(String.self, forKey: .legacyOrgId)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
            ?? c.decodeIfPresent(String.self, forKey: .legacyCreatedAt)
            ?? ""
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
            ?? c.decodeIfPresent(String.self, forKey: .legacyUpdatedAt)
            ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(content, forKey: .content)
        try c.encode(englishContent, forKey: .englishContent)
        try c.encode(targetModel, forKey: .targetModel)
        try c.encode(category, forKey: .category)
        try c.encode(tags, forKey: .tags)
        try c.encode(isFavorite, forKey: .isFavorite)
        try c.encodeIfPresent(orgId, forKey: .orgId)
        try c.encode(createdAt, forKey: .createdAt)
        try c.encode(updatedAt, forKey: .updatedAt)
    }
}
