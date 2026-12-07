import SwiftUI
import AppKit

/// Light / Dark 自适应色彩与字体规范（对齐 02_UIUX 规范）
public enum KanshanTheme {
    static let sectionSpacing: CGFloat = 18
    static let controlSpacing: CGFloat = 10
    static let controlHeight: CGFloat = 36
    static let controlRadius: CGFloat = 12
    static let panelInset: CGFloat = 22
    static let panelRadius: CGFloat = 22
    static let titlebarInset: CGFloat = 24
    static let settingsSidebarWidth: CGFloat = 174
    static let settingsMinWidth: CGFloat = 640
    static let settingsMinHeight: CGFloat = 430
    static let settingsWindowSize = NSSize(width: 690, height: 470)

    public static let zhihuBlue = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0x3B / 255.0, green: 0x82 / 255.0, blue: 0xF6 / 255.0, alpha: 1.0)
            : NSColor(srgbRed: 0x17 / 255.0, green: 0x72 / 255.0, blue: 0xF6 / 255.0, alpha: 1.0)
    })

    public static let actionEmerald = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0x10 / 255.0, green: 0xB9 / 255.0, blue: 0x81 / 255.0, alpha: 1.0)
            : NSColor(srgbRed: 0x05 / 255.0, green: 0x96 / 255.0, blue: 0x69 / 255.0, alpha: 1.0)
    })

    /// 泼冷水派 / 警示暖色主色：用于浅底、描边、呼吸点等大色块（规范值 #F59E0B）
    public static let amberPulse = Color(red: 0xF5 / 255.0, green: 0x9E / 255.0, blue: 0x0B / 255.0)

    /// 暖色小字专用：#F59E0B 在浅色模式白底上对比度不足（约 2.1:1），
    /// 故 10~12pt 文案改用加深琥珀；深色模式下反向提亮，保证两种外观均可读。
    public static let amberText = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0xFB / 255.0, green: 0xBF / 255.0, blue: 0x24 / 255.0, alpha: 1.0)
            : NSColor(srgbRed: 0xB4 / 255.0, green: 0x53 / 255.0, blue: 0x09 / 255.0, alpha: 1.0)
    })

    public static let cardSubSurface = Color.primary.opacity(0.04)
    public static let cardSubBorder = Color.primary.opacity(0.10)
}


struct KanshanWindowBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(
                colors: [KanshanTheme.zhihuBlue.opacity(colorScheme == .dark ? 0.23 : 0.14), .clear],
                center: .topLeading, startRadius: 24, endRadius: 490
            )
            RadialGradient(
                colors: [Color.purple.opacity(colorScheme == .dark ? 0.12 : 0.08), .clear],
                center: .bottomTrailing, startRadius: 0, endRadius: 365
            )
        }
        .ignoresSafeArea()
    }
}
