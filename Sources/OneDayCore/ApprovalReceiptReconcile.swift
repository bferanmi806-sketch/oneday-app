import Foundation

/// 审批回执对账（2026-12-02，用户真机实遇）：POST
/// /v1/runs/{id}/approval 的回执可能在回程丢失——
/// 服务端已记录批准并执行了命令，App 却只看到发送
/// 失败、弹「审批响应发送失败，请重试」，审批卡还
/// 僵在屏上不退。病根：发送失败时从不向服务端对账。
///
/// 本件是纯判定（无网络）：给定「实际 POST 出去的
/// request_id／代次」与一份新鲜的 GET run 状态快照
/// （RunStatusResponse），判定这张 prompt 在服务端
/// 是否仍 pending。服务端真源（hermes-agent
/// api_server_authority_runs.py 的 run_projection／
/// respond_run）：状态词 waiting_for_approval 由
/// pending_controls 里 kind == "approval" 的挂起项
/// 推导；prompt 已被消费后 respond 会回
/// approval_not_pending、代次已过回 stale_generation、
/// run 不存在回 not_found——三者都证明「此 prompt
/// 已不在 pending」。
///
/// 判定口径（与简报行为定死一致）：
/// - 已送达（delivered）：pending 里已无此 prompt，
///   或 run 已越过等待态 → 静默按批准成功收尾、退卡
/// - 仍挂起（stillPending）：prompt 仍在 pending →
///   保留卡＋「发送失败，请重试」
/// - 未确认（unconfirmed）：状态查询本身失败或快照
///   无身份证据可判 → 保留卡＋「未确认是否送达」文案
public enum ApprovalReceiptVerdict: String, Sendable, Equatable {
    case delivered
    case stillPending
    case unconfirmed
}

public enum ApprovalReceiptReconcile {

    /// POST 失败回执本身是否已证明 prompt 不在
    /// pending（服务端 respond_run 的三枚终局错误
    /// 码＋run 404）。命中即可直接按已送达收尾，
    /// 不必再等状态对账；未命中不代表未送达，仍须
    /// 走状态对账判定。
    public static func errorProvesResolved(_ error: Error) -> Bool {
        guard let hermes = error as? HermesError else { return false }
        switch hermes {
        case .serverError(_, _, let code):
            let normalized = code
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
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

    /// 发送失败后的对账判定。status 是状态查询的
    /// 结果三分：查到了（.some）、run 已不存在
    /// （状态端点 404，runStatus 返回 nil →
    /// .runGone）、查询本身失败（.queryFailed）。
    public enum StatusLookup: Sendable {
        case some(RunStatusResponse)
        case runGone
        case queryFailed
    }

    public static func verdictAfterSendFailure(
        promptRequestID: String?,
        promptGeneration: Int?,
        lookup: StatusLookup
    ) -> ApprovalReceiptVerdict {
        switch lookup {
        case .runGone:
            // run 本身已不存在：其上的 prompt 不
            // 可能还 pending
            return .delivered
        case .queryFailed:
            return .unconfirmed
        case .some(let status):
            switch promptStillPending(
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

    /// 卡在屏对账：给定卡的 prompt 身份与一份新鲜
    /// 状态快照，判它是否仍在服务端 pending。
    /// 返回 nil＝快照无足够证据，不表态（调用方不
    /// 许据此退卡或留卡弹提示，只当没查过）。
    public static func promptStillPending(
        promptRequestID: String?,
        promptGeneration: Int?,
        status: RunStatusResponse
    ) -> Bool? {
        // run 已终态：其上一切 prompt 皆已了结
        if status.status.isTerminal { return false }
        switch status.status {
        case .running, .queued, .waitingForClientTool, .stopping:
            // run 已越过审批等待（服务端状态词
            // waiting_for_approval 仅由 approval 类
            // 挂起项推导，不在等待态即无审批挂起）
            return false
        case .unknown:
            return nil
        case .waitingForApproval:
            break
        case .completed, .failed, .cancelled, .interrupted:
            return false // isTerminal 已覆盖，兜底同判
        }

        // 以下仅 waitingForApproval：比对身份。
        // 身份证据两源：状态单值口 approvalRequestID
        // 与 pending_controls 里的 approval 类挂起项
        let controlIDs = status.pendingControls
            .filter { $0.kind == "approval" }
            .compactMap { $0.promptID }
        var pendingIDs = Set(controlIDs)
        if let single = status.approvalRequestID {
            pendingIDs.insert(single)
        }
        let hasApprovalControl = status.pendingControls
            .contains { $0.kind == "approval" }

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
               let live = status.approvalExecutionGeneration,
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
}
