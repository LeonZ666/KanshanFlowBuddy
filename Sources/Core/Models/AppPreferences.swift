import Foundation

/// 桌面载体显示形态（双形态零打扰陪伴，均不依赖刘海硬件）
public enum PetDisplayMode: String, CaseIterable, Sendable, Identifiable {
    /// 自由悬浮桌宠（默认，140×164pt 可拖拽）
    case floatingPet
    /// 顶部通用灵动胶囊（156×34pt，贴主屏菜单栏下方居中）
    case topCapsule

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .floatingPet: return "自由悬浮桌宠"
        case .topCapsule: return "顶部灵动胶囊"
        }
    }

    public var menuTitle: String {
        switch self {
        case .floatingPet: return "形态：自由悬浮桌宠"
        case .topCapsule: return "形态：顶部灵动胶囊"
        }
    }
}

/// 持久化应用偏好与今日破局成就统计
@MainActor
public final class AppPreferences: ObservableObject {
    public static let shared = AppPreferences()

    private enum Keys {
        static let petDisplayMode = "kanshan.petDisplayMode"
        static let demoSpeedEnabled = "kanshan.demoSpeedEnabled"
        static let offlineDemoEnabled = "kanshan.offlineDemoEnabled"
        static let zhidaModel = "kanshan.zhidaModel"
        static let forceLateNightEasterEgg = "kanshan.forceLateNightEasterEgg"
        static let dailyBreakthroughCount = "kanshan.dailyBreakthroughCount"
        static let dailyBreakthroughDate = "kanshan.dailyBreakthroughDate"
        static let petOriginX = "kanshan.petOriginX"
        static let petOriginY = "kanshan.petOriginY"
        static let hasSavedPetOrigin = "kanshan.hasSavedPetOrigin"
    }

    private let defaults: UserDefaults

    @Published public var petDisplayMode: PetDisplayMode {
        didSet { defaults.set(petDisplayMode.rawValue, forKey: Keys.petDisplayMode) }
    }

    @Published public var isDemoSpeedEnabled: Bool {
        didSet { defaults.set(isDemoSpeedEnabled, forKey: Keys.demoSpeedEnabled) }
    }

    @Published public var isOfflineDemoEnabled: Bool {
        didSet { defaults.set(isOfflineDemoEnabled, forKey: Keys.offlineDemoEnabled) }
    }

    @Published public var zhidaModel: String {
        didSet { defaults.set(zhidaModel, forKey: Keys.zhidaModel) }
    }

    @Published public var forceLateNightEasterEgg: Bool {
        didSet { defaults.set(forceLateNightEasterEgg, forKey: Keys.forceLateNightEasterEgg) }
    }

    @Published public private(set) var dailyBreakthroughCount: Int

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.petDisplayMode = PetDisplayMode(rawValue: defaults.string(forKey: Keys.petDisplayMode) ?? "")
            ?? .floatingPet
        self.isDemoSpeedEnabled = defaults.bool(forKey: Keys.demoSpeedEnabled)
        self.isOfflineDemoEnabled = defaults.bool(forKey: Keys.offlineDemoEnabled)
        self.zhidaModel = defaults.string(forKey: Keys.zhidaModel) ?? "zhida-fast-1p5"
        self.forceLateNightEasterEgg = defaults.bool(forKey: Keys.forceLateNightEasterEgg)

        let today = Self.todayString()
        let savedDate = defaults.string(forKey: Keys.dailyBreakthroughDate)
        if savedDate == today {
            self.dailyBreakthroughCount = defaults.integer(forKey: Keys.dailyBreakthroughCount)
        } else {
            defaults.set(today, forKey: Keys.dailyBreakthroughDate)
            defaults.set(0, forKey: Keys.dailyBreakthroughCount)
            self.dailyBreakthroughCount = 0
        }
    }

    public func incrementBreakthroughCount() {
        let today = Self.todayString()
        if defaults.string(forKey: Keys.dailyBreakthroughDate) != today {
            defaults.set(today, forKey: Keys.dailyBreakthroughDate)
            dailyBreakthroughCount = 0
        }
        dailyBreakthroughCount += 1
        defaults.set(dailyBreakthroughCount, forKey: Keys.dailyBreakthroughCount)
    }

    public func savePetOrigin(_ point: CGPoint) {
        defaults.set(Double(point.x), forKey: Keys.petOriginX)
        defaults.set(Double(point.y), forKey: Keys.petOriginY)
        defaults.set(true, forKey: Keys.hasSavedPetOrigin)
    }

    public func loadPetOrigin() -> CGPoint? {
        guard defaults.bool(forKey: Keys.hasSavedPetOrigin) else { return nil }
        return CGPoint(
            x: defaults.double(forKey: Keys.petOriginX),
            y: defaults.double(forKey: Keys.petOriginY)
        )
    }

    public func clearPetOrigin() {
        defaults.set(false, forKey: Keys.hasSavedPetOrigin)
    }

    /// 判断当前是否处于大湾区深夜赶工彩蛋时段（22:30 ~ 04:30）或手动开启了模拟深夜开关
    public func isLateNightContext(now: Date = Date()) -> Bool {
        if forceLateNightEasterEgg { return true }
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: now)
        let minute = calendar.component(.minute, from: now)
        let totalMinutes = hour * 60 + minute
        return totalMinutes >= (22 * 60 + 30) || totalMinutes <= (4 * 60 + 30)
    }

    private static func todayString() -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}
