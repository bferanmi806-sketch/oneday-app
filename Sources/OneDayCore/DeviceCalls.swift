import Foundation

/// 设备工具调用的纯逻辑（0.34.0 批一）：结构化错误
/// 映射、调用参数解析（桥 arguments 是动态 JSON，逐
/// 工具在此收敛成强类型并校验）、设备会话状态机、
/// 写工具 App 侧幂等账本、调用元数据条目。框架执行
/// 与网络在 App 层，这里只做可单测的判定——口径与
/// device-bridge 契约逐字对齐（错误码/device_offline
/// 等由桥定义，本文件只产出 App 回给桥的错误）。

// MARK: - 结构化错误（respond 的 error 体）

/// App 执行一次调用失败时回给桥的错误：code 供智能
/// 体如实转述、message 是人话。不许吞错装成功。
public enum DeviceToolError: Error, Equatable, Sendable {
    /// 该件系统权限不可用（执行时复查仍非 granted/
    /// limited；桥侧一般先行拦截，此为手机侧兜底）
    case permissionDenied(String)
    /// 该件调用开关已关或工具未接线（执行时复查）
    case toolUnavailable(String)
    /// 参数缺失/非法（人话指明哪一项）
    case invalidArguments(String)
    /// 写目标越界（改他人共享日历上的他人事件等，
    /// 设计档 §5 红线：只许动本机日历与本人事件）
    case updateNotAllowed(String)
    /// 其余执行失败（框架错误原文的人话化）
    case failed(String)

    public var code: String {
        switch self {
        case .permissionDenied: return "permission_denied"
        case .toolUnavailable: return "tool_unavailable"
        case .invalidArguments: return "invalid_arguments"
        case .updateNotAllowed: return "update_not_allowed"
        case .failed: return "device_error"
        }
    }

    public var message: String {
        switch self {
        case .permissionDenied(let text),
             .toolUnavailable(let text),
             .invalidArguments(let text),
             .updateNotAllowed(let text),
             .failed(let text):
            return text
        }
    }
}

// MARK: - ISO 8601 时刻（桥契约的时刻格式）

public enum DeviceISO8601 {
    // ISO8601DateFormatter 非 Sendable，Swift 6 下不许
    // 作静态共享——按次构造（调用频度低、成本可忽略）
    private static func makeFormatter(fractional: Bool) -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = fractional
            ? [.withInternetDateTime, .withFractionalSeconds]
            : [.withInternetDateTime]
        return formatter
    }

    /// 解析桥下发的 ISO 8601 时刻（带/不带小数秒、
    /// 带时区偏移均可）；解析不了回 nil，不猜
    public static func parse(_ text: String) -> Date? {
        makeFormatter(fractional: true).date(from: text)
            ?? makeFormatter(fractional: false).date(from: text)
    }

    /// 出参时刻统一带小数秒的 ISO 8601（UTC）
    public static func format(_ date: Date) -> String {
        makeFormatter(fractional: true).string(from: date)
    }
}

// MARK: - 参数解析（arguments: [String: JSONValue] → 强类型）

private func requiredString(
    _ args: [String: JSONValue], _ key: String, _ field: String
) throws -> String {
    guard let value = args[key]?.stringValue,
          !value.trimmingCharacters(in: .whitespaces).isEmpty else {
        throw DeviceToolError.invalidArguments("缺少必填参数：\(field)")
    }
    return value
}

private func optionalString(
    _ args: [String: JSONValue], _ key: String
) -> String? {
    guard let value = args[key]?.stringValue,
          !value.trimmingCharacters(in: .whitespaces).isEmpty else {
        return nil
    }
    return value
}

private func requiredDate(
    _ args: [String: JSONValue], _ key: String, _ field: String
) throws -> Date {
    let text = try requiredString(args, key, field)
    guard let date = DeviceISO8601.parse(text) else {
        throw DeviceToolError.invalidArguments("\(field)不是合法的 ISO 8601 时刻")
    }
    return date
}

private func optionalDate(
    _ args: [String: JSONValue], _ key: String, _ field: String
) throws -> Date? {
    guard let text = optionalString(args, key) else { return nil }
    guard let date = DeviceISO8601.parse(text) else {
        throw DeviceToolError.invalidArguments("\(field)不是合法的 ISO 8601 时刻")
    }
    return date
}

/// calendar_list_events 的查询窗口：粒度上限在 App
/// 侧执行（设计档 §3.1）——窗口最长 14 天，超了把
/// end 收到 start＋14 天并标 clamped，不许一次调用
/// 拖全量历史
public struct CalendarListWindow: Equatable, Sendable {
    public let start: Date
    public let end: Date
    public let wasClamped: Bool

    public static let maxWindowSeconds: TimeInterval = 14 * 24 * 3600

    public static func parse(
        _ args: [String: JSONValue]
    ) throws -> CalendarListWindow {
        let start = try requiredDate(args, "start", "开始时刻")
        let end = try requiredDate(args, "end", "结束时刻")
        guard end > start else {
            throw DeviceToolError.invalidArguments("结束时刻必须晚于开始时刻")
        }
        if end.timeIntervalSince(start) > maxWindowSeconds {
            return CalendarListWindow(
                start: start,
                end: start.addingTimeInterval(maxWindowSeconds),
                wasClamped: true
            )
        }
        return CalendarListWindow(start: start, end: end, wasClamped: false)
    }
}

public struct CalendarCreateArgs: Equatable, Sendable {
    public let title: String
    public let start: Date
    public let end: Date
    public let allDay: Bool
    public let calendarName: String?
    public let location: String?
    public let notes: String?
    public let idempotencyKey: String

    public static func parse(
        _ args: [String: JSONValue]
    ) throws -> CalendarCreateArgs {
        let title = try requiredString(args, "title", "标题")
        let start = try requiredDate(args, "start", "开始时刻")
        let end = try requiredDate(args, "end", "结束时刻")
        guard end > start else {
            throw DeviceToolError.invalidArguments("结束时刻必须晚于开始时刻")
        }
        return CalendarCreateArgs(
            title: title, start: start, end: end,
            allDay: args["allDay"]?.boolValue ?? false,
            calendarName: optionalString(args, "calendarName"),
            location: optionalString(args, "location"),
            notes: optionalString(args, "notes"),
            idempotencyKey: try requiredString(
                args, "idempotencyKey", "幂等键"
            )
        )
    }
}

public struct CalendarUpdateArgs: Equatable, Sendable {
    public let eventID: String
    public let title: String?
    public let start: Date?
    public let end: Date?
    public let location: String?
    public let notes: String?
    public let idempotencyKey: String

    public static func parse(
        _ args: [String: JSONValue]
    ) throws -> CalendarUpdateArgs {
        let parsed = CalendarUpdateArgs(
            eventID: try requiredString(args, "eventId", "事件 id"),
            title: optionalString(args, "title"),
            start: try optionalDate(args, "start", "开始时刻"),
            end: try optionalDate(args, "end", "结束时刻"),
            location: optionalString(args, "location"),
            notes: optionalString(args, "notes"),
            idempotencyKey: try requiredString(
                args, "idempotencyKey", "幂等键"
            )
        )
        if let start = parsed.start, let end = parsed.end, end <= start {
            throw DeviceToolError.invalidArguments("结束时刻必须晚于开始时刻")
        }
        return parsed
    }
}

public struct ReminderCreateArgs: Equatable, Sendable {
    public let title: String
    public let due: Date?
    public let listName: String?
    public let notes: String?
    public let idempotencyKey: String

    public static func parse(
        _ args: [String: JSONValue]
    ) throws -> ReminderCreateArgs {
        ReminderCreateArgs(
            title: try requiredString(args, "title", "标题"),
            due: try optionalDate(args, "due", "到期时刻"),
            listName: optionalString(args, "listName"),
            notes: optionalString(args, "notes"),
            idempotencyKey: try requiredString(
                args, "idempotencyKey", "幂等键"
            )
        )
    }
}

public struct ReminderCompleteArgs: Equatable, Sendable {
    public let reminderID: String
    public let idempotencyKey: String

    public static func parse(
        _ args: [String: JSONValue]
    ) throws -> ReminderCompleteArgs {
        ReminderCompleteArgs(
            reminderID: try requiredString(args, "reminderId", "提醒 id"),
            idempotencyKey: try requiredString(
                args, "idempotencyKey", "幂等键"
            )
        )
    }
}

// MARK: - 设备会话状态机（客户端生命周期）

/// 设备会话的纯状态机：桥契约的生命周期——注册→长
/// 轮询→领调用→执行回执→继续轮询；轮询 409（会话被
/// 顶替/过期）或心跳 404 一律回注册；断开请求落回
/// offline。网络动作由 App 层按 handle 返回的动作执
/// 行，状态只此一处演进、便于单测钉死。
public enum DeviceSessionPhase: Equatable, Sendable {
    case offline
    case registering
    case active(sessionID: String)
    case executing(sessionID: String, callID: String)
}

public enum DeviceSessionEvent: Equatable, Sendable {
    case startRequested
    case registered(sessionID: String)
    case registrationFailed
    case pollReturnedCall(callID: String)
    case pollReturnedEmpty
    case respondFinished
    case pollUnknownSession
    case disconnectRequested
}

public enum DeviceSessionAction: Equatable, Sendable {
    case none
    case register
    case poll
    case disconnect
}

public struct DeviceSessionMachine: Equatable, Sendable {
    public private(set) var phase: DeviceSessionPhase = .offline

    public init() {}

    public var sessionID: String? {
        switch phase {
        case .offline, .registering: return nil
        case .active(let id), .executing(let id, _): return id
        }
    }

    public var isOnline: Bool { sessionID != nil }

    @discardableResult
    public mutating func handle(
        _ event: DeviceSessionEvent
    ) -> DeviceSessionAction {
        switch (phase, event) {
        case (.offline, .startRequested):
            phase = .registering
            return .register
        case (.registering, .registered(let id)):
            phase = .active(sessionID: id)
            return .poll
        case (.active, .registered(let id)):
            // 在线中重注册（权限/开关变化刷新桥侧快照
            // 的设计内高频路径）：桥已用新会话顶替旧会
            // 话，必须迁到新 id 并重启轮询——本组合曾
            // 落 default 被丢弃、新会话双环永不重启，
            // 45 秒后被桥判离线（2026-11-13 实案定因）
            phase = .active(sessionID: id)
            return .poll
        case (.executing(_, let callID), .registered(let id)):
            // 执行期重注册同理迁 id：在途调用的回执由
            // 轮询环自带会话 id 发出、成败落调用日志；
            // 状态机保留 callID，respondFinished 仍落
            // 回新会话的 active 继续轮询（回执路径不断）
            phase = .executing(sessionID: id, callID: callID)
            return .poll
        case (.registering, .registrationFailed):
            phase = .offline
            return .none
        case (.active(let id), .pollReturnedCall(let callID)):
            phase = .executing(sessionID: id, callID: callID)
            return .none
        case (.active, .pollReturnedEmpty):
            return .poll
        case (.executing(let id, _), .respondFinished):
            phase = .active(sessionID: id)
            return .poll
        case (.active, .pollUnknownSession),
             (.executing, .pollUnknownSession):
            // 会话被顶替或已过期：旧 id 作废、重新注册
            phase = .registering
            return .register
        case (.offline, .disconnectRequested):
            return .none
        case (.registering, .disconnectRequested):
            phase = .offline
            return .none
        case (.active, .disconnectRequested),
             (.executing, .disconnectRequested):
            phase = .offline
            return .disconnect
        default:
            // 其余组合是时序噪声（如已在注册中又收到
            // start）：不演进、不发动作
            return .none
        }
    }
}

// MARK: - 写工具幂等账本（App 侧第二层防重，设计档 §5）

/// 已执行写键记录：只存 key 与对象 id（＋工具名与时
/// 刻），不存任何内容。桥侧已有一层去重（write-keys），
/// 本账本是手机侧保险：同 key 24 小时内重复到达直接
/// 回原对象 id、不再真写第二次。
public struct WriteKeyRecord: Codable, Equatable, Sendable {
    public let key: String
    public let tool: String
    public let objectID: String?
    public let executedAt: TimeInterval

    public init(
        key: String, tool: String, objectID: String?,
        executedAt: TimeInterval
    ) {
        self.key = key
        self.tool = tool
        self.objectID = objectID
        self.executedAt = executedAt
    }
}

public enum WriteKeyLedger {
    public static let windowSeconds: TimeInterval = 24 * 3600

    /// 查 key 是否在窗口内已执行（命中即回原记录）
    public static func lookup(
        _ records: [WriteKeyRecord], key: String, now: Date
    ) -> WriteKeyRecord? {
        records.first {
            $0.key == key
                && now.timeIntervalSince(
                    Date(timeIntervalSince1970: $0.executedAt)
                ) < windowSeconds
        }
    }

    /// 记一笔并清掉过期记录（同 key 覆盖旧记录）
    public static func recording(
        _ records: [WriteKeyRecord], key: String, tool: String,
        objectID: String?, now: Date
    ) -> [WriteKeyRecord] {
        var kept = pruned(records, now: now).filter { $0.key != key }
        kept.append(WriteKeyRecord(
            key: key, tool: tool, objectID: objectID,
            executedAt: now.timeIntervalSince1970
        ))
        return kept
    }

    public static func pruned(
        _ records: [WriteKeyRecord], now: Date
    ) -> [WriteKeyRecord] {
        records.filter {
            now.timeIntervalSince(
                Date(timeIntervalSince1970: $0.executedAt)
            ) < windowSeconds
        }
    }
}

// MARK: - 调用元数据（详情页「最近调用」的数据源）

/// 一次工具调用的元数据条目：工具名/时刻/成败/错误
/// 码——只记元数据、永不记参数与结果内容（与桥审计
/// 同纪律）。详情页呈现最近一次调用结果用它。
/// 解码容错盒（2026-12-02 数据源收敛配套）：持久化
/// 集合里单个元素解不出（例如已删除数据源的旧记录
/// 混在集合里）时只丢该元素，不连累整集——删除
/// DeviceSourceID case 后，旧 UserDefaults 集合靠它
/// 平滑降级，不整表丢失、不崩
public struct LossyDecodableElement<Element: Decodable>: Decodable {
    public let value: Element?

    public init(from decoder: Decoder) throws {
        value = try? Element(from: decoder)
    }
}

public struct DeviceCallLogEntry: Codable, Equatable, Sendable {
    public let tool: String
    public let source: DeviceSourceID
    public let at: TimeInterval
    public let succeeded: Bool
    public let errorCode: String?

    public init(
        tool: String, source: DeviceSourceID, at: TimeInterval,
        succeeded: Bool, errorCode: String?
    ) {
        self.tool = tool
        self.source = source
        self.at = at
        self.succeeded = succeeded
        self.errorCode = errorCode
    }

    /// 呈现人话：成功＝「调用成功」；失败带错误码原
    /// 文（如实，不粉饰）
    public var summaryLine: String {
        if succeeded { return "最近调用：成功" }
        return "最近调用：失败（\(errorCode ?? "device_error")）"
    }
}

// MARK: - 批二·授权状态机（系统授权铁律的纯函数落点）

/// 授权决策（批二）：引擎的授权请求函数一律先过
/// 本门再动作，把「系统授权铁律」落进代码而不是
/// 靠调用方自觉——
/// - proceed：现态可用（granted/limited/
///   notApplicable），直达业务，永不重走异步请求；
/// - requestOnce：只有未决定（notDetermined）才发
///   那一次系统请求；
/// - degrade：已拒绝/受限/只写——不请求、不重复弹
///   窗，引擎如实回权限错误，由呈现层给「去设置里
///   打开」的人话降级。
/// 纯函数钉测（DeviceCallsTests 全档覆盖）。
public enum DevicePermissionGate {
    public enum Decision: Equatable, Sendable {
        case proceed
        case requestOnce
        case degrade
    }

    public static func decision(
        for state: DevicePermissionState
    ) -> Decision {
        switch state {
        case .granted, .limited, .notApplicable:
            return .proceed
        case .notDetermined:
            return .requestOnce
        case .denied, .restricted, .writeOnly:
            return .degrade
        }
    }
}

// MARK: - 定位参数

/// 定位检索的量级收敛：附近地点检索有条数上限并
/// 在回执标 truncated
public enum EverydayLimits {
    /// 附近地点检索的条数上限
    public static let maxPlaces = 20
}

/// location_current 参数：没有入参——读哪儿、何时
/// 读由系统定位服务当下决定，智能体只负责问一次
public struct LocationCurrentArgs: Equatable, Sendable {
    /// 详情页本地试读也要构造，故公开 init
    public init() {}

    public static func parse(
        _ args: [String: JSONValue]
    ) throws -> LocationCurrentArgs {
        LocationCurrentArgs()
    }

    public var humanSummary: String { "查看当前位置" }
}

/// location_search_places 参数：关键词必填；条数
/// 缺省 10、收敛到 1...20（粒度在 App 侧收敛）
public struct LocationSearchPlacesArgs: Equatable, Sendable {
    public let query: String
    public let limit: Int

    public static func parse(
        _ args: [String: JSONValue]
    ) throws -> LocationSearchPlacesArgs {
        var limit = 10
        if case .number(let raw)? = args["limit"] {
            limit = Int(raw)
        }
        return LocationSearchPlacesArgs(
            query: try requiredString(args, "query", "搜索关键词"),
            limit: min(max(limit, 1), EverydayLimits.maxPlaces)
        )
    }

    public var humanSummary: String { "搜索附近地点：\(query)" }
}

/// location_geocode 参数：正向（地址→坐标）与逆向
/// （坐标→地址）恰给其一——同给必有歧义、同缺无
/// 从换算，解析层直接拒；坐标范围逐个校验
public struct LocationGeocodeArgs: Equatable, Sendable {
    public let address: String?
    public let latitude: Double?
    public let longitude: Double?

    public static func parse(
        _ args: [String: JSONValue]
    ) throws -> LocationGeocodeArgs {
        let address = optionalString(args, "address")
        var latitude: Double?
        var longitude: Double?
        if case .number(let raw)? = args["latitude"] {
            latitude = raw
        }
        if case .number(let raw)? = args["longitude"] {
            longitude = raw
        }
        let hasAddress = address != nil
        let hasCoordinate = latitude != nil && longitude != nil
        if (latitude == nil) != (longitude == nil) {
            throw DeviceToolError.invalidArguments(
                "纬度与经度要成对给"
            )
        }
        guard hasAddress != hasCoordinate else {
            throw DeviceToolError.invalidArguments(
                "地址与坐标只能给一个"
            )
        }
        if let latitude, latitude < -90 || latitude > 90 {
            throw DeviceToolError.invalidArguments("纬度超出范围")
        }
        if let longitude, longitude < -180 || longitude > 180 {
            throw DeviceToolError.invalidArguments("经度超出范围")
        }
        return LocationGeocodeArgs(
            address: address, latitude: latitude, longitude: longitude
        )
    }

    public var humanSummary: String {
        if let address { return "查这个地址的坐标：\(address)" }
        return "查这个坐标是什么地方"
    }
}

/// 媒体书目类别（media_library_search 的 kind）：
/// 封闭枚举，表外值在解析层拒、不下发执行层猜
