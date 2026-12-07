import SwiftUI

/// 5 分钟微行动悬浮倒计时胶囊（96×28pt，桌宠头顶上方悬浮显示）
public struct SprintMiniBadgeView: View {
    public let formattedRemaining: String
    public let onCompleteEarly: () -> Void

    @State private var dotPulse = false

    public init(formattedRemaining: String, onCompleteEarly: @escaping () -> Void) {
        self.formattedRemaining = formattedRemaining
        self.onCompleteEarly = onCompleteEarly
    }

    public var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(KanshanTheme.actionEmerald)
                .frame(width: 6, height: 6)
                .scaleEffect(dotPulse ? 1.35 : 0.85)
                .animation(.easeInOut(duration: 1.0).repeatForever(autoreverses: true), value: dotPulse)

            Text(formattedRemaining)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.primary)

            Button(action: onCompleteEarly) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(KanshanTheme.actionEmerald)
            }
            .buttonStyle(.plain)
            .help("提前完成这 1 步")
        }
        .padding(.horizontal, 10)
        .frame(width: 102, height: 28)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule()
                .stroke(Color.primary.opacity(0.14), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
        .onAppear { dotPulse = true }
    }
}
