import AppKit
import XCTest
@testable import KanshanFlowBuddy

final class AssistantWorkspaceTests: XCTestCase {
    @MainActor
    func testAuthorizedReadAndNonDestructiveSave() throws {
        let manager = FileManager.default
        let parent = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let folder = parent.appendingPathComponent("project", isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: parent) }

        let defaults = try XCTUnwrap(UserDefaults(suiteName: "AssistantWorkspaceTests.\(UUID().uuidString)"))
        let workspace = AssistantWorkspace(defaults: defaults)
        try workspace.authorize(folder)

        let original = try workspace.save("原文", as: "说明.md")
        let revised = try workspace.save("修改稿", as: "说明.md")
        XCTAssertEqual(revised.lastPathComponent, "说明-2.md")
        XCTAssertEqual(try workspace.read(original.lastPathComponent), "原文")
        XCTAssertEqual(try workspace.read(revised.lastPathComponent), "修改稿")

        let external = parent.appendingPathComponent("external.txt")
        try Data("private".utf8).write(to: external)
        try manager.createSymbolicLink(at: folder.appendingPathComponent("alias.txt"), withDestinationURL: external)
        XCTAssertThrowsError(try workspace.read("alias.txt"))
        XCTAssertThrowsError(try workspace.read("../external.txt"))
        let safe = try workspace.save("safe", as: "alias.txt")
        XCTAssertEqual(safe.lastPathComponent, "alias-2.txt")
        XCTAssertEqual(try String(contentsOf: external, encoding: .utf8), "private")

        workspace.revoke()
        XCTAssertThrowsError(try workspace.save("draft", as: "final.txt"))
    }
}
