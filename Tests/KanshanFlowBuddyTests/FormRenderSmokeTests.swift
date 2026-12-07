import XCTest
import SwiftUI
import AppKit
@testable import KanshanFlowBuddy

/// 双形态离屏渲染冒烟测试：校验「自由悬浮桌宠」与「顶部灵动胶囊」在各状态下
/// 都能真实出图且尺寸符合规范，可捕捉 SwiftUI 布局回归与官方素材漏打包。
///
/// 需要人工核对视觉时，设置环境变量 `KANSHAN_DUMP_RENDERS=1` 运行，
/// PNG 会落在临时目录并打印路径；默认不写文件。
final class FormRenderSmokeTests: XCTestCase {

    private var dumpDirectory: URL? {
        guard ProcessInfo.processInfo.environment["KANSHAN_DUMP_RENDERS"] == "1" else { return nil }
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("kanshan_render", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// 渲染并断言出图成功；返回实际像素尺寸供调用方校验
    @MainActor
    private func render<V: View>(_ view: V, name: String, size: CGSize, dumpTo dir: URL?) -> CGSize? {
        let renderer = ImageRenderer(
            content: view
                .frame(width: size.width, height: size.height)
                .background(Color(white: 0.82))
        )
        renderer.scale = 3.0

        guard let nsImage = renderer.nsImage else {
            XCTFail("渲染失败（返回空图）: \(name)")
            return nil
        }
        if let dir,
           let tiff = nsImage.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: dir.appendingPathComponent("\(name).png"))
        }
        return nsImage.size
    }

    /// 顶部灵动胶囊：五态均可出图，且画布尺寸锁定规范值
    @MainActor
    func testTopCapsuleRendersInAllStates() {
        let dir = dumpDirectory
        let coordinator = FlowCoordinator()
        let canvas = TopCapsuleWindow.canvasSize

        let cases: [(BuddyState, String)] = [
            (.idle, "idle"), (.hustling, "hustling"), (.stuck, "stuck"), (.sprint, "sprint")
        ]
        for (state, label) in cases {
            coordinator.buddyState = state
            coordinator.sprintRemainingSeconds = 299
            guard let rendered = render(
                TopCapsuleView(coordinator: coordinator),
                name: "capsule_\(label)",
                size: canvas,
                dumpTo: dir
            ) else { continue }
            XCTAssertEqual(rendered.width, canvas.width, accuracy: 1.0, "胶囊 \(label) 宽度偏离规范")
            XCTAssertEqual(rendered.height, canvas.height, accuracy: 1.0, "胶囊 \(label) 高度偏离规范")
        }

        coordinator.buddyState = .idle
        coordinator.isCelebrating = true
        XCTAssertNotNil(
            render(TopCapsuleView(coordinator: coordinator), name: "capsule_celebrate",
                   size: canvas, dumpTo: dir)
        )

        if let dir { print("RENDER_OUT_DIR=\(dir.path)") }
    }

    /// 自由悬浮桌宠：含卡壳呼吸灯、冲刺倒计时胶囊与庆祝态均可出图
    @MainActor
    func testFloatingPetRendersInAllStates() {
        let dir = dumpDirectory
        let coordinator = FlowCoordinator()
        let canvas = CGSize(width: 140, height: 164)

        for (state, label) in [(BuddyState.idle, "idle"), (.stuck, "stuck"), (.sprint, "sprint")] {
            coordinator.buddyState = state
            guard let rendered = render(
                PetFloatingContainerView(coordinator: coordinator),
                name: "pet_\(label)",
                size: canvas,
                dumpTo: dir
            ) else { continue }
            XCTAssertEqual(rendered.width, canvas.width, accuracy: 1.0, "桌宠 \(label) 宽度偏离规范")
            XCTAssertEqual(rendered.height, canvas.height, accuracy: 1.0, "桌宠 \(label) 高度偏离规范")
        }

        coordinator.buddyState = .idle
        coordinator.isCelebrating = true
        XCTAssertNotNil(
            render(PetFloatingContainerView(coordinator: coordinator), name: "pet_celebrate",
                   size: canvas, dumpTo: dir)
        )
    }

    /// 破局圆桌面板宽度必须锁定 380pt
    @MainActor
    func testRoundtablePanelRendersAtSpecWidth() throws {
        let coordinator = FlowCoordinator()
        coordinator.inputQuery = "NSPanel 无法获焦"
        coordinator.currentCard = BreakthroughCard(
            problemSummary: "无边框悬浮窗无法获焦",
            practicalView: "改用 NSPanel 子类并重写 canBecomeKey=true。",
            skepticView: "别开 isMovableByWindowBackground，它会吞掉按钮点击。",
            sourceTitle: "macOS 悬浮窗踩坑复盘",
            sourceURL: "https://www.zhihu.com/question/123",
            microAction: "加一行 canBecomeKey 并重跑验证。",
            kanshanRemark: "窗口不当 Key，光标自然不理你。"
        )

        let rendered = try XCTUnwrap(render(
            BreakthroughPanelView(coordinator: coordinator),
            name: "panel_roundtable",
            size: CGSize(width: BreakthroughPanelView.panelWidth, height: 520),
            dumpTo: dumpDirectory
        ))
        XCTAssertEqual(rendered.width, BreakthroughPanelView.panelWidth, accuracy: 1.0)
    }
}
