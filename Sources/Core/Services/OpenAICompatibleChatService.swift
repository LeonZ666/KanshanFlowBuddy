import Foundation

/// 通用 OpenAI 兼容在线对话服务（支持 DeepSeek / 通义千问 / 豆包 / Kimi / OpenAI 及自定义端点）
public final class OpenAICompatibleChatService: Sendable {
    public struct Configuration: Equatable, Sendable {
        public let baseURL: String
        public let model: String
        public let apiKey: String

        public init(baseURL: String, model: String, apiKey: String) {
            self.baseURL = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            self.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
            self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        public var isReady: Bool {
            !baseURL.isEmpty && !model.isEmpty && !apiKey.isEmpty && endpointURL != nil
        }

        public var endpointURL: URL? {
            Self.resolveChatEndpoint(from: baseURL)
        }

        public static func resolveChatEndpoint(from rawBaseURL: String) -> URL? {
            let trimmed = rawBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let withoutTrailingSlash = trimmed.hasSuffix("/") ? String(trimmed.dropLast()) : trimmed
            let finalString: String
            if withoutTrailingSlash.lowercased().hasSuffix("/chat/completions") {
                finalString = withoutTrailingSlash
            } else {
                finalString = withoutTrailingSlash + "/chat/completions"
            }
            guard let url = URL(string: finalString),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "http",
                  url.host != nil else {
                return nil
            }
            return url
        }
    }

    public struct ChatMessage: Codable, Equatable, Sendable {
        public let role: String
        public let content: String

        public init(role: String, content: String) {
            self.role = role
            self.content = content
        }
    }

    public enum ServiceError: LocalizedError {
        case invalidConfiguration
        case authFailed
        case modelOrEndpointNotFound
        case rateLimited
        case httpStatus(Int, String)
        case emptyResponse

        public var errorDescription: String? {
            switch self {
            case .invalidConfiguration:
                return "在线模型配置不完整，请检查 Base URL、模型名和 API Key。"
            case .authFailed:
                return "在线模型 API Key 未通过验证，请检查设置。"
            case .modelOrEndpointNotFound:
                return "找不到对应的模型或接口地址，请检查 Base URL 和模型名称。"
            case .rateLimited:
                return "在线模型请求频率或额度受限，请稍后再试。"
            case let .httpStatus(code, detail):
                return detail.isEmpty ? "在线模型响应异常（HTTP \(code)）。" : "在线模型响应异常（HTTP \(code)）：\(detail.prefix(80))"
            case .emptyResponse:
                return "在线模型没有返回有效内容，请重试。"
            }
        }
    }

    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 60
            self.session = URLSession(configuration: config)
        }
    }

    /// 非流式完整对话请求（适合规划、结构化输出或连通性测试）
    public func complete(
        system: String,
        messages: [ChatMessage],
        config: Configuration,
        temperature: Double = 0.7
    ) async throws -> String {
        let request = try buildRequest(
            system: system,
            messages: messages,
            config: config,
            stream: false,
            temperature: temperature
        )
        let (data, response) = try await session.data(for: request)
        try validateHTTPResponse(response, data: data)
        let decoded = try JSONDecoder().decode(CompletionResponse.self, from: data)
        guard let content = decoded.choices?.first?.message?.content?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !content.isEmpty else {
            throw ServiceError.emptyResponse
        }
        return content
    }

    /// SSE 流式对话请求：首字实时回调，极大降低等待感
    public func streamChat(
        system: String,
        messages: [ChatMessage],
        config: Configuration,
        temperature: Double = 0.75,
        onDelta: @escaping @Sendable (String) async -> Void
    ) async throws -> String {
        let request = try buildRequest(
            system: system,
            messages: messages,
            config: config,
            stream: true,
            temperature: temperature
        )
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ServiceError.emptyResponse
        }
        guard (200...299).contains(http.statusCode) else {
            var errorBody = ""
            for try await line in bytes.lines {
                errorBody += line
                if errorBody.count > 200 { break }
            }
            throw mapHTTPError(statusCode: http.statusCode, body: errorBody)
        }

        var accumulated = ""
        for try await rawLine in bytes.lines {
            try Task.checkCancellation()
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if line == "data: [DONE]" || line == "data:[DONE]" {
                break
            }
            if let delta = Self.parseStreamDelta(fromSSELine: line), !delta.isEmpty {
                accumulated += delta
                await onDelta(accumulated)
            }
        }

        let trimmed = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ServiceError.emptyResponse
        }
        return trimmed
    }

    /// 供单元测试及流式解析复用的 SSE 行解析器
    public static func parseStreamDelta(fromSSELine line: String) -> String? {
        let prefix = line.hasPrefix("data:") ? String(line.dropFirst(5)) : line
        let payload = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !payload.isEmpty, payload != "[DONE]",
              let data = payload.data(using: .utf8),
              let chunk = try? JSONDecoder().decode(StreamChunkResponse.self, from: data) else {
            return nil
        }
        return chunk.choices?.first?.delta?.content
    }

    private func buildRequest(
        system: String,
        messages: [ChatMessage],
        config: Configuration,
        stream: Bool,
        temperature: Double
    ) throws -> URLRequest {
        guard config.isReady, let url = config.endpointURL else {
            throw ServiceError.invalidConfiguration
        }
        var allMessages: [ChatMessage] = []
        if !system.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            allMessages.append(ChatMessage(role: "system", content: system))
        }
        allMessages.append(contentsOf: messages)

        let body = CompletionRequest(
            model: config.model,
            messages: allMessages,
            stream: stream,
            temperature: temperature
        )
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    private func validateHTTPResponse(_ response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw ServiceError.emptyResponse
        }
        guard (200...299).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw mapHTTPError(statusCode: http.statusCode, body: body)
        }
    }

    private func mapHTTPError(statusCode: Int, body: String) -> ServiceError {
        switch statusCode {
        case 401, 403:
            return .authFailed
        case 404:
            return .modelOrEndpointNotFound
        case 429:
            return .rateLimited
        default:
            return .httpStatus(statusCode, body)
        }
    }
}

private struct CompletionRequest: Encodable {
    let model: String
    let messages: [OpenAICompatibleChatService.ChatMessage]
    let stream: Bool
    let temperature: Double
}

private struct CompletionResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable {
            let content: String?
        }
        let message: Message?
    }
    let choices: [Choice]?
}

private struct StreamChunkResponse: Decodable {
    struct Choice: Decodable {
        struct Delta: Decodable {
            let content: String?
        }
        let delta: Delta?
    }
    let choices: [Choice]?
}
