import XCTest
@testable import KanshanFlowBuddy

final class OnlineModelAndSpeechTests: XCTestCase {
    func testResolveChatEndpointHandlesTrailingSlashAndExplicitPath() {
        XCTAssertEqual(
            OpenAICompatibleChatService.Configuration.resolveChatEndpoint(from: "https://api.deepseek.com/v1")?.absoluteString,
            "https://api.deepseek.com/v1/chat/completions"
        )
        XCTAssertEqual(
            OpenAICompatibleChatService.Configuration.resolveChatEndpoint(from: "https://api.deepseek.com/v1/")?.absoluteString,
            "https://api.deepseek.com/v1/chat/completions"
        )
        XCTAssertEqual(
            OpenAICompatibleChatService.Configuration.resolveChatEndpoint(from: "https://api.openai.com/v1/chat/completions")?.absoluteString,
            "https://api.openai.com/v1/chat/completions"
        )
        XCTAssertNil(OpenAICompatibleChatService.Configuration.resolveChatEndpoint(from: "not-a-url"))
    }

    func testParseStreamDeltaExtractsContentAndIgnoresDone() {
        let deltaLine = #"data: {"choices":[{"delta":{"content":"下午好呀"}}]}"#
        XCTAssertEqual(OpenAICompatibleChatService.parseStreamDelta(fromSSELine: deltaLine), "下午好呀")
        XCTAssertNil(OpenAICompatibleChatService.parseStreamDelta(fromSSELine: "data: [DONE]"))
    }

    func testEdgeSpeechHelpersFormatRateXMLGECAndAudioFrame() {
        XCTAssertEqual(OnlineSpeechService.edgeRateString(for: 1.0), "+0%")
        XCTAssertEqual(OnlineSpeechService.edgeRateString(for: 1.15), "+15%")
        XCTAssertEqual(OnlineSpeechService.edgeRateString(for: 0.85), "-15%")

        XCTAssertEqual(OnlineSpeechService.escapeXML("A & B < C > \"D\" 'E'"), "A &amp; B &lt; C &gt; &quot;D&quot; &apos;E&apos;")

        let gec = OnlineSpeechService.generateSecMSGEC(now: Date(timeIntervalSince1970: 1_765_000_000))
        XCTAssertEqual(gec.count, 64)
        XCTAssertEqual(gec, gec.uppercased())

        let header = Data("Path:audio\r\nContent-Type:audio/mpeg\r\n".utf8)
        let audioBytes = Data([0xFF, 0xFB, 0x90, 0x64])
        var packet = Data([UInt8((header.count >> 8) & 0xFF), UInt8(header.count & 0xFF)])
        packet.append(header)
        packet.append(audioBytes)
        XCTAssertEqual(OnlineSpeechService.extractAudioChunk(from: packet), audioBytes)
    }

    func testResolveSpeechEndpointAppendsAudioSpeechPath() {
        XCTAssertEqual(
            OnlineSpeechService.resolveSpeechEndpoint(from: "https://api.openai.com/v1")?.absoluteString,
            "https://api.openai.com/v1/audio/speech"
        )
        XCTAssertEqual(
            OnlineSpeechService.resolveSpeechEndpoint(from: "https://api.openai.com/v1/audio/speech")?.absoluteString,
            "https://api.openai.com/v1/audio/speech"
        )
    }

    @MainActor
    func testAppPreferencesAppliesOnlinePresetAndClampsSpeechRate() {
        let suite = "com.kanshan.tests.online.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let prefs = AppPreferences(defaults: defaults)
        XCTAssertEqual(prefs.ttsEngineMode, .edgeNeural)
        XCTAssertEqual(prefs.edgeVoice, .xiaoxiao)
        XCTAssertEqual(prefs.speechRate, 1.0, accuracy: 0.001)

        prefs.applyOnlineLLMPreset(.qwen)
        XCTAssertEqual(prefs.onlineLLMBaseURL, "https://dashscope.aliyuncs.com/compatible-mode/v1")
        XCTAssertEqual(prefs.onlineLLMModel, "qwen-plus")
    }
}
