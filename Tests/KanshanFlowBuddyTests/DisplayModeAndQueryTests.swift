import XCTest
import AppKit
@testable import KanshanFlowBuddy

/// 覆盖双形态显示模式持久化、检索词提炼与官方素材命名约定
final class DisplayModeAndQueryTests: XCTestCase {

    // MARK: - 双形态显示模式

    func testPetDisplayModeHasBothFormsAndStableRawValues() {
        XCTAssertEqual(PetDisplayMode.allCases.count, 2)
        XCTAssertEqual(PetDisplayMode.floatingPet.rawValue, "floatingPet")
        XCTAssertEqual(PetDisplayMode.topCapsule.rawValue, "topCapsule")
        XCTAssertFalse(PetDisplayMode.floatingPet.displayName.isEmpty)
        XCTAssertFalse(PetDisplayMode.topCapsule.displayName.isEmpty)
    }

    @MainActor
    func testDisplayModeDefaultsToFloatingPetAndPersists() {
        let suite = "kanshan.tests.displaymode.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = AppPreferences(defaults: defaults)
        XCTAssertEqual(first.petDisplayMode, .floatingPet, "默认应为自由悬浮桌宠")

        first.petDisplayMode = .topCapsule

        // 重新构造一次，验证确实落盘
        let reloaded = AppPreferences(defaults: defaults)
        XCTAssertEqual(reloaded.petDisplayMode, .topCapsule)
    }

    @MainActor
    func testDisplayModeFallsBackOnCorruptedStoredValue() {
        let suite = "kanshan.tests.displaymode.bad.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        defaults.set("notAValidMode", forKey: "kanshan.petDisplayMode")
        let prefs = AppPreferences(defaults: defaults)
        XCTAssertEqual(prefs.petDisplayMode, .floatingPet, "非法值必须安全回退，不得崩溃")
    }

    // MARK: - 顶部胶囊尺寸规范

    @MainActor
    func testTopCapsuleSizeSpec() {
        XCTAssertEqual(TopCapsuleWindow.regularSize.width, 156)
        XCTAssertEqual(TopCapsuleWindow.regularSize.height, 34)
        // 卡壳态仅微微展宽，不得突变成大窗
        XCTAssertGreaterThan(TopCapsuleWindow.stuckSize.width, TopCapsuleWindow.regularSize.width)
        XCTAssertLessThan(TopCapsuleWindow.stuckSize.width, TopCapsuleWindow.regularSize.width * 1.5)
        // 画布需比胶囊本体更大，容纳展宽动画与微光外扩
        XCTAssertGreaterThanOrEqual(TopCapsuleWindow.canvasSize.width, TopCapsuleWindow.stuckSize.width)
        XCTAssertGreaterThanOrEqual(TopCapsuleWindow.canvasSize.height, TopCapsuleWindow.stuckSize.height)
    }

    // MARK: - 检索词提炼

    func testStripsXcodeDiagnosticPrefixAndPaths() {
        let raw = "/Users/me/Dev/Kanshan/Sources/UI/PanelView.swift:42:17: error: cannot find 'canBecomeKey' in scope"
        let refined = QueryRefiner.refineForZhihuSearch(raw)

        XCTAssertFalse(refined.contains("/Users/"), "绝对路径必须被清理")
        XCTAssertFalse(refined.contains("42:17"), "行列号必须被清理")
        XCTAssertFalse(refined.isEmpty)
        XCTAssertLessThanOrEqual(refined.count, QueryRefiner.maxQueryLength)
    }

    func testStripsMemoryAddressAndUUID() {
        let raw = "crash at 0x00007ff81c2d4a10 session 3F2504E0-4F89-11D3-9A0C-0305E82C3301 无法继续"
        let refined = QueryRefiner.refineForZhihuSearch(raw)

        XCTAssertFalse(refined.contains("0x00007ff81c2d4a10"))
        XCTAssertFalse(refined.contains("3F2504E0"))
    }

    func testPicksErrorLineFromMultilineStack() {
        let raw = """
        Build target KanshanFlowBuddy
        Compiling FlowCoordinator.swift
        error: value of type 'FlowCoordinator' has no member 'followUps'
        note: did you mean 'followUp'?
        """
        let refined = QueryRefiner.refineForZhihuSearch(raw)
        XCTAssertTrue(refined.contains("error") || refined.contains("FlowCoordinator"),
                      "多行堆栈应优先取报错行，实际: \(refined)")
    }

    /// 截断不得把 ASCII 标识符切成两半
    func testClampDoesNotSplitAsciiWords() {
        let text = "SwiftUI NSPanel canBecomeKey 无法获焦"
        let clamped = QueryRefiner.clampPreservingWords(text, limit: 20)

        XCTAssertLessThanOrEqual(clamped.count, 20)
        XCTAssertFalse(clamped.hasSuffix("canBecome"), "不应在标识符中间截断")
        XCTAssertFalse(clamped.hasSuffix("NSPane"))
    }

    /// 中文可以逐字截断，不应因回退策略丢掉主干
    func testClampKeepsChineseAtFullLimit() {
        let text = "粤港澳大湾区个人开发者跨境数据合规与收款主体选择要注意什么坑"
        let clamped = QueryRefiner.clampPreservingWords(text, limit: 14)
        XCTAssertEqual(clamped.count, 14)
    }

    func testShortQueryPassesThroughUnchanged() {
        let text = "NSPanel 无法获焦"
        XCTAssertEqual(QueryRefiner.refineForZhihuSearch(text), text)
    }

    /// 3 大高光场景都应产出非空、长度合规的检索词
    func testThreeSignatureScenariosProduceValidQueries() {
        for scenario in PresetScenario.defaults {
            let refined = QueryRefiner.refineForZhihuSearch(scenario.queryText)
            XCTAssertFalse(refined.isEmpty, "\(scenario.id) 检索词为空")
            XCTAssertLessThanOrEqual(refined.count, QueryRefiner.maxQueryLength, "\(scenario.id) 检索词超长")
        }
    }

    // MARK: - 官方素材命名约定

    /// PetAvatarView 的 mini / 全身前缀必须与 Assets.xcassets 中的 imageset 命名一致
    func testAvatarVariantAssetPrefixes() {
        XCTAssertEqual(PetAvatarView.Variant.full.assetPrefix, "kanshan_")
        XCTAssertEqual(PetAvatarView.Variant.mini.assetPrefix, "kanshan_mini_")
    }

    /// 7 个状态帧 + 7 个 mini 头像都必须真实存在于 Asset Catalog 中（防止素材漏打包）
    func testOfficialKanshanAssetsAreBundled() throws {
        let suffixes = ["idle_01", "idle_02", "hustle_01", "hustle_02",
                        "stuck_01", "sprint_01", "celebrate_01"]
        let bundle = Bundle(for: FlowCoordinator.self)

        for suffix in suffixes {
            for prefix in ["kanshan_", "kanshan_mini_"] {
                let name = "KanshanStates/\(prefix)\(suffix)"
                let image = bundle.image(forResource: name) ?? NSImage(named: name)
                XCTAssertNotNil(image, "缺少官方素材 \(name)")
                if let image {
                    XCTAssertGreaterThan(image.size.width, 0, "\(name) 尺寸异常")
                }
            }
        }
    }

    func testAppIconIsBundled() {
        XCTAssertNotNil(NSImage(named: "AppIcon"), "AppIcon 未打包，应用会显示空白默认图标")
    }
}
