import XCTest
@testable import KanshanFlowBuddy

final class AssistantResearchTests: XCTestCase {
    func testFencedPlanIgnoresUnrelatedObjectsAndTrailingBraces() {
        let raw = """
        {"metadata":"unrelated"}
        ```json
        {"queries":["采访经验"],"file":"采访.md","saveOnly":false}
        ```
        附注 }
        """
        let plan = AssistantResearch.decodePlan(raw)
        XCTAssertEqual(plan.queries, ["采访经验"])
        XCTAssertEqual(plan.file, "采访.md")
        XCTAssertNil(plan.clarification)
    }

    func testInvalidPlanCannotChooseFilesOrSave() {
        let plan = AssistantResearch.decodePlan(
            #"{"queries":"找采访经验","file":"笔记.md","saveName":"结果.md"}"#,
            fallbackRequest: "帮我查一下采访经验"
        )
        XCTAssertTrue(plan.queries.isEmpty)
        XCTAssertNil(plan.file)
        XCTAssertNil(plan.saveName)
        XCTAssertEqual(plan.saveOnly, false)
        XCTAssertNotNil(plan.clarification)
    }

    func testPlainTextPlanDegradesSafelyToSearchQuery() {
        let raw = """
        ### 制作 App 的核心步骤
        1. 明确目标平台与核心功能
        2. 选择技术栈并搭建原型
        """
        let plan = AssistantResearch.decodePlan(raw, fallbackRequest: "我想做个 app")
        XCTAssertFalse(plan.queries.isEmpty)
        XCTAssertNil(plan.file)
        XCTAssertNil(plan.saveName)
        XCTAssertEqual(plan.saveOnly, false)
        XCTAssertNil(plan.clarification)
    }

    func testPartialPlanWithOnlyClarificationIsUseful() {
        let plan = AssistantResearch.decodePlan(#"{"clarification":"你想写给谁？"}"#)
        XCTAssertTrue(plan.queries.isEmpty)
        XCTAssertEqual(plan.clarification, "你想写给谁？")
    }

    func testPlanWithDirectChatReplySkipsZhihuSearch() {
        let plan = AssistantResearch.decodePlan(#"{"queries":[],"chatReply":"下午好呀，随时可以聊聊。"}"#)
        XCTAssertTrue(plan.queries.isEmpty)
        XCTAssertEqual(plan.chatReply, "下午好呀，随时可以聊聊。")
        XCTAssertNil(plan.clarification)
    }

    func testCleanSpokenTextStripsMarkdownNoise() {
        let cleaned = AssistantResearch.cleanSpokenText("## 你好\n**下午好呀**，随时找我`聊`。")
        XCTAssertFalse(cleaned.contains("##"))
        XCTAssertFalse(cleaned.contains("**"))
        XCTAssertFalse(cleaned.contains("`"))
        XCTAssertTrue(cleaned.contains("下午好呀"))
    }

    func testReplyPreservesBracesAndEscapedQuotesInsideDraft() throws {
        let raw = #"回答如下：{"spoken":"这是结果","draft":"结构示例 {键：\"值\"}"} }"#
        let reply = try AssistantResearch.decodeReply(raw, evidenceCount: 0)
        XCTAssertEqual(reply.spoken, "这是结果")
        XCTAssertEqual(reply.draft, #"结构示例 {键："值"}"#)
    }

    func testDraftWithoutSpokenTextGetsSimplePresentation() throws {
        let reply = try AssistantResearch.decodeReply(##"{"draft":"# 文案"}"##, evidenceCount: 0)
        XCTAssertFalse(reply.spoken.isEmpty)
        XCTAssertEqual(reply.draft, "# 文案")
    }

    func testPlainTextReplyAllowedWithKnownCitationOnly() throws {
        let raw = "参考这项经验 [1]，先列出三个采访问题。"
        let reply = try AssistantResearch.decodeReply(raw, evidenceCount: 1)
        XCTAssertEqual(reply.draft, raw)
        XCTAssertThrowsError(try AssistantResearch.decodeReply(raw, evidenceCount: 0))
        XCTAssertThrowsError(try AssistantResearch.decodeReply("详见 https://zhihu.com/question/123", evidenceCount: 1))
    }

    func testIncompleteJSONDoesNotBecomeDraft() {
        XCTAssertThrowsError(try AssistantResearch.decodeReply(#"{"spoken":"还在写"#, evidenceCount: 0))
    }

    func testAssistantErrorDoesNotClaimAnOfflineExample() {
        let error = AssistantResearchError.request(.drafting, ZhihuAPIError.invalidResponse("provider detail"))
        XCTAssertTrue(error.localizedDescription.contains("生成回复"))
        XCTAssertFalse(error.localizedDescription.contains("离线示例"))
        XCTAssertFalse(error.localizedDescription.contains("provider detail"))
    }
}
