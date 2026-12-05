import Foundation

/// 服务端思考摘要契约（2026-12-05 先生定版：摘要过
/// 的思考对标大厂；插件 thinking-summary 承载，本体
/// 不改）。展开思考时按 (session_id, reply_message_id)
/// 取一轮的整理稿：ready 显节数组，generating 先显
/// 原文待就绪换稿，failed/absent/not_applicable 恒
/// 显原文——摘要是呈现增强，缺席永不报错。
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
