import Foundation

/// 对话意图路由与时段感知问候（Chat-First 策略）：
/// 1. 纯问候 / 呼唤 -> 本地零延迟自然应答（结合当前时段）
/// 2. 明确具体问题 / 专业方案 / 查知乎 / 创作改稿 / 文件协作 -> 进入快速规划，按需检索知乎语料
/// 3. 其余所有日常对话、寒暄、闲聊、情绪交流 -> 默认走单次快速直聊（绝不触发知乎搜索）
enum ConversationRouter {
    enum TimePeriod: String, Equatable, Sendable {
        case earlyMorning // 05:00 - 08:59
        case morning      // 09:00 - 11:29
        case noon         // 11:30 - 13:29
        case afternoon    // 13:30 - 17:59
        case evening      // 18:00 - 21:29
        case lateNight    // 21:30 - 04:59

        static func current(at date: Date = Date(), calendar: Calendar = .current) -> TimePeriod {
            let hour = calendar.component(.hour, from: date)
            let minute = calendar.component(.minute, from: date)
            let totalMinutes = hour * 60 + minute
            switch totalMinutes {
            case (5 * 60)..<(9 * 60):
                return .earlyMorning
            case (9 * 60)..<(11 * 60 + 30):
                return .morning
            case (11 * 60 + 30)..<(13 * 60 + 30):
                return .noon
            case (13 * 60 + 30)..<(18 * 60):
                return .afternoon
            case (18 * 60)..<(21 * 60 + 30):
                return .evening
            default:
                return .lateNight
            }
        }

        var label: String {
            switch self {
            case .earlyMorning: "清晨"
            case .morning: "上午"
            case .noon: "中午"
            case .afternoon: "下午"
            case .evening: "晚上"
            case .lateNight: "深夜"
            }
        }

        var welcomeTitle: String {
            switch self {
            case .earlyMorning: "早呀，今天想从哪儿开始？"
            case .morning: "上午好，想聊点什么？"
            case .noon: "中午好，歇会儿还是聊两句？"
            case .afternoon: "下午好，想一起琢磨点什么？"
            case .evening: "晚上好，今天过得怎么样？"
            case .lateNight: "这么晚还在，想聊点什么？"
            }
        }

        var greetingReplies: [String] {
            switch self {
            case .earlyMorning:
                return [
                    "早呀！起得真早。有什么想跟我聊的，或者今天要办的事，尽管吩咐。",
                    "早上好呀！刚醒还是已经开工了？想随便聊聊或者需要搭把手，随时说。"
                ]
            case .morning:
                return [
                    "上午好呀！今天状态怎么样？有什么想聊的，或者什么事需要我帮忙，尽管说。",
                    "你好呀，上午好！我在呢，想随便聊聊还是有什么问题要一起琢磨，直接说就行。"
                ]
            case .noon:
                return [
                    "中午好呀！吃过饭了吗？趁午休想聊两句，或者有什么事要处理，尽管吩咐。",
                    "你好呀，中午好！我在呢，有什么想聊的或者要帮忙查的，随时告诉我。"
                ]
            case .afternoon:
                return [
                    "下午好呀！忙到哪儿啦？有什么想跟我聊的，或者什么事需要帮忙，尽管吩咐。",
                    "你好呀，下午好！我在听着呢，想随便聊聊或者遇到啥卡壳的问题，随时说。"
                ]
            case .evening:
                return [
                    "晚上好呀！今天辛苦啦。想随便聊聊天，还是有什么事要一起收尾，尽管说。",
                    "你好呀，晚上好！我在呢，有什么想聊的或者想让我帮你想想的，直接说就行。"
                ]
            case .lateNight:
                return [
                    "这么晚还在呀，别太累着自己。想随便聊聊解解乏，还是有什么事要一起搞定？尽管说。",
                    "夜深啦，你好呀！我一直都在，想聊点什么或者需要帮什么忙，随时吩咐。"
                ]
            }
        }
    }

    enum Route: Equatable, Sendable {
        case instantGreeting(String)
        case casualChat
        case needsPlanning
    }

    private static let pureGreetingSet: Set<String> = [
        "你好", "您好", "早", "早安", "早呀", "早啊", "早上好", "上午好",
        "中午好", "午安", "下午好", "晚上好", "晚安好", "嗨", "哈喽", "哈啰",
        "嘿", "喂", "在吗", "在不在", "在么", "在嘛", "你好呀", "你好啊",
        "hello", "hi", "hey", "morning", "goodmorning", "goodafternoon", "goodevening",
        "看山", "刘看山", "小看山", "看山你好", "你好看山", "看山在吗", "看山在不在",
        "早安看山", "早上好看山", "下午好看山", "晚上好看山", "嗨看山", "哈喽看山"
    ]

    /// 明确要求查知乎 / 搜资料的指令词
    private static let explicitSearchSignals: [String] = [
        "知乎", "查一下", "查查", "帮我查", "搜一下", "搜搜", "搜索", "检索",
        "找一下资料", "查资料", "找资料", "看看大家怎么说", "高赞", "评论区", "避坑"
    ]

    /// 明确要求写稿、改稿或读写本地文件的指令词
    private static let workspaceOrWritingSignals: [String] = [
        "保存", "另存", "打开文件", "读取文件", ".md", ".txt",
        "写一篇", "帮我写", "起草", "改写", "润色", "写个大纲", "大纲",
        "周报", "日报", "稿件", "整理成文档", "总结成"
    ]

    /// 明确的技术 / 专业 / 深度排查领域词
    private static let technicalOrDomainSignals: [String] = [
        "swift", "swiftui", "xcode", "ios", "macos", "python", "javascript", "typescript",
        "react", "vue", "docker", "kubernetes", "git", "sql", "redis", "nginx", "cloudflare",
        "oauth", "api", "sdk", "bug", "报错", "崩溃", "闪退", "卡顿", "内存泄漏",
        "架构", "源码", "算法", "并发", "部署", "性能优化", "数据库", "大模型", "rag", "agent",
        "独立开发", "上架", "app store", "面试", "考研", "买房", "装修", "理财", "基金"
    ]

    /// 明确的具体问题 / 方案求教句式（需配合足够长度，避免日常短句误触发）
    private static let concreteQuestionSignals: [String] = [
        "怎么做", "怎么解决", "怎么排查", "怎么修", "怎么选", "怎么配置", "怎么优化",
        "如何实现", "如何解决", "如何选择", "如何评价", "怎么评价", "怎么看",
        "为什么会", "区别是什么", "有什么区别", "哪个更好", "优缺点",
        "教程", "攻略", "方案", "原理", "对比", "最佳实践", "经验"
    ]

    /// 已有活跃稿件时，触发改稿/继续写作的信号词
    private static let draftEditSignals: [String] = [
        "改一下", "修改", "重写", "精简", "扩写", "补充", "加上", "删掉", "换成", "调整", "继续写"
    ]

    static func route(
        _ input: String,
        hasActiveDraft: Bool,
        now: Date = Date(),
        variantIndex: Int = 0
    ) -> Route {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .casualChat }

        let normalized = normalize(trimmed)
        if isPureGreeting(normalized) {
            let period = TimePeriod.current(at: now)
            let options = period.greetingReplies
            let reply = options[abs(variantIndex) % options.count]
            return .instantGreeting(reply)
        }

        let lowercased = trimmed.lowercased()

        // 1. 明确要求查知乎 / 搜资料 -> 走规划与检索
        if explicitSearchSignals.contains(where: { lowercased.contains($0) }) {
            return .needsPlanning
        }

        // 2. 明确要求写稿 / 改稿 / 读写保存文件 -> 走规划
        if workspaceOrWritingSignals.contains(where: { lowercased.contains($0) }) {
            return .needsPlanning
        }

        // 3. 当前已有活跃稿件且用户在下达改稿指令 -> 走规划
        if hasActiveDraft, draftEditSignals.contains(where: { lowercased.contains($0) }) {
            return .needsPlanning
        }

        // 4. 明确涉及技术/专业问题或具体方案求教（且非极短寒暄） -> 走规划按需检索知乎
        if technicalOrDomainSignals.contains(where: { lowercased.contains($0) }) {
            return .needsPlanning
        }
        if trimmed.count >= 8, concreteQuestionSignals.contains(where: { lowercased.contains($0) }) {
            return .needsPlanning
        }

        // 5. 默认全部走快速自然直聊，绝不无故触发知乎搜索
        return .casualChat
    }

    static func isPureGreeting(_ normalized: String) -> Bool {
        guard !normalized.isEmpty else { return false }
        if pureGreetingSet.contains(normalized) {
            return true
        }
        // 剥离常见呼唤前缀或后缀后再判断，如 "看山，早啊" / "下午好呀看山"
        var stripped = normalized
        for token in ["刘看山", "小看山", "看山"] {
            stripped = stripped.replacingOccurrences(of: token, with: "")
        }
        for suffix in ["呀", "啊", "哦", "呢", "嘛", "哈", "啦"] where stripped.hasSuffix(suffix) && stripped.count > 1 {
            stripped = String(stripped.dropLast())
        }
        return pureGreetingSet.contains(stripped)
    }

    static func normalize(_ text: String) -> String {
        let ignored = CharacterSet.whitespacesAndNewlines
            .union(.punctuationCharacters)
            .union(.symbols)
        return String(String.UnicodeScalarView(text.unicodeScalars.filter { !ignored.contains($0) }))
            .lowercased()
    }
}
