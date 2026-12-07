import CryptoKit
import Foundation

/// 在线语音合成（TTS）服务：
/// 1. 免 Key 微软 Edge 中文神经语音（晓晓 / 云希 / 晓伊 / 云扬，纯 Swift WebSocket + CryptoKit）
/// 2. 可选 OpenAI 兼容 `/v1/audio/speech` 接口
public final class OnlineSpeechService: Sendable {
    public struct RequestOptions: Equatable, Sendable {
        public let engineMode: TTSEngineMode
        public let edgeVoice: EdgeNeuralVoice
        public let speechRate: Double
        public let openAIBaseURL: String
        public let openAIModel: String
        public let openAIVoice: String
        public let openAIAPIKey: String?

        public init(
            engineMode: TTSEngineMode,
            edgeVoice: EdgeNeuralVoice = .xiaoxiao,
            speechRate: Double = 1.0,
            openAIBaseURL: String = "https://api.openai.com/v1",
            openAIModel: String = "tts-1",
            openAIVoice: String = "nova",
            openAIAPIKey: String? = nil
        ) {
            self.engineMode = engineMode
            self.edgeVoice = edgeVoice
            self.speechRate = min(max(speechRate, 0.75), 1.35)
            self.openAIBaseURL = openAIBaseURL
            self.openAIModel = openAIModel
            self.openAIVoice = openAIVoice
            self.openAIAPIKey = openAIAPIKey
        }
    }

    public enum SpeechError: LocalizedError {
        case emptyText
        case invalidConfiguration
        case synthesisFailed(String)
        case timedOut

        public var errorDescription: String? {
            switch self {
            case .emptyText: "朗读文本为空"
            case .invalidConfiguration: "在线 TTS 配置不完整"
            case let .synthesisFailed(reason): "在线语音合成失败：\(reason)"
            case .timedOut: "在线语音合成超时"
            }
        }
    }

    private static let edgeTrustedClientToken = "6A5AA1D4EAFF4E9FB37E23D68491D6F4"
    private static let edgeSecMSGECVersion = "1-143.0.3650.75"

    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 10
            config.timeoutIntervalForResource = 15
            self.session = URLSession(configuration: config)
        }
    }

    public func synthesize(text: String, options: RequestOptions) async throws -> Data {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SpeechError.emptyText }

        switch options.engineMode {
        case .edgeNeural:
            return try await synthesizeWithEdge(
                text: trimmed,
                voice: options.edgeVoice.rawValue,
                speechRate: options.speechRate
            )
        case .openAICompatible:
            return try await synthesizeWithOpenAI(
                text: trimmed,
                baseURL: options.openAIBaseURL,
                model: options.openAIModel,
                voice: options.openAIVoice,
                apiKey: options.openAIAPIKey ?? "",
                speechRate: options.speechRate
            )
        case .system:
            throw SpeechError.invalidConfiguration
        }
    }

    // MARK: - 免 Key Edge Neural TTS

    private func synthesizeWithEdge(text: String, voice: String, speechRate: Double) async throws -> Data {
        let connectionID = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let muid = UUID().uuidString.replacingOccurrences(of: "-", with: "").uppercased()
        let gec = Self.generateSecMSGEC(now: Date())
        guard let url = URL(
            string: "wss://api.msedgeservices.com/tts/cognitiveservices/websocket/v1"
                + "?Ocp-Apim-Subscription-Key=\(Self.edgeTrustedClientToken)"
                + "&Sec-MS-GEC=\(gec)"
                + "&Sec-MS-GEC-Version=\(Self.edgeSecMSGECVersion)"
                + "&ConnectionId=\(connectionID)"
        ) else {
            throw SpeechError.invalidConfiguration
        }

        var request = URLRequest(url: url)
        request.setValue("chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold", forHTTPHeaderField: "Origin")
        request.setValue("muid=\(muid);", forHTTPHeaderField: "Cookie")
        request.setValue(
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0.0.0 Safari/537.36 Edg/143.0.0.0",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("no-cache", forHTTPHeaderField: "Pragma")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        let wsTask = session.webSocketTask(with: request)
        wsTask.resume()

        return try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Data.self) { group in
                group.addTask {
                    try await self.runEdgeWebSocketExchange(
                        wsTask: wsTask,
                        requestID: connectionID,
                        text: text,
                        voice: voice,
                        speechRate: speechRate
                    )
                }
                group.addTask {
                    try await Task.sleep(for: .seconds(9))
                    throw SpeechError.timedOut
                }
                guard let result = try await group.next() else {
                    wsTask.cancel(with: .normalClosure, reason: nil)
                    throw SpeechError.synthesisFailed("未收到音频数据")
                }
                group.cancelAll()
                wsTask.cancel(with: .normalClosure, reason: nil)
                return result
            }
        } onCancel: {
            wsTask.cancel(with: .goingAway, reason: nil)
        }
    }

    private func runEdgeWebSocketExchange(
        wsTask: URLSessionWebSocketTask,
        requestID: String,
        text: String,
        voice: String,
        speechRate: Double
    ) async throws -> Data {
        let timestamp = Self.edgeTimestamp(Date())
        let configPayload =
            "X-Timestamp:\(timestamp)\r\n"
            + "Content-Type:application/json; charset=utf-8\r\n"
            + "Path:speech.config\r\n\r\n"
            + #"{"context":{"synthesis":{"audio":{"metadataoptions":{"sentenceBoundaryEnabled":"false","wordBoundaryEnabled":"false"},"outputFormat":"audio-24khz-48kbitrate-mono-mp3"}}}}"#

        try await wsTask.send(.string(configPayload))

        let rateString = Self.edgeRateString(for: speechRate)
        let escapedText = Self.escapeXML(text)
        let ssml =
            "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='zh-CN'>"
            + "<voice name='\(voice)'>"
            + "<prosody pitch='+0Hz' rate='\(rateString)' volume='+0%'>\(escapedText)</prosody>"
            + "</voice></speak>"

        let ssmlPayload =
            "X-RequestId:\(requestID)\r\n"
            + "Content-Type:application/ssml+xml\r\n"
            + "X-Timestamp:\(timestamp)Z\r\n"
            + "Path:ssml\r\n\r\n"
            + ssml

        try await wsTask.send(.string(ssmlPayload))

        var audioData = Data()
        while true {
            try Task.checkCancellation()
            let message = try await wsTask.receive()
            switch message {
            case let .string(textMessage):
                if textMessage.contains("Path:turn.end") {
                    guard !audioData.isEmpty else {
                        throw SpeechError.synthesisFailed("音频流为空")
                    }
                    return audioData
                }
            case let .data(binary):
                if let chunk = Self.extractAudioChunk(from: binary) {
                    audioData.append(chunk)
                }
            @unknown default:
                break
            }
        }
    }

    // MARK: - OpenAI 兼容 /audio/speech

    private func synthesizeWithOpenAI(
        text: String,
        baseURL: String,
        model: String,
        voice: String,
        apiKey: String,
        speechRate: Double
    ) async throws -> Data {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty,
              let url = Self.resolveSpeechEndpoint(from: baseURL) else {
            throw SpeechError.invalidConfiguration
        }

        let payload = OpenAISpeechRequest(
            model: model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "tts-1" : model,
            input: text,
            voice: voice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "nova" : voice,
            response_format: "mp3",
            speed: speechRate
        )
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw SpeechError.synthesisFailed("HTTP \(code)")
        }
        guard !data.isEmpty else {
            throw SpeechError.synthesisFailed("空音频")
        }
        return data
    }

    // MARK: - 工具方法（便于单元测试）

    public static func resolveSpeechEndpoint(from rawBaseURL: String) -> URL? {
        let trimmed = rawBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let clean = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
        let finalString = clean.lowercased().hasSuffix("/audio/speech") ? clean : clean + "/audio/speech"
        guard let url = URL(string: finalString),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              url.host != nil else {
            return nil
        }
        return url
    }

    public static func generateSecMSGEC(now: Date) -> String {
        let winEpochOffset: Int64 = 11_644_473_600
        let seconds = Int64(now.timeIntervalSince1970) + winEpochOffset
        let rounded = seconds - (seconds % 300)
        let ticks = rounded * 10_000_000
        let raw = "\(ticks)\(edgeTrustedClientToken)"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02X", $0) }.joined()
    }

    public static func edgeRateString(for speechRate: Double) -> String {
        let clamped = min(max(speechRate, 0.75), 1.35)
        let percent = Int(((clamped - 1.0) * 100.0).rounded())
        return percent >= 0 ? "+\(percent)%" : "\(percent)%"
    }

    public static func escapeXML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    public static func extractAudioChunk(from binary: Data) -> Data? {
        guard binary.count > 2 else { return nil }
        let headerLen = Int(binary[binary.startIndex]) << 8 | Int(binary[binary.index(after: binary.startIndex)])
        let payloadStart = 2 + headerLen
        guard payloadStart < binary.count else { return nil }
        let headerRange = binary.startIndex.advanced(by: 2)..<binary.startIndex.advanced(by: payloadStart)
        let headerText = String(data: binary[headerRange], encoding: .utf8) ?? ""
        guard headerText.contains("Path:audio") else { return nil }
        return binary.subdata(in: binary.startIndex.advanced(by: payloadStart)..<binary.endIndex)
    }

    private static func edgeTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE MMM dd yyyy HH:mm:ss 'GMT+0000 (Coordinated Universal Time)'"
        return formatter.string(from: date)
    }
}

private struct OpenAISpeechRequest: Encodable {
    let model: String
    let input: String
    let voice: String
    let response_format: String
    let speed: Double
}
