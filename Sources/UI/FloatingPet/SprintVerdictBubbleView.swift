import SwiftUI
import AppKit

/// 冲刺结束后的验证回流二选一气泡（✅ 已破局 / ❌ 还是卡住了）
public struct SprintVerdictBubbleView: View {
    public let onSolved: () -> Void
    public let onStillStuck: () -> Void

    public static let bubbleSize = CGSize(width: 238, height: 62)

    public init(onSolved: @escaping () -> Void, onStillStuck: @escaping () -> Void) {
        self.onSolved = onSolved
        self.onStillStuck = onStillStuck
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("这一步跑通了吗？")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 7) {
                Button(action: onSolved) {
                    Text("✅ 已破局")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(KanshanTheme.actionEmerald)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("记一次破局，撒花庆祝并让今日计数 +1")

                Button(action: onStillStuck) {
                    Text("❌ 还是卡住了")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(KanshanTheme.amberText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(KanshanTheme.amberPulse.opacity(0.16))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(KanshanTheme.amberPulse.opacity(0.42), lineWidth: 0.7)
                        )
                }
                .buttonStyle(.plain)
                .help("带着失败上下文自动开启第二轮深度排查")
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(width: Self.bubbleSize.width, height: Self.bubbleSize.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Color.white.opacity(0.2), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.18), radius: 14, y: 5)
    }
}

/// 承载验证回流气泡的轻量无边框面板（紧贴桌宠上方显示，不抢主窗口焦点）
@MainActor
public final class SprintVerdictPanelController {
    private var panel: NSPanel?
    private let coordinator: FlowCoordinator

    public init(coordinator: FlowCoordinator) {
        self.coordinator = coordinator
    }

    public func show(relativeTo petFrame: NSRect, on screen: NSScreen?) {
        let size = SprintVerdictBubbleView.bubbleSize

        if panel == nil {
            let created = NSPanel(
                contentRect: NSRect(origin: .zero, size: size),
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

            let hosting = NSHostingController(
                rootView: SprintVerdictBubbleView(
                    onSolved: { [weak self] in self?.coordinator.resolveSprintVerdict(.solved) },
                    onStillStuck: { [weak self] in self?.coordinator.resolveSprintVerdict(.stillStuck) }
                )
            )
            hosting.view.wantsLayer = true
            hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
            created.contentViewController = hosting
            self.panel = created
        }

        guard let panel else { return }

        let visibleFrame = (screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let margin: CGFloat = 12
        let gap: CGFloat = 8

        var x = petFrame.midX - size.width / 2
        var y = petFrame.maxY + gap
        if y + size.height > visibleFrame.maxY - margin {
            y = max(visibleFrame.minY + margin, petFrame.minY - size.height - gap)
        }
        let maxX = max(visibleFrame.minX + margin, visibleFrame.maxX - size.width - margin)
        x = min(max(x, visibleFrame.minX + margin), maxX)

        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }

    public func hide() {
        panel?.orderOut(nil)
    }
}
