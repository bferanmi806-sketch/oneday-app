import Foundation

/// 服务端思考摘要契约（2026-12-05 先生定版：摘要过
/// 的思考对标大厂；插件 thinking-summary 承载，本体
/// 不改）。展开思考时按 (session_id, reply_message_id)
/// 取一轮的整理稿：ready 显节数组，generating 显示
/// 「正在整理…」占位，failed/absent/not_applicable
/// 只给「查看原文」二级入口——折叠永不直接摊原文
/// （322 改判，旧「先显原文／恒显原文」口径作废）。
public struct ThinkingSummarySection: Codable, Equatable, Sendable {
    public let title: String
    public let body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }
}

public enum ThinkingSummaryStatus: String, Equatable, Sendable {
    case ready
    case generating
    case failed
    case notApplicable = "not_applicable"
    case absent
    /// 服务端新状态或契约漂移：按缺席处理（显原文）
    case unknown
}

public struct ThinkingSummaryResponse: Decodable, Equatable, Sendable {
    public let sessionID: String?
    public let replyMessageID: Int?
    public let userMessageID: Int?
    public let status: ThinkingSummaryStatus
    public let sections: [ThinkingSummarySection]
    public let model: String?
    public let generatedAt: String?
    public let sourceMessageIDs: [Int]
    public let sourceChars: Int?
    public let summaryChars: Int?

    private enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case replyMessageID = "reply_message_id"
        case userMessageID = "user_message_id"
        case status
        case sections
        case model
        case generatedAt = "generated_at"
        case sourceMessageIDs = "source_message_ids"
        case sourceChars = "source_chars"
        case summaryChars = "summary_chars"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionID = try container.decodeIfPresent(
            String.self, forKey: .sessionID
        )
        replyMessageID = try container.decodeIfPresent(
            Int.self, forKey: .replyMessageID
        )
        userMessageID = try container.decodeIfPresent(
            Int.self, forKey: .userMessageID
        )
        let rawStatus = try container.decodeIfPresent(
            String.self, forKey: .status
        )
        status = rawStatus.flatMap(ThinkingSummaryStatus.init(rawValue:))
            ?? .unknown
        sections = try container.decodeIfPresent(
            [ThinkingSummarySection].self, forKey: .sections
        ) ?? []
        model = try container.decodeIfPresent(
            String.self, forKey: .model
        )
        generatedAt = try container.decodeIfPresent(
            String.self, forKey: .generatedAt
        )
        sourceMessageIDs = try container.decodeIfPresent(
            [Int].self, forKey: .sourceMessageIDs
        ) ?? []
        sourceChars = try container.decodeIfPresent(
            Int.self, forKey: .sourceChars
        )
        summaryChars = try container.decodeIfPresent(
            Int.self, forKey: .summaryChars
        )
    }
}

/// 滚动标题契约（插件 thinking-summary v0.2 /live）：
/// 直播期按 (session_id, turn_id) 轮询当前思考的
/// 一行动态标题。ready 带标题与 seq（只增不减，
/// 客户端 seq 不增不换）；generating 标题可空（推
/// 理未攒够）；absent/failed 回落现行活动行；
/// superseded＝轮已落定、terminal=true，客户端停
/// 轮询转落定摘要。缺席永不报错面。
public enum ThinkingLiveTitleStatus: String, Equatable, Sendable {
    case ready
    case generating
    case failed
    case notApplicable = "not_applicable"
    case absent
    case superseded
    /// 服务端新状态或契约漂移：按缺席处理
    case unknown

    public var isTerminal: Bool {
        switch self {
        case .superseded, .failed, .notApplicable:
            return true
        case .ready, .generating, .absent, .unknown:
            return false
        }
    }
}

public struct ThinkingLiveTitleResponse: Decodable, Equatable, Sendable {
    public let sessionID: String?
    public let turnID: String?
    public let status: ThinkingLiveTitleStatus
    public let title: String?
    public let seq: Int
    public let updatedAt: String?
    public let terminal: Bool

    public init(
        sessionID: String? = nil, turnID: String? = nil,
        status: ThinkingLiveTitleStatus, title: String? = nil,
        seq: Int = 0, updatedAt: String? = nil,
        terminal: Bool? = nil
    ) {
        self.sessionID = sessionID
        self.turnID = turnID
        self.status = status
        self.title = title
        self.seq = seq
        self.updatedAt = updatedAt
        self.terminal = terminal ?? status.isTerminal
    }

    private enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case turnID = "turn_id"
        case status
        case title
        case seq
        case updatedAt = "updated_at"
        case terminal
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        sessionID = try container.decodeIfPresent(
            String.self, forKey: .sessionID
        )
        turnID = try container.decodeIfPresent(
            String.self, forKey: .turnID
        )
        let rawStatus = try container.decodeIfPresent(
            String.self, forKey: .status
        )
        status = rawStatus.flatMap(
            ThinkingLiveTitleStatus.init(rawValue:)
        ) ?? .unknown
        title = try container.decodeIfPresent(
            String.self, forKey: .title
        )
        seq = try container.decodeIfPresent(
            Int.self, forKey: .seq
        ) ?? 0
        updatedAt = try container.decodeIfPresent(
            String.self, forKey: .updatedAt
        )
        terminal = try container.decodeIfPresent(
            Bool.self, forKey: .terminal
        ) ?? status.isTerminal
    }
}

/// 滚动标题轮次门（session-current 取数键的配套，
/// 2026-12-05 补环）：run 事件面不带 turn_id，客户
/// 端改按会话问「当前 live 行」——窗口开启时问到的
/// 可能是上一轮的终态行（历史），也可能中途换轮。
/// 门按 turn_id 认领：首个非终态响应认领本轮；认
/// 领前的终态/absent 是历史，不上屏、不停轮询；认
/// 领后异轮非终态＝换轮（seq 基线重置再上屏）；本
/// 轮终态上屏后停。seq 守卫/terminal 停/失败静默
/// 语义不变，只是「本轮」由门认领而非取数键保证。
/// 本体将来在事件带 turn_id 时可切回 /live 精确键，
/// 门对 nil turn_id（精确键形态）同样成立。
public struct LiveTitleGate: Sendable {
    public enum Decision: Equatable, Sendable {
        case ignore
        case apply
        case applyResettingSeq
        case applyAndStop
    }

    private var adoptedTurnID: String?
    private var hasAdopted = false

    public init() {}

    public mutating func ingest(
        _ response: ThinkingLiveTitleResponse
    ) -> Decision {
        if response.status == .absent
            || response.status == .unknown {
            return .ignore
        }
        if !hasAdopted {
            if response.terminal { return .ignore }
            hasAdopted = true
            adoptedTurnID = response.turnID
            return .apply
        }
        if response.turnID != adoptedTurnID {
            if response.terminal { return .ignore }
            adoptedTurnID = response.turnID
            return .applyResettingSeq
        }
        return response.terminal ? .applyAndStop : .apply
    }
}
