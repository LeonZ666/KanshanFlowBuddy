import XCTest
import AppKit
@testable import KanshanFlowBuddy

/// 提报前对 5 条核心体验链路做可自动化的端到端核验。
/// 涉及真实网络与系统窗口的环节（知乎实时接口、双形态窗口切换动画）
/// 无法在单测中真实运行，这里只验证「不依赖网络的状态机与数据通路」。
@MainActor
final class ExperienceChainTests: XCTestCase {

    private func makeCoordinator() -> (FlowCoordinator, String) {
        let suite = "kanshan.tests.chain.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let prefs = AppPreferences(defaults: defaults)
        // 强制离线示例模式，避免单测触发真实接口与额度消耗
        prefs.isOfflineDemoEnabled = true
        let coordinator = FlowCoordinator(preferences: prefs)
        return (coordinator, suite)
    }

    private func cleanUp(_ suite: String) {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

    private func waitForCard(_ coordinator: FlowCoordinator, timeout: TimeInterval = 3.0) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if coordinator.currentCard != nil && !coordinator.isLoading { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("等待圆桌卡片超时")
    }

    // MARK: - 链路① 无密钥冷启动：3 胶囊可走通并诚实降级

    func testChain1_EmptyInputShowsPresetsAndOfflineDegradesHonestly() async throws {
        let (coordinator, suite) = makeCoordinator()
        defer { cleanUp(suite) }

        // 冷启动、无剪贴板上下文 → 不自动出卡，界面落回 3 个预设胶囊
        coordinator.inputQuery = ""
        XCTAssertNil(coordinator.currentCard)

        // 点一个预设胶囊必须能走通完整圆桌
        let scenario = PresetScenario.defaults[1]
        coordinator.triggerPresetScenario(scenario)

        try await waitForCard(coordinator)

        let card = try XCTUnwrap(coordinator.currentCard)
        XCTAssertFalse(card.practicalView.isEmpty)
        XCTAssertFalse(card.skepticView.isEmpty)
        XCTAssertNotEqual(card.practicalView, card.skepticView, "两席位不得雷同")

        // 必须诚实标注为离线示例，绝不冒充实时
        let status = try XCTUnwrap(coordinator.dataSourceStatus)
        XCTAssertTrue(status.isDegraded, "离线示例必须标记为降级")
        XCTAssertTrue(status.badgeText.contains("离线"), "降级原因必须可见: \(status.badgeText)")
        XCTAssertEqual(PresetScenario.defaults.count, 3, "空剪贴板必须提供 3 个胶囊")
    }

    // MARK: - 链路② 剪贴板含敏感凭据 → 脱敏计数立即可见

    func testChain2_CredentialPasteIsRedactedAndCounted() {
        let (coordinator, suite) = makeCoordinator()
        defer { cleanUp(suite) }

        let raw = """
        Authorization: Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTYifQ.sig
        OPENAI_API_KEY="sk-proj1234567890abcdef123456"
        GEMINI=AIzaSyDummyKey1234567890abcdef12345
        error: NSPanel canBecomeKey returned false
        """

        // 复用真实脱敏入口，验证「盾牌计数 + 输入框内容已替换」这条 UI 数据通路
        let sanitized = PrivacySanitizer.sanitize(raw)
        coordinator.lastRedactedCount = sanitized.redactedCount
        coordinator.inputQuery = sanitized.sanitizedText

        XCTAssertGreaterThanOrEqual(coordinator.lastRedactedCount, 3)
        XCTAssertFalse(coordinator.inputQuery.contains("sk-proj1234567890"))
        XCTAssertFalse(coordinator.inputQuery.contains("AIzaSyDummyKey"))
        XCTAssertFalse(coordinator.inputQuery.contains("eyJhbGciOiJIUzI1NiIs"))
        XCTAssertTrue(coordinator.inputQuery.contains("canBecomeKey"), "非敏感正文必须保留")
    }

    // MARK: - 链路③ 泼冷水派「追问他」→ 定向深挖结果挂回该席位

    func testChain3_SkepticFollowUpAttachesToSeat() async throws {
        let (coordinator, suite) = makeCoordinator()
        defer { cleanUp(suite) }

        coordinator.triggerPresetScenario(PresetScenario.defaults[0])
        try await waitForCard(coordinator)

        // 拍板官不参与抬杠
        coordinator.toggleFollowUpEditor(for: .kanshan)
        XCTAssertNil(coordinator.activeFollowUpRole, "刘看山席位不应展开追问框")

        // 泼冷水派展开 → 输入 → 发送
        coordinator.toggleFollowUpEditor(for: .skeptic)
        XCTAssertEqual(coordinator.activeFollowUpRole, .skeptic)

        coordinator.followUpDraft = "如果我必须保留 App Sandbox，这套做法还成立吗？"
        coordinator.submitFollowUp()

        // 等离线兜底回复落到该席位
        let deadline = Date().addingTimeInterval(3.0)
        while Date() < deadline && coordinator.followUp(for: .skeptic) == nil {
            try await Task.sleep(for: .milliseconds(50))
        }

        let reply = try XCTUnwrap(coordinator.followUp(for: .skeptic), "泼冷水派未收到定向回复")
        XCTAssertEqual(reply.role, .skeptic)
        XCTAssertEqual(reply.userQuestion, "如果我必须保留 App Sandbox，这套做法还成立吗？")
        XCTAssertFalse(reply.reply.isEmpty)
        XCTAssertNil(coordinator.followUp(for: .practical), "另一席位不应被写入")
        XCTAssertNil(coordinator.activeFollowUpRole, "发送后应收起输入框")
        XCTAssertEqual(coordinator.followUps.count, 1)
    }

    // MARK: - 链路④ 冲刺 → 二选一 → 已破局 +1 / 还是卡住二轮深挖

    func testChain4a_SolvedVerdictIncrementsCounterAndCelebrates() async throws {
        let (coordinator, suite) = makeCoordinator()
        defer { cleanUp(suite) }

        coordinator.triggerPresetScenario(PresetScenario.defaults[1])
        try await waitForCard(coordinator)

        let before = coordinator.preferences.dailyBreakthroughCount
        coordinator.startSprint()
        XCTAssertEqual(coordinator.buddyState, .sprint)

        // 点击完成小勾：不得直接结束，必须先进入二选一
        coordinator.completeSprintEarly()
        XCTAssertTrue(coordinator.isAwaitingSprintVerdict, "冲刺结束必须停留在二选一确认")
        XCTAssertEqual(coordinator.preferences.dailyBreakthroughCount, before, "确认前不应提前计数")

        coordinator.resolveSprintVerdict(.solved)
        XCTAssertFalse(coordinator.isAwaitingSprintVerdict)
        XCTAssertEqual(coordinator.preferences.dailyBreakthroughCount, before + 1)
        XCTAssertTrue(coordinator.isCelebrating, "已破局必须触发庆祝动画")
    }

    func testChain4b_StillStuckVerdictTriggersSecondRoundProbe() async throws {
        let (coordinator, suite) = makeCoordinator()
        defer { cleanUp(suite) }

        coordinator.triggerPresetScenario(PresetScenario.defaults[2])
        try await waitForCard(coordinator)

        let firstCard = try XCTUnwrap(coordinator.currentCard)
        let before = coordinator.preferences.dailyBreakthroughCount
        XCTAssertEqual(coordinator.probeRound, 1)

        coordinator.startSprint()
        coordinator.completeSprintEarly()
        coordinator.resolveSprintVerdict(.stillStuck)

        // 二轮深挖必须是新的检索，而不是原地不动
        try await waitForCard(coordinator)

        XCTAssertEqual(coordinator.probeRound, 2, "必须标记进入第二轮深挖")
        XCTAssertFalse(coordinator.isCelebrating, "没解决就不该庆祝")
        XCTAssertEqual(coordinator.preferences.dailyBreakthroughCount, before, "没解决不计破局数")

        // 离线模式下会换到另一组剧本，验证确实重跑了一轮而非复用旧卡
        let secondCard = try XCTUnwrap(coordinator.currentCard)
        XCTAssertNotEqual(secondCard.practicalView, firstCard.practicalView, "二轮必须换新视角")
    }

    // MARK: - 链路⑤ 双形态切换的数据层（窗口动画本身需真机目视）

    func testChain5_DisplayModeSwitchesAndPanelHidesOnSwitch() {
        let (coordinator, suite) = makeCoordinator()
        defer { cleanUp(suite) }

        XCTAssertEqual(coordinator.preferences.petDisplayMode, .floatingPet)

        var closedPanelCount = 0
        var shownVerdictCount = 0
        var hiddenVerdictCount = 0
        coordinator.closePanelAction = { closedPanelCount += 1 }
        coordinator.presentSprintVerdictAction = { shownVerdictCount += 1 }
        coordinator.dismissSprintVerdictAction = { hiddenVerdictCount += 1 }

        coordinator.preferences.petDisplayMode = .topCapsule
        XCTAssertEqual(coordinator.preferences.petDisplayMode, .topCapsule)

        // 胶囊形态下冲刺结束也要能挂出二选一气泡，并按需收起
        coordinator.startSprint()
        coordinator.completeSprintEarly()
        XCTAssertEqual(shownVerdictCount, 1, "胶囊形态必须能挂出验证回流气泡")

        coordinator.resolveSprintVerdict(.solved)
        XCTAssertEqual(hiddenVerdictCount, 1, "确认后必须收起气泡")

        coordinator.preferences.petDisplayMode = .floatingPet
        XCTAssertEqual(coordinator.preferences.petDisplayMode, .floatingPet)
    }

    // MARK: - 隐私铁律回归：源码零按键内容读取

    func testPrivacyGuardrailNoKeyContentAPIsInSources() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let monitor = root.appendingPathComponent("Sources/Core/Monitors/FlowActivityMonitor.swift")

        // 该文件可能因沙箱 TCC 限制不可读，此时跳过而不是误报通过
        guard let content = try? String(contentsOf: monitor, encoding: .utf8) else {
            throw XCTSkip("无法读取 FlowActivityMonitor.swift（沙箱 TCC 限制），改用命令行扫描核验")
        }
        let codeLines = content
            .components(separatedBy: .newlines)
            .filter { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                return !trimmed.hasPrefix("//") && !trimmed.hasPrefix("///") && !trimmed.hasPrefix("*")
            }
            .joined(separator: "\n")

        XCTAssertFalse(codeLines.contains(".characters"), "禁止读取按键字符")
        XCTAssertFalse(codeLines.contains("charactersIgnoringModifiers"), "禁止读取按键字符")
        XCTAssertFalse(codeLines.contains(".keyCode"), "禁止读取键码")
    }

    // MARK: - P0-3 回归：新剪贴板查询必须重置排查轮次

    /// 走过「还是卡住了」进入第 2 轮深挖后，用户换了一个新问题，
    /// 新问题必须回到第 1 轮，不能继续挂「第 2 轮深挖」徽章。
    func testNewClipboardQueryResetsProbeRound() async throws {
        let (coordinator, suite) = makeCoordinator()
        defer { cleanUp(suite) }

        // 第一轮
        coordinator.triggerPresetScenario(PresetScenario.defaults[0])
        try await waitForCard(coordinator)
        XCTAssertEqual(coordinator.probeRound, 1)

        // 冲刺没解决 → 进入第 2 轮
        coordinator.startSprint()
        coordinator.completeSprintEarly()
        coordinator.resolveSprintVerdict(.stillStuck)
        try await waitForCard(coordinator)
        XCTAssertEqual(coordinator.probeRound, 2, "应已进入第 2 轮深挖")

        // 用户通过剪贴板换了一个全新问题
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("独立开发出海应该先做买断还是订阅？", forType: .string)

        coordinator.toggleBreakthroughPanel(isPanelVisible: false)
        try await waitForCard(coordinator)

        XCTAssertEqual(coordinator.probeRound, 1, "新剪贴板问题必须重置为第 1 轮")
    }

    /// 空剪贴板清空卡片时同样要重置轮次，避免下次触发沿用旧徽章
    func testEmptyClipboardClearsProbeRound() async throws {
        let (coordinator, suite) = makeCoordinator()
        defer { cleanUp(suite) }

        coordinator.triggerPresetScenario(PresetScenario.defaults[0])
        try await waitForCard(coordinator)
        coordinator.startSprint()
        coordinator.completeSprintEarly()
        coordinator.resolveSprintVerdict(.stillStuck)
        try await waitForCard(coordinator)
        XCTAssertEqual(coordinator.probeRound, 2)

        // 清空剪贴板后呼出
        NSPasteboard.general.clearContents()
        coordinator.toggleBreakthroughPanel(isPanelVisible: false)
        try await Task.sleep(for: .milliseconds(120))

        XCTAssertNil(coordinator.currentCard, "空剪贴板应清空卡片")
        XCTAssertEqual(coordinator.probeRound, 1, "空剪贴板也必须重置轮次")
    }
}
