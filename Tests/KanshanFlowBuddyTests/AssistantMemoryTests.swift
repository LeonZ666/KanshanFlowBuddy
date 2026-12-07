import Foundation
import XCTest
@testable import KanshanFlowBuddy

final class AssistantMemoryTests: XCTestCase {
    @MainActor
    func testHistorySurvivesNewStoreAndStaysScoped() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("project")
        let otherFolder = root.appendingPathComponent("other-project")
        let store = AssistantMemory(root: root)
        var memory = AssistantMemory.Project()
        memory.preferences = ["使用 Markdown"]
        memory.deliveries = [
            .init(task: "写第一稿", filename: "one.md", sources: []),
            .init(task: "改稿", filename: "two.md", sources: [])
        ]
        try store.save(memory, account: "account-a", directory: folder)
        let reopened = AssistantMemory(root: root)
        XCTAssertEqual(try reopened.load(account: "account-a", directory: folder).deliveries, memory.deliveries)
        XCTAssertTrue(try reopened.load(account: "account-a", directory: otherFolder).deliveries.isEmpty)
        XCTAssertTrue(try reopened.load(account: "account-b", directory: folder).preferences.isEmpty)
        try reopened.delete(account: "account-a", directory: folder)
        try reopened.delete(account: "account-a", directory: folder)
        XCTAssertTrue(try reopened.load(account: "account-a", directory: folder).deliveries.isEmpty)
    }

    @MainActor
    func testLegacyLatestDeliveryMigrates() throws {
        let data = Data("""
        {"preferences":["保留引用"], "latest":{"task":"改稿","filename":"old.md","sources":[]}}
        """.utf8)
        let project = try JSONDecoder().decode(AssistantMemory.Project.self, from: data)
        XCTAssertEqual(project.latest?.filename, "old.md")
        XCTAssertEqual(project.deliveries.count, 1)
        let restored = try JSONDecoder().decode(AssistantMemory.Project.self, from: JSONEncoder().encode(project))
        XCTAssertEqual(restored.deliveries, project.deliveries)
    }

    func testPersonalMemoryPersistsDeduplicatesAndIsolatesByAccount() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PersonalMemoryStore(root: root)

        let item1 = try store.add("我叫小明，平时写 Swift", accountID: "zhihu-1")
        let dup = try store.add("我叫小明，平时写 Swift", accountID: "zhihu-1")
        XCTAssertEqual(item1?.id, dup?.id)
        _ = try store.add("回答尽量简短直接", accountID: "zhihu-1")

        // 账号与访客空间严格隔离
        XCTAssertEqual(try store.load(accountID: "zhihu-1").count, 2)
        XCTAssertTrue(try store.load(accountID: "zhihu-2").isEmpty)
        XCTAssertTrue(try store.load(accountID: nil).isEmpty)

        // 关键词遗忘与清空
        let removed = try store.removeMatching("Swift", accountID: "zhihu-1")
        XCTAssertEqual(removed, 1)
        XCTAssertEqual(try store.load(accountID: "zhihu-1").map(\.content), ["回答尽量简短直接"])

        try store.clear(accountID: "zhihu-1")
        XCTAssertTrue(try store.load(accountID: "zhihu-1").isEmpty)
    }

    func testZhihuUserContextFormatsPromptSummary() {
        let context = AssistantAccount.UserContext(
            contents: [.init(title: "Swift 6 实战踩坑", summary: "并发隔离经验", url: "https://zhihu.com/p/1")],
            favlists: [.init(title: "macOS 开发", summary: "", url: "")],
            collections: [.init(title: "Liquid Glass 设计指南", summary: "", url: "https://zhihu.com/p/2")]
        )
        XCTAssertFalse(context.isEmpty)
        let summary = context.promptSummary(limit: 3)
        XCTAssertTrue(summary.contains("Swift 6 实战踩坑"))
        XCTAssertTrue(summary.contains("Liquid Glass 设计指南"))
        XCTAssertTrue(summary.contains("macOS 开发"))
    }
}
