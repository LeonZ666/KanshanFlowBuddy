import Foundation

/// 知乎直答推理客户端（严格遵循 http-api.md：仅使用 model / messages / stream 三个官方保证字段）
public final class ZhihuZhidaService: @unchecked Sendable {
    private static let endpoint = "https://developer.zhihu.com/v1/chat/completions"

    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            // 收紧长尾等待：zhida-fast 正常 2~4s 返回，超过 14s 宁可诚实降级到离线示例，
            // 也不让用户在圆桌加载态干等（深度思考模型走同一上限，必要时由调用方重试）
            config.timeoutIntervalForRequest = 14.0
            config.timeoutIntervalForResource = 18.0
            config.waitsForConnectivity = false
            self.session = URLSession(configuration: config)
        }
    }

    func assistantCompletion(system: String, context: String, model: String, secret: String) async throws -> String {
        try await assistantCompletion(system: system, context: context, model: model, credential: .directSecret(secret))
    }

    func assistantCompletion(
        system: String,
        context: String,
        model: String,
        credential: ZhihuAuthCredential
    ) async throws -> String {
        try await requestCompletion(
            messages: [.init(role: "system", content: system), .init(role: "user", content: context)],
            model: model,
            credential: credential
        )
    }

    // MARK: - 主圆桌生成

    public func generateCard(
        problemContext: String,
        searchHits: [ZhihuSearchHit],
        model: String,
        accessSecret: String,
        isLateNight: Bool,
        previousAngleToAvoid: String?,
        escalationNote: String? = nil
    ) async throws -> BreakthroughCard {
        let messages = buildRoundtableMessages(
            problemContext: problemContext,
            searchHits: searchHits,
            isLateNight: isLateNight,
            previousAngleToAvoid: previousAngleToAvoid,
            escalationNote: escalationNote
        )

        let rawContent = try await requestCompletion(
            messages: messages,
            model: model,
            accessSecret: accessSecret
        )

        return Self.parseCard(
            from: rawContent,
            fallbackQuery: problemContext,
            hits: searchHits,
            isLateNight: isLateNight
        )
    }

    // MARK: - 角色定向追问（抬一杠）

    /// 用户在卡片内点选「一线实操派」或「评论区泼冷水派」定向追问 / 反驳，带新约束条件做针对性回复
    public func askFollowUp(
        role: RoundtableRole,
        userQuestion: String,
        card: BreakthroughCard,
        searchHits: [ZhihuSearchHit],
        model: String,
        accessSecret: String
    ) async throws -> RoundtableFollowUp {
        let trimmedQuestion = userQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuestion.isEmpty else { throw ZhihuAPIError.emptyAnswer }

        let messages = buildFollowUpMessages(
            role: role,
            userQuestion: trimmedQuestion,
            card: card,
            searchHits: searchHits
        )

        let rawContent = try await requestCompletion(
            messages: messages,
            model: model,
            accessSecret: accessSecret
        )

        return Self.parseFollowUp(
            from: rawContent,
            role: role,
            userQuestion: trimmedQuestion,
            card: card,
            hits: searchHits
        )
    }

    // MARK: - 统一请求通道

    private func requestCompletion(
        messages: [ZhidaMessage],
        model: String,
        accessSecret: String
    ) async throws -> String {
        try await requestCompletion(messages: messages, model: model, credential: .directSecret(accessSecret))
    }

    private func requestCompletion(
        messages: [ZhidaMessage],
        model: String,
        credential: ZhihuAuthCredential
    ) async throws -> String {
        let payload = ZhidaRequestBody(model: model, messages: messages, stream: false)
        var request: URLRequest
        switch credential {
        case let .directSecret(accessSecret):
            let trimmedSecret = accessSecret.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedSecret.isEmpty else { throw ZhihuAPIError.missingSecret }
            guard let url = URL(string: Self.endpoint) else { throw ZhihuAPIError.invalidURL }
            request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("Bearer \(trimmedSecret)", forHTTPHeaderField: "Authorization")
            request.setValue(String(Int(Date().timeIntervalSince1970)), forHTTPHeaderField: "X-Request-Timestamp")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        case let .oauthProxy(backend, token):
            let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedToken.isEmpty else { throw ZhihuAPIError.missingSecret }
            request = URLRequest(url: backend.appendingPathComponent("api/desktop/zhida"))
            request.httpMethod = "POST"
            request.setValue("Bearer \(trimmedToken)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        request.httpBody = try JSONEncoder().encode(payload)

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

        let decoded = try JSONDecoder().decode(ZhidaResponseBody.self, from: data)
        if let errorObj = decoded.error {
            if errorObj.code?.contains("rate") == true || errorObj.code?.contains("limit") == true {
                throw ZhihuAPIError.rateLimited(errorObj.message ?? "限流")
            }
            throw ZhihuAPIError.invalidResponse(errorObj.message ?? "直答错误")
        }

        guard let rawContent = decoded.choices?.first?.message?.content,
              !rawContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ZhihuAPIError.emptyAnswer
        }
        return rawContent
    }

    // MARK: - 鲁棒解析

    /// 鲁棒 JSON 解析器：支持剥离 Markdown ```json 围栏、提取首个完整对象、缺失字段补全、
    /// 旧版 `pitfall_insight` 单段结构兼容与非 JSON 降级组装
    public static func parseCard(
        from rawContent: String,
        fallbackQuery: String,
        hits: [ZhihuSearchHit],
        isLateNight: Bool
    ) -> BreakthroughCard {
        let stripped = stripCodeFences(rawContent)
        if let jsonString = extractFirstJSONObject(in: stripped),
           let data = jsonString.data(using: .utf8),
           let raw = try? JSONDecoder().decode(PartialCardDTO.self, from: data) {
            let bestHit = hits.first
            let legacyInsight = raw.pitfallInsight?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            let summary = nonEmpty(raw.problemSummary, fallback: String(fallbackQuery.prefix(20)))
            let practical = nonEmpty(
                raw.practicalView,
                fallback: legacyInsight.isEmpty
                    ? (bestHit?.contentText ?? "先按知乎高赞路径跑通最小链路，再扩大改动范围。")
                    : legacyInsight
            )
            var skeptic = nonEmpty(
                raw.skepticView,
                fallback: fallbackSkepticView(hits: hits)
            )
            // 运行时去重兜底：模型偶发把泼冷水派写成实操派的复读。
            // 两席位一旦雷同，圆桌就失去张力，此时强制回退到精选评论原声。
            if isTooSimilar(practical, skeptic) {
                skeptic = fallbackSkepticView(hits: hits)
            }
            let title = nonEmpty(raw.sourceTitle, fallback: bestHit?.title ?? "知乎社区相关讨论")
            let url = sanitizeSourceURL(raw.sourceURL, fallbackHit: bestHit, query: fallbackQuery)
            let action = nonEmpty(raw.microAction, fallback: "打开当前报错位置，写一个 5 分钟可验证的最小复现输入。")
            let quip = nonEmpty(raw.kanshanRemark, fallback: defaultQuip(isLateNight: isLateNight))

            return BreakthroughCard(
                problemSummary: String(summary.prefix(28)),
                practicalView: String(practical.prefix(80)),
                skepticView: String(skeptic.prefix(80)),
                sourceTitle: title,
                sourceURL: url,
                microAction: String(action.prefix(60)),
                kanshanRemark: String(quip.prefix(40))
            )
        }

        // 若模型未按 JSON 输出，则智能切分段落保证三席位 UI 仍然优雅呈现
        let bestHit = hits.first
        let compact = stripped
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let segments = splitIntoSentences(compact)

        let practicalFallback = segments.first ?? "知乎社区建议先验证最小假设，再扩大改动范围。"
        let skepticFallback = segments.count > 1
            ? segments.dropFirst().joined(separator: "")
            : fallbackSkepticView(hits: hits)

        return BreakthroughCard(
            problemSummary: String(fallbackQuery.prefix(20)),
            practicalView: String(practicalFallback.prefix(80)),
            skepticView: String(skepticFallback.prefix(80)),
            sourceTitle: bestHit?.title ?? "知乎直答实时归纳",
            sourceURL: sanitizeSourceURL(nil, fallbackHit: bestHit, query: fallbackQuery),
            microAction: "把刚才看到的关键线索拆成 1 个可在 5 分钟内验证的小测试。",
            kanshanRemark: defaultQuip(isLateNight: isLateNight)
        )
    }

    /// 追问回复解析：优先取 JSON 的 reply 字段，否则按纯文本收敛为 2~3 句干货
    public static func parseFollowUp(
        from rawContent: String,
        role: RoundtableRole,
        userQuestion: String,
        card: BreakthroughCard,
        hits: [ZhihuSearchHit]
    ) -> RoundtableFollowUp {
        let stripped = stripCodeFences(rawContent)
        var replyText = stripped

        if let jsonString = extractFirstJSONObject(in: stripped),
           let data = jsonString.data(using: .utf8),
           let dto = try? JSONDecoder().decode(FollowUpDTO.self, from: data),
           let candidate = dto.reply?.trimmingCharacters(in: .whitespacesAndNewlines),
           !candidate.isEmpty {
            replyText = candidate
        }

        let compact = replyText
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let sentences = splitIntoSentences(compact)
        let trimmedReply = sentences.isEmpty
            ? compact
            : sentences.prefix(3).joined(separator: "")

        let finalReply = trimmedReply.isEmpty
            ? "这一轮没拿到有效回应，建议把问题再具体到某一行报错或某一个约束条件。"
            : String(trimmedReply.prefix(160))

        let bestHit = hits.first
        return RoundtableFollowUp(
            role: role,
            userQuestion: userQuestion,
            reply: finalReply,
            citationTitle: bestHit?.title ?? card.sourceTitle,
            citationURL: bestHit?.url ?? card.sourceURL
        )
    }

    // MARK: - Prompt 构造

    private func buildRoundtableMessages(
        problemContext: String,
        searchHits: [ZhihuSearchHit],
        isLateNight: Bool,
        previousAngleToAvoid: String?,
        escalationNote: String?
    ) -> [ZhidaMessage] {
        let systemPrompt = """
        你是「看山·破局搭子」里的圆桌主持人刘看山，寄居在开发者/创作者的 macOS 桌面上。
        你的职责不是陪聊，也不是灌鸡汤，而是把知乎真实社区资料组织成一场 15 秒微型圆桌，帮用户在 5 分钟内打破卡壳。

        圆桌必须有三个立场分明的席位，严禁三席位说同一件事，严禁空洞鸡汤与无条件附和：
        1. 一线实操派（practical_view）：只采信检索资料里高赞回答中真正跑通过的做法，给出最快能验证的具体路径、参数或顺序。
        2. 评论区泼冷水派（skeptic_view）：必须优先取材于「精选评论」里的质疑、吐槽与避坑经验，指出上面那条路在什么条件下会翻车、有什么隐藏成本或被忽略的前提。它要和实操派形成真实张力，而不是补充说明。
        3. 刘看山拍板（micro_action）：收束两方争议，给出此刻立刻能动手验证的唯一第一步。

        必须严格只输出合法 JSON 对象，禁止任何额外解释、前缀或 Markdown 代码块。
        JSON 字段要求：
        {
          "problem_summary": "一句话归纳当前卡点，不超过20字",
          "practical_view": "【一线实操派】最快跑通的具体方案，不超过55字",
          "skeptic_view": "【评论区泼冷水派】精选评论里的反共识暗坑或劝退点，不超过55字",
          "source_title": "原样引用检索资料中最主要的那条标题",
          "source_url": "原样引用检索资料中对应的完整 https 链接",
          "micro_action": "【刘看山拍板·5分钟最小破局动作】此刻立刻可验证的第一步，不超过45字",
          "kanshan_remark": "【看山补刀】知性冷幽默一句短评，不超过30字"
        }
        """

        let lateNightRule = isLateNight
            ? "当前为大湾区深夜赶工时段（22:30 后），请在 kanshan_remark 中自然融入深圳/大湾区深夜糖水或早点休息的暖心冷幽默。"
            : ""
        let angleRule = previousAngleToAvoid.map {
            "注意：用户点击了「换个视角」，请避开上一轮实操派思路（\($0)），整桌换一个截然不同的维度重开。"
        } ?? ""
        let escalationRule = escalationNote.map {
            """
            重要：这是第二轮深度排查。用户已经按上一轮的最小动作试过，但仍然没解决。
            上一轮失败情况：\($0)
            因此本轮严禁重复上一轮思路，必须升级排查深度：实操派要给出更底层或更换路径的做法，泼冷水派要直接点出上一轮为什么会失败的根因假设。
            """
        } ?? ""

        let userPrompt = """
        用户当前卡壳上下文（已脱敏）：
        \(problemContext)

        知乎站内检索资料（高赞回答 + 精选评论）：
        \(Self.renderHitsBlock(searchHits))

        \(lateNightRule)
        \(angleRule)
        \(escalationRule)
        请直接输出严格 JSON。
        """

        return [
            ZhidaMessage(role: "system", content: systemPrompt),
            ZhidaMessage(role: "user", content: userPrompt)
        ]
    }

    private func buildFollowUpMessages(
        role: RoundtableRole,
        userQuestion: String,
        card: BreakthroughCard,
        searchHits: [ZhihuSearchHit]
    ) -> [ZhidaMessage] {
        let systemPrompt = """
        \(role.promptPersona)
        你正在「看山·破局搭子」的知乎微型圆桌上被用户直接追问或反驳，必须以这个席位的立场作答，不要跳出角色，也不要替其他席位说话。

        回答要求：
        - 只输出 2~3 句中文干货，总长不超过 120 字，不要分点，不要前缀，不要 Markdown。
        - 必须正面回应用户带来的新约束或反驳，而不是重复你原来的观点。
        - 允许直接说「这个条件下我原来的做法不成立」，禁止无条件附和，禁止空话与鼓励式废话。
        - 结论要能在几分钟内被验证或被否证。
        """

        let userPrompt = """
        圆桌当前卡点：\(card.problemSummary)
        你（\(role.displayName)）原本的观点：\(card.view(for: role))
        对方席位观点：\(card.view(for: role == .practical ? .skeptic : .practical))
        刘看山上一轮拍板动作：\(card.microAction)

        知乎原始资料（可引用其中事实）：
        \(Self.renderHitsBlock(searchHits))

        用户对你的追问 / 反驳：
        \(userQuestion)

        请以 \(role.displayName) 的身份直接作答。
        """

        return [
            ZhidaMessage(role: "system", content: systemPrompt),
            ZhidaMessage(role: "user", content: userPrompt)
        ]
    }

    private static func renderHitsBlock(_ searchHits: [ZhihuSearchHit]) -> String {
        guard !searchHits.isEmpty else {
            return "（暂无检索命中，请基于知乎社区共识谨慎作答，不要编造链接）"
        }
        return searchHits.prefix(5).enumerated().map { idx, hit in
            let comments = hit.topComments.isEmpty ? "无" : hit.topComments.joined(separator: " | ")
            return """
            [\(idx + 1)] 标题：\(hit.title)（赞同：\(hit.voteUpCount)，作者：\(hit.authorName)）
            链接：\(hit.url)
            高赞摘要：\(hit.contentText)
            精选评论：\(comments)
            """
        }.joined(separator: "\n---\n")
    }

    // MARK: - 工具方法

    private static func stripCodeFences(_ text: String) -> String {
        text
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```JSON", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractFirstJSONObject(in text: String) -> String? {
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}"),
              start <= end else {
            return nil
        }
        return String(text[start...end])
    }

    private static func nonEmpty(_ value: String?, fallback: String) -> String {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? fallback : trimmed
    }

    /// 按中英文句末标点切句，保留标点便于直接拼接展示
    private static func splitIntoSentences(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var sentences: [String] = []
        var current = ""
        let terminators: Set<Character> = ["。", "！", "？", "；", ".", "!", "?", ";"]

        for char in text {
            current.append(char)
            if terminators.contains(char) {
                let trimmed = current.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty { sentences.append(trimmed) }
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { sentences.append(tail) }
        return sentences
    }

    /// 判定两席位是否高度雷同（完全相同，或去标点空白后一致，或一方为另一方子串且占比过半）
    static func isTooSimilar(_ lhs: String, _ rhs: String) -> Bool {
        let a = normalizeForComparison(lhs)
        let b = normalizeForComparison(rhs)
        guard !a.isEmpty, !b.isEmpty else { return true }

        if a == b { return true }

        // 短句包含关系：说明只是同一句的截断复读。
        // 中文 6 字已承载足够语义，故不沿用 ASCII 习惯的 8 字门槛；
        // 仍保留 50% 占比要求，避免「好的」这类通用短词误命中。
        if a.count >= 6, b.count >= 6 {
            let shorter = a.count <= b.count ? a : b
            let longer = a.count <= b.count ? b : a
            if longer.contains(shorter), Double(shorter.count) / Double(longer.count) >= 0.5 {
                return true
            }
        }

        // 字符级 Jaccard 相似度过高，视为复读
        let setA = Set(a)
        let setB = Set(b)
        let intersection = Double(setA.intersection(setB).count)
        let union = Double(setA.union(setB).count)
        guard union > 0 else { return true }
        return intersection / union >= 0.85
    }

    /// 比较前归一化：去掉标点、空白、席位前缀等噪声，仅保留实质字符
    private static func normalizeForComparison(_ text: String) -> String {
        text
            .replacingOccurrences(of: "【一线实操派】", with: "")
            .replacingOccurrences(of: "【评论区泼冷水派】", with: "")
            .replacingOccurrences(of: "评论区提醒：", with: "")
            .components(separatedBy: CharacterSet.alphanumerics
                .union(CharacterSet(charactersIn: "\u{4E00}"..."\u{9FFF}"))
                .inverted)
            .joined()
            .lowercased()
    }

    /// 泼冷水席位兜底：优先复用精选评论原声，避免该席位空白
    private static func fallbackSkepticView(hits: [ZhihuSearchHit]) -> String {
        if let comment = hits.compactMap({ $0.topComments.first }).first(where: { !$0.isEmpty }) {
            return "评论区提醒：\(comment)"
        }
        return "评论区提醒：先确认这条路的前置条件是否成立，别把样例环境当成生产环境。"
    }

    private static func sanitizeSourceURL(_ rawURL: String?, fallbackHit: ZhihuSearchHit?, query: String) -> String {
        if let hitURL = fallbackHit?.url, !hitURL.isEmpty {
            return hitURL
        }
        if let rawURL, rawURL.hasPrefix("https://") {
            return rawURL
        }
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return "https://www.zhihu.com/search?type=content&q=\(encoded)"
    }

    private static func defaultQuip(isLateNight: Bool) -> String {
        isLateNight ? "深圳的夜还长，搞定这 5 分钟就去喝碗糖水吧。" : "先把这 5 分钟跑通，比空想两小时管用。"
    }
}

private struct ZhidaRequestBody: Encodable {
    let model: String
    let messages: [ZhidaMessage]
    let stream: Bool
}

private struct ZhidaMessage: Codable {
    let role: String
    let content: String
}

private struct ZhidaResponseBody: Decodable {
    let choices: [ZhidaChoice]?
    let error: ZhidaErrorDTO?
}

private struct ZhidaChoice: Decodable {
    let message: ZhidaAssistantMessage?
}

private struct ZhidaAssistantMessage: Decodable {
    let content: String?
}

private struct ZhidaErrorDTO: Decodable {
    let message: String?
    let code: String?
}

private struct PartialCardDTO: Decodable {
    let problemSummary: String?
    let practicalView: String?
    let skepticView: String?
    let sourceTitle: String?
    let sourceURL: String?
    let microAction: String?
    let kanshanRemark: String?
    /// 兼容旧版单段结构，模型偶发回落到 v1 字段时不至于空屏
    let pitfallInsight: String?

    enum CodingKeys: String, CodingKey {
        case problemSummary = "problem_summary"
        case practicalView = "practical_view"
        case skepticView = "skeptic_view"
        case sourceTitle = "source_title"
        case sourceURL = "source_url"
        case microAction = "micro_action"
        case kanshanRemark = "kanshan_remark"
        case pitfallInsight = "pitfall_insight"
    }
}

private struct FollowUpDTO: Decodable {
    let reply: String?
}
