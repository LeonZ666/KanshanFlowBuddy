import XCTest
@testable import KanshanFlowBuddy

final class DemoFallbackServiceTests: XCTestCase {

    /// 从 App Bundle 读取预设（与生产路径一致）。
    /// 不用 `#filePath` 读源码树：宿主以 LSUIElement 后台模式运行时无法取得
    /// ~/Documents 的 TCC 授权，会直接报 "Operation not permitted"。
    private func loadBundledPresets() throws -> [DemoPresetItem] {
        let bundle = Bundle(for: FlowCoordinator.self)
        let url = try XCTUnwrap(
            bundle.url(forResource: "DemoFallbackPresets", withExtension: "json"),
            "DemoFallbackPresets.json 未打包进 App Bundle"
        )
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode([DemoPresetItem].self, from: data)
    }

    /// 生产加载路径：DemoFallbackService(bundle:) 必须能从包内读到 3 组剧本
    func testProductionBundleInitLoadsThreePresets() {
        let service = DemoFallbackService(bundle: Bundle(for: FlowCoordinator.self))
        XCTAssertEqual(service.presets.count, 3, "生产初始化未命中打包预设，可能回退到了内置兜底")
    }

    /// 3 组预设都必须是完整三席位圆桌结构，且各席位内容互不相同
    func testLoadsThreeRoundtablePresetsWithDistinctSeats() throws {
        let presets = try loadBundledPresets()
        XCTAssertEqual(presets.count, 3)

        for preset in presets {
            let card = preset.card
            XCTAssertFalse(card.problemSummary.isEmpty, "\(preset.id) 缺少卡点摘要")
            XCTAssertFalse(card.practicalView.isEmpty, "\(preset.id) 缺少实操派观点")
            XCTAssertFalse(card.skepticView.isEmpty, "\(preset.id) 缺少泼冷水派观点")
            XCTAssertFalse(card.microAction.isEmpty, "\(preset.id) 缺少拍板动作")
            XCTAssertFalse(card.kanshanRemark.isEmpty, "\(preset.id) 缺少看山补刀")
            XCTAssertNotEqual(card.practicalView, card.skepticView, "\(preset.id) 两席位观点重复，失去张力")
            XCTAssertTrue(card.sourceURL.hasPrefix("https://"), "\(preset.id) 溯源链接非法")

            // 离线追问兜底必须覆盖两个可追问席位
            let replies = try XCTUnwrap(preset.followUpReplies, "\(preset.id) 缺少离线追问兜底")
            XCTAssertNotNil(replies[RoundtableRole.practical.rawValue])
            XCTAssertNotNil(replies[RoundtableRole.skeptic.rawValue])
        }
    }

    func testKeywordMatchingPicksExpectedPreset() throws {
        let service = DemoFallbackService(presets: try loadBundledPresets())

        let pricingCard = service.matchCard(for: "独立开发出海先做订阅还是终身买断？")
        XCTAssertTrue(pricingCard.problemSummary.contains("买断"))

        let complianceCard = service.matchCard(for: "粤港澳大湾区跨境数据合规怎么做？")
        XCTAssertTrue(complianceCard.sourceTitle.contains("粤港澳"))

        let panelCard = service.matchCard(for: "SwiftUI NSPanel 悬浮窗输入框无法获焦")
        XCTAssertTrue(panelCard.practicalView.contains("NSPanel"))
    }

    /// 「换个视角」必须换掉实操派观点
    func testSwitchPerspectiveRotatesAwayFromSamePracticalView() throws {
        let service = DemoFallbackService(presets: try loadBundledPresets())

        let first = service.matchCard(for: "独立开发出海定价")
        let rotated = service.matchCard(for: "独立开发出海定价", rotateFromPracticalView: first.practicalView)

        XCTAssertNotEqual(rotated.practicalView, first.practicalView)
    }

    /// 离线模式下的角色追问：命中预设话术，并按角色区分立场
    func testOfflineFollowUpUsesPresetScriptPerRole() throws {
        let presets = try loadBundledPresets()
        let service = DemoFallbackService(presets: presets)
        let card = service.matchCard(for: "SwiftUI NSPanel 悬浮窗输入框无法获焦")

        let practical = service.matchFollowUp(role: .practical, userQuestion: "拖拽还是会抢事件", card: card)
        let skeptic = service.matchFollowUp(role: .skeptic, userQuestion: "我必须保留沙盒", card: card)

        XCTAssertEqual(practical.role, .practical)
        XCTAssertEqual(practical.userQuestion, "拖拽还是会抢事件")
        XCTAssertFalse(practical.reply.isEmpty)

        XCTAssertEqual(skeptic.role, .skeptic)
        XCTAssertNotEqual(practical.reply, skeptic.reply, "两个席位的离线兜底不应雷同")

        // 引用链接回落到卡片溯源
        XCTAssertEqual(practical.citationURL, card.sourceURL)
        XCTAssertTrue(practical.hasCitation)
    }

    /// 未命中预设话术时仍要给出按角色区分的诚实降级回复
    func testOfflineFollowUpFallsBackForUnknownCard() {
        let service = DemoFallbackService(presets: [])
        let unknownCard = BreakthroughCard(
            problemSummary: "未知卡点",
            practicalView: "实操派观点",
            skepticView: "泼冷水观点",
            sourceTitle: "标题",
            sourceURL: "https://www.zhihu.com/question/1",
            microAction: "先跑一个最小验证",
            kanshanRemark: "补刀"
        )

        let practical = service.matchFollowUp(role: .practical, userQuestion: "换个思路", card: unknownCard)
        let skeptic = service.matchFollowUp(role: .skeptic, userQuestion: "换个思路", card: unknownCard)

        XCTAssertFalse(practical.reply.isEmpty)
        XCTAssertFalse(skeptic.reply.isEmpty)
        XCTAssertNotEqual(practical.reply, skeptic.reply)
    }

    /// 复制圆桌 Markdown：三席位齐全，并包含定向追问记录
    func testRoundtableMarkdownContainsThreeSeatsAndFollowUps() {
        let card = BreakthroughCard(
            problemSummary: "悬浮窗无法获焦",
            practicalView: "改用 NSPanel 并重写 canBecomeKey。",
            skepticView: "别开 isMovableByWindowBackground。",
            sourceTitle: "知乎原帖",
            sourceURL: "https://www.zhihu.com/question/123",
            microAction: "加一行 canBecomeKey 并重跑。",
            kanshanRemark: "窗口不当 Key，光标不理你。"
        )

        let plain = card.toMarkdown()
        XCTAssertTrue(plain.contains("一线实操派"))
        XCTAssertTrue(plain.contains("评论区泼冷水派"))
        XCTAssertTrue(plain.contains("刘看山拍板"))
        XCTAssertTrue(plain.contains("https://www.zhihu.com/question/123"))
        XCTAssertFalse(plain.contains("定向追问"))

        let withFollowUps = card.toMarkdown(followUps: [
            RoundtableFollowUp(
                role: .skeptic,
                userQuestion: "沙盒下还成立吗",
                reply: "沙盒下这条路会被权限拦住。",
                citationTitle: "知乎原帖",
                citationURL: "https://www.zhihu.com/question/123"
            )
        ])

        XCTAssertTrue(withFollowUps.contains("定向追问"))
        XCTAssertTrue(withFollowUps.contains("沙盒下还成立吗"))
        XCTAssertTrue(withFollowUps.contains("沙盒下这条路会被权限拦住。"))
    }
}
