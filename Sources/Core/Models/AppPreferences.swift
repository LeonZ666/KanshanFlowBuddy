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

/// 在线 OpenAI 兼容对话模型一键预设
public enum OnlineLLMProviderPreset: String, CaseIterable, Sendable, Identifiable {
    case deepseek
    case qwen
    case doubao
    case kimi
    case openai
    case custom

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .deepseek: "DeepSeek"
        case .qwen: "通义千问"
        case .doubao: "豆包（火山方舟）"
        case .kimi: "Kimi"
        case .openai: "OpenAI"
        case .custom: "自定义兼容接口"
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .deepseek: "https://api.deepseek.com/v1"
        case .qwen: "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .doubao: "https://ark.cn-beijing.volces.com/api/v3"
        case .kimi: "https://api.moonshot.cn/v1"
        case .openai: "https://api.openai.com/v1"
        case .custom: ""
        }
    }

    public var defaultModel: String {
        switch self {
        case .deepseek: "deepseek-chat"
        case .qwen: "qwen-plus"
        case .doubao: "doubao-1-5-pro-32k-250115"
        case .kimi: "moonshot-v1-8k"
        case .openai: "gpt-4o-mini"
        case .custom: ""
        }
    }
}

/// 语音合成（TTS）引擎选择
public enum TTSEngineMode: String, CaseIterable, Sendable, Identifiable {
    /// 免 Key 在线中文神经音色（晓晓 / 云希等），断网自动回退本机语音
    case edgeNeural
    /// OpenAI 兼容 /v1/audio/speech 接口，失败自动回退
    case openAICompatible
    /// 仅使用 macOS 本机系统语音
    case system

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .edgeNeural: "在线神经语音（免 Key）"
        case .openAICompatible: "OpenAI 兼容 TTS"
        case .system: "本机系统语音"
        }
    }
}

/// 免 Key 在线中文神经语音音色
public enum EdgeNeuralVoice: String, CaseIterable, Sendable, Identifiable {
    case xiaoxiao = "zh-CN-XiaoxiaoNeural"
    case yunxi = "zh-CN-YunxiNeural"
    case xiaoyi = "zh-CN-XiaoyiNeural"
    case yunyang = "zh-CN-YunyangNeural"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .xiaoxiao: "晓晓 · 温暖自然（女）"
        case .yunxi: "云希 · 阳光清朗（男）"
        case .xiaoyi: "晓伊 · 轻快活泼（女）"
        case .yunyang: "云扬 · 沉稳专业（男）"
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
        static let useOnlineLLM = "kanshan.useOnlineLLM"
        static let onlineLLMPreset = "kanshan.onlineLLMPreset"
        static let onlineLLMBaseURL = "kanshan.onlineLLMBaseURL"
        static let onlineLLMModel = "kanshan.onlineLLMModel"
        static let ttsEngineMode = "kanshan.ttsEngineMode"
        static let edgeVoice = "kanshan.edgeVoice"
        static let speechRate = "kanshan.speechRate"
        static let openAITTSBaseURL = "kanshan.openAITTSBaseURL"
        static let openAITTSModel = "kanshan.openAITTSModel"
        static let openAITTSVoice = "kanshan.openAITTSVoice"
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

    @Published public var useOnlineLLM: Bool {
        didSet { defaults.set(useOnlineLLM, forKey: Keys.useOnlineLLM) }
    }

    @Published public var onlineLLMPreset: OnlineLLMProviderPreset {
        didSet { defaults.set(onlineLLMPreset.rawValue, forKey: Keys.onlineLLMPreset) }
    }

    @Published public var onlineLLMBaseURL: String {
        didSet { defaults.set(onlineLLMBaseURL, forKey: Keys.onlineLLMBaseURL) }
    }

    @Published public var onlineLLMModel: String {
        didSet { defaults.set(onlineLLMModel, forKey: Keys.onlineLLMModel) }
    }

    @Published public var ttsEngineMode: TTSEngineMode {
        didSet { defaults.set(ttsEngineMode.rawValue, forKey: Keys.ttsEngineMode) }
    }

    @Published public var edgeVoice: EdgeNeuralVoice {
        didSet { defaults.set(edgeVoice.rawValue, forKey: Keys.edgeVoice) }
    }

    /// 朗读语速倍率（0.75 ~ 1.35，默认 1.0）
    @Published public var speechRate: Double {
        didSet { defaults.set(speechRate, forKey: Keys.speechRate) }
    }

    @Published public var openAITTSBaseURL: String {
        didSet { defaults.set(openAITTSBaseURL, forKey: Keys.openAITTSBaseURL) }
    }

    @Published public var openAITTSModel: String {
        didSet { defaults.set(openAITTSModel, forKey: Keys.openAITTSModel) }
    }

    @Published public var openAITTSVoice: String {
        didSet { defaults.set(openAITTSVoice, forKey: Keys.openAITTSVoice) }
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
        self.useOnlineLLM = defaults.object(forKey: Keys.useOnlineLLM) as? Bool ?? true
        let preset = OnlineLLMProviderPreset(rawValue: defaults.string(forKey: Keys.onlineLLMPreset) ?? "") ?? .deepseek
        self.onlineLLMPreset = preset
        self.onlineLLMBaseURL = defaults.string(forKey: Keys.onlineLLMBaseURL) ?? preset.defaultBaseURL
        self.onlineLLMModel = defaults.string(forKey: Keys.onlineLLMModel) ?? preset.defaultModel
        self.ttsEngineMode = TTSEngineMode(rawValue: defaults.string(forKey: Keys.ttsEngineMode) ?? "") ?? .edgeNeural
        self.edgeVoice = EdgeNeuralVoice(rawValue: defaults.string(forKey: Keys.edgeVoice) ?? "") ?? .xiaoxiao
        let savedRate = defaults.object(forKey: Keys.speechRate) as? Double ?? 1.0
        self.speechRate = min(max(savedRate, 0.75), 1.35)
        self.openAITTSBaseURL = defaults.string(forKey: Keys.openAITTSBaseURL) ?? "https://api.openai.com/v1"
        self.openAITTSModel = defaults.string(forKey: Keys.openAITTSModel) ?? "tts-1"
        self.openAITTSVoice = defaults.string(forKey: Keys.openAITTSVoice) ?? "nova"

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

    public func applyOnlineLLMPreset(_ preset: OnlineLLMProviderPreset) {
        onlineLLMPreset = preset
        if preset != .custom {
            onlineLLMBaseURL = preset.defaultBaseURL
            onlineLLMModel = preset.defaultModel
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
