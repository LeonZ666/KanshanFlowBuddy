import Foundation

/// 加载本地 DemoFallbackPresets.json 并按语义关键词匹配最贴切的三席位圆桌示例
public final class DemoFallbackService: Sendable {
    public let presets: [DemoPresetItem]

    public init(bundle: Bundle = .main) {
        if let url = bundle.url(forResource: "DemoFallbackPresets", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode([DemoPresetItem].self, from: data),
           !decoded.isEmpty {
            self.presets = decoded
        } else {
            self.presets = Self.builtinFallback
        }
    }

    public init(presets: [DemoPresetItem]) {
        self.presets = presets.isEmpty ? Self.builtinFallback : presets
    }

    /// 关键词打分匹配；`rotateFromPracticalView` 用于「换个视角」时避开上一轮实操派观点
    public func matchCard(for query: String, rotateFromPracticalView: String? = nil) -> BreakthroughCard {
        matchPreset(for: query, rotateFromPracticalView: rotateFromPracticalView).card
    }

    /// 离线模式下的角色定向追问兜底：优先取预设话术，否则按角色立场生成诚实的降级回复
    public func matchFollowUp(
        role: RoundtableRole,
        userQuestion: String,
        card: BreakthroughCard
    ) -> RoundtableFollowUp {
        let trimmedQuestion = userQuestion.trimmingCharacters(in: .whitespacesAndNewlines)
        let preset = presets.first { $0.card == card }
        let scripted = preset?.followUpReplies?[role.rawValue]?.trimmingCharacters(in: .whitespacesAndNewlines)

        let reply: String
        if let scripted, !scripted.isEmpty {
            reply = scripted
        } else {
            reply = Self.genericFollowUpReply(role: role, card: card)
        }

        return RoundtableFollowUp(
            role: role,
            userQuestion: trimmedQuestion,
            reply: reply,
            citationTitle: card.sourceTitle,
            citationURL: card.sourceURL
        )
    }

    private func matchPreset(for query: String, rotateFromPracticalView: String?) -> DemoPresetItem {
        let lower = query.lowercased()
        let scored = presets.map { item -> (item: DemoPresetItem, score: Int) in
            let hits = item.keywords.reduce(into: 0) { partial, kw in
                if lower.contains(kw.lowercased()) {
                    partial += 1
                }
            }
            return (item, hits)
        }

        let sorted = scored.sorted { $0.score > $1.score }
        if let rotateFromPracticalView,
           sorted.first?.item.card.practicalView == rotateFromPracticalView,
           let alternative = sorted.first(where: { $0.item.card.practicalView != rotateFromPracticalView }) {
            return alternative.item
        }
        return sorted.first?.item ?? Self.builtinFallback[0]
    }

    private static func genericFollowUpReply(role: RoundtableRole, card: BreakthroughCard) -> String {
        switch role {
        case .practical:
            return "离线示例模式下我只能复用这条已验证路径：\(card.microAction) 把它跑一遍，拿到真实报错后再填密钥联网，实操细节才有针对性。"
        case .skeptic:
            return "先别急着扩大改动。你补充的这个条件，恰好是上面那条路最容易翻车的前提；联网后我会用精选评论里的具体反例回答，离线稿只能提醒到这一层。"
        case .kanshan:
            return "这一轮先照拍板动作验证，别加新变量。"
        }
    }

    private static let builtinFallback: [DemoPresetItem] = [
        DemoPresetItem(
            id: "fallback-1",
            category: "SwiftUI 悬浮窗排障",
            keywords: ["swiftui", "nspanel", "悬浮窗", "点击"],
            card: BreakthroughCard(
                problemSummary: "无边框悬浮窗无法获焦或点击异常",
                practicalView: "高赞答主实测：改用 NSPanel 子类并重写 canBecomeKey=true，输入框立刻能聚焦打字。",
                skepticView: "评论区泼冷水：别顺手开 isMovableByWindowBackground，它会吞掉按钮点击，拖拽得自己用位移阈值做。",
                sourceTitle: "macOS SwiftUI 无边框透明悬浮窗点击穿透与输入失焦踩坑复盘",
                sourceURL: "https://www.zhihu.com/search?type=content&q=macOS%20SwiftUI%20NSPanel%20canBecomeKey",
                microAction: "给面板类加 override var canBecomeKey: Bool { true }，重新运行点一次输入框。",
                kanshanRemark: "窗口都不肯当 Key，输入框当然跟你装哑巴。"
            ),
            followUpReplies: [
                RoundtableRole.practical.rawValue: "那就把拖拽从窗口背景改到自绘手柄上：mouseDown 记起点，mouseDragged 累计位移超过 4pt 才算拖拽，否则在 mouseUp 当成单击。这样点击和拖拽互不抢事件。",
                RoundtableRole.skeptic.rawValue: "注意 nonactivatingPanel 和 canBecomeKey 是两件事：面板能当 Key 也不等于应用会被激活，热键呼出时不调 NSApp.activate，光标照样不进输入框。"
            ]
        )
    ]
}
