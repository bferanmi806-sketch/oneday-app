#if os(iOS)
// Mac 地基棒平台守卫：Live Activity 是 iOS 专属能力（对位表第 92 件，Mac 以菜单栏状态项等价），macOS 编译排除；iOS 侧内容一字未动。
import ActivityKit
import Foundation

/// 实时活动属性（总表 163，DESIGN §385.3）：App 与
/// widget 扩展共用一型（两目标同依赖 OneDayCore，
/// 属性定义只此一份）。隐私口径钉死在本型形状上：
/// 静态属性只有任务名、内容态只有进度阶段与阶段起
/// 始时刻——不设正文字段、不设回复片段字段，锁屏
/// 可见面从类型层就没有正文可呈。
public struct RunLiveActivityAttributes: ActivityAttributes {

    /// 进度阶段：准备/生成/待批准/已完成/失败。
    /// 等待类（approval）与终态（completed/failed）
    /// 独立成档，呈现侧据此换徽标与收尾文案
    /// （机制对位 OpenBot mode 状态机，视觉自家）。
    public enum Phase: String, Codable, Equatable, Sendable {
        case preparing
        case generating
        case approval
        case completed
        case failed

        public func label(locale: Locale = AppLocale.uiLocale) -> String {
            switch self {
            case .preparing: return L10n.string("准备中", locale: locale)
            case .generating: return L10n.string("生成中", locale: locale)
            case .approval: return L10n.string("需要批准", locale: locale)
            case .completed: return L10n.string("已完成", locale: locale)
            case .failed: return L10n.string("没能完成", locale: locale)
            }
        }

        public var isTerminal: Bool {
            self == .completed || self == .failed
        }
    }

    public struct ContentState: Codable, Hashable, Sendable {
        public var phase: Phase
        /// 阶段起始时刻（呈现侧算已持续时长用）
        public var phaseStartedAt: Date
        /// 与聊天胶囊同词的短状态（调用工具 / 搜索中…）
        /// 缺省空串＝旧活动兼容，呈现回落 phase.label
        public var statusPhrase: String
        /// 整轮起始时刻（已用时按整轮算，不随阶段
        /// 切换归零）；旧活动无此键回落 phaseStartedAt
        public var startedAt: Date

        public init(
            phase: Phase,
            phaseStartedAt: Date,
            statusPhrase: String = "",
            startedAt: Date? = nil
        ) {
            self.phase = phase
            self.phaseStartedAt = phaseStartedAt
            self.statusPhrase = statusPhrase
            self.startedAt = startedAt ?? phaseStartedAt
        }

        public var displayStatus: String {
            let trimmed = statusPhrase.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            return trimmed.isEmpty ? phase.label() : trimmed
        }

        enum CodingKeys: String, CodingKey {
            case phase, phaseStartedAt, statusPhrase, startedAt
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            phase = try c.decode(Phase.self, forKey: .phase)
            phaseStartedAt = try c.decode(Date.self, forKey: .phaseStartedAt)
            statusPhrase = try c.decodeIfPresent(
                String.self, forKey: .statusPhrase
            ) ?? ""
            startedAt = try c.decodeIfPresent(
                Date.self, forKey: .startedAt
            ) ?? phaseStartedAt
        }
    }

    /// 任务名（会话标题；起跑沿由 App 侧截断后写入，
    /// 见 RunLiveActivityCenter 的截断口径）
    public var taskName: String

    public init(taskName: String) {
        self.taskName = taskName
    }
}

#endif
