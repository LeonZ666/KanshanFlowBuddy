import Foundation

/// 刘看山五态核心状态机（加庆祝瞬态动画标志）
public enum BuddyState: String, CaseIterable, Sendable {
    case idle
    case hustling
    case stuck
    case thinking
    case sprint

    public var displayName: String {
        switch self {
        case .idle: return "伴读态"
        case .hustling: return "狂热赶工"
        case .stuck: return "卡壳察觉"
        case .thinking: return "翻阅知乎"
        case .sprint: return "5分钟冲刺"
        }
    }

    public var subtitle: String {
        switch self {
        case .idle: return "安静陪伴，零弹窗打扰"
        case .hustling: return "与你的输入节奏同频"
        case .stuck: return "点我或按 ⌥Space 破局"
        case .thinking: return "正在翻阅知乎高赞与踩坑帖..."
        case .sprint: return "专注完成眼前这 1 步"
        }
    }

    public var defaultAssetNames: [String] {
        switch self {
        case .idle: return ["kanshan_idle_01", "kanshan_idle_02"]
        case .hustling: return ["kanshan_hustle_01", "kanshan_hustle_02"]
        case .stuck: return ["kanshan_stuck_01"]
        case .thinking: return ["kanshan_stuck_01"]
        case .sprint: return ["kanshan_sprint_01"]
        }
    }
}
