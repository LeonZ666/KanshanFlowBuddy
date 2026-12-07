import Foundation

/// 微型圆桌三席位角色（一线实操派 / 评论区泼冷水派 / 刘看山拍板官）
public enum RoundtableRole: String, Codable, CaseIterable, Sendable, Identifiable {
    case practical
    case skeptic
    case kanshan

    public var id: String { rawValue }

    /// 席位标题（界面角标）
    public var displayName: String {
        switch self {
        case .practical: return "一线实操派"
        case .skeptic: return "评论区泼冷水派"
        case .kanshan: return "刘看山拍板"
        }
    }

    /// 席位 Emoji 标识
    public var emoji: String {
        switch self {
        case .practical: return "🛠️"
        case .skeptic: return "🧨"
        case .kanshan: return "🦊"
        }
    }

    /// SF Symbols 图标
    public var systemImageName: String {
        switch self {
        case .practical: return "hammer.fill"
        case .skeptic: return "flame.fill"
        case .kanshan: return "bolt.fill"
        }
    }

    /// 是否支持用户定向追问（拍板官不参与抬杠，只负责收束）
    public var supportsFollowUp: Bool {
        self != .kanshan
    }

    /// 追问时注入直答的角色人设约束
    public var promptPersona: String {
        switch self {
        case .practical:
            return "你是「一线实操派」，立场来自知乎高赞回答里真正把方案跑通的答主：只谈能落地的具体做法、参数、命令与顺序，不讲正确但空洞的原则。"
        case .skeptic:
            return "你是「评论区泼冷水派」，立场来自知乎精选评论与避坑帖里的反共识声音：专门指出对方方案在什么条件下会翻车、隐藏成本与被忽略的前提，绝不附和用户，也绝不说正能量废话。"
        case .kanshan:
            return "你是「刘看山拍板官」，负责收束圆桌争议，给出此刻唯一值得做的一步。"
        }
    }
}

/// 轻量角色追问结果（记录追问对象、用户问题、针对性回复与引用链接）
public struct RoundtableFollowUp: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let role: RoundtableRole
    public let userQuestion: String
    public let reply: String
    public let citationTitle: String?
    public let citationURL: String?
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        role: RoundtableRole,
        userQuestion: String,
        reply: String,
        citationTitle: String? = nil,
        citationURL: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.userQuestion = userQuestion
        self.reply = reply
        self.citationTitle = citationTitle
        self.citationURL = citationURL
        self.createdAt = createdAt
    }

    /// 引用链接是否可用于渲染溯源标签
    public var hasCitation: Bool {
        guard let citationURL, citationURL.hasPrefix("https://") else { return false }
        return !(citationTitle?.isEmpty ?? true)
    }
}

/// 15 秒知乎微型圆桌卡核心数据模型（三席位结构）
public struct BreakthroughCard: Codable, Equatable, Sendable {
    /// 一句话归纳卡点（≤20 字）
    public let problemSummary: String
    /// 🛠️ 一线实操派：基于知乎高赞回答提炼最快跑通方案（≤55 字）
    public let practicalView: String
    /// 🧨 评论区泼冷水派：精选评论里的反共识暗坑与劝退点（≤55 字）
    public let skepticView: String
    /// 主知乎原帖标题
    public let sourceTitle: String
    /// 主知乎原帖链接（优先真实带 UTM 链接）
    public let sourceURL: String
    /// 🦊 刘看山拍板 · 5 分钟最小破局动作（≤45 字）
    public let microAction: String
    /// 刘看山知性冷幽默补刀（≤30 字）
    public let kanshanRemark: String

    enum CodingKeys: String, CodingKey {
        case problemSummary = "problem_summary"
        case practicalView = "practical_view"
        case skepticView = "skeptic_view"
        case sourceTitle = "source_title"
        case sourceURL = "source_url"
        case microAction = "micro_action"
        case kanshanRemark = "kanshan_remark"
    }

    public init(
        problemSummary: String,
        practicalView: String,
        skepticView: String,
        sourceTitle: String,
        sourceURL: String,
        microAction: String,
        kanshanRemark: String
    ) {
        self.problemSummary = problemSummary
        self.practicalView = practicalView
        self.skepticView = skepticView
        self.sourceTitle = sourceTitle
        self.sourceURL = sourceURL
        self.microAction = microAction
        self.kanshanRemark = kanshanRemark
    }

    /// 按席位取出对应观点正文
    public func view(for role: RoundtableRole) -> String {
        switch role {
        case .practical: return practicalView
        case .skeptic: return skepticView
        case .kanshan: return microAction
        }
    }

    /// 导出圆桌 Markdown（含可选的定向追问记录），方便复制留存复盘
    public func toMarkdown(followUps: [RoundtableFollowUp] = []) -> String {
        var lines: [String] = [
            "### \(problemSummary)",
            "",
            "**🛠️ 一线实操派**：\(practicalView)",
            "",
            "**🧨 评论区泼冷水派**：\(skepticView)",
            "",
            "**🦊 刘看山拍板 · 5 分钟最小破局动作**：\(microAction)",
            "",
            "**知乎溯源**：[\(sourceTitle)](\(sourceURL))"
        ]

        let ordered = RoundtableRole.allCases.compactMap { role in
            followUps.first { $0.role == role }
        }
        if !ordered.isEmpty {
            lines.append("")
            lines.append("#### 定向追问")
            for item in ordered {
                lines.append("")
                lines.append("- **追问\(item.role.displayName)**：\(item.userQuestion)")
                lines.append("  - \(item.role.emoji) \(item.reply)")
                if item.hasCitation, let title = item.citationTitle, let url = item.citationURL {
                    lines.append("  - 引用：[\(title)](\(url))")
                }
            }
        }

        lines.append("")
        lines.append("> 看山补刀：\(kanshanRemark)")
        return lines.joined(separator: "\n")
    }
}

/// 卡片数据来源状态（严格区分实时接口、缓存与诚实降级，符合赛事评审规范）
public enum DataSourceStatus: Equatable, Sendable {
    case liveZhihu(model: String, hitCount: Int)
    case cachedZhihu(hitCount: Int)
    case offlinePreset(reason: String, needsConfig: Bool)

    public var badgeText: String {
        switch self {
        case .liveZhihu(let model, let hitCount):
            let modelTag = model.contains("thinking") ? "深度思考" : "直答"
            return hitCount > 0 ? "知乎实时检索(\(hitCount)篇) + \(modelTag)" : "知乎\(modelTag)实时生成"
        case .cachedZhihu(let hitCount):
            return "知乎缓存命中(\(hitCount)篇)"
        case .offlinePreset(let reason, _):
            return reason
        }
    }

    public var isDegraded: Bool {
        if case .offlinePreset = self { return true }
        return false
    }

    public var needsConfigAction: Bool {
        if case .offlinePreset(_, let needsConfig) = self { return needsConfig }
        return false
    }
}

/// 5 分钟冲刺结束后的验证回流结论
public enum SprintVerdict: String, Equatable, Sendable {
    /// ✅ 已破局：撒花庆祝 + 今日计数 +1
    case solved
    /// ❌ 还是卡住了：带入失败上下文触发第二轮深度排查
    case stillStuck
}

/// 空剪贴板 / 首次冷启动时的 3 个快捷体验胶囊
public struct PresetScenario: Identifiable, Sendable {
    public let id: String
    public let chipTitle: String
    public let queryText: String

    public static let defaults: [PresetScenario] = [
        PresetScenario(
            id: "swiftui-panel",
            chipTitle: "悬浮窗点击穿透",
            queryText: "macOS SwiftUI 无边框透明 NSPanel 悬浮窗点击穿透且输入框无法获焦怎么办？"
        ),
        PresetScenario(
            id: "indie-pricing",
            chipTitle: "出海买断 vs 订阅",
            queryText: "独立开发 AI 工具出海，早期应该选终身买断制还是按月订阅制？"
        ),
        PresetScenario(
            id: "gba-compliance",
            chipTitle: "湾区跨境合规",
            queryText: "粤港澳大湾区个人开发者做跨端 AI 桌面工具，数据隐私与收款合规要注意什么坑？"
        )
    ]
}

/// 本地预设 JSON 条目
public struct DemoPresetItem: Codable, Sendable, Identifiable {
    public let id: String
    public let category: String
    public let keywords: [String]
    public let card: BreakthroughCard
    /// 离线模式下的角色追问兜底话术（按角色 rawValue 索引）
    public let followUpReplies: [String: String]?

    enum CodingKeys: String, CodingKey {
        case id
        case category
        case keywords
        case card
        case followUpReplies = "follow_up_replies"
    }

    public init(
        id: String,
        category: String,
        keywords: [String],
        card: BreakthroughCard,
        followUpReplies: [String: String]? = nil
    ) {
        self.id = id
        self.category = category
        self.keywords = keywords
        self.card = card
        self.followUpReplies = followUpReplies
    }
}
