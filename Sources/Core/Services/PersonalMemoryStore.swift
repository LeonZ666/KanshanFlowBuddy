import CryptoKit
import Foundation

/// 个人长期记忆（跨会话持久化，按知乎账号隔离；未登录时使用独立本地访客空间，切号绝不串数据）
public struct PersonalMemoryStore: Sendable {
    public struct Item: Codable, Identifiable, Equatable, Sendable {
        public let id: UUID
        public let content: String
        public let createdAt: Date

        public init(id: UUID = UUID(), content: String, createdAt: Date = Date()) {
            self.id = id
            self.content = content
            self.createdAt = createdAt
        }
    }

    public struct Profile: Codable, Equatable, Sendable {
        public var items: [Item] = []

        public init(items: [Item] = []) {
            self.items = items
        }
    }

    public static let guestScope = "local.guest"
    private let root: URL?

    public init(root: URL? = nil) {
        self.root = root
    }

    public static func scopeKey(accountID: String?) -> String {
        let trimmed = accountID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? guestScope : "zhihu.\(trimmed)"
    }

    public func load(accountID: String?) throws -> [Item] {
        let file = try storageURL(scope: Self.scopeKey(accountID: accountID))
        do {
            let data = try Data(contentsOf: file)
            return try JSONDecoder().decode(Profile.self, from: data).items
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    @discardableResult
    public func add(_ rawContent: String, accountID: String?) throws -> Item? {
        let content = rawContent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { return nil }
        var items = try load(accountID: accountID)
        if let existing = items.first(where: { $0.content == content }) {
            return existing
        }
        let item = Item(content: content)
        items.append(item)
        if items.count > 50 {
            items = Array(items.suffix(50))
        }
        try save(items, accountID: accountID)
        return item
    }

    public func remove(id: UUID, accountID: String?) throws {
        var items = try load(accountID: accountID)
        items.removeAll { $0.id == id }
        try save(items, accountID: accountID)
    }

    @discardableResult
    public func removeMatching(_ keyword: String, accountID: String?) throws -> Int {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 0 }
        var items = try load(accountID: accountID)
        let before = items.count
        items.removeAll { $0.content.localizedCaseInsensitiveContains(trimmed) }
        if items.count != before {
            try save(items, accountID: accountID)
        }
        return before - items.count
    }

    public func clear(accountID: String?) throws {
        let file = try storageURL(scope: Self.scopeKey(accountID: accountID))
        do {
            try FileManager.default.removeItem(at: file)
        } catch CocoaError.fileNoSuchFile {
            // 已为空视为清除成功
        }
    }

    private func save(_ items: [Item], accountID: String?) throws {
        let file = try storageURL(scope: Self.scopeKey(accountID: accountID))
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(Profile(items: items))
        try data.write(to: file, options: .atomic)
    }

    private func storageURL(scope: String) throws -> URL {
        let baseRoot: URL
        if let root {
            baseRoot = root
        } else {
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            baseRoot = support.appendingPathComponent("KanshanFlowBuddy/PersonalMemory", isDirectory: true)
        }
        let hash = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
        return baseRoot.appendingPathComponent("\(hash).json")
    }
}
