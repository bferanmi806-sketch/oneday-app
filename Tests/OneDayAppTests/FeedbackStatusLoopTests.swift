import XCTest
@testable import OneDayApp

/// 反馈闭环最小版行为钉（2026-12-02，用户亲批）：
/// ①状态未变不重复落通知——刷新对账在状态相同时
/// 条目逐字不变、无 change、无未读标记（否则每次
/// 打开帮助页都会重复报同一条已修复）；②404 兜
/// 底——查无此单/失败时留底状态保持原样，显示恒
/// 以 lastStatus 为准（出生值 received＝已收到），
/// 不报错不标异常；③旧版留底（无状态字段）解码
/// 兜底 received，不许整表丢失
final class FeedbackStatusLoopTests: XCTestCase {

    private func entry(
        _ ticketID: String,
        status: FeedbackTicketStatus = .received,
        unseen: Bool = false
    ) -> FeedbackHistoryEntry {
        FeedbackHistoryEntry(
            ticketID: ticketID,
            category: .bug,
            excerpt: "测试摘要",
            includedDiagnostics: false,
            screenshotCount: 0,
            submittedAt: Date(timeIntervalSince1970: 800_000_000),
            lastStatus: status,
            hasUnseenStatusChange: unseen
        )
    }

    // MARK: - 状态未变不重复报

    func testUnchangedStatusProducesNoChange() {
        let entries = [entry("OD-A", status: .received)]
        let outcome = FeedbackStatusSync.apply(
            entries: entries, fetched: ["OD-A": .received]
        )
        XCTAssertEqual(outcome.entries, entries)
        XCTAssertTrue(outcome.changes.isEmpty)
        XCTAssertFalse(outcome.entries[0].hasUnseenStatusChange)
    }

    func testAlreadyFixedStatusDoesNotReNotify() {
        // 已修复的单再次拉到 fixed：不许再报一次
        let entries = [entry("OD-B", status: .fixed)]
        let outcome = FeedbackStatusSync.apply(
            entries: entries, fetched: ["OD-B": .fixed]
        )
        XCTAssertEqual(outcome.entries, entries)
        XCTAssertTrue(outcome.changes.isEmpty)
    }

    // MARK: - 状态推进

    func testReceivedToFixedProducesChangeAndUnseenMark() {
        let outcome = FeedbackStatusSync.apply(
            entries: [entry("OD-C")], fetched: ["OD-C": .fixed]
        )
        XCTAssertEqual(outcome.entries[0].lastStatus, .fixed)
        XCTAssertTrue(outcome.entries[0].hasUnseenStatusChange)
        XCTAssertEqual(
            outcome.changes,
            [FeedbackStatusSync.Change(ticketID: "OD-C", newStatus: .fixed)]
        )
    }

    func testFixedToClosedProducesChange() {
        let outcome = FeedbackStatusSync.apply(
            entries: [entry("OD-D", status: .fixed)],
            fetched: ["OD-D": .closed]
        )
        XCTAssertEqual(outcome.entries[0].lastStatus, .closed)
        XCTAssertEqual(outcome.changes.count, 1)
        XCTAssertEqual(outcome.changes.first?.newStatus, .closed)
    }

    func testAcknowledgeClearsUnseenButKeepsStatus() {
        let acknowledged = FeedbackStatusSync.acknowledge(
            entries: [entry("OD-E", status: .fixed, unseen: true)]
        )
        XCTAssertEqual(acknowledged[0].lastStatus, .fixed)
        XCTAssertFalse(acknowledged[0].hasUnseenStatusChange)
    }

    // MARK: - 404 兜底

    func testMissingFetchResultKeepsStoredStatus() {
        // 404/失败的单不入 fetched 字典：留底原样，
        // 显示以 lastStatus 兜底（received＝已收到）
        let entries = [entry("OD-F"), entry("OD-G", status: .fixed)]
        let outcome = FeedbackStatusSync.apply(entries: entries, fetched: [:])
        XCTAssertEqual(outcome.entries, entries)
        XCTAssertTrue(outcome.changes.isEmpty)
        XCTAssertEqual(outcome.entries[0].lastStatus.displayName, "已收到")
        XCTAssertEqual(outcome.entries[1].lastStatus.displayName, "已修复待发版")
    }

    func testClosedTicketsAreNotRefreshed() {
        let ids = FeedbackStatusSync.refreshableIDs(from: [
            entry("OD-H"),
            entry("OD-I", status: .fixed),
            entry("OD-J", status: .closed),
        ])
        XCTAssertEqual(ids, ["OD-H", "OD-I"])
    }

    // MARK: - 留底兼容

    func testLegacyHistoryWithoutStatusFieldsDecodesAsReceived() throws {
        let legacy = """
        [{"id":"OD-OLD","ticketID":"OD-OLD","category":"bug",\
        "excerpt":"旧版留底","includedDiagnostics":true,\
        "screenshotCount":1,"submittedAt":800000000}]
        """
        let decoded = try JSONDecoder().decode(
            [FeedbackHistoryEntry].self, from: Data(legacy.utf8)
        )
        XCTAssertEqual(decoded.count, 1)
        XCTAssertEqual(decoded[0].lastStatus, .received)
        XCTAssertFalse(decoded[0].hasUnseenStatusChange)
        // 往返：再编码必须带上状态字段，后续刷新可落盘
        let reEncoded = try JSONEncoder().encode(decoded)
        let roundTripped = try JSONDecoder().decode(
            [FeedbackHistoryEntry].self, from: reEncoded
        )
        XCTAssertEqual(roundTripped, decoded)
    }

    func testStatusContractRawValues() {
        // 与服务端契约逐字一致，不许漂移
        XCTAssertEqual(FeedbackTicketStatus.received.rawValue, "received")
        XCTAssertEqual(FeedbackTicketStatus.fixed.rawValue, "fixed")
        XCTAssertEqual(FeedbackTicketStatus.closed.rawValue, "closed")
        XCTAssertEqual(FeedbackTicketStatus.fixed.changeMessage, "已修复，将随下个版本发布")
    }

    // MARK: - 接线结构钉

    func testHelpViewWiresStatusRefreshAndBanner() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let help = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/OneDayApp/SettingsSupportViews.swift"
            ),
            encoding: .utf8
        )
        XCTAssertTrue(help.contains("FeedbackStatusService.refresh"))
        XCTAssertTrue(help.contains("statusChangeBannerSection"))
        XCTAssertTrue(help.contains("lastStatus.displayName"))
        let service = try String(
            contentsOf: root.appendingPathComponent(
                "Sources/OneDayApp/FeedbackStatusService.swift"
            ),
            encoding: .utf8
        )
        XCTAssertTrue(service.contains("\"feedback/status\"") || service.contains("feedback/status"))
        XCTAssertTrue(service.contains("appendingPathComponent(\"feedback/status\")"))
    }

    /// 2026-12-02 改钉：反馈端点由 workers.dev 改走自有域名
    /// feedback.inkroot.cn（用户亲批，改善国内可达性）。
    /// 端点单源在 Project.swift 的 OneDayFeedbackEndpointURL，
    /// 提交与状态查询都经 FeedbackEndpointConfig 同源派生，
    /// 钉住域名防回漂到 workers.dev。
    func testFeedbackEndpointUsesOwnDomain() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let project = try String(
            contentsOf: root.appendingPathComponent("Project.swift"),
            encoding: .utf8
        )
        XCTAssertTrue(project.contains(
            "\"OneDayFeedbackEndpointURL\": \"https://feedback.inkroot.cn\""
        ))
        XCTAssertFalse(project.contains(
            "\"OneDayFeedbackEndpointURL\": \"https://oneday-feedback-worker.sdwxgzh.workers.dev\""
        ))
    }
}
