import SwiftUI

/// 纯 SwiftUI 原生矢量「北极狐刘看山」角色：在尚未导入官方 PNG 切图时提供完整可交互动画兜底
public struct KanshanVectorAvatar: View {
    public let state: BuddyState
    public let hustleFrameToggle: Bool
    public let isCelebrating: Bool

    @State private var isBlinking = false
    @State private var breathing = false
    @State private var celebratingBounce = false

    public init(state: BuddyState, hustleFrameToggle: Bool, isCelebrating: Bool) {
        self.state = state
        self.hustleFrameToggle = hustleFrameToggle
        self.isCelebrating = isCelebrating
    }

    private var headTiltAngle: Double {
        if isCelebrating { return -6 }
        switch state {
        case .stuck, .thinking: return 12
        case .hustling: return hustleFrameToggle ? -3 : 3
        case .idle, .sprint: return 0
        }
    }

    public var body: some View {
        ZStack {
            // 底部微弱投影，增强悬浮立体感
            Ellipse()
                .fill(Color.black.opacity(0.14))
                .frame(width: 58, height: 10)
                .offset(y: 44)
                .scaleEffect(celebratingBounce ? 0.8 : 1.0)

            // 主体角色容器
            ZStack {
                // 身体与知乎蓝围巾
                bodyLayer

                // 头部（含尖耳朵、灵动眼睛、鼻尖与表情）
                headLayer
                    .rotationEffect(.degrees(headTiltAngle), anchor: .bottom)
                    .animation(.spring(response: 0.35, dampingFraction: 0.68), value: headTiltAngle)

                // 前爪（随敲击或动作变化）
                pawsLayer

                // 冲刺头带
                if state == .sprint && !isCelebrating {
                    sprintHeadband
                }

                // 卡壳 / 检索态放大镜
                if (state == .stuck || state == .thinking) && !isCelebrating {
                    magnifierBadge
                        .offset(x: 28, y: 12)
                        .rotationEffect(.degrees(breathing ? -6 : 4))
                }

                // 庆祝彩带粒子
                if isCelebrating {
                    celebrationParticles
                }
            }
            .offset(y: celebratingBounce ? -10 : (breathing && state == .idle ? -1.5 : 0))
            .animation(
                isCelebrating
                    ? .spring(response: 0.35, dampingFraction: 0.45).repeatForever(autoreverses: true)
                    : .easeInOut(duration: 1.8).repeatForever(autoreverses: true),
                value: celebratingBounce
            )
        }
        .frame(width: 104, height: 104)
        .onAppear {
            breathing = true
            celebratingBounce = isCelebrating
        }
        // 眨眼循环交给 .task：视图销毁或形态切换时自动取消，避免后台 Task 常驻
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3.6))
                guard !Task.isCancelled else { return }
                isBlinking = true
                try? await Task.sleep(for: .milliseconds(130))
                guard !Task.isCancelled else { return }
                isBlinking = false
            }
        }
        .onChange(of: isCelebrating) { _, newValue in
            celebratingBounce = newValue
        }
    }

    private var bodyLayer: some View {
        ZStack {
            // 身体椭圆
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.99), Color(white: 0.93)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.black.opacity(0.12), lineWidth: 1.2)
                )
                .frame(width: 52, height: 38)
                .offset(y: 23)

            // 标志性知乎蓝围巾
            Capsule(style: .continuous)
                .fill(KanshanTheme.zhihuBlue)
                .frame(width: 48, height: 12)
                .offset(y: 12)

            // 围巾垂尾
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(KanshanTheme.zhihuBlue.opacity(0.92))
                .frame(width: 11, height: 18)
                .rotationEffect(.degrees(10))
                .offset(x: 13, y: 21)
        }
    }

    private var headLayer: some View {
        ZStack {
            // 左右尖耳朵
            FoxEarShape()
                .fill(Color(white: 0.98))
                .overlay(FoxEarShape().stroke(Color.black.opacity(0.12), lineWidth: 1.2))
                .overlay(
                    FoxEarShape()
                        .fill(Color(red: 0.98, green: 0.78, blue: 0.80))
                        .scaleEffect(0.55)
                        .offset(y: 2)
                )
                .frame(width: 22, height: 26)
                .rotationEffect(.degrees(-16))
                .offset(x: -20, y: -26)

            FoxEarShape()
                .fill(Color(white: 0.98))
                .overlay(FoxEarShape().stroke(Color.black.opacity(0.12), lineWidth: 1.2))
                .overlay(
                    FoxEarShape()
                        .fill(Color(red: 0.98, green: 0.78, blue: 0.80))
                        .scaleEffect(0.55)
                        .offset(y: 2)
                )
                .frame(width: 22, height: 26)
                .rotationEffect(.degrees(16))
                .offset(x: 20, y: -26)

            // 圆润狐狸脸轮廓
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white, Color(white: 0.95)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .stroke(Color.black.opacity(0.13), lineWidth: 1.2)
                )
                .frame(width: 66, height: 50)
                .offset(y: -8)

            // 腮红
            Circle()
                .fill(Color.pink.opacity(0.18))
                .frame(width: 10, height: 6)
                .offset(x: -18, y: -1)
            Circle()
                .fill(Color.pink.opacity(0.18))
                .frame(width: 10, height: 6)
                .offset(x: 18, y: -1)

            // 双眼
            HStack(spacing: 18) {
                eyeView
                eyeView
            }
            .offset(y: -9)

            // 黑色小鼻尖
            Ellipse()
                .fill(Color(red: 0.14, green: 0.16, blue: 0.22))
                .frame(width: 7, height: 5)
                .offset(y: -2)
        }
    }

    @ViewBuilder
    private var eyeView: some View {
        if isCelebrating {
            // 开心弯弯眼
            ArcSmileShape()
                .stroke(Color(red: 0.14, green: 0.16, blue: 0.22), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                .frame(width: 9, height: 5)
        } else if isBlinking {
            Capsule()
                .fill(Color(red: 0.14, green: 0.16, blue: 0.22))
                .frame(width: 8, height: 2)
        } else if state == .hustling {
            // 专注凝视小圆眼
            ZStack {
                Circle()
                    .fill(Color(red: 0.12, green: 0.15, blue: 0.22))
                    .frame(width: 7, height: 7)
                Circle()
                    .fill(Color.white)
                    .frame(width: 2.2, height: 2.2)
                    .offset(x: 1.5, y: -1.5)
            }
        } else {
            ZStack {
                Circle()
                    .fill(Color(red: 0.14, green: 0.16, blue: 0.22))
                    .frame(width: 6.5, height: 6.5)
                Circle()
                    .fill(Color.white)
                    .frame(width: 2, height: 2)
                    .offset(x: 1.2, y: -1.2)
            }
        }
    }

    @ViewBuilder
    private var pawsLayer: some View {
        if isCelebrating {
            // 开心举起双手
            HStack(spacing: 42) {
                Capsule()
                    .fill(Color.white)
                    .overlay(Capsule().stroke(Color.black.opacity(0.14), lineWidth: 1))
                    .frame(width: 11, height: 18)
                    .rotationEffect(.degrees(-32))
                Capsule()
                    .fill(Color.white)
                    .overlay(Capsule().stroke(Color.black.opacity(0.14), lineWidth: 1))
                    .frame(width: 11, height: 18)
                    .rotationEffect(.degrees(32))
            }
            .offset(y: 4)
        } else if state == .hustling {
            // 左右小爪子交替拍击桌面
            HStack(spacing: 24) {
                Capsule()
                    .fill(Color.white)
                    .overlay(Capsule().stroke(Color.black.opacity(0.16), lineWidth: 1))
                    .frame(width: 13, height: 11)
                    .offset(y: hustleFrameToggle ? -5 : 2)
                Capsule()
                    .fill(Color.white)
                    .overlay(Capsule().stroke(Color.black.opacity(0.16), lineWidth: 1))
                    .frame(width: 13, height: 11)
                    .offset(y: hustleFrameToggle ? 2 : -5)
            }
            .offset(y: 34)
            .animation(.easeOut(duration: 0.08), value: hustleFrameToggle)
        } else {
            HStack(spacing: 22) {
                Capsule()
                    .fill(Color.white)
                    .overlay(Capsule().stroke(Color.black.opacity(0.14), lineWidth: 1))
                    .frame(width: 12, height: 10)
                Capsule()
                    .fill(Color.white)
                    .overlay(Capsule().stroke(Color.black.opacity(0.14), lineWidth: 1))
                    .frame(width: 12, height: 10)
            }
            .offset(y: 33)
        }
    }

    private var sprintHeadband: some View {
        Capsule()
            .fill(KanshanTheme.actionEmerald)
            .frame(width: 58, height: 6)
            .overlay(
                Text("GO")
                    .font(.system(size: 5.5, weight: .black))
                    .foregroundStyle(.white)
            )
            .offset(y: -22)
    }

    private var magnifierBadge: some View {
        ZStack {
            Circle()
                .fill(KanshanTheme.zhihuBlue.opacity(0.16))
                .frame(width: 20, height: 20)
            Circle()
                .stroke(KanshanTheme.zhihuBlue, lineWidth: 2.2)
                .frame(width: 16, height: 16)
            RoundedRectangle(cornerRadius: 1.5)
                .fill(KanshanTheme.zhihuBlue)
                .frame(width: 3, height: 10)
                .rotationEffect(.degrees(-42))
                .offset(x: 8, y: 8)
        }
    }

    private var celebrationParticles: some View {
        ZStack {
            Circle().fill(KanshanTheme.zhihuBlue).frame(width: 6, height: 6).offset(x: -36, y: -32)
            Circle().fill(KanshanTheme.actionEmerald).frame(width: 5, height: 5).offset(x: 36, y: -30)
            RoundedRectangle(cornerRadius: 1).fill(KanshanTheme.amberPulse).frame(width: 6, height: 3).rotationEffect(.degrees(30)).offset(x: -30, y: -42)
            RoundedRectangle(cornerRadius: 1).fill(Color.pink).frame(width: 6, height: 3).rotationEffect(.degrees(-25)).offset(x: 28, y: -44)
        }
    }
}

private struct FoxEarShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.maxX * 0.95, y: rect.midY * 0.6)
        )
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.midX, y: rect.minY),
            control: CGPoint(x: rect.maxX * 0.05, y: rect.midY * 0.6)
        )
        path.closeSubpath()
        return path
    }
}

private struct ArcSmileShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.midX, y: rect.minY)
        )
        return path
    }
}
