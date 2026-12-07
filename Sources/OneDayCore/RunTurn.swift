import Foundation

/// 任务制生成通道（/v1/runs）的客户端契约与状态机
/// （0.31.0，DESIGN-V4 §58）。本质依据：生成与连接分
/// 家——提交返回 run_id、生成在服务端独立跑完、结果
/// 落服务端会话 transcript；客户端断线/切后台/被杀
/// 都不取消生成，回来只做对账（status 轮询＋events
/// 重挂＋transcript 落定）。判定与实证见
/// oneday-design-review/hermes-generation-lifecycle-
/// analysis-20261110.md 与 §58 探针实录。
///
/// 本文件全部为纯值类型/纯函数：线上 DTO 的宽容解
/// 码、events SSE 帧解析、轮次状态机转移、待对账账
/// 本的增删查、transcript 本轮落定提取。网络动作在
/// App 层 HermesClient，驱动在 ChatView。

// MARK: - Run 状态

/// GET /v1/runs/{id} 与终态事件共用的状态词表（生
/// 产实测：queued/running/waiting_for_approval/
/// stopping/completed/failed/cancelled/interrupted）。
/// 未知词一律归 .unknown，不猜。
public enum RunStatusKind: String, Sendable, Equatable {
    case queued
    case running
    case waitingForApproval = "waiting_for_approval"
    /// 客户端工具协议（2026-12-02 试点）：模型现调
    /// 手机本地数据、run 挂起等 App 执行后经答复门
    /// 回结果（设计稿 §1.2 的运行状态投影）
    case waitingForClientTool = "waiting_for_client_tool"
    case stopping
    case completed
    case failed
    case cancelled
    case interrupted
    case unknown

    public static func from(_ raw: String?) -> RunStatusKind {
        guard let raw, let kind = RunStatusKind(rawValue: raw)
        else { return .unknown }
        return kind
    }

    /// 服务端终态：轮次命运已定，可进对账落定
    public var isTerminal: Bool {
        switch self {
        case .completed, .failed, .cancelled, .interrupted:
            return true
        case .queued, .running, .waitingForApproval,
             .waitingForClientTool, .stopping, .unknown:
            return false
        }
    }

    /// 仍在生成系（含等待审批与停止中）：不可当完成、
    /// 也不可当失败
    public var isActive: Bool {
        switch self {
        case .queued, .running, .waitingForApproval,
             .waitingForClientTool, .stopping:
            return true
        case .completed, .failed, .cancelled, .interrupted,
             .unknown:
            return false
        }
    }
}

// MARK: - 线上 DTO

/// POST /v1/runs 的 202 回执（生产实测形态：
/// {run_id, status: "started", replayed: bool}；幂等
/// 重演时 status 带当下状态、replayed=true）
public struct RunSubmitResponse: Decodable, Sendable, Equatable {
    public let runID: String
    public let statusRaw: String
    public let replayed: Bool
    /// 客户端工具协议的接受回执（设计稿 §1.3）：增
    /// 强版服务端在回执里带 `client_tools: {protocol,
    /// accepted: [...]}`，accepted 为实际接受的工具
    /// 名子集。**字段缺席＝原装服务端不支持**（nil 与
    /// 空集严格分开：空集＝支持但本轮一件不收、同样
    /// 回落注入；缺席＝连协议都不认识）。能力缓存据
    /// 此落账（ClientToolCapabilityStore）
    public let clientToolsAccepted: [String]?
    public let clientToolProtocolVersion: Int?
    /// 忙时三选回执（2026-12-05 后端契约）：实际生
    /// 效模式／请求模式／转向目标 run／降级来源与原
    /// 因／被打断的 run 集。旧服务端全缺席（nil），
    /// 客户端据此走旧排队呈现，不猜
    public let busyMode: BusyInputMode?
    public let requestedBusyMode: BusyInputMode?
    public let targetRunID: String?
    public let degradedFrom: BusyInputMode?
    public let degradedReason: String?
    public let interruptedRunIDs: [String]

    enum CodingKeys: String, CodingKey {
        case runID = "run_id"
        case statusRaw = "status"
        case replayed
        case clientTools = "client_tools"
        case busyMode = "busy_mode"
        case requestedBusyMode = "requested_busy_mode"
        case targetRunID = "target_run_id"
        case degradedFrom = "degraded_from"
        case degradedReason = "degraded_reason"
        case interruptedRunIDs = "interrupted_run_ids"
    }

    private struct ClientToolsReceipt: Decodable, Sendable, Equatable {
        let accepted: [String]?
        let protocolVersion: Int?

        enum CodingKeys: String, CodingKey {
            case accepted
            case protocolVersion = "protocol"
        }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        runID = try container.decode(String.self, forKey: .runID)
        statusRaw = try container.decodeIfPresent(
            String.self, forKey: .statusRaw
        ) ?? ""
        replayed = try container.decodeIfPresent(
            Bool.self, forKey: .replayed
        ) ?? false
        let receipt = try container.decodeIfPresent(
            ClientToolsReceipt.self, forKey: .clientTools
        )
        if let receipt {
            // 字段在席但 accepted 缺失＝支持协议、本
            // 轮一件不收，按空集落账（与字段缺席的
            // 「不认识协议」分开）
            clientToolsAccepted = receipt.accepted ?? []
            clientToolProtocolVersion = receipt.protocolVersion
        } else {
            clientToolsAccepted = nil
            clientToolProtocolVersion = nil
        }
        busyMode = try container.decodeIfPresent(
            BusyInputMode.self, forKey: .busyMode
        )
        requestedBusyMode = try container.decodeIfPresent(
            BusyInputMode.self, forKey: .requestedBusyMode
        )
        targetRunID = try container.decodeIfPresent(
            String.self, forKey: .targetRunID
        )
        degradedFrom = try container.decodeIfPresent(
            BusyInputMode.self, forKey: .degradedFrom
        )
        degradedReason = try container.decodeIfPresent(
            String.self, forKey: .degradedReason
        )
        interruptedRunIDs = try container.decodeIfPresent(
            [String].self, forKey: .interruptedRunIDs
        ) ?? []
    }

    public init(
        runID: String, statusRaw: String, replayed: Bool,
        clientToolsAccepted: [String]? = nil,
        clientToolProtocolVersion: Int? = nil,
        busyMode: BusyInputMode? = nil,
        requestedBusyMode: BusyInputMode? = nil,
        targetRunID: String? = nil,
        degradedFrom: BusyInputMode? = nil,
        degradedReason: String? = nil,
        interruptedRunIDs: [String] = []
    ) {
        self.runID = runID
        self.statusRaw = statusRaw
        self.replayed = replayed
        self.clientToolsAccepted = clientToolsAccepted
        self.clientToolProtocolVersion = clientToolProtocolVersion
        self.busyMode = busyMode
        self.requestedBusyMode = requestedBusyMode
        self.targetRunID = targetRunID
        self.degradedFrom = degradedFrom
        self.degradedReason = degradedReason
        self.interruptedRunIDs = interruptedRunIDs
    }

    /// 转向已被当前轮接受（回执 status=steered 且
    /// 实际模式 steer）：本条不建自己的 run，旧轮
    /// 继续跑、下一工具步吸收
    public var isSteerAccepted: Bool {
        statusRaw == "steered" && busyMode == .steer
    }
}

/// GET /v1/runs/{id} 的状态回执（宽容解码：字段随
/// 轮次阶段增减，缺失不打死整页）。status 之外，
/// output 是终态的完整回复（也是 failed 时服务端给
/// 的人话说明），error 为失败原文。
public struct RunStatusResponse: Decodable, Sendable, Equatable {
    public let runID: String?
    public let status: RunStatusKind
    public let output: String?
    public let error: String?
    public let sessionID: String?
    public let approvalRequestID: String?
    public let approvalCommand: String?
    public let approvalDescription: String?
    public let approvalChoices: [String]?
    public let approvalExecutionGeneration: Int?
    /// 挂起控制快照（设计稿 §1.2）：GET run 投影通
    /// 用列出全部 pending controls；客户端工具的恢
    /// 复路径（App 重进聊天找回挂起请求）只认这里
    public let pendingControls: [RunPendingControl]
    /// 未被吸收的转向文本（终态回执带出）：转向注入
    /// 后轮次先结束、模型没来得及吸收时服务端在此
    /// 交回原文，客户端回队重发、不许吞掉
    public let pendingSteer: String?

    /// 恢复用：当前挂起的客户端工具请求（无则 nil）
    public var clientToolPrompt: RunClientToolPrompt? {
        pendingControls.first(where: { $0.kind == "client_tool" })?
            .clientTool
    }

    enum CodingKeys: String, CodingKey {
        case runID = "run_id"
        case status
        case output
        case error
        case sessionID = "session_id"
        case requestID = "request_id"
        case pendingRequestID = "pending_request_id"
        case approvalRequestID = "approval_request_id"
        case command
        case description
        case reason
        case choices
        case executionGeneration = "execution_generation"
        case generation
        case approval
        case approvalRequest = "approval_request"
        case pendingApproval = "pending_approval"
        case pendingControls = "pending_controls"
        case pendingSteer = "pending_steer"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        runID = try container.decodeIfPresent(
            String.self, forKey: .runID
        )
        status = RunStatusKind.from(
            try container.decodeIfPresent(
                String.self, forKey: .status
            )
        )
        output = try container.decodeIfPresent(
            String.self, forKey: .output
        )
        error = try container.decodeIfPresent(
            String.self, forKey: .error
        )
        sessionID = try container.decodeIfPresent(
            String.self, forKey: .sessionID
        )
        let topRequestID = try container.decodeIfPresent(
            String.self, forKey: .requestID
        ) ?? container.decodeIfPresent(
            String.self, forKey: .pendingRequestID
        ) ?? container.decodeIfPresent(
            String.self, forKey: .approvalRequestID
        )
        let topCommand = try container.decodeIfPresent(
            String.self, forKey: .command
        )
        let topDescription = try container.decodeIfPresent(
            String.self, forKey: .description
        ) ?? container.decodeIfPresent(
            String.self, forKey: .reason
        )
        let topChoices = try container.decodeIfPresent(
            [String].self, forKey: .choices
        )
        let topGeneration = try container.decodeIfPresent(
            Int.self, forKey: .executionGeneration
        ) ?? container.decodeIfPresent(
            Int.self, forKey: .generation
        )
        let nested = try container.decodeIfPresent(
            ApprovalPayload.self, forKey: .approval
        ) ?? container.decodeIfPresent(
            ApprovalPayload.self, forKey: .approvalRequest
        ) ?? container.decodeIfPresent(
            ApprovalPayload.self, forKey: .pendingApproval
        )
        approvalRequestID = topRequestID ?? nested?.requestID
        approvalCommand = topCommand ?? nested?.command
        approvalDescription = topDescription ?? nested?.description ?? nested?.reason
        approvalChoices = topChoices ?? nested?.choices
        approvalExecutionGeneration = topGeneration
            ?? nested?.executionGeneration
            ?? nested?.generation
        // 单项解坏不许打死整页状态：整组 try? 兜底
        // 成空集（恢复路径失效但状态判定不受影响）
        let rawControls = (try? container.decodeIfPresent(
            [PendingControlPayload].self, forKey: .pendingControls
        )) ?? nil
        pendingControls = (rawControls ?? []).map { $0.control }
        pendingSteer = try container.decodeIfPresent(
            String.self, forKey: .pendingSteer
        )
    }

    public init(
        runID: String?, status: RunStatusKind, output: String?,
        error: String?, sessionID: String?, approvalRequestID: String? = nil,
        approvalCommand: String? = nil, approvalDescription: String? = nil,
        approvalChoices: [String]? = nil, approvalExecutionGeneration: Int? = nil,
        pendingControls: [RunPendingControl] = [],
        pendingSteer: String? = nil
    ) {
        self.runID = runID
        self.status = status
        self.output = output
        self.error = error
        self.sessionID = sessionID
        self.approvalRequestID = approvalRequestID
        self.approvalCommand = approvalCommand
        self.approvalDescription = approvalDescription
        self.approvalChoices = approvalChoices
        self.approvalExecutionGeneration = approvalExecutionGeneration
        self.pendingControls = pendingControls
        self.pendingSteer = pendingSteer
    }

    /// pending_controls 单项的宽容解码：键名随服务
    /// 端投影口径多源并存（prompt_id/request_id、
    /// tool/tool_name、arguments/args），逐键回落、
    /// 解不出整项丢弃不打死整页（数组元素解码失败
    /// 由上层 try? 兜底成空集的口径在 init 里处理）
    private struct PendingControlPayload: Decodable, Sendable, Equatable {
        let control: RunPendingControl

        enum CodingKeys: String, CodingKey {
            case kind
            case promptID = "prompt_id"
            case requestID = "request_id"
            case id
            case executionGeneration = "execution_generation"
            case generation
            case tool
            case toolName = "tool_name"
            case name
            case arguments
            case args
            case params
            case timeoutSeconds = "timeout_s"
            case timeout
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let kind = try c.decodeIfPresent(
                String.self, forKey: .kind
            ) ?? ""
            let promptID = try c.decodeIfPresent(
                String.self, forKey: .promptID
            ) ?? c.decodeIfPresent(String.self, forKey: .requestID)
                ?? c.decodeIfPresent(String.self, forKey: .id)
            let generation = try c.decodeIfPresent(
                Int.self, forKey: .executionGeneration
            ) ?? c.decodeIfPresent(Int.self, forKey: .generation)
            var clientTool: RunClientToolPrompt?
            if kind == "client_tool", let promptID {
                let toolName = try c.decodeIfPresent(
                    String.self, forKey: .tool
                ) ?? c.decodeIfPresent(String.self, forKey: .toolName)
                    ?? c.decodeIfPresent(String.self, forKey: .name)
                    ?? ""
                let arguments = try c.decodeIfPresent(
                    [String: JSONValue].self, forKey: .arguments
                ) ?? c.decodeIfPresent(
                    [String: JSONValue].self, forKey: .args
                ) ?? c.decodeIfPresent(
                    [String: JSONValue].self, forKey: .params
                ) ?? [:]
                let timeout = try c.decodeIfPresent(
                    Int.self, forKey: .timeoutSeconds
                ) ?? c.decodeIfPresent(Int.self, forKey: .timeout)
                clientTool = RunClientToolPrompt(
                    requestID: promptID,
                    toolName: toolName,
                    arguments: arguments,
                    timeoutSeconds: timeout,
                    executionGeneration: generation
                )
            }
            control = RunPendingControl(
                kind: kind,
                promptID: promptID,
                executionGeneration: generation,
                clientTool: clientTool
            )
        }
    }

    private struct ApprovalPayload: Decodable, Sendable, Equatable {
        let requestID: String?
        let command: String?
        let description: String?
        let reason: String?
        let choices: [String]?
        let executionGeneration: Int?
        let generation: Int?

        enum CodingKeys: String, CodingKey {
            case requestID = "request_id"
            case pendingRequestID = "pending_request_id"
            case approvalRequestID = "approval_request_id"
            case command
            case description
            case reason
            case choices
            case executionGeneration = "execution_generation"
            case generation
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            requestID = try c.decodeIfPresent(String.self, forKey: .requestID)
                ?? c.decodeIfPresent(String.self, forKey: .pendingRequestID)
                ?? c.decodeIfPresent(String.self, forKey: .approvalRequestID)
            command = try c.decodeIfPresent(String.self, forKey: .command)
            description = try c.decodeIfPresent(String.self, forKey: .description)
            reason = try c.decodeIfPresent(String.self, forKey: .reason)
            choices = try c.decodeIfPresent([String].self, forKey: .choices)
            executionGeneration = try c.decodeIfPresent(Int.self, forKey: .executionGeneration)
            generation = try c.decodeIfPresent(Int.self, forKey: .generation)
        }
    }
}

/// 一轮 run 的输入：纯文本走字符串形态；带图尾条走
/// 单元素消息数组形态（服务端 _run_user_message 取
/// 末元素 content，parts 数组原样透传——0.31.0 探针
/// 实测图片问答成立）。编码产物直接作请求体的
/// "input" 值。
public enum RunInput: Sendable {
    case text(String)
    case message(ChatMessage)

    public func encodedValue() throws -> Any {
        switch self {
        case .text(let text):
            return text
        case .message(let message):
            let data = try JSONEncoder().encode(message)
            let object = try JSONSerialization
                .jsonObject(with: data)
            guard let dict = object as? [String: Any] else {
                return [["role": message.role,
                         "content": message.content]]
            }
            return [dict]
        }
    }
}

// MARK: - Events 流

/// runs events 的一帧（data: JSON，键序为线上格式：
/// {event, run_id, timestamp, ...fields, seq}）。
/// 与现行渲染的映射（§58 探针实测）：
/// - message.delta＝正文增量；message.interim＝工具
///   旁白正文（现行 chat 通道里同为正文增量、无从区
///   分，合并同路）；
/// - tool.started/completed＝工具卡的起/落（complet-
///   ed 带 ≤500 字结果预览，全文以 transcript 为准）；
/// - reasoning.available＝思考的 500 字有损预览（生
///   产 admission 路径实测不发；思考全文以 transcr-
///   ipt 的 reasoning_content 对账回填为准）；
/// - run.<终态>＝轮次终态（completed 带 output）。
/// 运行中工具审批请求载荷（SSE `approval.request`）
public struct RunApprovalPrompt: Codable, Sendable, Equatable, Identifiable {
    public let requestID: String
    public let command: String
    public let description: String
    public let choices: [String]
    public let executionGeneration: Int?

    public var id: String { requestID }

    public init(
        requestID: String, command: String, description: String,
        choices: [String], executionGeneration: Int?
    ) {
        self.requestID = requestID
        self.command = command
        self.description = description
        self.choices = choices
        self.executionGeneration = executionGeneration
    }
}

/// 运行中客户端工具请求载荷（SSE `client_tool.
/// request`；客户端工具协议，设计稿 §1.2）：模型现
/// 调手机本地数据，服务端登记挂起、等发起 run 的
/// App 在本地执行后经 POST /v1/runs/{id}/client-
/// tool 答复。参数只收目录内的标量（v1 三工具的参
/// 数面：fresh/days_ahead/limit/include_completed），
/// 以 JSONValue 原样承载、执行器按工具名取值。
public struct RunClientToolPrompt: Sendable, Equatable, Identifiable {
    public let requestID: String
    public let toolName: String
    public let arguments: [String: JSONValue]
    public let timeoutSeconds: Int?
    public let executionGeneration: Int?

    public var id: String { requestID }

    public init(
        requestID: String, toolName: String,
        arguments: [String: JSONValue] = [:],
        timeoutSeconds: Int? = nil,
        executionGeneration: Int? = nil
    ) {
        self.requestID = requestID
        self.toolName = toolName
        self.arguments = arguments
        self.timeoutSeconds = timeoutSeconds
        self.executionGeneration = executionGeneration
    }

    /// 参数取值（执行器口径：范围钳制在执行器侧做，
    /// 这里只做类型宽容读取）
    public func intArgument(_ key: String) -> Int? {
        arguments[key]?.intValue
    }

    public func stringArgument(_ key: String) -> String? {
        arguments[key]?.stringValue
    }

    public func boolArgument(_ key: String) -> Bool? {
        arguments[key]?.boolValue
    }

    /// 只读状态卡的人话句（直播坞呈现口径，设计稿
    /// §3.4）：只写参数里真有的范围，取不到不编
    public var statusText: String {
        switch toolName {
        case ClientToolName.location:
            return "正在读取你的位置"
        case ClientToolName.calendar:
            let days = intArgument("days_ahead") ?? 4
            return "正在读取你的日历（今起 \(days) 天）"
        case ClientToolName.reminders:
            return "正在读取你的提醒事项"
        case ClientToolName.setAppearance:
            return "正在切换外观"
        default:
            return "正在读取你手机上的数据"
        }
    }
}

/// GET run 投影里的一个挂起控制项（`pending_
/// controls` 快照，设计稿 §1.2）：snapshot 是通用
/// 的——approval/clarify/client_tool 同列。客户端只
/// 对 client_tool 做恢复执行，其余 kind 原样保留
/// 形状、不解读。
public struct RunPendingControl: Sendable, Equatable {
    public let kind: String
    public let promptID: String?
    public let executionGeneration: Int?
    /// kind == "client_tool" 时的请求载荷；其余 kind
    /// 为 nil
    public let clientTool: RunClientToolPrompt?

    public init(
        kind: String, promptID: String?,
        executionGeneration: Int?,
        clientTool: RunClientToolPrompt? = nil
    ) {
        self.kind = kind
        self.promptID = promptID
        self.executionGeneration = executionGeneration
        self.clientTool = clientTool
    }
}

/// 运行中多选澄清请求载荷（SSE `clarify.request`）
public struct RunClarifyPrompt: Sendable, Equatable, Identifiable {
    public let requestID: String
    public let question: String
    public let options: [String]
    public let executionGeneration: Int?

    public var id: String { requestID }

    public init(
        requestID: String, question: String, options: [String],
        executionGeneration: Int?
    ) {
        self.requestID = requestID
        self.question = question
        self.options = options
        self.executionGeneration = executionGeneration
    }
}

public enum RunStreamEvent: Sendable, Equatable {
    case contentDelta(String)
    case interim(String)
    case interimBoundary
    case toolStarted(id: String, name: String, preview: String)
    case toolCompleted(
        id: String, name: String, preview: String, failed: Bool
    )
    case reasoningPreview(String)
    /// 文件部件到达（`message.part`，part.type ==
    /// "file"）：引用已齐，客户端即渲染文件卡、
    /// 下载走独立传输，不等流结束
    case filePart(FilePart)
    case approvalRequest(RunApprovalPrompt)
    case approvalResponded(requestID: String?, choice: String?)
    case clarifyRequest(RunClarifyPrompt)
    case clarifyResponded
    /// 客户端工具协议：模型现调本机数据（设计稿
    /// §1.2）；settled＝答复已落账/挂起已退役
    case clientToolRequest(RunClientToolPrompt)
    case clientToolResponded
    case terminal(kind: RunStatusKind, output: String?)
    case other(name: String)
}

/// Lifecycle events forwarded by Hermes for a delegated worker.
public struct RunChildProgress: Sendable, Equatable {
    public let id: String
    public let goal: String
    public let summary: String?
    public let state: String?
    public let sessionID: String?
}

public struct RunEventEnvelope: Sendable, Equatable {
    public let seq: Int?
    public let event: RunStreamEvent
    public var timestamp: Double?
    public var textPhase: TurnPartKind?
    public var child: RunChildProgress?
    /// 本轮 turn_id（滚动标题精确键接缝）：服务端
    /// 事件现行不带此字段（2026-12-05 字段白名单
    /// 核查：api_server_runs 事件构造全固定字段、
    /// platforms 面零 turn_id），轮询已改走插件
    /// /live/current 按会话取当前行＋LiveTitleGate
    /// 认领；解析器宽容提取保留——本体将来在任一
    /// 事件带上 turn_id 时可切回 /live 精确键
    public var turnID: String?

    public init(seq: Int?, event: RunStreamEvent) {
        self.seq = seq
        self.event = event
    }
}

/// events 订阅收尾原因（大厂口径）：缓冲没了要走
/// 状态／transcript 快照续屏，不能当「还在直播」空转。
public enum RunEventsEndReason: Sendable, Equatable {
    case liveEnded
    case bufferUnavailable
    case disconnected
}

/// runs events 的逐行解析器（SSE：data: 行承 JSON、
/// id: 行与注释行忽略——seq 以 JSON 内字段为准，
/// 实测每帧都带）。解不出的数据行回 nil，不打死整
/// 条流。
public struct RunEventParser: Sendable {
    public init() {}

    public mutating func consume(
        line: String
    ) -> RunEventEnvelope? {
        guard line.hasPrefix("data:") else { return nil }
        let payload = line.dropFirst(5)
            .trimmingCharacters(in: .whitespaces)
        guard !payload.isEmpty, payload != "[DONE]",
              let data = payload.data(using: .utf8),
              let object = try? JSONSerialization
                .jsonObject(with: data),
              let dict = object as? [String: Any],
              let name = dict["event"] as? String
        else { return nil }
        let seq = (dict["seq"] as? NSNumber)?.intValue
        func string(_ key: String) -> String? {
            dict[key] as? String
        }
        let event: RunStreamEvent
        switch name {
        case "message.delta":
            event = .contentDelta(string("delta") ?? "")
        case "message.interim":
            event = (dict["already_streamed"] as? Bool == true) ? .interimBoundary : .interim(string("text") ?? "")
        case "tool.started":
            event = .toolStarted(
                id: string("tool_call_id") ?? "",
                name: string("tool") ?? "",
                preview: string("preview") ?? ""
            )
        case "tool.completed":
            event = .toolCompleted(
                id: string("tool_call_id") ?? "",
                name: string("tool") ?? "",
                preview: string("preview") ?? "",
                failed: (dict["error"] as? Bool) ?? false
            )
        case "reasoning.available":
            event = .reasoningPreview(string("text") ?? "")
        case "message.part":
            // 文件部件：part 字典为主（{"type": "file",
            // file_id/file_name/file_size/mime_type/sha256/
            // download_url}）；顶层平铺字段为兜底。非
            // file 类型或解不出 → other，不打死整条流
            let partDict = (dict["part"] as? [String: Any])
                ?? (dict["file"] as? [String: Any])
            let partObject: [String: Any]? = partDict ?? (
                (dict["file_id"] as? String) != nil ? dict : nil
            )
            if let partObject,
               (partObject["type"] as? String ?? "file") == "file"
               || (partObject["type"] as? String) == "input_file",
               JSONSerialization.isValidJSONObject(partObject),
               let data = try? JSONSerialization.data(withJSONObject: partObject),
               let file = try? JSONDecoder().decode(FilePart.self, from: data),
               file.isValid {
                event = .filePart(file)
            } else {
                event = .other(name: name)
            }
        case "approval.request":
            let requestID = string("request_id") ?? string("prompt_id") ?? UUID().uuidString
            let command = string("command") ?? ""
            let description = string("description") ?? string("reason") ?? "需要你确认执行此操作"
            let rawChoices = (dict["choices"] as? [String]) ?? ["once", "session", "deny"]
            let gen = (dict["execution_generation"] as? NSNumber)?.intValue
                ?? (dict["generation"] as? NSNumber)?.intValue
            event = .approvalRequest(RunApprovalPrompt(
                requestID: requestID,
                command: command,
                description: description,
                choices: rawChoices,
                executionGeneration: gen
            ))
        case "approval.responded":
            event = .approvalResponded(requestID: string("request_id"), choice: string("choice"))
        case "clarify.request":
            let requestID = string("request_id") ?? string("prompt_id") ?? string("clarify_id") ?? UUID().uuidString
            let question = string("question") ?? string("prompt") ?? "请补充说明或选择一个选项"
            let options = (dict["options"] as? [String]) ?? (dict["choices"] as? [String]) ?? []
            let gen = (dict["execution_generation"] as? NSNumber)?.intValue
                ?? (dict["generation"] as? NSNumber)?.intValue
            event = .clarifyRequest(RunClarifyPrompt(
                requestID: requestID,
                question: question,
                options: options,
                executionGeneration: gen
            ))
        case "clarify.responded":
            event = .clarifyResponded
        case "client_tool.request":
            let requestID = string("request_id") ?? string("prompt_id") ?? UUID().uuidString
            let toolName = string("tool") ?? string("tool_name") ?? string("name") ?? ""
            let rawArgs = (dict["arguments"] as? [String: Any])
                ?? (dict["args"] as? [String: Any])
                ?? (dict["params"] as? [String: Any])
                ?? [:]
            let arguments: [String: JSONValue] = {
                guard JSONSerialization.isValidJSONObject(rawArgs),
                      let data = try? JSONSerialization.data(
                        withJSONObject: rawArgs
                      ),
                      let decoded = try? JSONDecoder().decode(
                        [String: JSONValue].self, from: data
                      )
                else { return [:] }
                return decoded
            }()
            let timeout = (dict["timeout_s"] as? NSNumber)?.intValue
                ?? (dict["timeout"] as? NSNumber)?.intValue
            let gen = (dict["execution_generation"] as? NSNumber)?.intValue
                ?? (dict["generation"] as? NSNumber)?.intValue
            event = .clientToolRequest(RunClientToolPrompt(
                requestID: requestID,
                toolName: toolName,
                arguments: arguments,
                timeoutSeconds: timeout,
                executionGeneration: gen
            ))
        case "client_tool.settled", "client_tool.responded":
            event = .clientToolResponded
        case "run.completed":
            event = .terminal(
                kind: .completed, output: string("output")
            )
        case "run.failed":
            event = .terminal(
                kind: .failed, output: string("output")
            )
        case "run.cancelled":
            event = .terminal(kind: .cancelled, output: nil)
        case "run.interrupted":
            event = .terminal(kind: .interrupted, output: nil)
        default:
            event = .other(name: name)
        }
        let isText = name == "message.delta" || name == "message.interim"
        let hidden = isText && (string("phase") == "analysis" || string("display_kind") == "hidden" || dict["hidden"] as? Bool == true)
        var envelope = RunEventEnvelope(seq: seq, event: hidden ? .other(name: name) : event)
        if name == "message.delta" && !hidden {
            switch string("phase") {
            case "final_answer", "final": envelope.textPhase = .final
            case "commentary": envelope.textPhase = .narration
            default: break
            }
        }
        envelope.timestamp = (dict["timestamp"] as? NSNumber)?.doubleValue
        envelope.turnID = string("turn_id").flatMap {
            $0.isEmpty ? nil : $0
        }
        if name == "subagent.start" || name == "subagent.complete" {
            let id = string("subagent_id") ?? string("child_session_id")
            if let id, !id.isEmpty {
                envelope.child = RunChildProgress(id: id, goal: string("goal") ?? "",
                    summary: string("summary") ?? string("preview"), state: string("status"),
                    sessionID: string("child_session_id"))
            }
        }
        return envelope
    }
}

// MARK: - 轮次状态机

/// 一轮 run 在客户端的相位（0.31.0，与 0.20.0 的
/// 切后台对账合并为一套——旧 PendingStreamRecovery
/// 与「删半截重发」整类退役，见 §58）。铁律：生成
/// 阶段的流断/切后台永远先进 .unknown（结果未知），
/// 绝不映射成网络错误、绝不自动重发；落定只认
/// transcript。
public enum RunTurnPhase: Sendable, Equatable {
    /// 提交中（POST 未回执，含同 key 重演提交）
    case submitting
    /// 生成中（已受理；stopping＝已发停止、等终态）
    case generating(stopping: Bool)
    /// 结果未知（流断/后台/进程中断后待对账）
    case unknown
    /// 对账中（查状态/拉 transcript 落定）
    case reconciling
    /// 完成（成品已落定本地）
    case finished
    /// 失败（服务端终态 failed 或提交被拒）
    case failed
    /// 真取消（stop 落定/中断终态）
    case cancelled
}

public enum RunTurnEvent: Sendable, Equatable {
    case submitAccepted
    /// 提交被明确拒绝（鉴权/参数/状态码类真失败）
    case submitRejected
    /// 提交结果不明（超时/瞬断：服务端可能已受理，
    /// 靠同 Idempotency-Key 重演或对账定性）
    case submitAmbiguous
    /// events 流断开（切后台被系统掐断同路）
    case streamLost
    case foregrounded
    /// 对账得知仍在生成
    case statusRunning
    /// 对账/事件得知服务端终态
    case statusTerminal(RunStatusKind)
    /// 状态记录查不到（过期/404：转 transcript 定性）
    case statusMissing
    /// transcript 已含本轮落定段
    case transcriptSettled
    /// transcript 尚无本轮落定段
    case transcriptPending
    case stopRequested
    /// 对账预算耗尽：停在未知（体面出口，非错误）
    case settleExhausted
}

public struct RunTurnStateMachine: Sendable, Equatable {
    public private(set) var phase: RunTurnPhase = .submitting
    /// 已知的服务端终态（落定走向据此分 finished/
    /// failed/cancelled）；nil＝尚无终态证据
    public private(set) var terminalKind: RunStatusKind?
    public private(set) var stopRequested = false

    public init() {}

    public var isSettled: Bool {
        switch phase {
        case .finished, .failed, .cancelled: return true
        case .submitting, .generating, .unknown,
             .reconciling: return false
        }
    }

    @discardableResult
    public mutating func apply(
        _ event: RunTurnEvent
    ) -> RunTurnPhase {
        if isSettled { return phase }
        switch (phase, event) {
        // MARK: 提交中
        case (.submitting, .submitAccepted):
            phase = .generating(stopping: stopRequested)
        case (.submitting, .submitRejected):
            phase = .failed
        case (.submitting, .submitAmbiguous),
             (.submitting, .streamLost):
            phase = .unknown
        case (.submitting, .stopRequested):
            stopRequested = true
        // MARK: 生成中
        case (.generating, .streamLost):
            phase = .unknown
        case (.generating, .stopRequested):
            stopRequested = true
            phase = .generating(stopping: true)
        case (.generating, .statusTerminal(let kind)):
            terminalKind = kind
            phase = .reconciling
        case (.generating, .transcriptSettled):
            // 部分落定路径未先经 statusTerminal 进
            // reconciling；直接 settled 以免相位卡在
            // generating，胶囊长期「正在回复」
            phase = settledPhase
        case (.generating, .statusRunning):
            break
        // MARK: 未知
        case (.unknown, .foregrounded),
             (.unknown, .submitAccepted):
            phase = .reconciling
        case (.unknown, .statusRunning):
            phase = .generating(stopping: stopRequested)
        case (.unknown, .statusTerminal(let kind)):
            terminalKind = kind
            phase = .reconciling
        case (.unknown, .stopRequested):
            stopRequested = true
        case (.unknown, .statusMissing),
             (.unknown, .settleExhausted):
            break
        // MARK: 对账中
        case (.reconciling, .statusRunning):
            phase = .generating(stopping: stopRequested)
        case (.reconciling, .statusTerminal(let kind)):
            terminalKind = kind
        case (.reconciling, .transcriptSettled):
            phase = settledPhase
        case (.reconciling, .settleExhausted):
            phase = .unknown
        case (.reconciling, .stopRequested):
            stopRequested = true
        case (.reconciling, .transcriptPending),
             (.reconciling, .statusMissing),
             (.reconciling, .foregrounded):
            break
        default:
            break
        }
        return phase
    }

    /// transcript 落定时的终局相位：优先服务端终态，
    /// 其次停止意图，最后按完成处理（transcript-only
    /// 定性路径）
    private var settledPhase: RunTurnPhase {
        switch terminalKind {
        case .completed, .none: return .finished
        case .failed: return .failed
        case .cancelled, .interrupted: return .cancelled
        case .queued, .running, .waitingForApproval,
             .waitingForClientTool, .stopping, .unknown:
            return stopRequested ? .cancelled : .finished
        }
    }
}

// MARK: - App 级对账决策

/// App 级对账的单轮决策（纯函数）：回前台/网络恢
/// 复时对账本里全部未落定 run 逐条定动作——与前
/// 台 reconcileRun 的落定语义同源（状态只报命运、
/// transcript 才是成品），但 App 级无「访问」概念：
/// 查不到/无证据一律保持未知，不记 missing 访问、
/// 不下终局裁决（那归前台对账的跨访问累计），更
/// 不许据此定性失败/中断。查询抛错＝无证据，由调
/// 用方直接按 .keepUnknown 处理、不经本函数。
public enum RunReconcileDecision: Sendable, Equatable {
    /// 服务端终态已定：transcript 落定；段缺失时
    /// 再按状态合成兜底（失败判失败、completed 有
    /// output 才合成、interrupted/cancelled 静默关账）
    case settleTerminal
    /// 仍在生成：挂后台哨兵续跟，落定等终态到达
    case watchWhileRunning
    /// 状态记录查不到（404）：先 transcript 定性，
    /// 无段保持未知（账本保留、下次触发续查）
    case transcriptOrKeepUnknown
    /// 未知状态词：无证据，保持未知
    case keepUnknown

    public static func decide(
        status: RunStatusKind?
    ) -> RunReconcileDecision {
        guard let status else {
            return .transcriptOrKeepUnknown
        }
        if status.isTerminal { return .settleTerminal }
        if status.isActive { return .watchWhileRunning }
        return .keepUnknown
    }
}

// MARK: - 待对账账本

/// 一轮未落定 run 的持久记账（杀进程可恢复）：提交
/// 前先落账（runID 可后补）、落定即删。重演提交与
/// 对账所需的全部凭据在此——Idempotency-Key＋服务
/// 端会话＋本轮用户条目锚点。落盘在 App 层
/// （UserDefaults JSON，与 SideChatStore 同模式）。
public struct PendingRunApproval: Codable, Sendable, Equatable {
    public let prompt: RunApprovalPrompt
    public let createdAt: Date
    public init(prompt: RunApprovalPrompt, createdAt: Date) {
        self.prompt = prompt
        self.createdAt = createdAt
    }
}

public struct RunLedgerEntry: Codable, Sendable, Equatable {
    public var wireBusyMode: BusyInputMode?
    public var pendingApprovals: [PendingRunApproval] = []
    public var approvalEventSeq: Int?
    public var threadID: String
    public var sessionID: String
    public var runID: String?
    public var idempotencyKey: String
    public var userEntryID: String
    /// 本轮用户消息原文（287 件一）：活动流水本轮行
    /// 的标题摘句素材——账本是客户端唯一握有本轮原
    /// 话的地方。旧落盘账无此字段，解码缺省 nil
    public var userText: String?
    /// 本轮带外指令（带外通道包，2026-12-02）：本
    /// 机实时上下文块改走 runs 的 instructions 通道
    /// 后，正文只剩原话——提交回执丢失同 key 重演时
    /// 须同体带上本字段，模型才不丢本轮上下文。旧
    /// 落盘账无此字段，解码缺省 nil（重演降级为无
    /// 上下文，与从未注入等价、不出错）
    public var instructions: String?
    public var submittedAt: Date
    public var stopRequested: Bool
    /// run 丢失对账累计（发送失败机制包·语义 7）：
    /// status 真查不到（404）且 transcript 无迹的
    /// 对账访问次数＋首次查不到的时刻，跨访问落盘
    /// 累计。旧口径 600s 期限只在单次调用内——run
    /// 被服务端丢失后每次访问重磨 600s、永无终局
    /// （断环 B2），账本成活账。此二字段是终局裁
    /// 决（RunLedger.missingRunIsLost）的唯一材料
    public var missingReconcileCount: Int
    public var firstMissingAt: Date?

    public init(
        threadID: String, sessionID: String, runID: String?,
        idempotencyKey: String, userEntryID: String,
        userText: String? = nil,
        instructions: String? = nil,
        submittedAt: Date, stopRequested: Bool = false,
        missingReconcileCount: Int = 0,
        firstMissingAt: Date? = nil
    ) {
        self.threadID = threadID
        self.sessionID = sessionID
        self.runID = runID
        self.idempotencyKey = idempotencyKey
        self.userEntryID = userEntryID
        self.userText = userText
        self.instructions = instructions
        self.submittedAt = submittedAt
        self.stopRequested = stopRequested
        self.missingReconcileCount = missingReconcileCount
        self.firstMissingAt = firstMissingAt
    }

    private enum CodingKeys: String, CodingKey {
        case threadID, sessionID, runID, idempotencyKey, wireBusyMode
        case userEntryID, userText, instructions, submittedAt
        case stopRequested
        case pendingApprovals, approvalEventSeq, missingReconcileCount, firstMissingAt
    }

    /// 存量落盘 JSON 无丢失累计二字段：缺键按零账
    /// 解，不许整账解码失败连坐全部未落定轮
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(
            keyedBy: CodingKeys.self
        )
        approvalEventSeq = try container.decodeIfPresent(Int.self, forKey: .approvalEventSeq)
        wireBusyMode = try container.decodeIfPresent(BusyInputMode.self, forKey: .wireBusyMode)
        pendingApprovals = try container.decodeIfPresent([PendingRunApproval].self, forKey: .pendingApprovals) ?? []
        threadID = try container.decode(
            String.self, forKey: .threadID
        )
        sessionID = try container.decode(
            String.self, forKey: .sessionID
        )
        runID = try container.decodeIfPresent(
            String.self, forKey: .runID
        )
        idempotencyKey = try container.decode(
            String.self, forKey: .idempotencyKey
        )
        userEntryID = try container.decode(
            String.self, forKey: .userEntryID
        )
        userText = try container.decodeIfPresent(
            String.self, forKey: .userText
        )
        instructions = try container.decodeIfPresent(
            String.self, forKey: .instructions
        )
        submittedAt = try container.decode(
            Date.self, forKey: .submittedAt
        )
        stopRequested = try container.decodeIfPresent(
            Bool.self, forKey: .stopRequested
        ) ?? false
        missingReconcileCount = try container
            .decodeIfPresent(
                Int.self, forKey: .missingReconcileCount
            ) ?? 0
        firstMissingAt = try container.decodeIfPresent(
            Date.self, forKey: .firstMissingAt
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(
            keyedBy: CodingKeys.self
        )
        try container.encodeIfPresent(approvalEventSeq, forKey: .approvalEventSeq)
        try container.encodeIfPresent(wireBusyMode, forKey: .wireBusyMode)
        if !pendingApprovals.isEmpty { try container.encode(pendingApprovals, forKey: .pendingApprovals) }
        try container.encode(threadID, forKey: .threadID)
        try container.encode(sessionID, forKey: .sessionID)
        try container.encodeIfPresent(runID, forKey: .runID)
        try container.encode(
            idempotencyKey, forKey: .idempotencyKey
        )
        try container.encode(userEntryID, forKey: .userEntryID)
        try container.encodeIfPresent(userText, forKey: .userText)
        try container.encodeIfPresent(
            instructions, forKey: .instructions
        )
        try container.encode(submittedAt, forKey: .submittedAt)
        try container.encode(stopRequested, forKey: .stopRequested)
        try container.encode(
            missingReconcileCount, forKey: .missingReconcileCount
        )
        try container.encodeIfPresent(
            firstMissingAt, forKey: .firstMissingAt
        )
    }
}

public enum RunLedger {
    /// §451（发送机制换代）：同线程多条并存——身份
    /// 键＝(threadID, userEntryID)。提交可先行多轮
    /// （服务端 FIFO 排班），账本逐条记各轮凭据；同
    /// 键 upsert 原位更新（提交前落账→受理后补
    /// runID 是同一条的两写，不许换位改序）。旧单
    /// 条口径（同线程只留一条、新轮覆盖旧账）随发
    /// 送互斥退役而作废；存量落盘数据同为数组、读
    /// 入天然兼容。
    public static func upsert(
        _ entries: [RunLedgerEntry], _ entry: RunLedgerEntry
    ) -> [RunLedgerEntry] {
        var next = entries
        if let index = next.firstIndex(where: {
            $0.threadID == entry.threadID
                && $0.userEntryID == entry.userEntryID
        }) {
            next[index] = entry
        } else {
            next.append(entry)
        }
        return next
    }

    /// 线程内最早一条未落定账（提交序 FIFO 头）：
    /// 恢复/对账的接管点恒取它——后条再急也不许越
    /// 过头条落定（消费按提交序，§451 App-3）
    public static func entry(
        forThreadID id: String, in entries: [RunLedgerEntry]
    ) -> RunLedgerEntry? {
        RunLedger.entries(forThreadID: id, in: entries).first
    }

    /// 线程内全部未落定账，按提交序（submittedAt）
    public static func entries(
        forThreadID id: String, in entries: [RunLedgerEntry]
    ) -> [RunLedgerEntry] {
        entries
            .filter { $0.threadID == id }
            .sorted { $0.submittedAt < $1.submittedAt }
    }

    /// 整线程清账（线程删除等全清口径才用；单轮落
    /// 定清账走 removing(userEntryID:)——多条并存
    /// 后按线程删会误清同线程其他未落定轮）
    public static func removing(
        threadID: String, from entries: [RunLedgerEntry]
    ) -> [RunLedgerEntry] {
        entries.filter { $0.threadID != threadID }
    }

    /// 单轮清账：只删本轮这一条
    public static func removing(
        userEntryID: String, from entries: [RunLedgerEntry]
    ) -> [RunLedgerEntry] {
        entries.filter { $0.userEntryID != userEntryID }
    }

    /// run 丢失终局裁决（发送失败机制包·语义 7）：
    /// 查不到的对账访问累计达 3 次，或首次查不到
    /// 距今满 24h——给「结果丢失」终局（条目落可
    /// 重发失败面、账本摘除），不许活账本无限续磨。
    /// 次数与时长双闸取或：勤访问的用户三次见分
    /// 晓，久不打开的用户 24h 后一进线程即裁决
    public static let lostRunMissingVisitLimit = 3
    public static let lostRunMissingAgeLimit: TimeInterval =
        24 * 3600

    public static func missingRunIsLost(
        missingCount: Int, firstMissingAt: Date?, now: Date
    ) -> Bool {
        if missingCount >= lostRunMissingVisitLimit {
            return true
        }
        if let firstMissingAt,
           now.timeIntervalSince(firstMissingAt)
               >= lostRunMissingAgeLimit {
            return true
        }
        return false
    }
}

/// §451 提交错误分型（与 driveRun 提交段同口径单
/// 源）：提交泵 performSubmit 与 driveRun 共用同一
/// 分型——确定未发出（设备无网、请求没出设备）折
/// 回待发巷；瞬断（transientNetwork）有界重试、同
/// key 重演回原 run；其余为明确拒绝，但回执不明
/// 两形除外（2xx 解码失败、5xx——受理与否判不
/// 出，归结果未知，见下段）。429（全局并发帽）经
/// 客户端 rateLimited 到达、走等待门（提交段内按
/// Retry-After 等待，不落失败）；409（queue_full）
/// 归明确拒绝：条目落 .failed 未受理失败，堵泵走
/// 发件箱重试轨（DESIGN §451）。
///
/// 发送失败机制包（横扫 P1-1 关账）：非 Hermes-
/// Error 不再一律判瞬态——判不出成因的错误单列
/// .unknown，只许在单次尝试内再试 1 次，耗尽走
/// 结果未知（账本留席交对账，不定性为错误、不
/// 直落失败）。2026-12-02 回执对账审计第 1 条补
/// 洞：.unknown 的定义扩为「结果未知」双形——成
/// 因判不出（非 HermesError）与回执不明（Hermes-
/// Error.isSubmitReceiptUnclear：解码失败/5xx，
/// run 可能已建成）同归此档、同走 1 次重试＋账
/// 本留席交对账，绝不许冒充明确拒绝摘账标失败。
/// 本分型只是「单次尝试内的传输手段」（语义
/// 2）：不持独立预算、不增发件箱次数账，条目一
/// 生的自动预算只在 OutboxAutoRetryPolicy 一本账
public enum RunSubmitRetry {
    public enum Classification: Sendable {
        case notSentOffline
        case transient
        case unknown
        case rejected
    }

    /// 瞬态重试上限（driveRun 同值：首投之外至多
    /// 再试 2 次，恒同幂等键）
    public static let maxTransientRetries = 2

    /// 未知成因重试上限：只试 1 次——判不出的错误
    /// 不配拿瞬态的全额重试（P1-1）
    public static let maxUnknownRetries = 1

    public static func classify(
        _ error: Error
    ) -> Classification {
        guard let hermesError = error as? HermesError
        else { return .unknown }
        if case .notSentOffline = hermesError {
            return .notSentOffline
        }
        if hermesError.isTransient { return .transient }
        // 结果未知补洞（2026-12-02 回执对账审计第
        // 1 条）：回执不明两形（2xx 解码失败、准入
        // 后 5xx）受理与否判不出——旧口径在此直落
        // .rejected，performSubmit 随之摘账本＋标
        // 失败，run 其实可能已建成、自断对账路。
        // 现归 .unknown：同 key 再试 1 次，耗尽账
        // 本留席交既有对账环核实（重演取回/run-
        // Status 对账），查实前不许向用户报失败
        if hermesError.isSubmitReceiptUnclear {
            return .unknown
        }
        return .rejected
    }
}

// MARK: - Transcript 落定

/// 本轮在服务端 transcript 里的落定段（对账提取）：
/// 锚点＝transcript 最后一条 user 行之后的段（同会
/// 话同时至多一轮在飞，末尾 user 行必属本轮）。工
/// 具卡走 ToolCardBuilder 既有配对拼装；思考取各
/// assistant 行 reasoning_content 拼接（实测思考挂
/// 在工具调用行上、终答行常为空）；正文取段内全部
/// 非空 assistant 正文按序拼接（与直播合并成一条
/// 的现行呈现同构）；failed_turn 行＝服务端失败边
/// 界（不当答案呈现）；hidden 行不呈现。
public struct SettledRunTurn: Sendable, Equatable {
    /// 段内已有本轮产物（工具行/正文/思考/失败行任一）
    public var found: Bool
    public var toolCards: [ToolCard]
    public var reasoning: String?
    public var finalText: String?
    /// 按段分条的正文（一条助理泡一段）；空＝无正文。
    /// finalText 仍为 "\n\n" 拼接，供朗读/旧调用方。
    public var finalTexts: [String]
    public struct TextOrigin: Sendable, Equatable {
        public let rowID: Int?
        public let date: Date
    }
    /// 服务端只有最终 output 时，沿用直播有序部件的
    /// 先后顺序，供本地时间线排序（2026-12-05 有序
    /// 部件重构：落定序即部件序，不再有中间排序账本）
    public mutating func applyOrderedParts(
        _ turn: OrderedTurnParts, at start: Date
    ) {
        var textDates: [Int: Date] = [:]
        var cardDates: [String: Date] = [:]
        var slot = 0
        func nextDate() -> Date {
            defer { slot += 1 }
            return start.addingTimeInterval(Double(slot) * 0.001)
        }
        for part in turn.parts {
            switch part.kind {
            case .narration, .final:
                if let index = part.segmentIndex {
                    textDates[index] = nextDate()
                }
            case .tool, .interactive:
                if let id = part.toolID {
                    cardDates[id] = nextDate()
                }
            case .thinking, .file:
                // 思考与文件不参与正文/工具卡的时刻
                // 账本：文件卡随其条目落位，不另占时序
                break
            }
        }
        textOrigins = finalTexts.enumerated().compactMap { index, text in
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            return TextOrigin(rowID: nil, date: textDates[index] ?? nextDate())
        }
        toolCardDates = toolCards.map { cardDates[$0.id] ?? nextDate() }
    }
    public var textOrigins: [TextOrigin] = []
    /// Some terminal snapshots begin at the last model step. Preserve proven
    /// earlier segments without assigning them the server ID of that step.
    public mutating func retainObservedPrefix(_ observed: [String], fallbackDate: Date, finalStepOnly: Bool = false) {
        guard !failed, let first = displayTexts.first, !observed.isEmpty else { return }
        let match = observed.firstIndex { !$0.isEmpty && first.hasPrefix($0) }
        let count = match ?? (finalStepOnly ? max(0, observed.count - 1) : 0)
        guard count > 0 else { return }
        let prefix = Array(observed.prefix(count))
        let original = displayTexts
        let base = textOrigins.first?.date ?? assistantRowDate ?? fallbackDate
        if textOrigins.isEmpty, original.count == 1 {
            textOrigins = [.init(rowID: assistantRowID, date: base)]
        }
        finalTexts = prefix + original
        finalText = finalTexts.joined(separator: "\n\n")
        textOrigins = prefix.indices.map { .init(rowID: nil, date: base.addingTimeInterval(Double($0 - count) * 0.001)) } + textOrigins
        assistantRowID = nil
    }
    public var displayTexts: [String] {
        let parts = finalTexts.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        if parts.isEmpty, let finalText, !finalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return [finalText]
        }
        return parts
    }

    public var failed: Bool
    /// 服务端失败边界行原文（横幅文案兜底）
    public var failureText: String?
    /// 台账 187：本轮锚点 user 行的服务端行 id（段
    /// 定位键：§451 起即入参锚行本身、无锚口径下
    /// 为末条 user 行——恒精确）：
    /// 落定点据此给本地 user 条目钉 serverRowID（反
    /// 应寻址坐标）；取不到（异常 id）为 nil
    public var userRowID: Int?
    /// 台账 187：终答正文的服务端行 id——仅当正文
    /// 恰出自段内一条 assistant 行时给出；多行拼接
    /// 成文时钉任一行都是错址，恒 nil（那类条目的
    /// 钉桩留给导入/回补路径，行被拆开落盘后各自成
    /// 条目、坐标自明）
    public var assistantRowID: Int?
    /// 总表 203／§441：本轮最终 assistant 行的选
    /// 择框载荷与行 id——提取口在段内取带 options
    /// 的最后一条 assistant 行（终态 attach 每轮
    /// 至多挂一行）；落定点据此播种本机覆盖层。
    /// 失败轮恒 nil（失败分支先行返回）
    public var options: MessageOptions?
    public var optionsRowID: Int?
    /// 服务端内联交付附件（2.6.1+：供落定时预灌 DeliveryStore）
    public var attachments: [BridgeDelivery]
    /// 0.51.2 修复（真机三报之三·消息乱序）：落定
    /// 条目的行级服务端时刻——锚点 user 行／终答
    /// 正文末行／每张工具卡各自来源行。落定据此
    /// 写 createdAt，废除旧「本地 endDate＋毫秒偏
    /// 移」重盖戳（双时钟混排正是乱序病灶）；取
    /// 不到为 nil、落定回落旧口径兜底
    public var userRowDate: Date?
    public var assistantRowDate: Date?
    public var toolCardDates: [Date?]
    /// 0.51.2 修复（真机三报之二·密码卡不显示）：
    /// 凭据请求结构化块（服务端 2.17.2 起随消息顶
    /// 层 vault_request 下发）与挂载行 id——提取口
    /// 在段内取带块的最后一条 assistant 行（终态
    /// attach 每轮至多挂一行，与 options 同口
    /// 径）；落定点据此播种本机覆盖层，端上凭块
    /// 同步渲染、不再二次拉取
    public var vaultRequest: MessageVaultRequest?
    public var vaultRequestRowID: Int?

    public init(
        found: Bool, toolCards: [ToolCard], reasoning: String?,
        finalText: String?, failed: Bool, failureText: String?,
        userRowID: Int? = nil, assistantRowID: Int? = nil,
        options: MessageOptions? = nil, optionsRowID: Int? = nil,
        attachments: [BridgeDelivery] = [],
        userRowDate: Date? = nil, assistantRowDate: Date? = nil,
        toolCardDates: [Date?] = [],
        vaultRequest: MessageVaultRequest? = nil,
        vaultRequestRowID: Int? = nil,
        finalTexts: [String]? = nil
    ) {
        self.found = found
        self.toolCards = toolCards
        self.reasoning = reasoning
        self.finalText = finalText
        if let finalTexts {
            self.finalTexts = finalTexts
        } else if let finalText, !finalText.isEmpty {
            self.finalTexts = [finalText]
        } else {
            self.finalTexts = []
        }
        self.failed = failed
        self.failureText = failureText
        self.userRowID = userRowID
        self.assistantRowID = assistantRowID
        self.options = options
        self.optionsRowID = optionsRowID
        self.attachments = attachments
        self.userRowDate = userRowDate
        self.assistantRowDate = assistantRowDate
        self.toolCardDates = toolCardDates
        self.vaultRequest = vaultRequest
        self.vaultRequestRowID = vaultRequestRowID
    }

    public static let notFound = SettledRunTurn(
        found: false, toolCards: [], reasoning: nil,
        finalText: nil, failed: false, failureText: nil
    )
}

public enum RunTranscriptSettle {
    public static func settle(
        messages: [SessionMessage]
    ) -> SettledRunTurn {
        settle(messages: messages, anchorRowID: nil)
    }

    /// §451（发送机制换代）锚定提取：本轮 user 行以
    /// 服务端行 id 定位，段＝锚行之后、下一条 user
    /// 行之前——多轮已受理时，后轮的 user/assistant
    /// 行不许串进本轮段（旧「末条 user 行」锚在多
    /// 轮并存、对账迟到时必串段，本函数是其替代）。
    /// 锚已给出但 transcript 无此行＝本轮段尚未落
    /// 盘：回 .notFound 由对账重试，绝不回落末条锚
    /// （宁迟勿错）。anchorRowID 为 nil 沿旧口径
    /// （锚＝末条 user 行、段至 transcript 末尾），
    /// 供尚无服务端行 id 的调用方兼容。
    public static func settle(
        messages: [SessionMessage], anchorRowID: Int?
    ) -> SettledRunTurn {
        let messages = SessionHistoryImport.visibleTranscript(messages)
        let anchorIndex: Int
        if let anchorRowID {
            guard let index = messages.firstIndex(where: {
                $0.role == "user" && Self.rowID($0) == anchorRowID
            }) else { return .notFound }
            anchorIndex = index
        } else {
            guard let index = messages.lastIndex(
                where: { $0.role == "user" }
            ) else { return .notFound }
            anchorIndex = index
        }
        // 忙时转向行（display_kind=steer）是本轮内的
        // 注入、不是下一轮起点——段界只认普通 user
        // 行，否则转向后的终条会被截在本轮之外丢失
        let segmentEnd = messages[(anchorIndex + 1)...]
            .firstIndex {
                $0.role == "user" && $0.displayKind != "steer"
            }
            ?? messages.endIndex
        let segment = Array(
            messages[(anchorIndex + 1)..<segmentEnd]
        )
        let hasTurnRows = segment.contains {
            $0.role == "assistant" || $0.role == "tool"
        }
        guard hasTurnRows else { return .notFound }

        if let failedRow = segment.first(
            where: { $0.displayKind == "failed_turn" }
        ) {
            let text = failedRow.content.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            return SettledRunTurn(
                found: true, toolCards: [], reasoning: nil,
                finalText: nil, failed: true,
                failureText: text.isEmpty ? nil : text,
                userRowID: Self.rowID(messages[anchorIndex]),
                userRowDate: messages[anchorIndex].date
            )
        }

        // 工具卡与各自来源行的服务端时刻成对提取
        // （0.51.2：落定写行级时刻用，见 Settled-
        // RunTurn.toolCardDates）
        let items = ToolCardBuilder.build(from: segment)
        var texts: [String] = []
        var origins: [SettledRunTurn.TextOrigin] = []
        var cards: [ToolCard] = []
        var cardDates: [Date?] = []
        // 保留有效时间戳；同刻和缺时刻条目按 transcript 顺序打破平局。
        let firstDate = segment.compactMap(\.date).first ?? Date()
        var previousDate = messages[anchorIndex].date
            ?? firstDate.addingTimeInterval(-Double(items.count + 1) * 0.001)
        func nextDate(_ serverDate: Date?) -> Date {
            let minimum = Date(timeIntervalSinceReferenceDate:
                previousDate.timeIntervalSinceReferenceDate.nextUp)
            previousDate = max(serverDate ?? minimum, minimum)
            return previousDate
        }
        for item in items {
            switch item {
            case .message(let row):
                guard row.role == "assistant", row.displayKind != "hidden",
                      !row.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else { continue }
                texts.append(row.content)
                origins.append(.init(rowID: Self.rowID(row), date: nextDate(row.date)))
            case .toolCard(let card, let date):
                cards.append(card)
                cardDates.append(nextDate(date))
            }
        }
        let reasoningParts = segment
            .filter { $0.role == "assistant" }
            .map {
                ($0.reasoningContent ?? $0.reasoning ?? "")
                    .trimmingCharacters(
                        in: .whitespacesAndNewlines
                    )
            }
            .filter { !$0.isEmpty }
        var turnAttachments: [BridgeDelivery] = []
        var seenAttachmentIDs: Set<String> = []
        for row in segment where row.role == "assistant" && row.displayKind != "hidden" {
            for att in row.attachments where seenAttachmentIDs.insert(att.id).inserted {
                turnAttachments.append(att)
            }
        }
        var textParts = texts
        let joinedBase = textParts.joined(separator: "\n\n")
        var extraMarkers: [String] = []
        for att in turnAttachments {
            let marker = DeliveryMarker.markerText(for: att.id)
            if !joinedBase.contains(marker) {
                extraMarkers.append(marker)
            }
        }
        if !extraMarkers.isEmpty {
            textParts.append(extraMarkers.joined(separator: "\n"))
        }
        guard !cards.isEmpty || !textParts.isEmpty
                || !reasoningParts.isEmpty
        else { return .notFound }
        var result = SettledRunTurn(
            found: true,
            toolCards: cards,
            reasoning: reasoningParts.isEmpty
                ? nil : reasoningParts.joined(separator: "\n\n"),
            finalText: textParts.isEmpty
                ? nil : textParts.joined(separator: "\n\n"),
            failed: false, failureText: nil,
            userRowID: Self.rowID(messages[anchorIndex]),
            assistantRowID: origins.count == 1 ? origins[0].rowID : nil,
            options: segment.last(where: {
                $0.role == "assistant" && $0.options != nil
            })?.options,
            optionsRowID: segment.last(where: {
                $0.role == "assistant" && $0.options != nil
            }).flatMap { Self.rowID($0) },
            attachments: turnAttachments,
            userRowDate: messages[anchorIndex].date,
            // 保留末段时刻供缺少来源的合成条目回落。
            assistantRowDate: origins.last?.date,
            toolCardDates: cardDates,
            vaultRequest: segment.last(where: {
                $0.role == "assistant" && $0.vaultRequest != nil
            })?.vaultRequest,
            vaultRequestRowID: segment.last(where: {
                $0.role == "assistant" && $0.vaultRequest != nil
            }).flatMap { Self.rowID($0) },
            finalTexts: textParts
        )
        result.textOrigins = origins
        return result
    }

    /// 服务端行 id 的整数形（台账 187，与 Session-
    /// HistoryImport 的钉桩口径同）：正整数才成坐标
    private static func rowID(_ message: SessionMessage) -> Int? {
        guard message.id > 0 else { return nil }
        return Int(exactly: message.id)
    }

    /// 落定对账补缺（0.36.29，题 B 自愈）：服务端存档
    /// 里有、本地线程里缺的 user 条目清单——新建旁聊
    /// 首发出现过「服务端存档完好、本地线程只剩助手
    /// 回复」的丢失（诊断定案等级中：发送/落盘/导入/
    /// 落定四链静态排除，时序缝未证死），落定时以存
    /// 档为锚自愈，不依赖先证死竞态。
    /// 匹配口径：内容（去首尾空白）＋时间窗——服务
    /// 端 user 行与本地 user 条目按时间序贪心配对，
    /// 同文重复发送（如连发两句「你好」）靠配对消耗
    /// 区分、不误补不漏补；hidden 行与空白行不作锚
    /// （与服务端读面口径同）；**只补 user**——助手
    /// 条目由 settle 段落定自理，此处永不补造
    /// 0.46.1（§116）规范形判同：比对键不再用原文——
    /// 服务端 user 行存的是网关展开全文、本地条目是
    /// 干净正文，原文永不相等会把已在场的条目判缺、
    /// 再补一份展开块进来双份并存（用户截图实证）。
    /// 两边同过 user 规范化（SessionHistoryImport.
    /// normalizedUserContent）比（干净正文＋附件路径
    /// 集）：任一侧路径集为空时只比正文（本地发送条
    /// 目不落文件路径、集恒空，不因缺记录判异），两
    /// 侧都有路径时须全等，防同文异附件错配
    public static func missingUserMessages(
        messages: [SessionMessage],
        localUserEntries: [(content: String, createdAt: Date)],
        timeWindow: TimeInterval = 600
    ) -> [SessionMessage] {
        reconcileUserMessages(
            messages: messages,
            localUserEntries: localUserEntries.map {
                (content: $0.content, createdAt: $0.createdAt,
                 filePaths: [String](), imagePaths: [String]())
            },
            timeWindow: timeWindow
        ).missing
    }

    /// 对账回填（§121 题二 a）：配上对的本地条目缺
    /// 服务端附件路径时，产出一条回填指令——App 侧
    /// 据（text=本地条目规范正文、createdAt）定位条
    /// 目，把服务端路径集写入其落盘字段。发送链已于
    /// §121 改为发送即回填，本结构管存量与导入外条
    /// 目（下一次落定对账自动补牌）
    public struct PathBackfill: Equatable {
        /// 本地条目的规范正文（去首尾空白）
        public let text: String
        /// 本地条目的创建时间（配对锚，与 App 侧传入
        /// 的 createdAt 同值）
        public let createdAt: Date
        /// 服务端条目的文件路径集（规范化 fileRefs）
        public let filePaths: [String]
        /// 服务端条目的图片路径集（规范化 imagePaths）
        public let imagePaths: [String]

        public init(
            text: String, createdAt: Date,
            filePaths: [String], imagePaths: [String]
        ) {
            self.text = text
            self.createdAt = createdAt
            self.filePaths = filePaths
            self.imagePaths = imagePaths
        }
    }

    /// 对账结果：判缺清单＋路径回填清单（互斥——回
    /// 填只对配上对的条目产出）
    public struct UserMessageReconcile {
        public let missing: [SessionMessage]
        public let pathBackfills: [PathBackfill]

        public init(
            missing: [SessionMessage],
            pathBackfills: [PathBackfill]
        ) {
            self.missing = missing
            self.pathBackfills = pathBackfills
        }
    }

    /// 落定对账全量版（§121）：判同口径与 missing-
    /// UserMessages 完全一致（规范形正文＋路径集＋
    /// 时间窗、贪心配对消耗），两点扩围——①本地条
    /// 目已落盘的附件路径（filePaths/imagePaths 入
    /// 参）并入配对路径集：发送回填后本地与服务端
    /// 路径全等、配对更严（同文异附件双非空仍判
    /// 异、不错配）；②配上对但本地缺服务端路径时
    /// 产出 PathBackfill（本地已全持有则不产出）
    public static func reconcileUserMessages(
        messages: [SessionMessage],
        localUserEntries: [(
            content: String, createdAt: Date,
            filePaths: [String], imagePaths: [String]
        )],
        timeWindow: TimeInterval = 600
    ) -> UserMessageReconcile {
        pairUserMessages(
            messages: messages,
            localUserEntries: localUserEntries,
            timeWindow: timeWindow
        ) { _, _ in }
    }

    /// §451：配对图——本地条目下标（入参序位）→ 服
    /// 务端 user 行 id。与 reconcileUserMessages 共
    /// 用同一贪心配对回路（pairUserMessages），判同
    /// 口径逐字一致：落定提取改锚时 App 凭本地条目
    /// 查本轮 user 行 id（条目 serverRowID 尚未回填
    /// 时的解析路）。配不上（服务端尚无此行）即无键。
    public static func pairedRowIDs(
        messages: [SessionMessage],
        localUserEntries: [(
            content: String, createdAt: Date,
            filePaths: [String], imagePaths: [String]
        )],
        timeWindow: TimeInterval = 600
    ) -> [Int: Int] {
        var result: [Int: Int] = [:]
        _ = pairUserMessages(
            messages: messages,
            localUserEntries: localUserEntries,
            timeWindow: timeWindow
        ) { localIndex, server in
            if let rowID = Self.rowID(server) {
                result[localIndex] = rowID
            }
        }
        return result
    }

    /// 贪心配对回路本体：服务端 user 行（滤隐藏/
    /// 空文）按 transcript 序，本地条目按时间序逐
    /// 条配对（规范化正文全等＋路径集规则＋时间窗
    /// 内）。产出缺行与路径回填（对账口径），每配
    /// 上一对回调 onPair（本地入参序位，服务端行）。
    private static func pairUserMessages(
        messages: [SessionMessage],
        localUserEntries: [(
            content: String, createdAt: Date,
            filePaths: [String], imagePaths: [String]
        )],
        timeWindow: TimeInterval,
        onPair: (Int, SessionMessage) -> Void
    ) -> UserMessageReconcile {
        let serverUsers = messages.filter {
            $0.role == "user" && $0.displayKind != "steer"
                && SessionHistoryImport.isVisibleMessage($0)
                && !$0.content.trimmingCharacters(
                    in: .whitespacesAndNewlines
                ).isEmpty
        }
        var locals = localUserEntries.enumerated().map {
            offset, entry in
            let normalized = SessionHistoryImport
                .normalizedUserContent(entry.content)
            return (
                text: normalized.text.trimmingCharacters(
                    in: .whitespacesAndNewlines
                ),
                paths: Set(normalized.allPaths)
                    .union(entry.filePaths)
                    .union(entry.imagePaths),
                filePaths: Set(normalized.fileRefs)
                    .union(entry.filePaths),
                imagePaths: Set(normalized.imagePaths)
                    .union(entry.imagePaths),
                createdAt: entry.createdAt,
                originalIndex: offset
            )
        }.sorted { $0.createdAt < $1.createdAt }
        var missing: [SessionMessage] = []
        var backfills: [PathBackfill] = []
        for server in serverUsers {
            let normalized = SessionHistoryImport
                .normalizedUserContent(server.content)
            let serverText = normalized.text.trimmingCharacters(
                in: .whitespacesAndNewlines
            )
            let serverPaths = Set(normalized.allPaths)
            let pairedIndex = locals.firstIndex { local in
                guard local.text == serverText else {
                    return false
                }
                guard serverPaths.isEmpty || local.paths.isEmpty
                        || serverPaths == local.paths
                else { return false }
                guard let serverDate = server.date else {
                    return true
                }
                return abs(
                    local.createdAt.timeIntervalSince(serverDate)
                ) <= timeWindow
            }
            if let pairedIndex {
                let local = locals.remove(at: pairedIndex)
                onPair(local.originalIndex, server)
                // 配上对：服务端路径本地未全持有才回填
                // （fileRefs/imagePaths 分开核，任一缺
                // 即整条产出，App 侧按字段各自补缺）
                if !Set(normalized.fileRefs)
                        .isSubset(of: local.filePaths)
                    || !Set(normalized.imagePaths)
                        .isSubset(of: local.imagePaths) {
                    backfills.append(PathBackfill(
                        text: local.text,
                        createdAt: local.createdAt,
                        filePaths: normalized.fileRefs,
                        imagePaths: normalized.imagePaths
                    ))
                }
            } else {
                missing.append(server)
            }
        }
        return UserMessageReconcile(
            missing: missing, pathBackfills: backfills
        )
    }
}
