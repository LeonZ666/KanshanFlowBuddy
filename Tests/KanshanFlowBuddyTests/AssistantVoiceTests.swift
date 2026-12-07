import AVFoundation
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

    @MainActor
    func testAudioInputValidationFailsSafelyWithoutInputDevice() {
        let voice = AssistantVoice(hasAudioInputDevice: { false })
        XCTAssertFalse(voice.validateAudioInputForCapture())

        var capturedError: String?
        voice.onError = { capturedError = $0 }
        voice.listen()
        XCTAssertNotNil(capturedError)
    }

    @MainActor
    func testAudioInputValidationFailsWhenFormatsAreInvalid() {
        let voice = AssistantVoice(
            hasAudioInputDevice: { true },
            hasValidInputFormats: { _ in false }
        )
        XCTAssertFalse(voice.validateAudioInputForCapture())

        if let validFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1) {
            XCTAssertTrue(AssistantVoice.isValidAudioFormat(validFormat))
        }
    }

    @MainActor
    func testSpeakDegradesSafelyWithoutAudioInputDevice() {
        let voice = AssistantVoice(hasAudioInputDevice: { false })
        var receivedError: String?
        voice.onError = { receivedError = $0 }

        voice.speak("测试安全降级") {}
        voice.stopSpeaking()

        XCTAssertNil(receivedError)
    }

    func testObjCAudioTapBridgeCatchesNSExceptionAndReturnsError() {
        let unattachedPlayer = AVAudioPlayerNode()
        var tapError: NSError?
        let installed = KFBInstallAudioTapSafely(unattachedPlayer, 0, 1024, nil, { _, _ in }, &tapError)

        XCTAssertFalse(installed)
        XCTAssertNotNil(tapError)
    }

    @MainActor
    func testPrepareSpeechSegmentsCleansMarkdownAndSplitsNaturally() {
        let raw = "## 下午好呀！**有什么想聊的**[1]，或者看这里 https://zhihu.com/question/1 ？尽管吩咐。"
        let segments = AssistantVoice.prepareSpeechSegments(raw)
        XCTAssertEqual(segments.count, 3)
        XCTAssertEqual(segments[0], "下午好呀！")
        XCTAssertFalse(segments.joined().contains("**"))
        XCTAssertFalse(segments.joined().contains("[1]"))
        XCTAssertFalse(segments.joined().contains("https://"))
    }
}
