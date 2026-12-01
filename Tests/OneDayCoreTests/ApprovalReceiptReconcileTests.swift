import XCTest
@testable import OneDayCore

/// 审批回执对账（2026-12-02，用户真机实遇）：用户点
/// 「仅本次允许」后 App 弹「审批响应发送失败，请重
/// 试」，但服务端其实已记录批准并执行了命令、审批
/// 卡还僵在屏上——病根是发送失败时从不向服务端对
/// 账。本组钉住判定表：发送失败 × 服务端状态 →
/// App 动作（已送达静默收尾／仍 pending 留卡报错／
/// 查不到未确认留卡）。服务端真源：hermes-agent
/// api_server_authority_runs.py（waiting_for_
/// approval 由 pending_controls 的 approval 项推
/// 导；已消费的 prompt 再答回 approval_not_pending、
/// 代次已过回 stale_generation、run 无回 not_found）。
final class ApprovalReceiptReconcileTests: XCTestCase {

    private let promptID = "prompt-abc"
    private let generation = 7

    private func status(
        _ kind: RunStatusKind,
        approvalRequestID: String? = nil,
        approvalGeneration: Int? = nil,
        controls: [RunPendingControl] = []
    ) -> RunStatusResponse {
        RunStatusResponse(
            runID: "run-1",
            status: kind,
            output: nil,
            error: nil,
            sessionID: "sess-1",
            approvalRequestID: approvalRequestID,
            approvalExecutionGeneration: approvalGeneration,
            pendingControls: controls
        )
    }

    private func approvalControl(
        _ id: String?, generation: Int? = nil
    ) -> RunPendingControl {
        RunPendingControl(
            kind: "approval",
            promptID: id,
            executionGeneration: generation
        )
    }

    // MARK: - 必钉一：发送失败但服务端已解决 → 静默成功收尾

    /// 回执丢失的正形：POST 其实已达服务端并被消
    /// 费，run 已恢复 running——对账必须判已送达，
    /// 不许再弹「发送失败」
    func testSendFailureButRunResumedIsDelivered() {
        let verdict = ApprovalReceiptReconcile.verdictAfterSendFailure(
            promptRequestID: promptID,
            promptGeneration: generation,
            lookup: .some(status(.running))
        )
        XCTAssertEqual(verdict, .delivered)
    }

    /// run 还在等待态、但 pending 里挂着的是下一张
    /// 别的 prompt——本张已了结，同判已送达
    func testSendFailureButPendingMovedToAnotherPromptIsDelivered() {
        let verdict = ApprovalReceiptReconcile.verdictAfterSendFailure(
            promptRequestID: promptID,
            promptGeneration: generation,
            lookup: .some(status(
                .waitingForApproval,
                approvalRequestID: "prompt-next",
                approvalGeneration: generation,
                controls: [approvalControl("prompt-next")]
            ))
        )
        XCTAssertEqual(verdict, .delivered)
    }

    /// run 本身已 404 不存在：其上 prompt 不可能还
    /// pending，判已送达退卡
    func testSendFailureAndRunGoneIsDelivered() {
        let verdict = ApprovalReceiptReconcile.verdictAfterSendFailure(
            promptRequestID: promptID,
            promptGeneration: generation,
            lookup: .runGone
        )
        XCTAssertEqual(verdict, .delivered)
    }

    /// run 已终态：一切 prompt 皆了结
    func testSendFailureAndRunTerminalIsDelivered() {
        let verdict = ApprovalReceiptReconcile.verdictAfterSendFailure(
            promptRequestID: promptID,
            promptGeneration: generation,
            lookup: .some(status(.completed))
        )
        XCTAssertEqual(verdict, .delivered)
    }

    /// 同 ID 但代次已换：挂着的是后一代请求，本卡
    /// 这张已了结
    func testSendFailureAndGenerationSupersededIsDelivered() {
        let verdict = ApprovalReceiptReconcile.verdictAfterSendFailure(
            promptRequestID: promptID,
            promptGeneration: generation,
            lookup: .some(status(
                .waitingForApproval,
                approvalRequestID: promptID,
                approvalGeneration: generation + 1,
                controls: [approvalControl(promptID)]
            ))
        )
        XCTAssertEqual(verdict, .delivered)
    }

    // MARK: - 必钉二：仍 pending → 保留卡＋失败提示

    /// POST 真没达服务端：状态仍 waiting、pending
    /// 里正是本张（单值口与 controls 两源同证）——
    /// 判仍挂起，App 留卡弹「发送失败，请重试」
    func testSendFailureAndPromptStillPendingKeepsCard() {
        let verdict = ApprovalReceiptReconcile.verdictAfterSendFailure(
            promptRequestID: promptID,
            promptGeneration: generation,
            lookup: .some(status(
                .waitingForApproval,
                approvalRequestID: promptID,
                approvalGeneration: generation,
                controls: [approvalControl(promptID, generation: generation)]
            ))
        )
        XCTAssertEqual(verdict, .stillPending)
    }

    /// 身份只在 pending_controls 一源（authority 投
    /// 影无单值口字段的实形）也要认出仍挂起
    func testSendFailureAndPromptPendingViaControlsOnlyKeepsCard() {
        let verdict = ApprovalReceiptReconcile.verdictAfterSendFailure(
            promptRequestID: promptID,
            promptGeneration: generation,
            lookup: .some(status(
                .waitingForApproval,
                controls: [approvalControl(promptID)]
            ))
        )
        XCTAssertEqual(verdict, .stillPending)
    }

    // MARK: - 未确认：查不到不许冒充失败或成功

    /// 状态查询本身失败（网络仍断）：未确认——留
    /// 卡、文案须与真失败区分
    func testSendFailureAndStatusQueryFailedIsUnconfirmed() {
        let verdict = ApprovalReceiptReconcile.verdictAfterSendFailure(
            promptRequestID: promptID,
            promptGeneration: generation,
            lookup: .queryFailed
        )
        XCTAssertEqual(verdict, .unconfirmed)
    }

    /// 等待态但快照无任何审批身份证据（解码兜底把
    /// pending_controls 压成空集一类）：不表态 →
    /// 未确认，不许猜已送达把卡退掉
    func testSendFailureAndWaitingWithoutIdentityEvidenceIsUnconfirmed() {
        let verdict = ApprovalReceiptReconcile.verdictAfterSendFailure(
            promptRequestID: promptID,
            promptGeneration: generation,
            lookup: .some(status(.waitingForApproval))
        )
        XCTAssertEqual(verdict, .unconfirmed)
    }

    /// 状态词 unknown：无证据，同归未确认
    func testSendFailureAndUnknownStatusIsUnconfirmed() {
        let verdict = ApprovalReceiptReconcile.verdictAfterSendFailure(
            promptRequestID: promptID,
            promptGeneration: generation,
            lookup: .some(status(.unknown))
        )
        XCTAssertEqual(verdict, .unconfirmed)
    }

    // MARK: - 重试被回「已解决」类错误 → 按已送达收尾

    /// 服务端 respond_run 的三枚终局错误码都证明
    /// prompt 已不在 pending（重试路径据此静默收尾）
    func testResolvedErrorCodesProveDelivered() {
        for code in ["approval_not_pending", "stale_generation", "not_found"] {
            let error = HermesError.serverError(
                endpoint: "运行审批接口", status: 400, code: code
            )
            XCTAssertTrue(
                ApprovalReceiptReconcile.errorProvesResolved(error),
                "\(code) 应证明 prompt 已了结"
            )
        }
        let gone = HermesError.unexpectedStatus(
            endpoint: "运行审批接口", status: 404
        )
        XCTAssertTrue(ApprovalReceiptReconcile.errorProvesResolved(gone))
    }

    /// 无关错误不许冒充已解决：参数错、5xx、鉴权
    /// 拒绝都必须继续走状态对账，不许直接退卡
    func testUnrelatedErrorsDoNotProveResolved() {
        let invalid = HermesError.serverError(
            endpoint: "运行审批接口", status: 400, code: "invalid_params"
        )
        XCTAssertFalse(ApprovalReceiptReconcile.errorProvesResolved(invalid))
        let fiveHundred = HermesError.unexpectedStatus(
            endpoint: "运行审批接口", status: 500
        )
        XCTAssertFalse(ApprovalReceiptReconcile.errorProvesResolved(fiveHundred))
        XCTAssertFalse(
            ApprovalReceiptReconcile.errorProvesResolved(
                HermesError.apiKeyRejected
            )
        )
    }

    // MARK: - 卡在屏对账（轮询快照退卡判定）

    /// 僵尸卡正形：卡还挂着、run 已恢复 running →
    /// promptStillPending == false，轮询据此退卡
    func testCardReconcileRetiresWhenRunResumed() {
        XCTAssertEqual(
            ApprovalReceiptReconcile.promptStillPending(
                promptRequestID: promptID,
                promptGeneration: generation,
                status: status(.running)
            ),
            false
        )
    }

    /// 卡正是当前挂起项时不许误退
    func testCardReconcileKeepsLivePrompt() {
        XCTAssertEqual(
            ApprovalReceiptReconcile.promptStillPending(
                promptRequestID: promptID,
                promptGeneration: generation,
                status: status(
                    .waitingForApproval,
                    approvalRequestID: promptID,
                    approvalGeneration: generation,
                    controls: [approvalControl(promptID)]
                )
            ),
            true
        )
    }

    /// 兜底卡（身份派生自状态快照）：等待态且有审
    /// 批挂起项时它代表的就是当前张，不许退
    func testCardReconcileKeepsFallbackCardWhileWaiting() {
        XCTAssertEqual(
            ApprovalReceiptReconcile.promptStillPending(
                promptRequestID: "fallback:run-1",
                promptGeneration: generation,
                status: status(
                    .waitingForApproval,
                    controls: [approvalControl(promptID)]
                )
            ),
            true
        )
    }

    /// 无证据时返回 nil（不表态）：等待态但身份全
    /// 缺，轮询不许据此退卡
    func testCardReconcileAbstainsWithoutEvidence() {
        XCTAssertNil(
            ApprovalReceiptReconcile.promptStillPending(
                promptRequestID: promptID,
                promptGeneration: generation,
                status: status(.waitingForApproval)
            )
        )
    }
}
