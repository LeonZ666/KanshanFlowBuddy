import Foundation
import AppKit

/// 全局状态、圆桌编排、定向追问、5 分钟冲刺计时与验证回流中心
@MainActor
public final class FlowCoordinator: ObservableObject {
    @Published public var buddyState: BuddyState = .idle
    @Published public var hustleFrameToggle: Bool = false
    @Published public var isCelebrating: Bool = false

    @Published public var inputQuery: String = ""
    @Published public var currentCard: BreakthroughCard?
    @Published public var isLoading: Bool = false
    @Published public var lastRedactedCount: Int = 0
    @Published public var dataSourceStatus: DataSourceStatus?

    /// 本轮圆桌的定向追问结果（每个席位最多保留最新一条）
    @Published public var followUps: [RoundtableFollowUp] = []
    /// 当前展开追问输入框的席位（nil 表示未展开）
    @Published public var activeFollowUpRole: RoundtableRole?
    /// 追问输入框草稿
    @Published public var followUpDraft: String = ""
    /// 正在请求追问回复的席位
    @Published public var loadingFollowUpRole: RoundtableRole?

    @Published public var sprintRemainingSeconds: Int = 300
    /// 冲刺结束后等待用户给出「已破局 / 还是卡住了」结论
    @Published public var isAwaitingSprintVerdict: Bool = false
    /// 当前排查轮次（1 = 首轮圆桌，≥2 = 验证回流后的深度排查）
    @Published public var probeRound: Int = 1

    public let preferences: AppPreferences
    public let searchService: ZhihuSearchService
    public let zhidaService: ZhihuZhidaService
    public let fallbackService: DemoFallbackService
    public lazy var activityMonitor: FlowActivityMonitor = FlowActivityMonitor(
        currentStateProvider: { [weak self] in self?.buddyState ?? .idle },
        demoSpeedProvider: { [weak self] in self?.preferences.isDemoSpeedEnabled ?? false }
    )

    public var openPanelAction: (() -> Void)?
    public var closePanelAction: (() -> Void)?
    public var openSettingsAction: (() -> Void)?
    /// 面板内容高度变化时请求宿主重新贴合窗口尺寸
    public var relayoutPanelAction: (() -> Void)?
    /// 冲刺结束时在桌宠旁挂出验证回流二选一气泡
    public var presentSprintVerdictAction: (() -> Void)?
    public var dismissSprintVerdictAction: (() -> Void)?
    /// 顶部胶囊非按钮区域被点击时回调（由 AppDelegate 注入，用于呼出圆桌）
    public var onCapsuleTapped: (() -> Void)?
    /// 设置页切换显示形态后，请求宿主真正切换载体窗口
    public var requestDisplayModeApply: (() -> Void)?

    private var sprintTimer: Timer?
    private var activeTask: Task<Void, Never>?
    private var followUpTask: Task<Void, Never>?
    /// 最近一次检索命中，供角色追问复用，避免重复消耗搜索额度
    private var lastSearchHits: [ZhihuSearchHit] = []
    /// 上一轮拍板动作，验证回流失败时作为第二轮上下文
    private var lastAttemptedAction: String?

    public init(
        preferences: AppPreferences = .shared,
        searchService: ZhihuSearchService = ZhihuSearchService(),
        zhidaService: ZhihuZhidaService = ZhihuZhidaService(),
        fallbackService: DemoFallbackService = DemoFallbackService()
    ) {
        self.preferences = preferences
        self.searchService = searchService
        self.zhidaService = zhidaService
        self.fallbackService = fallbackService

        activityMonitor.onEvaluatedState = { [weak self] next in
            guard let self else { return }
            self.buddyState = next
        }
        activityMonitor.onKeystrokePulse = { [weak self] in
            self?.hustleFrameToggle.toggle()
        }
    }

    public func startMonitoring() {
        activityMonitor.start()
    }

    public func stopMonitoring() {
        activityMonitor.stop()
        sprintTimer?.invalidate()
        activeTask?.cancel()
        followUpTask?.cancel()
    }

    public var formattedSprintRemaining: String {
        let mins = sprintRemainingSeconds / 60
        let secs = sprintRemainingSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    /// 取出指定席位的最新追问结果
    public func followUp(for role: RoundtableRole) -> RoundtableFollowUp? {
        followUps.first { $0.role == role }
    }

    // MARK: - 面板开合

    /// 点击桌宠或按 Option+Space：自动读取并脱敏剪贴板后展开圆桌
    public func toggleBreakthroughPanel(isPanelVisible: Bool) {
        if isPanelVisible {
            closePanel()
            return
        }

        if buddyState != .sprint {
            buddyState = .thinking
        }

        let rawPasteboard = NSPasteboard.general.string(forType: .string) ?? ""
        let sanitized = PrivacySanitizer.sanitize(rawPasteboard)
        lastRedactedCount = sanitized.redactedCount
        inputQuery = sanitized.sanitizedText

        openPanelAction?()

        if !sanitized.sanitizedText.isEmpty {
            // 新剪贴板意味着全新问题：必须重置排查轮次与失败上下文，
            // 否则上一轮走过「还是卡住了」后，新问题会误挂「第 2 轮深挖」徽章。
            probeRound = 1
            lastAttemptedAction = nil
            performBreakthroughLookup(query: sanitized.sanitizedText, rotateFromPracticalView: nil)
        } else {
            currentCard = nil
            dataSourceStatus = nil
            probeRound = 1
            lastAttemptedAction = nil
            resetRoundtableContext()
            requestRelayout()
        }
    }

    public func closePanel() {
        closePanelAction?()
        collapseFollowUpEditor()
        if buddyState == .thinking {
            buddyState = .idle
        }
    }

    public func submitManualQuery() {
        let sanitized = PrivacySanitizer.sanitize(inputQuery)
        lastRedactedCount = sanitized.redactedCount
        inputQuery = sanitized.sanitizedText
        guard !sanitized.sanitizedText.isEmpty else { return }
        probeRound = 1
        performBreakthroughLookup(query: sanitized.sanitizedText, rotateFromPracticalView: nil)
    }

    public func triggerPresetScenario(_ scenario: PresetScenario) {
        inputQuery = scenario.queryText
        lastRedactedCount = 0
        probeRound = 1
        performBreakthroughLookup(query: scenario.queryText, rotateFromPracticalView: nil)
    }

    public func switchPerspective() {
        let query = inputQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        performBreakthroughLookup(query: query, rotateFromPracticalView: currentCard?.practicalView)
    }

    /// 模拟状态（菜单栏/右键调试用）
    public func forceState(_ state: BuddyState) {
        sprintTimer?.invalidate()
        isCelebrating = false
        if isAwaitingSprintVerdict {
            isAwaitingSprintVerdict = false
            dismissSprintVerdictAction?()
        }
        buddyState = state
        if state == .sprint {
            startSprintCountdown()
        }
    }

    // MARK: - 角色定向追问

    /// 点击席位右上角「追问他」：展开或收起该席位的单行追问输入框
    public func toggleFollowUpEditor(for role: RoundtableRole) {
        guard role.supportsFollowUp else { return }
        if activeFollowUpRole == role {
            collapseFollowUpEditor()
        } else {
            activeFollowUpRole = role
            followUpDraft = ""
        }
        requestRelayout()
    }

    public func collapseFollowUpEditor() {
        activeFollowUpRole = nil
        followUpDraft = ""
    }

    /// 发送定向追问 / 反驳，结果直接挂在该席位下方
    public func submitFollowUp() {
        guard let role = activeFollowUpRole else { return }
        guard let card = currentCard else { return }
        let question = followUpDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }

        let sanitized = PrivacySanitizer.sanitize(question)
        let safeQuestion = sanitized.sanitizedText.isEmpty ? question : sanitized.sanitizedText
        if sanitized.redactedCount > 0 {
            lastRedactedCount += sanitized.redactedCount
        }

        followUpTask?.cancel()
        loadingFollowUpRole = role
        activeFollowUpRole = nil
        followUpDraft = ""
        requestRelayout()

        let hits = lastSearchHits
        followUpTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.loadingFollowUpRole = nil
                self.requestRelayout()
            }

            // 离线示例模式：直接走预设兜底话术，诚实不伪装实时
            if self.preferences.isOfflineDemoEnabled {
                let offline = self.fallbackService.matchFollowUp(role: role, userQuestion: safeQuestion, card: card)
                self.storeFollowUp(offline)
                return
            }

            guard let accessSecret = KeychainHelper.loadAccessSecret(), !accessSecret.isEmpty else {
                let offline = self.fallbackService.matchFollowUp(role: role, userQuestion: safeQuestion, card: card)
                self.storeFollowUp(offline)
                self.dataSourceStatus = .offlinePreset(reason: "未配置知乎密钥，追问展示离线示例", needsConfig: true)
                return
            }

            do {
                let result = try await self.zhidaService.askFollowUp(
                    role: role,
                    userQuestion: safeQuestion,
                    card: card,
                    searchHits: hits,
                    model: self.preferences.zhidaModel,
                    accessSecret: accessSecret
                )
                try Task.checkCancellation()
                self.storeFollowUp(result)
            } catch is CancellationError {
                return
            } catch let apiError as ZhihuAPIError {
                let offline = self.fallbackService.matchFollowUp(role: role, userQuestion: safeQuestion, card: card)
                self.storeFollowUp(offline)
                self.dataSourceStatus = .offlinePreset(
                    reason: apiError.userFacingReason,
                    needsConfig: apiError.needsConfiguration
                )
            } catch {
                let offline = self.fallbackService.matchFollowUp(role: role, userQuestion: safeQuestion, card: card)
                self.storeFollowUp(offline)
                self.dataSourceStatus = .offlinePreset(reason: "网络超时或不可达，追问展示离线示例", needsConfig: false)
            }
        }
    }

    private func storeFollowUp(_ item: RoundtableFollowUp) {
        followUps.removeAll { $0.role == item.role }
        followUps.append(item)
    }

    // MARK: - 5 分钟冲刺与验证回流闭环

    /// 触发 5 分钟微行动冲刺（演示加速模式为 15 秒）
    public func startSprint() {
        lastAttemptedAction = currentCard?.microAction
        closePanelAction?()
        collapseFollowUpEditor()
        if isAwaitingSprintVerdict {
            isAwaitingSprintVerdict = false
            dismissSprintVerdictAction?()
        }
        buddyState = .sprint
        startSprintCountdown()
    }

    /// 点击倒计时胶囊上的完成小勾：不直接结束，先询问是否真的破局
    public func completeSprintEarly() {
        presentSprintVerdict()
    }

    public func triggerCelebrationDemo() {
        sprintTimer?.invalidate()
        if isAwaitingSprintVerdict {
            isAwaitingSprintVerdict = false
            dismissSprintVerdictAction?()
        }
        preferences.incrementBreakthroughCount()
        playCelebrationAnimation()
    }

    /// 冲刺归零或主动完成时弹出极简二选一确认
    private func presentSprintVerdict() {
        sprintTimer?.invalidate()
        sprintTimer = nil
        sprintRemainingSeconds = 0
        isAwaitingSprintVerdict = true
        presentSprintVerdictAction?()
    }

    /// 用户给出验证结论
    public func resolveSprintVerdict(_ verdict: SprintVerdict) {
        isAwaitingSprintVerdict = false
        dismissSprintVerdictAction?()

        switch verdict {
        case .solved:
            preferences.incrementBreakthroughCount()
            probeRound = 1
            lastAttemptedAction = nil
            playCelebrationAnimation()

        case .stillStuck:
            startSecondRoundDeepProbe()
        }
    }

    /// ❌ 还是卡住了：重新展开圆桌，把失败上下文写入并自动触发第二轮深度排查
    private func startSecondRoundDeepProbe() {
        let baseQuery = inputQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let failedAction = lastAttemptedAction ?? currentCard?.microAction

        buddyState = .thinking
        probeRound += 1
        openPanelAction?()

        guard !baseQuery.isEmpty else {
            currentCard = nil
            dataSourceStatus = nil
            resetRoundtableContext()
            requestRelayout()
            return
        }

        let escalation = failedAction.map { "用户已按「\($0)」执行完一轮 5 分钟验证，问题依然存在。" }
            ?? "用户已按上一轮最小动作验证过，问题依然存在。"

        performBreakthroughLookup(
            query: baseQuery,
            rotateFromPracticalView: currentCard?.practicalView,
            escalationNote: escalation
        )
    }

    private func startSprintCountdown() {
        sprintTimer?.invalidate()
        sprintRemainingSeconds = preferences.isDemoSpeedEnabled ? 15 : 300

        sprintTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.sprintRemainingSeconds > 1 {
                    self.sprintRemainingSeconds -= 1
                } else {
                    self.presentSprintVerdict()
                }
            }
        }
    }

    private func playCelebrationAnimation() {
        isCelebrating = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.5))
            guard let self else { return }
            self.isCelebrating = false
            self.buddyState = .idle
        }
    }

    // MARK: - 圆桌检索编排

    private func resetRoundtableContext() {
        followUps.removeAll()
        activeFollowUpRole = nil
        followUpDraft = ""
        loadingFollowUpRole = nil
    }

    private func requestRelayout() {
        relayoutPanelAction?()
    }

    private func performBreakthroughLookup(
        query: String,
        rotateFromPracticalView: String?,
        escalationNote: String? = nil
    ) {
        activeTask?.cancel()
        followUpTask?.cancel()
        isLoading = true
        resetRoundtableContext()
        requestRelayout()

        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.isLoading = false
                self.requestRelayout()
            }

            // 1. 若用户手动开启「离线示例模式」，诚实展示离线示例
            if self.preferences.isOfflineDemoEnabled {
                let card = self.fallbackService.matchCard(for: query, rotateFromPracticalView: rotateFromPracticalView)
                self.currentCard = card
                self.lastSearchHits = []
                self.dataSourceStatus = .offlinePreset(reason: "离线示例模式（可随时切换回实时接口）", needsConfig: false)
                return
            }

            // 2. 检查 Access Secret 是否存在
            guard let accessSecret = KeychainHelper.loadAccessSecret(), !accessSecret.isEmpty else {
                let card = self.fallbackService.matchCard(for: query, rotateFromPracticalView: rotateFromPracticalView)
                self.currentCard = card
                self.lastSearchHits = []
                self.dataSourceStatus = .offlinePreset(reason: "未配置知乎密钥，当前展示离线示例", needsConfig: true)
                return
            }

            // 3. 真实单密钥知乎检索 + 知乎直答三席位圆桌推理
            let refinedQuery = QueryRefiner.refineForZhihuSearch(query)
            let isLateNight = self.preferences.isLateNightContext()
            // 第二轮深度排查升级为深度思考模型，首轮沿用用户偏好
            let model = escalationNote == nil ? self.preferences.zhidaModel : "zhida-thinking-1p5"

            do {
                let (hits, fromCache) = try await self.searchService.search(
                    query: refinedQuery,
                    count: 5,
                    accessSecret: accessSecret
                )

                try Task.checkCancellation()

                let card = try await self.zhidaService.generateCard(
                    problemContext: query,
                    searchHits: hits,
                    model: model,
                    accessSecret: accessSecret,
                    isLateNight: isLateNight,
                    previousAngleToAvoid: rotateFromPracticalView,
                    escalationNote: escalationNote
                )

                try Task.checkCancellation()

                self.currentCard = card
                self.lastSearchHits = hits
                self.dataSourceStatus = fromCache
                    ? .cachedZhihu(hitCount: hits.count)
                    : .liveZhihu(model: model, hitCount: hits.count)
            } catch is CancellationError {
                return
            } catch let apiError as ZhihuAPIError {
                let card = self.fallbackService.matchCard(for: query, rotateFromPracticalView: rotateFromPracticalView)
                self.currentCard = card
                self.lastSearchHits = []
                self.dataSourceStatus = .offlinePreset(
                    reason: apiError.userFacingReason,
                    needsConfig: apiError.needsConfiguration
                )
            } catch {
                let card = self.fallbackService.matchCard(for: query, rotateFromPracticalView: rotateFromPracticalView)
                self.currentCard = card
                self.lastSearchHits = []
                self.dataSourceStatus = .offlinePreset(
                    reason: "网络超时或不可达，已切换离线示例",
                    needsConfig: false
                )
            }
        }
    }
}
