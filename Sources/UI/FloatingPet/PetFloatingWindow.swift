import AppKit
import SwiftUI

/// 140×140pt 无边框透明置顶悬浮窗：精确用 4pt 阈值区分拖拽与单击，支持右键菜单
@MainActor
public final class PetFloatingWindow: NSPanel {
    public var onPetClicked: (() -> Void)?
    public var onPositionChanged: ((CGPoint) -> Void)?
    public var contextMenuProvider: (() -> NSMenu)?

    private var dragStartScreenPoint: CGPoint?
    private var windowStartOrigin: CGPoint?
    private var didDragExceedThreshold = false

    public init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = false
        acceptsMouseMovedEvents = true
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    public override func mouseDown(with event: NSEvent) {
        dragStartScreenPoint = NSEvent.mouseLocation
        windowStartOrigin = frame.origin
        didDragExceedThreshold = false
    }

    public override func mouseDragged(with event: NSEvent) {
        guard let startMouse = dragStartScreenPoint,
              let startOrigin = windowStartOrigin else { return }

        let currentMouse = NSEvent.mouseLocation
        let dx = currentMouse.x - startMouse.x
        let dy = currentMouse.y - startMouse.y

        if hypot(dx, dy) >= 4.0 {
            didDragExceedThreshold = true
        }

        if didDragExceedThreshold {
            var targetOrigin = CGPoint(x: startOrigin.x + dx, y: startOrigin.y + dy)
            if let screenFrame = (screen ?? NSScreen.main)?.visibleFrame {
                targetOrigin.x = min(max(targetOrigin.x, screenFrame.minX), screenFrame.maxX - frame.width)
                targetOrigin.y = min(max(targetOrigin.y, screenFrame.minY), screenFrame.maxY - frame.height)
            }
            setFrameOrigin(targetOrigin)
            onPositionChanged?(targetOrigin)
        }
    }

    public override func mouseUp(with event: NSEvent) {
        if !didDragExceedThreshold {
            onPetClicked?()
        }
        dragStartScreenPoint = nil
        windowStartOrigin = nil
        didDragExceedThreshold = false
    }

    public override func rightMouseDown(with event: NSEvent) {
        guard let menu = contextMenuProvider?(), let contentView else {
            super.rightMouseDown(with: event)
            return
        }
        NSMenu.popUpContextMenu(menu, with: event, for: contentView)
    }
}

struct AssistantFloatingPetView: View {
    @ObservedObject var session: AssistantSession
    @ObservedObject var preferences: AppPreferences

    var body: some View {
        LivingKanshanView(activity: session.petActivity, size: 126,
                          active: preferences.petDisplayMode == .floatingPet)
            .frame(width: 140, height: 164, alignment: .bottom)
            .accessibilityLabel("看山")
    }
}

/// 承载桌宠本体与冲刺胶囊的组合视图
public struct PetFloatingContainerView: View {
    @ObservedObject public var coordinator: FlowCoordinator

    public init(coordinator: FlowCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        ZStack(alignment: .top) {
            PetAvatarView(
                state: coordinator.buddyState,
                hustleFrameToggle: coordinator.hustleFrameToggle,
                isCelebrating: coordinator.isCelebrating
            )
            .padding(.top, 24)

            if coordinator.buddyState == .sprint && !coordinator.isCelebrating && !coordinator.isAwaitingSprintVerdict {
                SprintMiniBadgeView(
                    formattedRemaining: coordinator.formattedSprintRemaining,
                    onCompleteEarly: { coordinator.completeSprintEarly() }
                )
                .padding(.top, 2)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: 140, height: 164)
        .background(Color.clear)
    }
}
