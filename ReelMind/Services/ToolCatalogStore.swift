import Foundation
import Observation

@MainActor
@Observable
public final class ToolCatalogStore {
    public static let shared = ToolCatalogStore()

    private let storageKey = "reelmind_custom_tools"
    public private(set) var tools: [String] = []

    private init() {
        load()
    }

    private func load() {
        let saved = UserDefaults.appGroup.stringArray(forKey: storageKey) ?? []
        tools = normalized(saved)
    }

    private func persist() {
        tools = normalized(tools)
        UserDefaults.appGroup.set(tools, forKey: storageKey)
    }

    private func normalized(_ list: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in list {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let key = trimmed.lowercased()
            if seen.insert(key).inserted {
                result.append(trimmed)
            }
        }
        return result.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public func addTool(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !tools.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            tools.append(trimmed)
            persist()
        }
    }

    public func renameTool(from oldName: String, to newName: String) {
        let cleanOld = oldName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanNew = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanOld.isEmpty, !cleanNew.isEmpty else { return }
        tools.removeAll { $0.caseInsensitiveCompare(cleanOld) == .orderedSame }
        tools.append(cleanNew)
        persist()
    }

    public func deleteTool(_ name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        tools.removeAll { $0.caseInsensitiveCompare(clean) == .orderedSame }
        persist()
    }

    public func allTools(including assigned: [String]) -> [String] {
        normalized(tools + assigned)
    }
}
