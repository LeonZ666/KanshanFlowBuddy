import XCTest
@testable import KanshanFlowBuddy

final class ZhihuResponseParserTests: XCTestCase {

    private func makeHit(
        title: String = "知乎原帖标题示例",
        url: String = "https://www.zhihu.com/answer/999",
        comments: [String] = []
    ) -> ZhihuSearchHit {
        ZhihuSearchHit(
            title: title,
            contentType: "Answer",
            contentText: "高赞摘要正文",
            url: url,
            voteUpCount: 42,
            authorName: "知友",
            topComments: comments
        )
    }

    // MARK: - 三席位圆桌 JSON 解析

    func testParsesThreeSeatFencedJSON() {
        let raw = """
        ```json
        {
          "problem_summary": "NSPanel 输入框无法聚焦",
          "practical_view": "高赞实测：改用 NSPanel 子类并重写 canBecomeKey=true，输入框立刻能打字。",
          "skeptic_view": "评论区泼冷水：别开 isMovableByWindowBackground，它会吞掉按钮点击事件。",
          "source_title": "macOS 悬浮窗开发避坑",
          "source_url": "https://www.zhihu.com/question/123456",
          "micro_action": "在 NSPanel 子类中添加 override var canBecomeKey: Bool { true }。",
          "kanshan_remark": "窗口不当 Key，光标自然不理你。"
        }
        ```
        """

        let card = ZhihuZhidaService.parseCard(
            from: raw,
            fallbackQuery: "悬浮窗无法输入",
            hits: [],
            isLateNight: false
        )

        XCTAssertEqual(card.problemSummary, "NSPanel 输入框无法聚焦")
        XCTAssertTrue(card.practicalView.contains("canBecomeKey"))
        XCTAssertTrue(card.skepticView.contains("评论区"))
        XCTAssertNotEqual(card.practicalView, card.skepticView)
        XCTAssertEqual(card.sourceURL, "https://www.zhihu.com/question/123456")
        XCTAssertTrue(card.microAction.contains("canBecomeKey"))
        XCTAssertFalse(card.kanshanRemark.isEmpty)
    }

    /// 三席位取值必须与 RoundtableRole 一一对应
    func testViewForRoleMapsEachSeat() {
        let card = BreakthroughCard(
            problemSummary: "摘要",
            practicalView: "实操派观点",
            skepticView: "泼冷水观点",
            sourceTitle: "标题",
            sourceURL: "https://www.zhihu.com/question/1",
            microAction: "拍板动作",
            kanshanRemark: "补刀"
        )

        XCTAssertEqual(card.view(for: .practical), "实操派观点")
        XCTAssertEqual(card.view(for: .skeptic), "泼冷水观点")
        XCTAssertEqual(card.view(for: .kanshan), "拍板动作")
    }

    /// 模型偶发回落到旧版单段 pitfall_insight 时，必须兜进实操派席位且泼冷水席位不留空
    func testLegacyPitfallInsightFallsIntoPracticalSeat() {
        let raw = """
        {
          "problem_summary": "旧版单段结构",
          "pitfall_insight": "旧版字段里的高赞踩坑结论。",
          "source_title": "旧版标题",
          "source_url": "https://www.zhihu.com/question/222",
          "micro_action": "照旧执行一个最小验证。",
          "kanshan_remark": "旧版补刀。"
        }
        """

        let card = ZhihuZhidaService.parseCard(
            from: raw,
            fallbackQuery: "旧版兼容",
            hits: [makeHit(comments: ["评论区原声：这招在沙盒里不生效。"])],
            isLateNight: false
        )

        XCTAssertEqual(card.practicalView, "旧版字段里的高赞踩坑结论。")
        XCTAssertFalse(card.skepticView.isEmpty)
        XCTAssertTrue(card.skepticView.contains("沙盒"))
    }

    // MARK: - 非 JSON 优雅回退

    func testGracefullyFallsBackOnPlainTextResponse() {
        let raw = "建议先把悬浮窗的点击拦截逻辑拆出来。顺便检查一下是否设置了 isMovableByWindowBackground。"
        let card = ZhihuZhidaService.parseCard(
            from: raw,
            fallbackQuery: "点击穿透报错",
            hits: [makeHit()],
            isLateNight: true
        )

        XCTAssertEqual(card.sourceTitle, "知乎原帖标题示例")
        XCTAssertEqual(card.sourceURL, "https://www.zhihu.com/answer/999")
        XCTAssertFalse(card.practicalView.isEmpty)
        XCTAssertFalse(card.skepticView.isEmpty)
        XCTAssertFalse(card.microAction.isEmpty)
        XCTAssertTrue(card.kanshanRemark.contains("深圳"))
    }

    /// 完全空内容时，泼冷水席位仍要用精选评论原声兜底，绝不空屏
    func testSkepticSeatFallsBackToTopComment() {
        let card = ZhihuZhidaService.parseCard(
            from: "   ",
            fallbackQuery: "空响应兜底",
            hits: [makeHit(comments: ["评论区原声：这条路在 M 芯片上会直接崩。"])],
            isLateNight: false
        )

        XCTAssertFalse(card.practicalView.isEmpty)
        XCTAssertTrue(card.skepticView.contains("M 芯片"))
    }

    /// 运行时去重兜底：模型把泼冷水派写成实操派复读时，必须回退到精选评论原声
    func testDuplicateSeatsFallBackToCommentVoice() {
        let duplicated = "改用 NSPanel 并重写 canBecomeKey=true，输入框就能打字。"
        let raw = """
        {
          "problem_summary": "两席位雷同",
          "practical_view": "\(duplicated)",
          "skeptic_view": "\(duplicated)",
          "source_title": "标题",
          "source_url": "https://www.zhihu.com/question/321",
          "micro_action": "加一行 canBecomeKey 重跑。",
          "kanshan_remark": "补刀"
        }
        """

        let card = ZhihuZhidaService.parseCard(
            from: raw,
            fallbackQuery: "雷同兜底",
            hits: [makeHit(comments: ["评论区原声：沙盒下这条路直接失效。"])],
            isLateNight: false
        )

        XCTAssertEqual(card.practicalView, duplicated, "实操派保留模型输出")
        XCTAssertNotEqual(card.skepticView, card.practicalView, "两席位不得雷同")
        XCTAssertTrue(card.skepticView.contains("沙盒"), "应回退到精选评论原声，实际: \(card.skepticView)")
    }

    /// 近似重复（标点/空白差异、一方为另一方的截断）也应被判定为雷同
    func testNearDuplicateSeatsAreDetected() {
        XCTAssertTrue(ZhihuZhidaService.isTooSimilar("改用 NSPanel 并重写 canBecomeKey。", "改用NSPanel并重写canBecomeKey"))
        XCTAssertTrue(ZhihuZhidaService.isTooSimilar("先跑通最小链路再扩大范围", "先跑通最小链路"))
        XCTAssertFalse(ZhihuZhidaService.isTooSimilar("改用 NSPanel 并重写 canBecomeKey", "别开 isMovableByWindowBackground，会吞点击"))
        XCTAssertFalse(ZhihuZhidaService.isTooSimilar("先跑通最小链路再扩大范围", "你以为的需求可能根本没人要"))
    }

    // MARK: - 角色定向追问解析

    func testParseFollowUpFromPlainTextCapsAtThreeSentences() {
        let card = BreakthroughCard(
            problemSummary: "摘要",
            practicalView: "实操派观点",
            skepticView: "泼冷水观点",
            sourceTitle: "卡片标题",
            sourceURL: "https://www.zhihu.com/question/1",
            microAction: "拍板动作",
            kanshanRemark: "补刀"
        )

        let raw = "第一句给结论。第二句给验证方式。第三句给风险。第四句应当被截断。"
        let result = ZhihuZhidaService.parseFollowUp(
            from: raw,
            role: .skeptic,
            userQuestion: "如果我必须保留沙盒呢？",
            card: card,
            hits: [makeHit(title: "命中标题", url: "https://www.zhihu.com/answer/777")]
        )

        XCTAssertEqual(result.role, .skeptic)
        XCTAssertEqual(result.userQuestion, "如果我必须保留沙盒呢？")
        XCTAssertTrue(result.reply.contains("第一句"))
        XCTAssertTrue(result.reply.contains("第三句"))
        XCTAssertFalse(result.reply.contains("第四句"))
        XCTAssertEqual(result.citationTitle, "命中标题")
        XCTAssertEqual(result.citationURL, "https://www.zhihu.com/answer/777")
        XCTAssertTrue(result.hasCitation)
    }

    func testParseFollowUpPrefersJSONReplyFieldAndFallsBackToCardCitation() {
        let card = BreakthroughCard(
            problemSummary: "摘要",
            practicalView: "实操派观点",
            skepticView: "泼冷水观点",
            sourceTitle: "卡片兜底标题",
            sourceURL: "https://www.zhihu.com/question/555",
            microAction: "拍板动作",
            kanshanRemark: "补刀"
        )

        let raw = """
        ```json
        { "reply": "这个约束下我原来的做法不成立，得换成本地缓存方案。" }
        ```
        """

        let result = ZhihuZhidaService.parseFollowUp(
            from: raw,
            role: .practical,
            userQuestion: "我不能联网",
            card: card,
            hits: []
        )

        XCTAssertEqual(result.role, .practical)
        XCTAssertTrue(result.reply.contains("本地缓存"))
        XCTAssertFalse(result.reply.contains("reply"))
        XCTAssertEqual(result.citationTitle, "卡片兜底标题")
        XCTAssertEqual(result.citationURL, "https://www.zhihu.com/question/555")
    }

    func testFollowUpEmptyContentProducesHonestPlaceholder() {
        let card = BreakthroughCard(
            problemSummary: "摘要",
            practicalView: "实操派观点",
            skepticView: "泼冷水观点",
            sourceTitle: "标题",
            sourceURL: "https://www.zhihu.com/question/1",
            microAction: "拍板动作",
            kanshanRemark: "补刀"
        )

        let result = ZhihuZhidaService.parseFollowUp(
            from: "   \n  ",
            role: .skeptic,
            userQuestion: "再具体点",
            card: card,
            hits: []
        )

        XCTAssertFalse(result.reply.isEmpty)
        XCTAssertTrue(result.reply.contains("没拿到有效回应"))
    }

    // MARK: - 角色元数据

    func testOnlyNonKanshanSeatsSupportFollowUp() {
        XCTAssertTrue(RoundtableRole.practical.supportsFollowUp)
        XCTAssertTrue(RoundtableRole.skeptic.supportsFollowUp)
        XCTAssertFalse(RoundtableRole.kanshan.supportsFollowUp)
        XCTAssertEqual(RoundtableRole.allCases.count, 3)
    }
}
