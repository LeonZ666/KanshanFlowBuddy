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
}
