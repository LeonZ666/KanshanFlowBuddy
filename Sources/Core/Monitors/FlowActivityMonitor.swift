import Foundation
import AppKit
import ApplicationServices

/// 纯净的行为节律状态评估器（独立于系统 API，方便单元测试覆盖）
public struct FlowRhythmEvaluator: Sendable {
    public var keyTimestamps: [TimeInterval] = []
    public var eventTimestamps: [TimeInterval] = []
    public var lastHustleTime: TimeInterval?

    public init() {}

    public mutating func recordKeystroke(at timestamp: TimeInterval) {
        keyTimestamps.append(timestamp)
        prune(now: timestamp)
    }

    public mutating func recordContextSignal(at timestamp: TimeInterval) {
        eventTimestamps.append(timestamp)
        prune(now: timestamp)
    }

    public mutating func prune(now: TimeInterval) {
        let cutoff = now - 180.0
        keyTimestamps.removeAll { $0 < cutoff }
        eventTimestamps.removeAll { $0 < cutoff }
    }

    public mutating func evaluateNextState(
        currentState: BuddyState,
        now: TimeInterval,
        isDemoSpeedEnabled: Bool
    ) -> BuddyState {
        prune(now: now)

        // 正在破局检索或 5 分钟冲刺时，不自动覆盖当前工作态
        if currentState == .thinking || currentState == .sprint {
            return currentState
        }

        let recent10sKeys = keyTimestamps.filter { now - $0 <= 10.0 }.count
        let hustleThreshold = isDemoSpeedEnabled ? 8 : 18
        if recent10sKeys >= hustleThreshold {
            lastHustleTime = now
            return .hustling
        }

        let stuckPauseThreshold: TimeInterval = isDemoSpeedEnabled ? 8.0 : 90.0
        if let lastHustle = lastHustleTime, now - lastHustle < 180.0 {
            let lastKey = keyTimestamps.last ?? 0
            let idleDuration = now - lastKey
            let recentSignals = eventTimestamps.filter { $0 >= lastHustle && $0 <= now }.count
            if idleDuration >= stuckPauseThreshold && recentSignals >= 2 {
                return .stuck
            }
        }

        // 若此前处于卡壳态但未被打断，保持卡壳提醒
        if currentState == .stuck {
            return .stuck
        }

        let recent30sKeys = keyTimestamps.filter { now - $0 <= 30.0 }.count
        if recent30sKeys < 10 {
            return .idle
        }

        return currentState
    }
}

/// 行为节律监听器：
/// 隐私铁律：绝不访问 NSEvent.characters / charactersIgnoringModifiers / keyCode，仅采集时间戳；
/// 后台绝不读取剪贴板正文，仅对比 changeCount。
@MainActor
public final class FlowActivityMonitor: ObservableObject {
    @Published public private(set) var isAccessibilityGranted: Bool = false
    @Published public private(set) var recentKeystrokePulseCount: Int = 0

    public var onEvaluatedState: ((BuddyState) -> Void)?
    public var onKeystrokePulse: (() -> Void)?

    private var evaluator = FlowRhythmEvaluator()
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var workspaceObserver: NSObjectProtocol?
    private var evalTimer: Timer?
    private var lastPasteboardChangeCount: Int
    private var isStarted = false

    private var currentStateProvider: () -> BuddyState
    private var demoSpeedProvider: () -> Bool

    public init(
        currentStateProvider: @escaping () -> BuddyState,
        demoSpeedProvider: @escaping () -> Bool
    ) {
        self.currentStateProvider = currentStateProvider
        self.demoSpeedProvider = demoSpeedProvider
        self.lastPasteboardChangeCount = NSPasteboard.general.changeCount
    }

    public func start() {
        guard !isStarted else { return }
        isStarted = true

        refreshAccessibilityStatus()

        // 仅在拥有辅助功能权限时接收其他 App 的全局敲击时间戳（绝不读取任何字符或按键码）
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleKeystrokeTimestamp()
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.handleKeystrokeTimestamp()
            }
            return event
        }

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evaluator.recordContextSignal(at: Date().timeIntervalSince1970)
                self?.evaluateNow()
            }
        }

        evalTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickSecond()
            }
        }
    }

    public func stop() {
        if let globalKeyMonitor {
            NSEvent.removeMonitor(globalKeyMonitor)
            self.globalKeyMonitor = nil
        }
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
            self.workspaceObserver = nil
        }
        evalTimer?.invalidate()
        evalTimer = nil
        isStarted = false
    }

    /// 检测辅助功能权限（不主动弹出系统授权对话框打扰用户）
    public func refreshAccessibilityStatus() {
        isAccessibilityGranted = AXIsProcessTrusted()
    }

    /// 引导用户在系统设置中开启辅助功能权限
    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func handleKeystrokeTimestamp() {
        let now = Date().timeIntervalSince1970
        evaluator.recordKeystroke(at: now)
        recentKeystrokePulseCount &+= 1
        onKeystrokePulse?()
        evaluateNow()
    }

    private func tickSecond() {
        refreshAccessibilityStatus()

        let currentCount = NSPasteboard.general.changeCount
        if currentCount != lastPasteboardChangeCount {
            lastPasteboardChangeCount = currentCount
            evaluator.recordContextSignal(at: Date().timeIntervalSince1970)
        }
        evaluateNow()
    }

    private func evaluateNow() {
        let now = Date().timeIntervalSince1970
        let current = currentStateProvider()
        let next = evaluator.evaluateNextState(
            currentState: current,
            now: now,
            isDemoSpeedEnabled: demoSpeedProvider()
        )
        if next != current {
            onEvaluatedState?(next)
        }
    }
}
