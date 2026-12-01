import Foundation

enum FeedbackCategory: String, CaseIterable, Identifiable, Codable, Sendable, Hashable {
    case bug
    case feature
    case connection
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bug: return "使用问题"
        case .feature: return "功能建议"
        case .connection: return "连接异常"
        case .other: return "其他反馈"
        }
    }

    var symbol: String {
        switch self {
        case .bug: return "ladybug"
        case .feature: return "lightbulb"
        case .connection: return "wifi.exclamationmark"
        case .other: return "ellipsis.bubble"
        }
    }

    var placeholder: String {
        switch self {
        case .bug:
            return "描述遇到了什么问题，以及大致的操作步骤…"
        case .feature:
            return "希望 OneDay 增加什么能力，或在什么场景下更好用？"
        case .connection:
            return "描述连接 Hermes 时的现象或报错提示…"
        case .other:
            return "任何使用感受、体验细节或想对我们说的话…"
        }
    }
}

struct FeedbackDiagnosticSnapshot: Codable, Sendable, Equatable {
    let appVersion: String
    let buildNumber: String
    let iosVersion: String
    let deviceModel: String
    let localeIdentifier: String
    let serverConfigured: Bool
    let activeModelLabel: String
    let recentCrashCount: Int
    let recentCrashSummaries: [String]
    let recentTraceLines: [String]
    let generatedAtISO8601: String

    init(
        appVersion: String,
        buildNumber: String,
        iosVersion: String,
        deviceModel: String,
        localeIdentifier: String,
        serverConfigured: Bool,
        activeModelLabel: String,
        recentCrashCount: Int,
        recentCrashSummaries: [String],
        recentTraceLines: [String],
        generatedAtISO8601: String
    ) {
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.iosVersion = iosVersion
        self.deviceModel = deviceModel
        self.localeIdentifier = localeIdentifier
        self.serverConfigured = serverConfigured
        self.activeModelLabel = activeModelLabel
        self.recentCrashCount = recentCrashCount
        self.recentCrashSummaries = recentCrashSummaries.map(Self.scrub)
        self.recentTraceLines = recentTraceLines.map(Self.scrub)
        self.generatedAtISO8601 = generatedAtISO8601
    }

    /// 脱敏清洗（快照构造与诊断附件组装共用同一道门，
    /// 2026-12-02：附件全文同样过此门——含 "://" 或
    /// "@" 的词整词替换，不许有第二套口径）
    static func scrub(_ raw: String) -> String {
        raw.split(separator: " ", omittingEmptySubsequences: false).map { part -> String in
            let s = String(part)
            return (s.contains("://") || s.contains("@")) ? "[已脱敏]" : s
        }.joined(separator: " ")
    }

    var formattedPlainText: String {
        var lines: [String] = [
            "App 版本：OneDay v\(appVersion) (\(buildNumber))",
            "系统版本：\(iosVersion)",
            "设备型号：\(deviceModel)",
            "语言区域：\(localeIdentifier)",
            "服务器状态：\(serverConfigured ? "已配置（地址已脱敏）" : "未配置")",
            "当前模型：\(activeModelLabel)",
            "本机崩溃记录数：\(recentCrashCount)",
        ]
        if !recentCrashSummaries.isEmpty {
            lines.append("")
            lines.append("近期崩溃摘要（已脱敏）：")
            lines.append(contentsOf: recentCrashSummaries.map { "- \($0)" })
        }
        if !recentTraceLines.isEmpty {
            lines.append("")
            lines.append("近期聊天诊断留痕（已脱敏）：")
            lines.append(contentsOf: recentTraceLines.map { "- \($0)" })
        }
        return lines.joined(separator: "\n")
    }
}

struct FeedbackImageAttachment: Codable, Sendable, Equatable {
    let filename: String
    let mimeType: String
    let base64Data: String

    init(filename: String, mimeType: String = "image/jpeg", base64Data: String) {
        self.filename = filename
        self.mimeType = mimeType
        self.base64Data = base64Data
    }
}

struct FeedbackSubmissionPayload: Codable, Sendable {
    let category: FeedbackCategory
    let message: String
    let contact: String?
    let diagnostics: FeedbackDiagnosticSnapshot?
    let screenshots: [FeedbackImageAttachment]
    /// 诊断全文附件（2026-12-02）：Worker 契约键名
    /// `diagnostic_files`（蛇形，与其余沿用驼峰的旧键
    /// 并存——旧键是服务端既有解析口径，不许顺手改名）
    let diagnosticFiles: [FeedbackDiagnosticFile]
    let clientPlatform: String
    let submittedAt: String

    private enum CodingKeys: String, CodingKey {
        case category, message, contact, diagnostics, screenshots
        case diagnosticFiles = "diagnostic_files"
        case clientPlatform, submittedAt
    }

    init(
        category: FeedbackCategory,
        message: String,
        contact: String?,
        diagnostics: FeedbackDiagnosticSnapshot?,
        screenshots: [FeedbackImageAttachment],
        diagnosticFiles: [FeedbackDiagnosticFile] = [],
        clientPlatform: String = "iOS",
        submittedAt: String
    ) {
        self.category = category
        self.message = message
        self.contact = contact
        self.diagnostics = diagnostics
        self.screenshots = screenshots
        self.diagnosticFiles = diagnosticFiles
        self.clientPlatform = clientPlatform
        self.submittedAt = submittedAt
    }
}

enum FeedbackSubmissionResult: Sendable, Equatable {
    case submitted(ticketID: String)
    case fallbackRequired(reason: String)
}

enum FeedbackEndpointConfig {
    static let githubIssuesURL = URL(string: "https://github.com/yyyyymmmmm/oneday-app/issues")!

    static var supportEmail: String {
        let configured = (Bundle.main.object(forInfoDictionaryKey: "OneDayFeedbackEmail") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return configured.isEmpty ? "inkroot001@gmail.com" : configured
    }

    static var endpointURL: URL? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "OneDayFeedbackEndpointURL") as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), url.scheme == "https" else {
            return nil
        }
        return url
    }

    static var clientHeader: String? {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "OneDayFeedbackClientHeader") as? String else {
            return nil
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// 反馈工单状态（服务端 Worker 契约三值，2026-12-02
/// 反馈闭环最小版）：GET /feedback/status 回
/// `{id, status, updated_at}`，status 原值与本枚举
/// rawValue 逐字一致。received＝已收到（提交成功即
/// 此态，也是状态未知/查无此单时的本机兜底显示）；
/// fixed＝已修复待发版；closed＝已关闭（终态，不再
/// 刷新）。
enum FeedbackTicketStatus: String, Codable, Sendable, Equatable, CaseIterable {
    case received
    case fixed
    case closed

    var displayName: String {
        switch self {
        case .received: return "已收到"
        case .fixed: return "已修复待发版"
        case .closed: return "已关闭"
        }
    }

    var isClosed: Bool { self == .closed }

    /// 状态推进的人话（横幅/回执用）：fixed 带出发
    /// 布口径，closed 只报关单
    var changeMessage: String {
        switch self {
        case .received: return "已收到"
        case .fixed: return "已修复，将随下个版本发布"
        case .closed: return "已关闭"
        }
    }
}

struct FeedbackHistoryEntry: Codable, Identifiable, Sendable, Equatable {
    let id: String
    let ticketID: String
    let category: FeedbackCategory
    let excerpt: String
    let includedDiagnostics: Bool
    let screenshotCount: Int
    let submittedAt: Date
    /// 最近一次已知状态（2026-12-02 闭环最小版）：
    /// 提交成功出生为 received，之后由状态刷新推进；
    /// 旧版留底无此字段，解码兜底 received
    var lastStatus: FeedbackTicketStatus
    /// 状态已推进但用户还没在反馈记录页确认过
    /// （红点/横幅的未读标记；确认后清零，不重复报）
    var hasUnseenStatusChange: Bool

    init(
        ticketID: String,
        category: FeedbackCategory,
        excerpt: String,
        includedDiagnostics: Bool,
        screenshotCount: Int,
        submittedAt: Date = Date(),
        lastStatus: FeedbackTicketStatus = .received,
        hasUnseenStatusChange: Bool = false
    ) {
        self.id = ticketID
        self.ticketID = ticketID
        self.category = category
        self.excerpt = excerpt
        self.includedDiagnostics = includedDiagnostics
        self.screenshotCount = screenshotCount
        self.submittedAt = submittedAt
        self.lastStatus = lastStatus
        self.hasUnseenStatusChange = hasUnseenStatusChange
    }

    private enum CodingKeys: String, CodingKey {
        case id, ticketID, category, excerpt
        case includedDiagnostics, screenshotCount, submittedAt
        case lastStatus, hasUnseenStatusChange
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        ticketID = try container.decode(String.self, forKey: .ticketID)
        category = try container.decode(FeedbackCategory.self, forKey: .category)
        excerpt = try container.decode(String.self, forKey: .excerpt)
        includedDiagnostics = try container.decode(Bool.self, forKey: .includedDiagnostics)
        screenshotCount = try container.decode(Int.self, forKey: .screenshotCount)
        submittedAt = try container.decode(Date.self, forKey: .submittedAt)
        lastStatus = try container.decodeIfPresent(
            FeedbackTicketStatus.self, forKey: .lastStatus
        ) ?? .received
        hasUnseenStatusChange = try container.decodeIfPresent(
            Bool.self, forKey: .hasUnseenStatusChange
        ) ?? false
    }
}

enum FeedbackHistoryStore {
    private static let storageKey = "oneday.feedback.history.v1"
    private static let maxEntries = 20

    static func load() -> [FeedbackHistoryEntry] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([FeedbackHistoryEntry].self, from: data)
        else { return [] }
        return decoded
    }

    static func append(_ entry: FeedbackHistoryEntry) {
        var current = load()
        current.removeAll { $0.ticketID == entry.ticketID }
        current.insert(entry, at: 0)
        if current.count > maxEntries {
            current = Array(current.prefix(maxEntries))
        }
        save(current)
    }

    /// 整表写回（状态刷新/确认已读后落盘，与 load
    /// 同键同口径；仍受 maxEntries 上限约束）
    static func save(_ entries: [FeedbackHistoryEntry]) {
        let capped = Array(entries.prefix(maxEntries))
        if let data = try? JSONEncoder().encode(capped) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
