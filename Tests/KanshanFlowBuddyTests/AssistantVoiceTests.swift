import XCTest
@testable import KanshanFlowBuddy

final class AssistantVoiceTests: XCTestCase {
    @MainActor
    func testRecognizesAnExplicitStandaloneInterruption() {
        XCTAssertTrue(AssistantVoice.isInterruption("看山，停一下。", spoken: "我找到了一篇相关回答。"))
        XCTAssertTrue(AssistantVoice.isInterruption("停止播报", spoken: "我找到了一篇相关回答。"))
        XCTAssertFalse(AssistantVoice.isInterruption("先讲完再停一下", spoken: "我找到了一篇相关回答。"))
        XCTAssertFalse(AssistantVoice.isInterruption(" ", spoken: "我找到了一篇相关回答。"))
    }

    @MainActor
    func testDoesNotTreatWordsFromTheUtteranceAsAnInterruption() {
        XCTAssertFalse(AssistantVoice.isInterruption("停一下", spoken: "说「停一下」可以暂停。"))
        XCTAssertFalse(AssistantVoice.isInterruption("看山停止播报", spoken: "请说：看山，停止播报。"))
    }
}
