import SwiftUI
import AppKit

/// 自动素材检测容器：优先加载 Assets.xcassets/KanshanStates/ 中的官方刘看山 PNG，缺失时无缝回退矢量角色
public struct PetAvatarView: View {
    /// 渲染变体：悬浮桌宠用全身帧，顶部胶囊用头部特写帧（28pt 下仍可辨识）
    public enum Variant {
        case full
        case mini

        var assetPrefix: String {
            switch self {
            case .full: return "kanshan_"
            case .mini: return "kanshan_mini_"
            }
        }
    }

    public let state: BuddyState
    public let hustleFrameToggle: Bool
    public let isCelebrating: Bool
    public let variant: Variant
    /// 角色绘制边长（全身默认 104pt，胶囊 mini 建议 24pt）
    public let artworkSize: CGFloat
    /// 画布边长（全身 140pt 需为呼吸灯留出定位空间；mini 与 artworkSize 一致）
    public let canvasSize: CGFloat
    /// 是否绘制卡壳呼吸微光（胶囊形态由胶囊自身绘制微光，这里关闭避免重复）
    public let showsStuckPulse: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var idleAltFrame = false
    @State private var pulseActive = false

    public init(
        state: BuddyState,
        hustleFrameToggle: Bool,
        isCelebrating: Bool,
        variant: Variant = .full,
        artworkSize: CGFloat = 104,
        canvasSize: CGFloat = 140,
        showsStuckPulse: Bool = true
    ) {
        self.state = state
        self.hustleFrameToggle = hustleFrameToggle
        self.isCelebrating = isCelebrating
        self.variant = variant
        self.artworkSize = artworkSize
        self.canvasSize = canvasSize
        self.showsStuckPulse = showsStuckPulse
    }

    /// 当前状态对应的素材名（不含 mini / 全身前缀差异）
    private var frameSuffix: String {
        if isCelebrating { return "celebrate_01" }
        switch state {
        case .idle:
            return idleAltFrame ? "idle_02" : "idle_01"
        case .hustling:
            return hustleFrameToggle ? "hustle_02" : "hustle_01"
        case .stuck, .thinking:
            return "stuck_01"
        case .sprint:
            return "sprint_01"
        }
    }

    private var candidateAssetName: String {
        variant.assetPrefix + frameSuffix
    }

    private func loadOfficialImage(named name: String) -> NSImage? {
        if let namespaced = NSImage(named: "KanshanStates/\(name)") {
            return namespaced
        }
        return NSImage(named: name)
    }

    public var body: some View {
        ZStack {
            if let officialImage = loadOfficialImage(named: candidateAssetName) {
                Image(nsImage: officialImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: artworkSize, height: artworkSize)
                    // 赶工态随击键脉冲轻微起伏，官方帧切换之外再补一层节律手感
                    .scaleEffect(state == .hustling && hustleFrameToggle ? 1.03 : 1.0)
                    .animation(.easeOut(duration: 0.09), value: hustleFrameToggle)
            } else {
                // 官方素材缺失时无缝回退纯 SwiftUI 矢量刘看山，保证零黑屏零破图
                KanshanVectorAvatar(
                    state: state,
                    hustleFrameToggle: hustleFrameToggle,
                    isCelebrating: isCelebrating
                )
                .frame(width: artworkSize, height: artworkSize)
                .scaleEffect(variant == .mini ? 1.35 : 1.0)
                .clipped()
            }

            // 卡壳态右上肩知乎蓝呼吸提示微光圆点（仅全身形态、.stuck 且非庆祝态显示）
            if showsStuckPulse && state == .stuck && !isCelebrating {
                // 官方卡壳帧的头部朝右上，微光点需再外移一点，避免压住刘看山标志性的黑鼻子
                stuckPulseDot
                    .position(x: canvasSize * 0.814, y: canvasSize * 0.171)
                    .animation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true), value: pulseActive)
            }
        }
        .frame(width: canvasSize, height: canvasSize)
        .contentShape(Rectangle())
        .onAppear {
            pulseActive = !reduceMotion
        }
        // 用 .task 承载空闲帧循环：视图销毁或形态切换时由 SwiftUI 自动取消，
        // 避免 onAppear 里手写 Task 在视图切换后变成永远跑不完的后台循环。
        .task(id: reduceMotion) {
            guard !reduceMotion else { idleAltFrame = false; return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4.0))
                guard !Task.isCancelled else { return }
                idleAltFrame.toggle()
            }
        }
    }

    private var stuckPulseDot: some View {
        ZStack {
            Circle()
                .fill(KanshanTheme.zhihuBlue.opacity(0.32))
                .frame(width: 22, height: 22)
                .scaleEffect(pulseActive ? 1.35 : 0.85)
                .opacity(pulseActive ? 0.25 : 0.75)

            Circle()
                .fill(
                    LinearGradient(
                        colors: [KanshanTheme.zhihuBlue, KanshanTheme.amberPulse.opacity(0.85)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 11, height: 11)
                .overlay(Circle().stroke(Color.white.opacity(0.9), lineWidth: 1.5))
        }
    }
}

/// Visual-only reactions. This view never opens a session or starts audio.
@MainActor
struct LivingKanshanView: View {
    enum Activity: Equatable {
        case resting, listening, thinking, speaking, paused
    }

    private enum Motion: String, CaseIterable {
        case greet
        case focus

        @MainActor static let images: [Motion: NSImage] = Dictionary(uniqueKeysWithValues: allCases.compactMap { clip in
            guard let url = Bundle.main.url(forResource: clip.rawValue, withExtension: "gif"),
                  let image = NSImage(contentsOf: url) else { return nil }
            return (clip, image)
        })
    }

    let activity: Activity
    let size: CGFloat
    var miniature = false
    var active = true
    var respondsToPointer = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var attention: KanshanPointerAttention?
    @State private var blink = false
    @State private var contactPressure: CGFloat = 0
    @State private var contactSequence = 0

    var body: some View {
        Group {
            if active, !reduceMotion, !miniature, let clip, let image = Motion.images[clip] {
                AnimatedKanshanImage(image: image, size: size)
                    .frame(width: size, height: size)
                    .clipped()
            } else if activity == .resting, !miniature {
                PointerGazeAvatar(size: size, direction: attention?.direction ?? .zero,
                                  pressure: contactPressure, blink: blink)
            } else {
                PetAvatarView(state: pose, hustleFrameToggle: false, isCelebrating: false,
                              variant: miniature ? .mini : .full,
                              artworkSize: size, canvasSize: size, showsStuckPulse: false)
            }
        }
        .accessibilityHidden(true)
        .frame(width: size, height: size)
        .rotationEffect(.degrees(miniature ? Double(attention?.direction.width ?? 0) * 3 : 0), anchor: .bottom)
        .scaleEffect(y: activity == .listening && !reduceMotion ? 1.04 : 1, anchor: .bottom)
        .animation(.easeOut(duration: 0.18), value: attention?.direction)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: activity)
        .background {
            if active && respondsToPointer && !reduceMotion && activity == .resting {
                KanshanPointerTracking(size: size) { update in
                    let enteredContact = update?.contact == true && attention?.contact != true
                    attention = update
                    if enteredContact {
                        contactPressure = 0
                        contactSequence += 1
                        withAnimation(.easeOut(duration: 0.13)) { contactPressure = 1 }
                    }
                }
                .frame(width: size, height: size)
            }
        }
        .task(id: active && !reduceMotion && activity == .resting && !miniature) {
            guard active, !reduceMotion, activity == .resting, !miniature else {
                blink = false
                return
            }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(6))
                    guard attention == nil else { continue }
                    withAnimation(.easeInOut(duration: 0.08)) { blink = true }
                    try await Task.sleep(for: .milliseconds(115))
                    withAnimation(.easeInOut(duration: 0.10)) { blink = false }
                } catch { return }
            }
        }
        .task(id: contactSequence) {
            guard contactPressure > 0 else { return }
            do { try await Task.sleep(for: .milliseconds(240)) } catch { return }
            withAnimation(.easeInOut(duration: 0.26)) { contactPressure = 0 }
        }
        .onChange(of: activity) { _, _ in resetPointer() }
        .onChange(of: active) { _, visible in
            if !visible { resetPointer() }
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { resetPointer() }
        }
    }

    private func resetPointer() {
        attention = nil
        contactPressure = 0
        blink = false
    }

    private var clip: Motion? {
        switch activity {
        case .resting: nil
        case .thinking: .focus
        case .speaking: .greet
        case .listening, .paused: nil
        }
    }

    private var pose: BuddyState {
        switch activity {
        case .resting: .idle
        case .listening: .hustling
        case .thinking: .thinking
        case .speaking: .sprint
        case .paused: .idle
        }
    }
}

private struct PointerGazeAvatar: View {
    let size: CGFloat
    let direction: CGSize
    let pressure: CGFloat
    let blink: Bool

    var body: some View {
        if let layers = KanshanArtworkRig.resting {
            ZStack {
                sprite(layers.body)
                sprite(layers.eyes)
                    .scaleEffect(x: 1, y: blink ? 0.20 : 1,
                                 anchor: UnitPoint(x: layers.eye.x, y: layers.eye.y))
                    .offset(x: direction.width * size * 0.012, y: direction.height * size * 0.009)
                sprite(layers.paw)
                    .rotationEffect(.degrees(Double(pressure) * 11),
                                    anchor: UnitPoint(x: layers.joint.x, y: layers.joint.y))
            }
        } else {
            Image("KanshanStates/kanshan_idle_01")
                .resizable().scaledToFit()
                .frame(width: size, height: size)
        }
    }

    private func sprite(_ image: CGImage) -> some View {
        Image(decorative: image, scale: 1)
            .resizable().scaledToFit()
            .frame(width: size, height: size)
    }
}

private struct KanshanPointerAttention: Equatable {
    let direction: CGSize
    let contact: Bool
}

private struct KanshanPointerTracking: NSViewRepresentable {
    let size: CGFloat
    let onChange: (KanshanPointerAttention?) -> Void

    func makeNSView(context: Context) -> TrackingView {
        let view = TrackingView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        view.onChange = onChange
        return view
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: TrackingView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }
    func updateNSView(_ view: TrackingView, context: Context) { view.onChange = onChange }
    static func dismantleNSView(_ view: TrackingView, coordinator: ()) { view.stop() }

    final class TrackingView: NSView {
        var onChange: ((KanshanPointerAttention?) -> Void)?
        private var timer: Timer?
        private var previous: KanshanPointerAttention?
        private var pointerMonitor: Any?
        private var lastPhysicalPoint: NSPoint?
        private var windowEventPoint: NSPoint?

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            pointerMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .leftMouseDragged]) { [weak self] event in
                MainActor.assumeIsolated {
                    if let self, let window = self.window, event.windowNumber == window.windowNumber {
                        self.lastPhysicalPoint = NSEvent.mouseLocation
                        self.windowEventPoint = window.convertPoint(toScreen: event.locationInWindow)
                        self.sample()
                    }
                }
                return event
            }
            let timer = Timer(timeInterval: 1.0 / 25, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.sample() }
            }
            timer.tolerance = 0.012
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }

        func stop() {
            timer?.invalidate()
            timer = nil
            if let pointerMonitor {
                NSEvent.removeMonitor(pointerMonitor)
                self.pointerMonitor = nil
            }
            windowEventPoint = nil
            lastPhysicalPoint = nil
            previous = nil
        }

        private func sample() {
            guard let window, window.isVisible, !NSApp.isHidden, !bounds.isEmpty else { return }
            let physicalPoint = NSEvent.mouseLocation
            if let lastPhysicalPoint, hypot(physicalPoint.x - lastPhysicalPoint.x, physicalPoint.y - lastPhysicalPoint.y) > 1 {
                windowEventPoint = nil
            }
            let windowPoint = windowEventPoint.map { window.convertPoint(fromScreen: $0) }
                ?? window.mouseLocationOutsideOfEventStream
            let local = convert(windowPoint, from: nil)
            let x = (local.x - bounds.midX) / bounds.width
            let y = (local.y - bounds.midY) / bounds.height
            let distance = hypot(x, y)
            let next: KanshanPointerAttention?
            if distance <= 1.2 {
                let direction = CGSize(width: quantize((x + 0.055) * 2.0),
                                       height: quantize((y + 0.187) * 1.75))
                let touching = previous?.contact == true
                let bodyX = (x - 0.015) / (touching ? 0.38 : 0.34)
                let bodyY = y / (touching ? 0.49 : 0.46)
                next = KanshanPointerAttention(direction: direction, contact: hypot(bodyX, bodyY) <= 1)
            } else {
                next = nil
            }
            guard next != previous else { return }
            previous = next
            onChange?(next)
        }

        private func quantize(_ value: CGFloat) -> CGFloat {
            (min(1, max(-1, value)) * 24).rounded() / 24
        }
    }
}

private struct AnimatedKanshanImage: NSViewRepresentable {
    final class PassiveImageView: NSImageView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    let image: NSImage
    let size: CGFloat

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSImageView, context: Context) -> CGSize? {
        CGSize(width: size, height: size)
    }

    func makeNSView(context: Context) -> NSImageView {
        let view = PassiveImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.image = image
        view.animates = true
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) {
        if view.image !== image { view.image = image }
    }

    static func dismantleNSView(_ view: NSImageView, coordinator: ()) {
        view.animates = false
    }
}
