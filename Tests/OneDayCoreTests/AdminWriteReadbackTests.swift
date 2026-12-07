import XCTest
@testable import OneDayCore

/// 管理面写后回读对账（2026-12-02，审计 9b/9c/9d
/// 收口）：管理面写操作旧形态是「写回执即定性」，
/// 回执在回程丢失时服务端其实已写成、App 却报失
/// 败；或 2xx 到手从不回读，服务端没落值也冒充成
/// 功。本组钉住判定表：回执不明才对账、回读证实
/// 已写必须判 delivered（不许报失败）、回读证实
/// 没写判 notApplied、回读本身失败判 unconfirmed。
/// 模型一律 JSON 解码构造，与服务端真实回执同形。
final class AdminWriteReadbackTests: XCTestCase {

    private func decode<T: Decodable>(_ type: T.Type, _ json: String) -> T {
        try! JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    private func gatewayStatus(
        running: Bool?, state: String?
    ) -> ServerStatus {
        var fields: [String] = ["\"gateway_platforms\": {}"]
        if let running {
            fields.append("\"gateway_running\": \(running)")
        }
        if let state {
            fields.append("\"gateway_state\": \"\(state)\"")
        }
        return decode(
            ServerStatus.self, "{\(fields.joined(separator: ","))}"
        )
    }

    private func cronJob(
        name: String? = "晨间简报", prompt: String? = "写简报",
        schedule: String = "\"0 9 * * *\"",
        enabled: Bool = true, deliver: String? = "local"
    ) -> CronJob {
        var fields: [String] = [
            "\"id\": \"job-1\"",
            "\"schedule\": \(schedule)",
            "\"enabled\": \(enabled)"
        ]
        if let name { fields.append("\"name\": \"\(name)\"") }
        if let prompt { fields.append("\"prompt\": \"\(prompt)\"") }
        if let deliver { fields.append("\"deliver\": \"\(deliver)\"") }
        return decode(
            CronJob.self, "{\(fields.joined(separator: ","))}"
        )
    }

    private func envEntries(_ json: String) -> [EnvVarEntry] {
        decode(EnvVars.self, json).entries
    }

    // MARK: - 回执不明分型（2026-12-02：只有回执真
    // 可能丢失的失败才许回读翻案；明确拒绝与确定
    // 未发出不许对账）

    func testAmbiguousErrorsTriggerReadback() {
        XCTAssertTrue(ReceiptAmbiguity.isAmbiguous(
            HermesError.unreachable("timeout")
        ))
        XCTAssertTrue(ReceiptAmbiguity.isAmbiguous(
            HermesError.transientNetwork
        ))
        XCTAssertTrue(ReceiptAmbiguity.isAmbiguous(
            HermesError.unexpectedStatus(endpoint: "网关重启", status: 503)
        ))
        XCTAssertTrue(ReceiptAmbiguity.isAmbiguous(
            HermesError.serverError(endpoint: "网关重启", status: 500, code: "x")
        ))
        XCTAssertTrue(ReceiptAmbiguity.isAmbiguous(
            HermesError.decodingFailed(endpoint: "密钥写入")
        ))
    }

    func testDefinitiveErrorsDoNotTriggerReadback() {
        XCTAssertFalse(ReceiptAmbiguity.isAmbiguous(
            HermesError.notSentOffline
        ))
        XCTAssertFalse(ReceiptAmbiguity.isAmbiguous(
            HermesError.unexpectedStatus(endpoint: "网关重启", status: 400)
        ))
        XCTAssertFalse(ReceiptAmbiguity.isAmbiguous(
            HermesError.apiKeyRejected
        ))
        XCTAssertFalse(ReceiptAmbiguity.isAmbiguous(
            HermesError.sessionExpired
        ))
        XCTAssertFalse(ReceiptAmbiguity.isAmbiguous(
            NSError(domain: "other", code: 1)
        ))
    }

    // MARK: - 网关动作（审计 9b，2026-12-02：必钉
    // 「回执丢失但回读证实已写→不报失败」）

    /// 停止指令回执丢失、回读见网关已停：必须判
    /// delivered，不许再报「操作失败」
    func testGatewayStopReceiptLostButStoppedIsDelivered() {
        let verdict = GatewayActionReadback.verdict(
            action: .stop,
            status: gatewayStatus(running: false, state: "stopped")
        )
        XCTAssertEqual(verdict, .delivered)
    }

    func testGatewayStartReceiptLostButRunningIsDelivered() {
        let verdict = GatewayActionReadback.verdict(
            action: .start,
            status: gatewayStatus(running: true, state: "running")
        )
        XCTAssertEqual(verdict, .delivered)
    }

    func testGatewayRestartReceiptLostButRunningIsDelivered() {
        let verdict = GatewayActionReadback.verdict(
            action: .restart,
            status: gatewayStatus(running: nil, state: "running")
        )
        XCTAssertEqual(verdict, .delivered)
    }

    func testGatewayStopStillRunningIsNotApplied() {
        let verdict = GatewayActionReadback.verdict(
            action: .stop,
            status: gatewayStatus(running: true, state: "running")
        )
        XCTAssertEqual(verdict, .notApplied)
    }

    /// 重启后回读见已停：可能正在重启中途，不许
    /// 断言未生效，只能未确认
    func testGatewayRestartStoppedIsUnconfirmedNotFailure() {
        let verdict = GatewayActionReadback.verdict(
            action: .restart,
            status: gatewayStatus(running: false, state: "stopped")
        )
        XCTAssertEqual(verdict, .unconfirmed)
    }

    func testGatewayReadbackFailedIsUnconfirmed() {
        let verdict = GatewayActionReadback.verdict(
            action: .stop, status: nil
        )
        XCTAssertEqual(verdict, .unconfirmed)
    }

    func testCancelDrainRequiresRunningState() {
        let running = gatewayStatus(running: true, state: "running")
        let draining = gatewayStatus(running: true, state: "draining")
        XCTAssertEqual(GatewayActionReadback.verdict(action: .cancelDrain, status: running), .delivered)
        XCTAssertEqual(GatewayActionReadback.verdict(action: .cancelDrain, status: draining), .notApplied)
        XCTAssertEqual(GatewayActionReadback.verdict(action: .cancelDrain, status: nil), .unconfirmed)
    }

    func testGatewayDrainStates() {
        XCTAssertEqual(
            GatewayActionReadback.verdict(
                action: .drain,
                status: gatewayStatus(running: true, state: "draining")
            ),
            .delivered
        )
        XCTAssertEqual(
            GatewayActionReadback.verdict(
                action: .drain,
                status: gatewayStatus(running: true, state: "running")
            ),
            .notApplied
        )
    }

    // MARK: - 定时任务编辑（审计 9d，2026-12-02：
    // 必钉「回执丢失但回读证实已写→不报失败」）

    private var expectedEdit: CronEditReadback.Expected {
        CronEditReadback.Expected(
            name: "晨间简报", prompt: "写简报",
            schedule: "0 9 * * *", deliver: "local", enabled: true
        )
    }

    /// 编辑回执丢失、回读 job 与提交值逐项一致：
    /// 必须判已核过（调用方按保存成功收尾）
    func testCronEditReceiptLostButReadbackMatchesIsVerified() {
        let assessment = CronEditReadback.assess(
            expected: expectedEdit, actual: cronJob()
        )
        XCTAssertTrue(assessment.isVerified)
        XCTAssertEqual(assessment.mismatched, [])
    }

    /// 计划被服务端存成对象形态：取表达式核对，
    /// 不许因形态不同误判对不上
    func testCronEditScheduleObjectFormMatches() {
        let job = cronJob(
            schedule: "{\"expression\": \"0 9 * * *\", \"kind\": \"cron\"}"
        )
        let assessment = CronEditReadback.assess(
            expected: expectedEdit, actual: job
        )
        XCTAssertTrue(assessment.isVerified)
    }

    func testCronEditOldValuesStillThereIsMismatch() {
        let job = cronJob(name: "旧名字", schedule: "\"0 8 * * *\"")
        let assessment = CronEditReadback.assess(
            expected: expectedEdit, actual: job
        )
        XCTAssertFalse(assessment.isVerified)
        XCTAssertTrue(assessment.mismatched.contains(.name))
        XCTAssertTrue(assessment.mismatched.contains(.schedule))
    }

    func testCronEditEnabledFlippedIsMismatch() {
        let assessment = CronEditReadback.assess(
            expected: expectedEdit, actual: cronJob(enabled: false)
        )
        XCTAssertEqual(assessment.mismatched, [.enabled])
    }

    func testCronEditJobGoneIsMismatch() {
        let assessment = CronEditReadback.assess(
            expected: expectedEdit, actual: nil
        )
        XCTAssertEqual(assessment.mismatched, [.jobMissing])
    }

    /// 本次没改投递（deliver=nil）：回读投递是什
    /// 么都不核，不许误报对不上
    func testCronEditDeliverNotUpdatedIsNotChecked() {
        let expected = CronEditReadback.Expected(
            name: "晨间简报", prompt: "写简报",
            schedule: "0 9 * * *", deliver: nil, enabled: true
        )
        let assessment = CronEditReadback.assess(
            expected: expected, actual: cronJob(deliver: "telegram")
        )
        XCTAssertTrue(assessment.isVerified)
    }

    // MARK: - 凭据写入（审计 9c，2026-12-02：必钉
    // 「回执丢失但回读证实已写→不报失败」；指纹只
    // 核存在性与脱敏尾巴，明文不回显）

    /// 最后一字段回执丢失、回读 is_set＋脱敏尾巴
    /// 对得上写入值：必须判 verified
    func testEnvWriteReceiptLostButFingerprintMatchesIsVerified() {
        let entries = envEntries(
            "{\"SVC_API_KEY\": {\"is_set\": true, \"redacted_value\": \"sk-…1234\"}}"
        )
        let state = EnvWriteReadback.assess(
            key: "SVC_API_KEY", value: "sk-abcdef1234", entries: entries
        )
        XCTAssertEqual(state, .verified)
    }

    func testEnvWriteTailMismatchIsMismatch() {
        let entries = envEntries(
            "{\"SVC_API_KEY\": {\"is_set\": true, \"redacted_value\": \"sk-…9999\"}}"
        )
        let state = EnvWriteReadback.assess(
            key: "SVC_API_KEY", value: "sk-abcdef1234", entries: entries
        )
        XCTAssertEqual(state, .mismatch)
    }

    func testEnvWriteNotSetIsMismatch() {
        let entries = envEntries(
            "{\"SVC_API_KEY\": {\"is_set\": false, \"redacted_value\": null}}"
        )
        let state = EnvWriteReadback.assess(
            key: "SVC_API_KEY", value: "sk-abcdef1234", entries: entries
        )
        XCTAssertEqual(state, .mismatch)
    }

    /// 键不在服务端目录：不许误判没落账，交调用
    /// 方走 reveal 兜底
    func testEnvWriteKeyAbsentFromCatalogIsNotInCatalog() {
        let entries = envEntries(
            "{\"OTHER_KEY\": {\"is_set\": true, \"redacted_value\": \"x…y\"}}"
        )
        let state = EnvWriteReadback.assess(
            key: "CUSTOM_USERNAME", value: "abc", entries: entries
        )
        XCTAssertEqual(state, .notInCatalog)
    }

    func testEnvRevealFallbackComparesExactly() {
        XCTAssertTrue(EnvWriteReadback.revealMatches(
            value: "p@ss", revealed: "p@ss"
        ))
        XCTAssertFalse(EnvWriteReadback.revealMatches(
            value: "p@ss", revealed: "other"
        ))
        XCTAssertFalse(EnvWriteReadback.revealMatches(
            value: "p@ss", revealed: nil
        ))
        XCTAssertFalse(EnvWriteReadback.revealMatches(
            value: "p@ss", revealed: ""
        ))
    }
}
