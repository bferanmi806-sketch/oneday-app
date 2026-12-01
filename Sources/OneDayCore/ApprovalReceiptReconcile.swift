import Foundation

/// 审批回执对账（2026-12-02，用户真机实遇）：POST
/// /v1/runs/{id}/approval 的回执可能在回程丢失——
/// 服务端已记录批准并执行了命令，App 却只看到发送
/// 失败、弹「审批响应发送失败，请重试」，审批卡还
/// 僵在屏上不退。病根：发送失败时从不向服务端对账。
///
/// 【收口说明（2026-12-02 统一对账口）】本件的判
/// 定已收成全 run 控制面共用的单一实现
/// RunControlReceiptReconcile（kind=.approval），
/// 本文件只余兼容门面：三个入口逐一转发、零判定
/// 逻辑，保留旧名是为既有调用点与钉测不 churn。
/// 判定口径与服务端真源见 RunControlReceipt
/// Reconcile 文件头。
public enum ApprovalReceiptVerdict: String, Sendable, Equatable {
    case delivered
    case stillPending
    case unconfirmed
}

public enum ApprovalReceiptReconcile {

    /// 状态查询结果三分（转发统一口的同名类型）
    public enum StatusLookup: Sendable {
        case some(RunStatusResponse)
        case runGone
        case queryFailed

        var unified: RunControlReceiptReconcile.StatusLookup {
            switch self {
            case .some(let status):
                return .some(status)
            case .runGone:
                return .runGone
            case .queryFailed:
                return .queryFailed
            }
        }
    }

    /// POST 失败回执本身是否已证明 prompt 不在
    /// pending（转发统一口；respond 家族三 kind
    /// 共用同一组终局码）
    public static func errorProvesResolved(_ error: Error) -> Bool {
        RunControlReceiptReconcile.errorProvesResolved(error)
    }

    /// 发送失败后的对账判定（转发统一口，
    /// kind=.approval）
    public static func verdictAfterSendFailure(
        promptRequestID: String?,
        promptGeneration: Int?,
        lookup: StatusLookup
    ) -> ApprovalReceiptVerdict {
        switch RunControlReceiptReconcile.verdictAfterSendFailure(
            kind: .approval,
            promptRequestID: promptRequestID,
            promptGeneration: promptGeneration,
            lookup: lookup.unified
        ) {
        case .delivered:
            return .delivered
        case .stillPending:
            return .stillPending
        case .unconfirmed:
            return .unconfirmed
        }
    }

    /// 卡在屏对账（转发统一口，kind=.approval）：
    /// 返回 nil＝快照无足够证据，不表态
    public static func promptStillPending(
        promptRequestID: String?,
        promptGeneration: Int?,
        status: RunStatusResponse
    ) -> Bool? {
        RunControlReceiptReconcile.promptStillPending(
            kind: .approval,
            promptRequestID: promptRequestID,
            promptGeneration: promptGeneration,
            status: status
        )
    }
}
