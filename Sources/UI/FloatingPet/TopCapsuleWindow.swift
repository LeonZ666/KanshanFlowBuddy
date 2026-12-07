import AppKit
import SwiftUI

/// 顶部通用灵动胶囊窗：贴主屏菜单栏正下方居中悬浮。
/// 不依赖 MacBook 物理刘海，外接显示器与所有 Mac 机型体验一致。
@MainActor
public final class TopCapsuleWindow: NSPanel {
    public var onCapsuleClicked: (() -> Void)?
    public var contextMenuProvider: (() -> NSMenu)?

    /// 常规尺寸与卡壳展宽尺寸
    public static let regularSize = CGSize(width: 156, height: 34)
    public static let stuckSize = CGSize(width: 210, height: 36)
    /// 画布额外留白，承载展宽动画与微光外扩，避免裁切
    public static let canvasSize = CGSize(width: 230, height: 44)
    /// 贴菜单栏下方的间距
    public static let topGap: CGFloat = 4

    public init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.canvasSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .statusBar
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = false
        ignoresMouseEvents = false
    }

    public override var canBecomeKey: Bool { false }
    public override var canBecomeMain: Bool { false }

    // 注意：这里刻意不重写 mouseUp。窗口级截获会吞掉 SwiftUI 按钮（如冲刺态的完成勾号），
    // 导致「点勾号」被误判为「点胶囊呼出圆桌」。呼出手势改由 TopCapsuleView 在
    // 非按钮区域用 onTapGesture 承担，按钮点击与右键菜单都能正常各自生效。

    public override func rightMouseDown(with event: NSEvent) {
        guard let menu = contextMenuProvider?(), let contentView else {
            super.rightMouseDown(with: event)
            return
        }
        NSMenu.popUpContextMenu(menu, with: event, for: contentView)
    }

    /// 重新吸附到目标屏幕顶部正中（菜单栏下方）
    public func snapToTop(of screen: NSScreen?) {
        let target = screen ?? NSScreen.main
        guard let visibleFrame = target?.visibleFrame else { return }
        let origin = CGPoint(
            x: visibleFrame.midX - Self.canvasSize.width / 2,
            y: visibleFrame.maxY - Self.canvasSize.height - Self.topGap
        )
        setFrameOrigin(origin)
    }

    /// 胶囊可视区域（供破局面板以此为锚点向下展开）
    public var capsuleVisualFrame: NSRect {
        let width = Self.stuckSize.width
        return NSRect(
            x: frame.midX - width / 2,
            y: frame.midY - Self.regularSize.height / 2,
            width: width,
            height: Self.regularSize.height
        )
    }
}

/// 顶部灵动胶囊内容视图：伴读静默点 / 赶工节律条 / 卡壳微光提示 / 冲刺倒计时
public struct TopCapsuleView: View {
    @ObservedObject public var coordinator: FlowCoordinator

    private let session: AssistantSession?

    @State private var pulseActive = false
    @State private var isHovering = false

    public init(coordinator: FlowCoordinator) {
        self.coordinator = coordinator
        self.session = nil
    }

    init(coordinator: FlowCoordinator, session: AssistantSession) {
        self.coordinator = coordinator
        self.session = session
    }

    private var isStuckHint: Bool {
        coordinator.buddyState == .stuck && !coordinator.isCelebrating
    }

    private var capsuleWidth: CGFloat {
        isStuckHint ? TopCapsuleWindow.stuckSize.width : TopCapsuleWindow.regularSize.width
    }

    private var capsuleHeight: CGFloat {
        isStuckHint ? TopCapsuleWindow.stuckSize.height : TopCapsuleWindow.regularSize.height
    }

    public var body: some View {
        HStack(spacing: 7) {
            if let session {
                AssistantCapsuleContent(session: session)
            } else {
                avatarCluster
                Spacer(minLength: 2)
                trailingCluster
            }
        }
        .padding(.horizontal, 9)
        .frame(width: capsuleWidth, height: capsuleHeight)
        .assistantGlassSurface(radius: capsuleHeight / 2, interactive: true)
        .overlay(
            Capsule()
                .stroke(
                    isStuckHint
                        ? KanshanTheme.zhihuBlue.opacity(pulseActive ? 0.55 : 0.28)
                        : Color.primary.opacity(isHovering ? 0.22 : 0.14),
                    lineWidth: 0.75
                )
        )
        // 卡壳时整条胶囊透出柔和知乎蓝微光，绝不弹大窗
        .shadow(
            color: isStuckHint
                ? KanshanTheme.zhihuBlue.opacity(pulseActive ? 0.38 : 0.16)
                : .black.opacity(0.16),
            radius: isStuckHint ? 12 : 7,
            y: 2
        )
        .animation(.spring(response: 0.34, dampingFraction: 0.78), value: isStuckHint)
        .animation(.easeInOut(duration: 1.6).repeatForever(autoreverses: true), value: pulseActive)
        .frame(width: TopCapsuleWindow.canvasSize.width, height: TopCapsuleWindow.canvasSize.height)
        .contentShape(Capsule())
        // 呼出手势绑定在胶囊本体（非按钮区域）。冲刺态的完成勾号是独立 Button，
        // 会优先消费自身点击，因此点勾号不会误开圆桌面板。
        .onTapGesture {
            coordinator.onCapsuleTapped?()
        }
        .onHover { isHovering = $0 }
        .onAppear { pulseActive = true }
        .help("点击或按 ⌥Space 打开看山语音助手")
    }

    private var avatarCluster: some View {
        ZStack(alignment: .topTrailing) {
            PetAvatarView(
                state: coordinator.buddyState,
                hustleFrameToggle: coordinator.hustleFrameToggle,
                isCelebrating: coordinator.isCelebrating,
                variant: .mini,
                artworkSize: 24,
                canvasSize: 24,
                showsStuckPulse: false
            )

            if isStuckHint {
                Circle()
                    .fill(KanshanTheme.zhihuBlue)
                    .frame(width: 5.5, height: 5.5)
                    .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 1))
                    .offset(x: 2, y: -1)
                    .opacity(pulseActive ? 1.0 : 0.45)
            }
        }
        .frame(width: 24, height: 24)
    }

    @ViewBuilder
    private var trailingCluster: some View {
        if coordinator.buddyState == .sprint && !coordinator.isCelebrating && !coordinator.isAwaitingSprintVerdict {
            sprintCluster
        } else if isStuckHint {
            Text("⌥Space 打开看山")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(KanshanTheme.zhihuBlue)
                .lineLimit(1)
                .fixedSize()
                .transition(.opacity)
        } else if coordinator.buddyState == .hustling {
            rhythmBars
        } else {
            idleDot
        }
    }

    /// 冲刺态：右侧直接切换为绿色等宽倒计时 + 提前完成勾号
    private var sprintCluster: some View {
        HStack(spacing: 5) {
            Text(coordinator.formattedSprintRemaining)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(KanshanTheme.actionEmerald)

            Button {
                coordinator.completeSprintEarly()
            } label: {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(KanshanTheme.actionEmerald)
            }
            .buttonStyle(.plain)
            .help("提前完成这 1 步")
        }
        .transition(.opacity)
    }

    /// 赶工态：4 根极简声波式打字节律律动条，零遮挡工作窗口
    private var rhythmBars: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<4, id: \.self) { index in
                Capsule()
                    .fill(KanshanTheme.zhihuBlue.opacity(0.85))
                    .frame(width: 2.5, height: barHeight(index))
                    .animation(.easeOut(duration: 0.13), value: coordinator.hustleFrameToggle)
            }
        }
        .frame(height: 16)
        .transition(.opacity)
    }

    /// 伴读态：一个极弱的呼吸静默点
    private var idleDot: some View {
        Circle()
            .fill(Color.primary.opacity(0.28))
            .frame(width: 5, height: 5)
            .scaleEffect(pulseActive ? 1.0 : 0.72)
            .transition(.opacity)
    }

    /// 由击键脉冲驱动的伪随机条高，避免整齐跳动显得机械
    private func barHeight(_ index: Int) -> CGFloat {
        let phase = coordinator.hustleFrameToggle ? 1 : 0
        let pattern: [[CGFloat]] = [
            [6, 13, 8, 15],
            [14, 7, 15, 9]
        ]
        return pattern[phase][index]
    }
}

private struct AssistantCapsuleContent: View {
    @ObservedObject var session: AssistantSession

    var body: some View {
        LivingKanshanView(activity: session.petActivity, size: 24, miniature: true)
        Spacer(minLength: 4)
        if session.phase != .idle {
            Text(session.phase.rawValue)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        } else {
            Circle().fill(.secondary.opacity(0.35)).frame(width: 5, height: 5)
                .accessibilityHidden(true)
        }
    }
}
