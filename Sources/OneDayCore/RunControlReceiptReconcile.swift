import Foundation

/// run 控制面回执对账 · 统一对账口（2026-12-02 收
/// 口，用户亲令「大厂标准、大厂架构」；前身是审批
/// 单面的 ApprovalReceiptReconcile，现收成全控制
/// 面共用一份判定，ApprovalReceiptReconcile 只余
/// 兼容门面、判定实现以本文件为唯一真源）。
///
/// 【病根】用户动作的 POST 发出后只凭本地结果定
/// 性：回执在回程丢失时，服务端其实已办成，App
/// 却报失败、留僵尸卡、甚至诱导用户重发（纠偏重
/// 发＝二次注入）。大厂口径：写请求的结果以服务
/// 端状态为准——失败先对账、再定性。
///
/// 【判定三步（判定型控制面共用）】
/// 1. 错误码证明：POST 的错误本身若是服务端「此
///    事已了结」的终局码（errorProvesResolved），
///    直接判已送达，不必查状态。
/// 2. 状态查询：查一次 GET /v1/runs/{id}，按本面
///    的 pending 身份在快照里对账
///    （promptStillPending）。
/// 3. 三分定性：delivered（已办成→静默成功收
///    尾）／stillPending（明证未办→保留待办＋真
///    失败文案）／unconfirmed（查不到→保留＋未
///    确认文案）。
///
/// 【谁调它、各面传什么】
/// - 审批 approval：kind=.approval＋request_id/
///   代次；身份证据双源（pending_controls 的
///   approval 项＋状态单值口 approval_request_
///   id）。服务端投影仅在 approval 挂起时给状态
///   词 waiting_for_approval，状态词本身即证据。
/// - 澄清 clarify：kind=.clarify＋request_id/代
///   次；身份证据只有 pending_controls 的
///   clarify 项——服务端投影对 clarify 不改状态
///   词（恒 running），状态词无证据力。
/// - 纠偏 steer：无 pending 身份（注入式、无挂
///   起项），走 steerVerdict 专用判定：服务端明
///   拒/明示失败是「已达的答复」而非回执丢失；
///   传输类失败查一次状态，终局＝窗口已闭按未
///   注入收尾，其余一律未确认（投影无 steer 证
///   据，不许冒充失败诱导重发）。
/// - 停止 stop：无回执文案之争、只有「停没停
///   住」之问，走 stopVerdict：重试耗尽后查一
///   次状态，终局/停止中＝已停，仍活跃＝没落
///   地，查不到＝未确认。
/// - 现调 client-tool：不走三分判定，走「同键
///   重发一次」——其 respond 与审批/澄清同源
///   （服务端 respond_run 按 kind 分发、三枚终
///   局码共用），重发命中终局码时以本文件的
///   errorProvesResolved 证明首发已办成。
///
/// 【服务端真源】hermes-agent v0.23.0：
/// gateway/platforms/api_server_authority_runs.py
/// 的 respond_run（approval/clarify/client_tool
/// 共用、kind 参数分发）——body 键集合不符回
/// invalid_params；run 非 started 或代次不符回
/// stale_generation；prompt 不在挂起快照回
/// approval_not_pending（三 kind 同码）；run 不
/// 存在回 not_found。run_projection：状态词由
/// admission 行状态投影，仅 approval 挂起时改
/// 判 waiting_for_approval（试点补丁另加
/// client_tool→waiting_for_client_tool），
/// pending_controls 列全部挂起项。steer 在
/// gateway/platforms/api_server_runs.py 的
/// _handle_steer_run：仅 running 可注入，明拒
/// 回 run_not_accepting_steer/steer_not_accepted
/// （409）、run 无回 run_not_found（404）、服
/// 务端处理失败回 steer_failed（500）。
public enum RunControlReceiptReconcile {

    /// 状态查询结果三分（全判定共用）：查到了
    /// （.some）、run 已不存在（状态端点 404，
    /// HermesClient.runStatus 返回 nil →
    /// .runGone）、查询本身失败（.queryFailed）
    public enum StatusLookup: Sendable {
        case some(RunStatusResponse)
        case runGone
        case queryFailed
    }

    private static func normalizedCode(_ code: String) -> String {
        code.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    // MARK: - 错误码证明（respond 家族共用）

    /// POST 失败回执本身是否已证明 prompt 不在
    /// pending（服务端 respond_run 的三枚终局错
    /// 误码＋run 404）。approval/clarify/client_
    /// tool 三 kind 共用同一 respond_run、同一组
    /// 码，故本证明三面通用。命中即可直接按已送
    /// 达收尾，不必再等状态对账；未命中不代表未
    /// 送达，仍须走状态对账判定。
    public static func errorProvesResolved(_ error: Error) -> Bool {
        guard let hermes = error as? HermesError else { return false }
        switch hermes {
        case .serverError(_, _, let code):
            let normalized = normalizedCode(code)
            return normalized == "approval_not_pending"
                || normalized == "stale_generation"
                || normalized == "not_found"
                || normalized.hasSuffix("approval_not_pending")
        case .unexpectedStatus(_, let status):
            return status == 404
        default:
            return false
        }
    }

    // MARK: - pending 身份对账（approval / clarify）

    /// 卡在屏对账：给定卡的 prompt 身份与一份新
    /// 鲜状态快照，判它是否仍在服务端 pending。
    /// 返回 nil＝快照无足够证据，不表态（调用方
    /// 不许据此退卡或留卡弹提示，只当没查过）。
    public static func promptStillPending(
        kind: RunControlPromptKind,
        promptRequestID: String?,
        promptGeneration: Int?,
        status: RunStatusResponse
    ) -> Bool? {
        // run 已终态：其上一切 prompt 皆已了结
        // （全 kind 共用）
        if status.status.isTerminal { return false }
        // 状态词 unknown＝服务端自己都没定性，无
        // 任何证据（全 kind 共用）
        if status.status == .unknown { return nil }
        switch kind {
        case .approval:
            return approvalPromptStillPending(
                promptRequestID: promptRequestID,
                promptGeneration: promptGeneration,
                status: status
            )
        case .clarify:
            return clarifyPromptStillPending(
                promptRequestID: promptRequestID,
                promptGeneration: promptGeneration,
                status: status
            )
        }
    }

    /// 审批身份对账：状态词本身即证据——服务端
    /// 仅在 approval 挂起时投影 waiting_for_
    /// approval，不在等待态即无审批挂起；等待态
    /// 内再比对身份（单值口＋pending_controls
    /// 双源）
    private static func approvalPromptStillPending(
        promptRequestID: String?,
        promptGeneration: Int?,
        status: RunStatusResponse
    ) -> Bool? {
        switch status.status {
        case .running, .queued, .waitingForClientTool, .stopping:
            // run 已越过审批等待（服务端状态词
            // waiting_for_approval 仅由 approval
            // 类挂起项推导，不在等待态即无审批挂起）
            return false
        case .waitingForApproval:
            break
        case .unknown:
            return nil // 共用前置已处理，不可达，兜底不表态
        case .completed, .failed, .cancelled, .interrupted:
            return false // isTerminal 已覆盖，兜底同判
        }

        // 以下仅 waitingForApproval：比对身份。
        // 身份证据两源：状态单值口 approvalRequestID
        // 与 pending_controls 里的 approval 类挂起项
        let controlIDs = status.pendingControls
            .filter { $0.kind == RunControlPromptKind.approval.rawValue }
            .compactMap { $0.promptID }
        var pendingIDs = Set(controlIDs)
        if let single = status.approvalRequestID {
            pendingIDs.insert(single)
        }
        let hasApprovalControl = status.pendingControls
            .contains { $0.kind == RunControlPromptKind.approval.rawValue }

        guard let requestID = promptRequestID,
              !requestID.hasPrefix("fallback:") else {
            // 兜底卡（身份即从状态快照派生）或身份
            // 未知：快照正处在等待态且确有审批挂起
            // 项时，它代表的就是当前这张——仍 pending；
            // 身份证据全缺时不表态
            if hasApprovalControl || status.approvalRequestID != nil {
                return true
            }
            return nil
        }

        if pendingIDs.contains(requestID) {
            // 同 ID 再核代次：代次已换说明挂着的是
            // 后一代的同名请求，本卡这张已了结
            if let mine = promptGeneration,
               let live = status.pendingControls.first(where: { $0.kind == "approval" && $0.promptID == requestID })?.executionGeneration
                ?? (status.approvalRequestID == requestID ? status.approvalExecutionGeneration : nil),
               mine != live {
                return false
            }
            return true
        }
        if !pendingIDs.isEmpty {
            // 服务端明列了别的审批挂起项、没有本张
            return false
        }
        if hasApprovalControl {
            // 有审批挂起项但身份解不出（投影缺 ID）：
            // 无证据证明本张已了结，不表态
            return nil
        }
        // 等待态却查不到任何审批身份证据（解码兜
        // 底把 pending_controls 压成空集一类）：不表态
        return nil
    }

    /// 澄清身份对账：状态词对 clarify 无证据力
    /// （投影恒 running，见文件头），只认
    /// pending_controls 里的 clarify 项——本张
    /// 在列且代次合＝仍挂起；不在列（已被消费续
    /// 跑、或被后一张取代）＝已了结
    private static func clarifyPromptStillPending(
        promptRequestID: String?,
        promptGeneration: Int?,
        status: RunStatusResponse
    ) -> Bool? {
        let controls = status.pendingControls
            .filter { $0.kind == RunControlPromptKind.clarify.rawValue }
        guard let requestID = promptRequestID,
              !requestID.isEmpty else {
            // 身份未知：有 clarify 挂起项时以其为
            // 当前挂起（与审批兜底卡同口径）；全无
            // ＝已了结
            return controls.isEmpty ? false : true
        }
        guard let mine = controls
            .first(where: { $0.promptID == requestID }) else {
            // 快照里没有本张：已被消费续跑、或被后
            // 一张取代——本张都已了结
            return false
        }
        if let promptGeneration,
           let liveGeneration = mine.executionGeneration,
           promptGeneration != liveGeneration {
            // 同 ID 代次已换：挂着的是后一代，本张已了结
            return false
        }
        return true
    }

    /// 发送失败后的对账判定（三分定性，全 kind
    /// 共用组装：runGone→已送达、queryFailed→
    /// 未确认、some→按 promptStillPending 映射）
    public static func verdictAfterSendFailure(
        kind: RunControlPromptKind,
        promptRequestID: String?,
        promptGeneration: Int?,
        lookup: StatusLookup
    ) -> RunControlReceiptVerdict {
        switch lookup {
        case .runGone:
            // run 本身已不存在：其上的 prompt 不
            // 可能还 pending
            return .delivered
        case .queryFailed:
            return .unconfirmed
        case .some(let status):
            switch promptStillPending(
                kind: kind,
                promptRequestID: promptRequestID,
                promptGeneration: promptGeneration,
                status: status
            ) {
            case .some(true):
                return .stillPending
            case .some(false):
                return .delivered
            case .none:
                return .unconfirmed
            }
        }
    }

    // MARK: - 纠偏 steer 专用判定

    /// 纠偏回执判定：steer 是注入式、无 pending
    /// 身份，投影里也没有它的证据，故判定只做
    /// 「错误分型＋窗口核对」——
    /// - notInjected：服务端明拒（run_not_
    ///   accepting_steer/steer_not_accepted）、
    ///   run 不存在（run_not_found/404），或传输
    ///   失败后查得 run 已终局/不存在（窗口已
    ///   闭）：纠偏确定没进这一轮，文案按「暂无
    ///   法插入」收尾（只陈述现在时事实，不断言
    ///   那一发在途中的遭遇）
    /// - failed：服务端明示处理失败（steer_
    ///   failed/invalid_steer_input）：答复已
    ///   达、确属失败，「发送失败」文案诚实
    /// - unconfirmed：传输类失败且 run 仍在跑
    ///   （或状态也查不到）：可能已注入——不许
    ///   报失败诱导重发（重发＝二次注入）
    /// lookup 传 nil＝尚未查状态：仅错误分型可
    /// 判的情形直接出判，传输类错误先回
    /// .unconfirmed 占位，调用方查完状态须带
    /// lookup 再判一次终局分支
    public static func steerVerdict(
        error: Error, lookup: StatusLookup?
    ) -> SteerReceiptVerdict {
        if let hermes = error as? HermesError {
            switch hermes {
            case .serverError(_, _, let code):
                switch normalizedCode(code) {
                case "run_not_accepting_steer",
                     "steer_not_accepted",
                     "run_not_found":
                    return .notInjected
                case "steer_failed", "invalid_steer_input":
                    return .failed
                default:
                    break
                }
            case .unexpectedStatus(_, let status):
                if status == 404 { return .notInjected }
            default:
                break
            }
        }
        // 传输类（或无码错误）：靠状态核对窗口
        guard let lookup else { return .unconfirmed }
        switch lookup {
        case .runGone:
            return .notInjected
        case .queryFailed:
            return .unconfirmed
        case .some(let status):
            return status.status.isTerminal
                ? .notInjected
                : .unconfirmed
        }
    }

    // MARK: - 停止 stop 专用判定

    /// 停止回执判定：stop 的问题不是「回执丢没
    /// 丢」而是「到底停没停住」——重试耗尽后查
    /// 一次状态：
    /// - confirmedStopped：run 已终局/停止中/不
    ///   存在——无可继续生成者，「已停止」呈现成立
    /// - stillActive：run 仍在生成系——停止没落
    ///   地，呈现必须更正，不许与随后落定的全文
    ///   自相矛盾
    /// - unconfirmed：状态词 unknown 或查询失
    ///   败——不表态，只留痕
    public static func stopVerdict(
        lookup: StatusLookup
    ) -> StopReceiptVerdict {
        switch lookup {
        case .runGone:
            return .confirmedStopped
        case .queryFailed:
            return .unconfirmed
        case .some(let status):
            if status.status.isTerminal
                || status.status == .stopping {
                return .confirmedStopped
            }
            if status.status == .unknown {
                return .unconfirmed
            }
            return .stillActive
        }
    }
}

/// 三分定性（判定型控制面共用）：delivered＝服
/// 务端已办成→静默成功收尾；stillPending＝明证
/// 未办→保留待办＋真失败文案；unconfirmed＝查
/// 不到→保留＋未确认文案
public enum RunControlReceiptVerdict: String, Sendable, Equatable {
    case delivered
    case stillPending
    case unconfirmed
}

/// 有 pending 身份的 run 控制面种类（值即服务
/// 端 pending_controls 的 kind 词）。client_
/// tool 不在此列：它的收尾是同键重发（见
/// RunControlReceiptReconcile 文件头），不走三
/// 分判定；steer/stop 无 pending 身份，各走专
/// 用判定
public enum RunControlPromptKind: String, Sendable, Equatable {
    case approval
    case clarify
}

/// 纠偏回执判定结果（见 steerVerdict）
public enum SteerReceiptVerdict: String, Sendable, Equatable {
    case notInjected
    case failed
    case unconfirmed
}

/// 停止回执判定结果（见 stopVerdict）
public enum StopReceiptVerdict: String, Sendable, Equatable {
    case confirmedStopped
    case stillActive
    case unconfirmed
}
