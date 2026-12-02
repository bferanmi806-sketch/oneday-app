import Foundation
import XCTest
@testable import OneDayCore

/// 卡顿卡死批（2026-12-02，工单 OD-20261202-BC00）：
/// 崩溃记录四条全是 process-exit 看门狗「5 秒内未
/// 能优雅退出」＋主线程停在 pthread 条件等待、应
/// 用 CPU 0%。代码层坐实的主病灶＝暂存店
/// waitForStageFlight 的 NSCondition.wait() 无超
/// 时：写者（后台 detached 写盘）被系统挂起/迟迟
/// 不落定时，可达主线程的等待方（重发取数、点取
/// 消、编辑暂存清理）跟着无限期停驻。本组钉住改
/// 法：等待带截止、超时按各调用点语义放行（读/移
/// 抛 stageStillInFlight、删跳过由 prune 补账）、
/// 落盘语义不丢；并钉住远端取数失败账的退避表
/// （404 长退避、其余短退避、×4 放大封顶、成功
/// 销账），防图卡对已删文件无限重打 404。
final class TerminationWatchdogFixTests: XCTestCase {

    private func temporaryRoot() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "TerminationWatchdogFixTests-\(UUID().uuidString)",
                isDirectory: true
            )
    }

    // MARK: - 在飞等待：超时放行

    /// 写者永不落定（模拟退后台冻结）时，读侧必须
    /// 在上限内抛 stageStillInFlight 返回，不许无
    /// 限期停驻——这是看门狗卡死链的正身
    func testLoadPayloadsTimesOutWhenFlightNeverSettles() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = StagedSendAttachmentStore(
            rootURL: root, stageFlightWaitLimit: 0.2)
        let entryID = UUID()
        store.beginStageFlight(entryID)
        defer { store.endStageFlight(entryID) }

        let started = Date()
        XCTAssertThrowsError(
            try store.loadPayloads(entryID: entryID)
        ) { error in
            XCTAssertEqual(
                error as? StagedSendAttachmentStoreError,
                .stageStillInFlight)
        }
        let elapsed = Date().timeIntervalSince(started)
        XCTAssertGreaterThanOrEqual(elapsed, 0.15)
        XCTAssertLessThan(elapsed, 1.5)
    }

    /// 写者在上限内落定时等待正常放行（正常路径行
    /// 为与旧口径一致：等到落定再读）
    func testWaitSettlesWhenFlightEndsWithinLimit() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = StagedSendAttachmentStore(
            rootURL: root, stageFlightWaitLimit: 2.0)
        let entryID = UUID()
        store.beginStageFlight(entryID)
        DispatchQueue.global().asyncAfter(
            deadline: .now() + 0.15
        ) {
            store.endStageFlight(entryID)
        }
        let started = Date()
        XCTAssertTrue(store.waitForStageFlight(entryID))
        XCTAssertGreaterThanOrEqual(
            Date().timeIntervalSince(started), 0.1)
        XCTAssertFalse(store.stageInFlight(entryID: entryID))
    }

    /// 多个在飞计数须全落定才放行：只落定一个时仍
    /// 按未落定处理（等待语义不许被超时改法削弱）
    func testWaitRequiresAllFlightsSettled() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = StagedSendAttachmentStore(
            rootURL: root, stageFlightWaitLimit: 0.2)
        let entryID = UUID()
        store.beginStageFlight(entryID)
        store.beginStageFlight(entryID)
        store.endStageFlight(entryID)
        XCTAssertTrue(store.stageInFlight(entryID: entryID))
        XCTAssertFalse(store.waitForStageFlight(entryID))
        store.endStageFlight(entryID)
        XCTAssertTrue(store.waitForStageFlight(entryID))
    }

    /// 删除在写者未落定时跳过本趟（不删、不卡）：
    /// 暂存内容完好，写者落定后删除照常生效——清
    /// 理幂等、由后续 remove/prune 补账
    func testRemoveSkipsWhileFlightStuckThenWorks() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = StagedSendAttachmentStore(
            rootURL: root, stageFlightWaitLimit: 0.2)
        let entryID = UUID()
        _ = try store.stage(
            entryID: entryID,
            payloads: [StagedSendPayload(
                name: "a.txt", data: Data("hi".utf8))])

        store.beginStageFlight(entryID)
        let started = Date()
        try store.remove(entryID: entryID)
        XCTAssertLessThan(
            Date().timeIntervalSince(started), 1.5)
        store.endStageFlight(entryID)

        // 跳过趟没删成：载荷完好可读
        let loaded = try store.loadPayloads(entryID: entryID)
        XCTAssertEqual(loaded.map(\.name), ["a.txt"])
        // 落定后删除照常生效
        try store.remove(entryID: entryID)
        XCTAssertEqual(
            try store.loadPayloads(entryID: entryID).count, 0)
    }

    /// 转移在写者未落定时抛错放行：不许半途搬目录
    /// 把 stage 的原子换入撕成两半
    func testTransferThrowsWhileFlightStuck() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = StagedSendAttachmentStore(
            rootURL: root, stageFlightWaitLimit: 0.2)
        let sourceID = UUID()
        let destinationID = UUID()
        _ = try store.stage(
            entryID: sourceID,
            payloads: [StagedSendPayload(
                name: "a.txt", data: Data("hi".utf8))])
        store.beginStageFlight(sourceID)
        defer { store.endStageFlight(sourceID) }
        XCTAssertThrowsError(
            try store.transfer(
                from: sourceID, to: destinationID)
        ) { error in
            XCTAssertEqual(
                error as? StagedSendAttachmentStoreError,
                .stageStillInFlight)
        }
    }

    // MARK: - 失败账：退避表

    /// 退避表逐档钉死：短退避 60 起、长退避（404）
    /// 300 起，均 ×4 放大、3600 封顶
    func testLedgerBackoffTable() {
        let ledger = RemoteFetchFailureLedger()
        XCTAssertEqual(
            ledger.backoffInterval(
                consecutiveFailures: 1, notFound: false), 60)
        XCTAssertEqual(
            ledger.backoffInterval(
                consecutiveFailures: 2, notFound: false), 240)
        XCTAssertEqual(
            ledger.backoffInterval(
                consecutiveFailures: 3, notFound: false), 960)
        XCTAssertEqual(
            ledger.backoffInterval(
                consecutiveFailures: 4, notFound: false), 3_600)
        XCTAssertEqual(
            ledger.backoffInterval(
                consecutiveFailures: 9, notFound: false), 3_600)
        XCTAssertEqual(
            ledger.backoffInterval(
                consecutiveFailures: 1, notFound: true), 300)
        XCTAssertEqual(
            ledger.backoffInterval(
                consecutiveFailures: 2, notFound: true), 1_200)
        XCTAssertEqual(
            ledger.backoffInterval(
                consecutiveFailures: 3, notFound: true), 3_600)
    }

    /// 窗内挡、窗外放：失败后退避窗内不许再发自动
    /// 请求，窗一过放行一趟（文件被重新上传即可恢
    /// 复）；连续失败窗口随档放大
    func testLedgerBlocksWithinWindowAndReopens() {
        let ledger = RemoteFetchFailureLedger()
        let key = "filedata:/data/gone.png"
        XCTAssertTrue(ledger.shouldFetch(key: key, now: 1_000))
        ledger.recordFailure(key: key, notFound: true, now: 1_000)
        XCTAssertFalse(ledger.shouldFetch(key: key, now: 1_299))
        XCTAssertTrue(ledger.shouldFetch(key: key, now: 1_300))
        ledger.recordFailure(key: key, notFound: true, now: 1_300)
        XCTAssertFalse(ledger.shouldFetch(key: key, now: 2_499))
        XCTAssertTrue(ledger.shouldFetch(key: key, now: 2_500))
    }

    /// 成功销账＋键间独立：一处成功不许带着别处的
    /// 退避，销账后下次失败重新从首次退避起算
    func testLedgerSuccessClearsAndKeysIndependent() {
        let ledger = RemoteFetchFailureLedger()
        let keyA = "filedata:/data/a.png"
        let keyB = "filedata:/data/b.png"
        ledger.recordFailure(key: keyA, notFound: false, now: 0)
        ledger.recordFailure(key: keyA, notFound: false, now: 0)
        XCTAssertEqual(ledger.failureCount(key: keyA), 2)
        XCTAssertTrue(ledger.shouldFetch(key: keyB, now: 0))

        ledger.recordSuccess(key: keyA)
        XCTAssertEqual(ledger.failureCount(key: keyA), 0)
        XCTAssertTrue(ledger.shouldFetch(key: keyA, now: 0))
        ledger.recordFailure(key: keyA, notFound: false, now: 0)
        XCTAssertFalse(ledger.shouldFetch(key: keyA, now: 59))
        XCTAssertTrue(ledger.shouldFetch(key: keyA, now: 60))
    }
}
