import XCTest
@testable import OneDayCore

/// run 控制面统一对账口（2026-12-02 收口）：审批
/// 单面的对账判定收成全控制面共用一份实现，本组
/// 钉住新收口的各支——clarify 三分判定（与审批同
/// 型同位，但服务端投影对 clarify 不改状态词、
/// 身份只认 pending_controls）、steer 错误分型
/// ＋窗口核对、stop 终局核对，以及 respond 家族
/// 错误码证明三 kind 共用。审批本支的全量判定表
/// 仍在 ApprovalReceiptReconcileTests（经门面转
/// 发本口，语义不许回退）。
/// 服务端真源：hermes-agent api_server_
/// authority_runs.py 的 respond_run（approval/
/// clarify/client_tool 共用，prompt 不在挂起快
/// 照同回 approval_not_pending、代次不符回
/// stale_generation、run 无回 not_found）与
/// run_projection（仅 approval 挂起改判状态词
/// waiting_for_approval）；steer 在 api_server_
/// runs.py 的 _handle_steer_run。
final class RunControlReceiptReconcileTests: XCTestCase {

    private let promptID = "prompt-abc"
    private let generation = 7

    private func status(
        _ kind: RunStatusKind,
        controls: [RunPendingControl] = []
    ) -> RunStatusResponse {
        RunStatusResponse(
            runID: "run-1",
            status: kind,
            output: nil,
            error: nil,
            sessionID: "sess-1",
            pendingControls: controls
        )
    }

    private func clarifyControl(
        _ id: String?, generation: Int? = nil
    ) -> RunPendingControl {
        RunPendingControl(
            kind: "clarify",
            promptID: id,
            executionGeneration: generation
        )
    }

    private func clarifyVerdict(
        lookup: RunControlReceiptReconcile.StatusLookup
    ) -> RunControlReceiptVerdict {
        RunControlReceiptReconcile.verdictAfterSendFailure(
            kind: .clarify,
            promptRequestID: promptID,
            promptGeneration: generation,
            lookup: lookup
        )
    }

    // MARK: - clarify 必钉一：已办成 → 静默成功收尾

    /// 澄清回执丢失的正形：答案其实已被服务端消
    /// 费、run 续跑——状态词仍是 running（投影对
    /// clarify 不改状态词），只认 pending_
    /// controls 里已无本张 → 已送达，不许留僵尸卡
    func testClarifyConsumedAndRunResumedIsDelivered() {
        let verdict = clarifyVerdict(
            lookup: .some(status(.running))
        )
        XCTAssertEqual(verdict, .delivered)
    }

    /// run 已终态：澄清连同本轮一并了结
    func testClarifyRunTerminalIsDelivered() {
        let verdict = clarifyVerdict(
            lookup: .some(status(.completed))
        )
        XCTAssertEqual(verdict, .delivered)
    }

    /// 快照里挂着的是后一张澄清——本张已被消费
    /// 或取代，同判已送达
    func testClarifySupersededByAnotherPromptIsDelivered() {
        let verdict = clarifyVerdict(
            lookup: .some(status(
                .running,
                controls: [clarifyControl("prompt-next")]
            ))
        )
        XCTAssertEqual(verdict, .delivered)
    }

    /// 同 ID 代次已换：挂着的是后一代，本张已了结
    func testClarifyGenerationSupersededIsDelivered() {
        let verdict = clarifyVerdict(
            lookup: .some(status(
                .running,
                controls: [clarifyControl(promptID, generation: generation + 1)]
            ))
        )
        XCTAssertEqual(verdict, .delivered)
    }

    /// 快照里只有别 kind 的挂起项（审批）：本张
    /// 澄清不在列，同判已了结——kind 隔离不许串
    func testClarifyAbsentWhileOtherKindPendingIsDelivered() {
        let verdict = clarifyVerdict(
            lookup: .some(status(
                .waitingForApproval,
                controls: [RunPendingControl(
                    kind: "approval",
                    promptID: promptID,
                    executionGeneration: generation
                )]
            ))
        )
        XCTAssertEqual(verdict, .delivered)
    }

    /// run 本身已不存在：其上澄清不可能还挂起
    func testClarifyRunGoneIsDelivered() {
        let verdict = clarifyVerdict(lookup: .runGone)
        XCTAssertEqual(verdict, .delivered)
    }

    // MARK: - clarify 必钉二：仍 pending → 保留卡＋报失败

    /// POST 真没达服务端：pending_controls 里正
    /// 是本张（ID＋代次同证）——判仍挂起，App 恢
    /// 复澄清卡弹「答复发送失败，请重试」
    func testClarifyStillPendingKeepsCard() {
        let verdict = clarifyVerdict(
            lookup: .some(status(
                .running,
                controls: [clarifyControl(promptID, generation: generation)]
            ))
        )
        XCTAssertEqual(verdict, .stillPending)
    }

    /// 快照项代次缺失（投影未带）：只认 ID 在列，
    /// 不许因代次无从核对就误判已了结把卡退掉
    func testClarifyStillPendingWhenSnapshotGenerationMissing() {
        let verdict = clarifyVerdict(
            lookup: .some(status(
                .running,
                controls: [clarifyControl(promptID)]
            ))
        )
        XCTAssertEqual(verdict, .stillPending)
    }

    // MARK: - clarify 未确认：查不到不许冒充失败或成功

    /// 状态查询本身失败：未确认——留卡、文案与真
    /// 失败区分
    func testClarifyStatusQueryFailedIsUnconfirmed() {
        let verdict = clarifyVerdict(lookup: .queryFailed)
        XCTAssertEqual(verdict, .unconfirmed)
    }

    /// 状态词 unknown：服务端自己都没定性，纵有
    /// 身份证据也不表态 → 未确认
    func testClarifyUnknownStatusIsUnconfirmed() {
        let verdict = clarifyVerdict(
            lookup: .some(status(
                .unknown,
                controls: [clarifyControl(promptID, generation: generation)]
            ))
        )
        XCTAssertEqual(verdict, .unconfirmed)
    }

    // MARK: - clarify 卡在屏对账（promptStillPending 直判）

    /// 本张在列 → true（不许误退）；不在列 →
    /// false（僵尸卡可退）；身份未知时有挂起项
    /// 以其为当前张、无挂起项判已了结
    func testClarifyPromptStillPendingDirect() {
        XCTAssertEqual(
            RunControlReceiptReconcile.promptStillPending(
                kind: .clarify,
                promptRequestID: promptID,
                promptGeneration: generation,
                status: status(
                    .running,
                    controls: [clarifyControl(promptID, generation: generation)]
                )
            ),
            true
        )
        XCTAssertEqual(
            RunControlReceiptReconcile.promptStillPending(
                kind: .clarify,
                promptRequestID: promptID,
                promptGeneration: generation,
                status: status(.running)
            ),
            false
        )
        XCTAssertEqual(
            RunControlReceiptReconcile.promptStillPending(
                kind: .clarify,
                promptRequestID: nil,
                promptGeneration: nil,
                status: status(
                    .running,
                    controls: [clarifyControl(promptID)]
                )
            ),
            true
        )
        XCTAssertEqual(
            RunControlReceiptReconcile.promptStillPending(
                kind: .clarify,
                promptRequestID: nil,
                promptGeneration: nil,
                status: status(.running)
            ),
            false
        )
    }

    // MARK: - respond 家族错误码证明（三 kind 共用）

    /// respond_run 对 approval/clarify/client_
    /// tool 同源同码：三枚终局码＋404 都证明
    /// prompt 已不在 pending——clarify 与现调重
    /// 发共用此证明，不许各面另立一份
    func testRespondFamilyResolvedCodesProveDelivered() {
        for code in ["approval_not_pending", "stale_generation", "not_found"] {
            let error = HermesError.serverError(
                endpoint: "运行澄清接口", status: 400, code: code
            )
            XCTAssertTrue(
                RunControlReceiptReconcile.errorProvesResolved(error),
                "\(code) 应证明 prompt 已了结"
            )
        }
        let gone = HermesError.unexpectedStatus(
            endpoint: "客户端工具答复接口", status: 404
        )
        XCTAssertTrue(
            RunControlReceiptReconcile.errorProvesResolved(gone)
        )
        let invalid = HermesError.serverError(
            endpoint: "运行澄清接口", status: 400, code: "invalid_params"
        )
        XCTAssertFalse(
            RunControlReceiptReconcile.errorProvesResolved(invalid)
        )
    }

    // MARK: - 统一口 approval 支与门面等价（抽钉）

    /// 收口不许改审批语义：统一口 kind=.approval
    /// 在两个关键形状上与门面判定一致（全量表在
    /// ApprovalReceiptReconcileTests）
    func testUnifiedApprovalBranchMatchesFacade() {
        let resumed = RunControlReceiptReconcile.verdictAfterSendFailure(
            kind: .approval,
            promptRequestID: promptID,
            promptGeneration: generation,
            lookup: .some(status(.running))
        )
        XCTAssertEqual(resumed, .delivered)
        let waiting = RunStatusResponse(
            runID: "run-1",
            status: .waitingForApproval,
            output: nil,
            error: nil,
            sessionID: "sess-1",
            approvalRequestID: promptID,
            approvalExecutionGeneration: generation,
            pendingControls: [RunPendingControl(
                kind: "approval",
                promptID: promptID,
                executionGeneration: generation
            )]
        )
        let pending = RunControlReceiptReconcile.verdictAfterSendFailure(
            kind: .approval,
            promptRequestID: promptID,
            promptGeneration: generation,
            lookup: .some(waiting)
        )
        XCTAssertEqual(pending, .stillPending)
    }

    // MARK: - steer 错误分型＋窗口核对

    private func transportError() -> Error {
        NSError(
            domain: NSURLErrorDomain,
            code: NSURLErrorTimedOut,
            userInfo: nil
        )
    }

    /// 服务端明拒（仅 running 可注入）：是已达的
    /// 答复、不是回执丢失 → 未注入，按「暂无法插
    /// 入」收尾，不许报发送失败
    func testSteerRefusalCodesAreNotInjected() {
        for code in ["run_not_accepting_steer", "steer_not_accepted", "run_not_found"] {
            let error = HermesError.serverError(
                endpoint: "纠偏接口", status: 409, code: code
            )
            XCTAssertEqual(
                RunControlReceiptReconcile.steerVerdict(
                    error: error, lookup: nil
                ),
                .notInjected,
                "\(code) 应判未注入"
            )
        }
        let gone = HermesError.unexpectedStatus(
            endpoint: "纠偏接口", status: 404
        )
        XCTAssertEqual(
            RunControlReceiptReconcile.steerVerdict(
                error: gone, lookup: nil
            ),
            .notInjected
        )
    }

    /// 服务端明示处理失败：答复已达、确属失败，
    /// 「发送失败」文案诚实
    func testSteerDefinitiveFailureCodesAreFailed() {
        for code in ["steer_failed", "invalid_steer_input"] {
            let error = HermesError.serverError(
                endpoint: "纠偏接口", status: 500, code: code
            )
            XCTAssertEqual(
                RunControlReceiptReconcile.steerVerdict(
                    error: error, lookup: nil
                ),
                .failed,
                "\(code) 应判明示失败"
            )
        }
    }

    /// 传输失败＋run 仍在跑：可能已注入 → 未确
    /// 认，不许报失败诱导重发（重发＝二次注入）
    func testSteerTransportFailureWhileRunningIsUnconfirmed() {
        let verdict = RunControlReceiptReconcile.steerVerdict(
            error: transportError(),
            lookup: .some(status(.running))
        )
        XCTAssertEqual(verdict, .unconfirmed)
    }

    /// 传输失败后查得 run 已终局/不存在：注入窗
    /// 口已闭 → 按未注入收尾
    func testSteerTransportFailureAfterRunEndedIsNotInjected() {
        XCTAssertEqual(
            RunControlReceiptReconcile.steerVerdict(
                error: transportError(),
                lookup: .some(status(.completed))
            ),
            .notInjected
        )
        XCTAssertEqual(
            RunControlReceiptReconcile.steerVerdict(
                error: transportError(),
                lookup: .runGone
            ),
            .notInjected
        )
    }

    /// 传输失败且状态也查不到：未确认，不许猜
    func testSteerTransportFailureAndQueryFailedIsUnconfirmed() {
        let verdict = RunControlReceiptReconcile.steerVerdict(
            error: transportError(),
            lookup: .queryFailed
        )
        XCTAssertEqual(verdict, .unconfirmed)
    }

    /// 网关类 5xx 不是明拒：不许冒充未注入，走
    /// 状态核对（run 在跑 → 未确认）
    func testSteerGatewayErrorIsNotRefusal() {
        let error = HermesError.unexpectedStatus(
            endpoint: "纠偏接口", status: 502
        )
        let verdict = RunControlReceiptReconcile.steerVerdict(
            error: error,
            lookup: .some(status(.running))
        )
        XCTAssertEqual(verdict, .unconfirmed)
    }

    // MARK: - stop 终局核对

    /// 已终局/停止中/run 不存在：无可继续生成
    /// 者，「已停止」呈现成立
    func testStopVerdictConfirmedStopped() {
        XCTAssertEqual(
            RunControlReceiptReconcile.stopVerdict(
                lookup: .some(status(.completed))
            ),
            .confirmedStopped
        )
        XCTAssertEqual(
            RunControlReceiptReconcile.stopVerdict(
                lookup: .some(status(.stopping))
            ),
            .confirmedStopped
        )
        XCTAssertEqual(
            RunControlReceiptReconcile.stopVerdict(
                lookup: .runGone
            ),
            .confirmedStopped
        )
    }

    /// run 仍在生成系：停止没落地，呈现必须更正
    func testStopVerdictStillActive() {
        for kind in [
            RunStatusKind.running, .queued, .waitingForApproval,
        ] {
            XCTAssertEqual(
                RunControlReceiptReconcile.stopVerdict(
                    lookup: .some(status(kind))
                ),
                .stillActive,
                "\(kind) 应判仍在跑"
            )
        }
    }

    /// 查不到/状态词 unknown：不表态，只留痕
    func testStopVerdictUnconfirmed() {
        XCTAssertEqual(
            RunControlReceiptReconcile.stopVerdict(
                lookup: .queryFailed
            ),
            .unconfirmed
        )
        XCTAssertEqual(
            RunControlReceiptReconcile.stopVerdict(
                lookup: .some(status(.unknown))
            ),
            .unconfirmed
        )
    }
}
