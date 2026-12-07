import AppKit
import SwiftUI

/// 可获焦无边框毛玻璃面板（NSPanel 子类，重写 canBecomeKey=true 确保顶部输入框与追问框可打字）
@MainActor
public final class BreakthroughPanel: NSPanel {
    public var onEscapePressed: (() -> Void)?

    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { false }

    public override func cancelOperation(_ sender: Any?) {
        onEscapePressed?()
    }
}

@MainActor
public final class BreakthroughPanelController {
    /// 锚点展开方向：悬浮桌宠优先向上弹出，顶部胶囊固定向下展开
    public enum AnchorMode {
        case above
        case below
    }

    private var panel: BreakthroughPanel?
    private let coordinator: FlowCoordinator

    private static let panelWidth: CGFloat = BreakthroughPanelView.panelWidth
    private static let minPanelHeight: CGFloat = 280
    private static let fallbackPanelHeight: CGFloat = 460

    /// 记录最近一次锚点，供内容高度变化时原地重新贴合
    private var lastAnchorFrame: NSRect = .zero
    private var lastScreen: NSScreen?
    private var lastAnchorMode: AnchorMode = .above

    public init(coordinator: FlowCoordinator) {
        self.coordinator = coordinator
    }

    public var isVisible: Bool {
        panel?.isVisible ?? false
    }

    public func show(relativeTo petFrame: NSRect, on screen: NSScreen?, anchorMode: AnchorMode = .above) {
        lastAnchorFrame = petFrame
        lastScreen = screen
        lastAnchorMode = anchorMode

        if panel == nil {
            let created = BreakthroughPanel(
                contentRect: NSRect(x: 0, y: 0, width: Self.panelWidth, height: Self.fallbackPanelHeight),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            created.isFloatingPanel = true
            created.level = .floating
            created.backgroundColor = .clear
            created.isOpaque = false
            created.hasShadow = false
            created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            created.onEscapePressed = { [weak self] in
                self?.coordinator.closePanel()
            }

            let hosting = NSHostingController(rootView: BreakthroughPanelView(coordinator: coordinator))
            hosting.view.wantsLayer = true
            hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
            created.contentViewController = hosting
            self.panel = created
        }

        applyFittedFrame(animated: false)
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
    }

    public func hide() {
        panel?.orderOut(nil)
    }

    /// 内容高度变化（加载态 / 圆桌态 / 展开追问 / 空胶囊态切换）时重新贴合窗口尺寸
    public func relayout() {
        guard let panel, panel.isVisible else { return }
        // 等 SwiftUI 完成本次布局后再量取 fittingSize，避免测到旧高度
        DispatchQueue.main.async { [weak self] in
            self?.applyFittedFrame(animated: true)
        }
    }

    private func applyFittedFrame(animated: Bool) {
        guard let panel, let contentView = panel.contentViewController?.view else { return }

        contentView.invalidateIntrinsicContentSize()
        contentView.layoutSubtreeIfNeeded()

        let visibleFrame = (lastScreen ?? panel.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let fitted = contentView.fittingSize.height
        let maxHeight = max(Self.minPanelHeight, visibleFrame.height - 24)
        let rawHeight = fitted > 1 ? fitted : Self.fallbackPanelHeight
        let panelHeight = min(max(rawHeight, Self.minPanelHeight), maxHeight)

        let size = CGSize(width: Self.panelWidth, height: panelHeight)
        let origin = computeOrigin(
            petFrame: lastAnchorFrame,
            panelSize: size,
            visibleFrame: visibleFrame,
            anchorMode: lastAnchorMode
        )
        let targetFrame = NSRect(origin: origin, size: size)

        guard targetFrame != panel.frame else { return }

        if animated {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.allowsImplicitAnimation = true
                panel.setFrame(targetFrame, display: true, animate: false)
            }
        } else {
            panel.setFrame(targetFrame, display: true)
        }
    }

    /// `.above`：优先显示在桌宠正上方 12pt，上方不足时避让到左右侧；
    /// `.below`：从顶部胶囊正下方 10pt 居中向下展开。两种模式均强制钳制在屏幕安全区内。
    private func computeOrigin(
        petFrame: NSRect,
        panelSize: CGSize,
        visibleFrame: NSRect,
        anchorMode: AnchorMode
    ) -> CGPoint {
        let gap: CGFloat = 12
        let margin: CGFloat = 12

        if anchorMode == .below {
            let x = petFrame.midX - panelSize.width / 2
            let y = petFrame.minY - 10 - panelSize.height
            let maxX = max(visibleFrame.minX + margin, visibleFrame.maxX - panelSize.width - margin)
            let maxY = max(visibleFrame.minY + margin, visibleFrame.maxY - panelSize.height - margin)
            return CGPoint(
                x: min(max(x, visibleFrame.minX + margin), maxX),
                y: min(max(y, visibleFrame.minY + margin), maxY)
            )
        }

        var x = petFrame.midX - panelSize.width / 2
        var y = petFrame.maxY + gap

        if y + panelSize.height > visibleFrame.maxY - margin {
            // 上方空间不足，尝试放在桌宠左侧；若左侧也不够，放在右侧
            let leftX = petFrame.minX - panelSize.width - gap
            if leftX >= visibleFrame.minX + margin {
                x = leftX
            } else {
                x = petFrame.maxX + gap
            }
            y = petFrame.midY - panelSize.height / 2
        }

        let maxX = max(visibleFrame.minX + margin, visibleFrame.maxX - panelSize.width - margin)
        let maxY = max(visibleFrame.minY + margin, visibleFrame.maxY - panelSize.height - margin)
        let clampedX = min(max(x, visibleFrame.minX + margin), maxX)
        let clampedY = min(max(y, visibleFrame.minY + margin), maxY)
        return CGPoint(x: clampedX, y: clampedY)
    }
}
