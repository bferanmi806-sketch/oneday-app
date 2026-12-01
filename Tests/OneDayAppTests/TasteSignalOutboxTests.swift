import XCTest
@testable import OneDayApp

/// 口味信号待发箱钉测（2026-12-02，审计 7c 治理）：
/// 旧形态点赞信号整文件读-改-写末端 try? 静默，写失败
/// 即假成功丢账。本测钉住新投递环三条命脉——①写失败
/// 留箱、下次触发重投成功；②写回执丢失（写已落盘但
/// 报失败）后重投按文件内 sig 标记收敛、同 id 不重复
/// 落账；③读失败绝不当空文件覆写。投递环用生产本体
/// TasteSignalDelivery.drain，仅读写两口以闭包脚本化
final class TasteSignalOutboxTests: XCTestCase {

    private struct StubFailure: Error {}

    /// 假文件：投递环读写的单文件内存替身
    private final class FakeFile {
        var content: String?
        var writeCalls = 0
    }

    private var suiteName: String!
    private var defaults: UserDefaults!
    private var store: TasteSignalOutboxStore!

    override func setUp() {
        super.setUp()
        suiteName = "taste-outbox-tests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        store = TasteSignalOutboxStore(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        store = nil
        defaults = nil
        super.tearDown()
    }

    private func entry(
        id: String, server: String = "https://h.example.com",
        line: String = "- [2026-12-02 05:00] 点赞 ｜ 主题：效率 ｜ 帖子：样例 ｜ 出处：briefings/a.md"
    ) -> TasteSignalEntry {
        TasteSignalEntry(
            id: id, serverKey: server, line: line,
            createdAt: 1_767_000_000
        )
    }

    // MARK: - 合并纯逻辑：去重与表头

    func testMergeSkipsAlreadyPresentAndAppendsNew() {
        let old = entry(id: "id-old")
        let fresh = entry(id: "id-new", line: "- [2026-12-02 05:01] 讨论 ｜ 主题：事业 ｜ 帖子：乙 ｜ 出处：briefings/b.md")
        let existing = TasteSignalFileSync.fileHeader
            + old.line + " " + TasteSignalFileSync.marker(for: "id-old") + "\n"
        let result = TasteSignalFileSync.mergedContent(
            existing: existing, pending: [old, fresh]
        )
        XCTAssertEqual(result.alreadyPresentIDs, ["id-old"])
        XCTAssertEqual(result.appendedIDs, ["id-new"])
        XCTAssertTrue(result.needsWrite)
        // 旧行恰好一份、新行带标记恰好一份
        XCTAssertEqual(
            result.content.components(separatedBy: "sig:id-old").count - 1, 1
        )
        XCTAssertEqual(
            result.content.components(separatedBy: "sig:id-new").count - 1, 1
        )
        XCTAssertTrue(result.content.contains(fresh.line))
    }

    func testMergeCreatesHeaderWhenFileMissing() {
        let result = TasteSignalFileSync.mergedContent(
            existing: nil, pending: [entry(id: "id-1")]
        )
        XCTAssertTrue(
            result.content.hasPrefix(TasteSignalFileSync.fileHeader)
        )
        XCTAssertEqual(result.appendedIDs, ["id-1"])
        XCTAssertTrue(result.needsWrite)
    }

    // MARK: - 待发箱落盘：往返与服务器隔离

    func testStoreRoundTripAndServerIsolation() {
        store.enqueue(entry(id: "a"))
        store.enqueue(entry(id: "b", server: "https://other.example.com"))
        XCTAssertEqual(
            store.pendingEntries(serverKey: "https://h.example.com")
                .map(\.id),
            ["a"]
        )
        // 同 id 重入箱不重复登记
        store.enqueue(entry(id: "a"))
        XCTAssertEqual(store.pendingCount, 2)
        store.remove(ids: ["a"])
        XCTAssertEqual(
            store.pendingEntries(serverKey: "https://h.example.com").count,
            0
        )
        XCTAssertEqual(store.pendingCount, 1)
    }

    // MARK: - 投递环：写失败留箱，重投成功

    func testDrainWriteFailureKeepsEntriesThenRetrySucceeds() async {
        let file = FakeFile()
        store.enqueue(entry(id: "s1"))
        var failWrites = true
        let read: () async throws -> String? = { file.content }
        let write: (String) async throws -> Void = { content in
            file.writeCalls += 1
            if failWrites { throw StubFailure() }
            file.content = content
        }
        await TasteSignalDelivery.drain(
            store: store, serverKey: "https://h.example.com",
            read: read, write: write
        )
        // 写失败：条目留箱、文件未动
        XCTAssertEqual(store.pendingCount, 1)
        XCTAssertNil(file.content)
        // 下个触发点重投：成功落账并出箱，行＋标记恰好一份
        failWrites = false
        await TasteSignalDelivery.drain(
            store: store, serverKey: "https://h.example.com",
            read: read, write: write
        )
        XCTAssertEqual(store.pendingCount, 0)
        XCTAssertEqual(
            file.content?.components(separatedBy: "sig:s1").count, 2
        )
        XCTAssertTrue(
            file.content?.hasPrefix(TasteSignalFileSync.fileHeader) ?? false
        )
    }

    // MARK: - 投递环：回执丢失后重投不重复落账

    func testDrainLostReceiptConvergesWithoutDuplicate() async {
        let file = FakeFile()
        store.enqueue(entry(id: "s9"))
        let read: () async throws -> String? = { file.content }
        // 写实际落盘、回执却报失败（网络回程丢失的替身）
        let write: (String) async throws -> Void = { content in
            file.writeCalls += 1
            file.content = content
            throw StubFailure()
        }
        await TasteSignalDelivery.drain(
            store: store, serverKey: "https://h.example.com",
            read: read, write: write
        )
        XCTAssertEqual(store.pendingCount, 1)
        XCTAssertEqual(file.writeCalls, 1)
        // 重投：读回现文见标记 → 判已落账直接出箱，不再写
        await TasteSignalDelivery.drain(
            store: store, serverKey: "https://h.example.com",
            read: read, write: write
        )
        XCTAssertEqual(store.pendingCount, 0)
        XCTAssertEqual(file.writeCalls, 1)
        XCTAssertEqual(
            file.content?.components(separatedBy: "sig:s9").count, 2
        )
    }

    // MARK: - 投递环：读失败留箱且绝不覆写

    func testDrainReadFailureKeepsEntriesAndNeverWrites() async {
        let file = FakeFile()
        file.content = "既有账面，不许被盖"
        store.enqueue(entry(id: "s7"))
        let read: () async throws -> String? = { throw StubFailure() }
        let write: (String) async throws -> Void = { content in
            file.writeCalls += 1
            file.content = content
        }
        await TasteSignalDelivery.drain(
            store: store, serverKey: "https://h.example.com",
            read: read, write: write
        )
        XCTAssertEqual(store.pendingCount, 1)
        XCTAssertEqual(file.writeCalls, 0)
        XCTAssertEqual(file.content, "既有账面，不许被盖")
    }
}
