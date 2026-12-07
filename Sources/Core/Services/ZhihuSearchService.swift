import Foundation

/// 知乎开放平台鉴权凭证：支持本地直连 Access Secret 或已登录知乎 OAuth 的服务端代理
public enum ZhihuAuthCredential: Equatable, Sendable {
    case directSecret(String)
    case oauthProxy(backend: URL, sessionToken: String)
}

public struct ZhihuSearchHit: Codable, Equatable, Sendable {
    public let title: String
    public let contentType: String
    public let contentText: String
    public let url: String
    public let voteUpCount: Int
    public let authorName: String
    public let topComments: [String]
}

public struct ZhihuQuotaItem: Codable, Equatable, Sendable, Identifiable {
    public var id: String { apiID }
    public let apiID: String
    public let apiName: String
    public let totalQuota: Int64
    public let totalUsed: Int64
    public let remainingQuota: Int64

    enum CodingKeys: String, CodingKey {
        case apiID = "APIID"
        case apiName = "APIName"
        case totalQuota = "TotalQuota"
        case totalUsed = "TotalUsed"
        case remainingQuota = "RemainingQuota"
    }
}

public enum ZhihuAPIError: Error, Equatable, Sendable {
    case missingSecret
    case invalidURL
    case authFailed(String)
    case rateLimited(String)
    case httpStatus(Int, String)
    case invalidResponse(String)
    case emptyAnswer

    public var userFacingReason: String {
        switch self {
        case .missingSecret:
            return "未配置知乎密钥，当前展示离线示例"
        case .invalidURL:
            return "请求地址构造异常，已切换离线示例"
        case .authFailed:
            return "知乎密钥无效或已过期 (20001)，已切换离线示例"
        case .rateLimited:
            return "知乎接口今日额度或频控受限 (30001)，已切换离线示例"
        case .httpStatus(let code, _):
            return "知乎服务响应异常 (\(code))，已切换离线示例"
        case .invalidResponse:
            return "知乎数据解析失败，已切换离线示例"
        case .emptyAnswer:
            return "知乎直答未返回有效内容，已切换离线示例"
        }
    }

    public var needsConfiguration: Bool {
        switch self {
        case .missingSecret, .authFailed:
            return true
        default:
            return false
        }
    }
}

/// 知乎搜索与额度查询客户端（严格遵循 http-api.md：Bearer Access Secret + 秒级 X-Request-Timestamp）
public final class ZhihuSearchService: @unchecked Sendable {
    private static let searchEndpoint = "https://developer.zhihu.com/api/v1/content/zhihu_search"
    private static let quotaEndpoint = "https://developer.zhihu.com/api/v1/quota"

    private final class CachedSearchEntry {
        let hits: [ZhihuSearchHit]
        let createdAt: Date
        init(hits: [ZhihuSearchHit], createdAt: Date = Date()) {
            self.hits = hits
            self.createdAt = createdAt
        }
    }

    private let session: URLSession
    private let cache = NSCache<NSString, CachedSearchEntry>()
    private let cacheTTL: TimeInterval = 30 * 60

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            // 检索是圆桌链路的第一跳，必须快速失败，给后续直答留足预算（目标端到端 3~5s）
            config.timeoutIntervalForRequest = 6.0
            config.timeoutIntervalForResource = 8.0
            config.waitsForConnectivity = false
            self.session = URLSession(configuration: config)
        }
    }

    public func search(query: String, count: Int = 5, accessSecret: String) async throws -> (hits: [ZhihuSearchHit], fromCache: Bool) {
        try await search(query: query, count: count, credential: .directSecret(accessSecret))
    }

    public func search(query: String, count: Int = 5, credential: ZhihuAuthCredential) async throws -> (hits: [ZhihuSearchHit], fromCache: Bool) {
        let cleanedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedQuery.isEmpty else { return ([], false) }

        // 缓存键带上 Count，避免不同条数需求命中同一条缓存导致命中数虚高
        let cacheKey = "\(cleanedQuery)#\(min(max(count, 1), 10))" as NSString
        if let entry = cache.object(forKey: cacheKey),
           Date().timeIntervalSince(entry.createdAt) < cacheTTL {
            return (entry.hits, true)
        }

        let request: URLRequest
        switch credential {
        case let .directSecret(rawSecret):
            let trimmedSecret = rawSecret.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedSecret.isEmpty else { throw ZhihuAPIError.missingSecret }
            var components = URLComponents(string: Self.searchEndpoint)
            components?.queryItems = [
                URLQueryItem(name: "Query", value: cleanedQuery),
                URLQueryItem(name: "Count", value: String(min(max(count, 1), 10)))
            ]
            guard let url = components?.url else { throw ZhihuAPIError.invalidURL }
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue("Bearer \(trimmedSecret)", forHTTPHeaderField: "Authorization")
            req.setValue(String(Int(Date().timeIntervalSince1970)), forHTTPHeaderField: "X-Request-Timestamp")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request = req
        case let .oauthProxy(backend, token):
            let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedToken.isEmpty else { throw ZhihuAPIError.missingSecret }
            var components = URLComponents(
                url: backend.appendingPathComponent("api/desktop/search"),
                resolvingAgainstBaseURL: false
            )
            components?.queryItems = [
                URLQueryItem(name: "Query", value: cleanedQuery),
                URLQueryItem(name: "Count", value: String(min(max(count, 1), 10)))
            ]
            guard let url = components?.url else { throw ZhihuAPIError.invalidURL }
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue("Bearer \(trimmedToken)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            request = req
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ZhihuAPIError.invalidResponse("非 HTTP 响应")
        }
        guard (200...299).contains(http.statusCode) else {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw ZhihuAPIError.authFailed("HTTP \(http.statusCode)")
            }
            if http.statusCode == 429 {
                throw ZhihuAPIError.rateLimited("HTTP 429")
            }
            throw ZhihuAPIError.httpStatus(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }

        let decoded = try JSONDecoder().decode(SearchEnvelope.self, from: data)
        switch decoded.code {
        case 0:
            let hits = (decoded.data?.items ?? []).map { item in
                let plainText = item.contentText
                    .replacingOccurrences(of: "<em>", with: "")
                    .replacingOccurrences(of: "</em>", with: "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return ZhihuSearchHit(
                    title: item.title,
                    contentType: item.contentType,
                    contentText: String(plainText.prefix(260)),
                    url: item.url,
                    voteUpCount: item.voteUpCount,
                    authorName: item.authorName,
                    // 精选评论是「评论区泼冷水派」席位的唯一素材来源，
                    // 取 3 条并过滤掉过短的无信息量短评，保证反共识观点有料可挖
                    topComments: (item.commentInfoList ?? [])
                        .map { $0.content.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { $0.count >= 6 }
                        .prefix(3)
                        .map { String($0.prefix(140)) }
                )
            }
            cache.setObject(CachedSearchEntry(hits: hits), forKey: cacheKey)
            return (hits, false)
        case 20001:
            throw ZhihuAPIError.authFailed(decoded.message)
        case 30001:
            throw ZhihuAPIError.rateLimited(decoded.message)
        default:
            throw ZhihuAPIError.invalidResponse("\(decoded.code): \(decoded.message)")
        }
    }

    /// 额度查询接口（官方承诺不消耗业务额度，兼作密钥有效性测试）
    public func fetchQuota(accessSecret: String) async throws -> [ZhihuQuotaItem] {
        let trimmedSecret = accessSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSecret.isEmpty else { throw ZhihuAPIError.missingSecret }

        var components = URLComponents(string: Self.quotaEndpoint)
        components?.queryItems = [
            URLQueryItem(name: "APIIDs", value: "zhihu_search,zhida_openai")
        ]
        guard let url = components?.url else { throw ZhihuAPIError.invalidURL }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(trimmedSecret)", forHTTPHeaderField: "Authorization")
        request.setValue(String(Int(Date().timeIntervalSince1970)), forHTTPHeaderField: "X-Request-Timestamp")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ZhihuAPIError.invalidResponse("非 HTTP 响应")
        }
        guard (200...299).contains(http.statusCode) else {
            if http.statusCode == 401 || http.statusCode == 403 {
                throw ZhihuAPIError.authFailed("HTTP \(http.statusCode)")
            }
            throw ZhihuAPIError.httpStatus(http.statusCode, "")
        }

        let decoded = try JSONDecoder().decode(QuotaEnvelope.self, from: data)
        switch decoded.code {
        case 0:
            return decoded.data ?? []
        case 20001:
            throw ZhihuAPIError.authFailed(decoded.message)
        case 30001:
            throw ZhihuAPIError.rateLimited(decoded.message)
        default:
            throw ZhihuAPIError.invalidResponse(decoded.message)
        }
    }
}

private struct SearchEnvelope: Decodable {
    let code: Int
    let message: String
    let data: SearchData?

    enum CodingKeys: String, CodingKey {
        case code = "Code"
        case message = "Message"
        case data = "Data"
    }
}

private struct SearchData: Decodable {
    let items: [SearchItemDTO]

    enum CodingKeys: String, CodingKey {
        case items = "Items"
    }
}

private struct SearchItemDTO: Decodable {
    let title: String
    let contentType: String
    let contentText: String
    let url: String
    let voteUpCount: Int
    let authorName: String
    let commentInfoList: [CommentDTO]?

    enum CodingKeys: String, CodingKey {
        case title = "Title"
        case contentType = "ContentType"
        case contentText = "ContentText"
        case url = "Url"
        case voteUpCount = "VoteUpCount"
        case authorName = "AuthorName"
        case commentInfoList = "CommentInfoList"
    }
}

private struct CommentDTO: Decodable {
    let content: String

    enum CodingKeys: String, CodingKey {
        case content = "Content"
    }
}

private struct QuotaEnvelope: Decodable {
    let code: Int
    let message: String
    let data: [ZhihuQuotaItem]?

    enum CodingKeys: String, CodingKey {
        case code = "Code"
        case message = "Message"
        case data = "Data"
    }
}
