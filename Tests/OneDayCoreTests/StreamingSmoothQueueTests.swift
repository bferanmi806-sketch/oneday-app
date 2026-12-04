import XCTest
@testable import OneDayCore

/// 流式单一匀速平滑队列钉测（2026-12-02 换代立
/// 钉）：取代 StreamingPublishGateTests——旧双门
/// （发布门跳尾窗/reveal skip）的步进钉随旧件
/// 退役；§494 不变量钉（前缀单调、flush 逐字
/// 一致、非前缀自重置、首拍小步）平移保留，判
/// 读按匀速队列新口径改写。速率常数出处见设计
/// 文件 streaming-smooth-queue-design-20261202。
final class StreamingSmoothQueueTests: XCTestCase {

    private func text(_ n: Int) -> String {
        String(repeating: "字", count: n)
    }

    // MARK: - 首拍：立刻有字，非整段甩出（§494 平移）

    func testPunctuationPausesForShortRepliesButYieldsToDrainAndBacklog() {
        var queue = StreamingSmoothQueue()
        XCTAssertEqual(queue.offer("好。继续", now: 0), "好")
        XCTAssertEqual(queue.tick(now: 0.05), "好。")
        XCTAssertNil(queue.tick(now: 0.10))
        queue.beginDrain()
        XCTAssertEqual(queue.tick(now: 0.12), "好。继续")
        queue.reset()
        XCTAssertEqual(queue.offer("Wait, please", now: 0), "Wait, ")
        XCTAssertNil(queue.tick(now: 0.03))
        XCTAssertNotNil(queue.offer("Wait, please " + String(repeating: "继续", count: 100), now: 0.10))
    }

    func testFirstReleaseIsSingleUnitOnly() {
        var queue = StreamingSmoothQueue()
        let snapshot = queue.offer("你好世界", now: 100)
        // CJK 一字一单元：首拍只「你」
        XCTAssertEqual(snapshot, "你")
        XCTAssertEqual(queue.publishedText, "你")
        XCTAssertEqual(queue.publishCount, 1)
        XCTAssertTrue(queue.hasUnpublished)
    }

    func testFirstReleaseDoesNotDumpLongChunk() {
        var queue = StreamingSmoothQueue()
        let snapshot = queue.offer(text(40), now: 0)
        XCTAssertEqual(snapshot, text(1))
        XCTAssertTrue(queue.hasUnpublished)
    }

    func testFirstReleaseLatinTakesWholeWordNotMidWord() {
        // 2026-12-02 改判：旧发布门首拍按 4 字硬切
        // （"hell" 式半词），队列按词界释放——拉丁
        // 首词连尾随空白整词出，不切词中段
        var queue = StreamingSmoothQueue()
        let snapshot = queue.offer("hello world", now: 0)
        XCTAssertEqual(snapshot, "hello ")
        XCTAssertEqual(queue.publishedText, "hello ")
    }

    func testFirstReleaseCapsPathologicalWord() {
        var queue = StreamingSmoothQueue()
        let snapshot = queue.offer(
            String(repeating: "a", count: 100), now: 0
        )
        XCTAssertEqual(
            snapshot?.count, StreamingSmoothQueue.firstReleaseCap)
    }

    // MARK: - 节流与步进

    func testNoBacklogNoPublish() {
        var queue = StreamingSmoothQueue()
        _ = queue.offer("abc", now: 0)
        XCTAssertEqual(queue.publishedText, "abc")
        XCTAssertNil(queue.tick(now: 10))
        XCTAssertNil(queue.offer("abc", now: 10))
        XCTAssertEqual(queue.publishCount, 1)
    }

    func testSmallBacklogPacesBelowOneCharPerTick() {
        var queue = StreamingSmoothQueue()
        _ = queue.offer(text(10), now: 0)
        XCTAssertEqual(queue.publishedText, text(1))
        // 距上拍 16ms、预算不足一字：不发布
        XCTAssertNil(queue.offer(text(20), now: 0.016))
        XCTAssertEqual(queue.publishedText, text(1))
        // 再满一拍预算攒够一字：只进一字（基础速
        // 率 50 字/秒 ≈ 1.6 字/32ms，不许整段追上）
        let snapshot = queue.tick(now: 0.032)
        XCTAssertEqual(snapshot, text(2))
    }

    func testLongUnitConsumedByChars() {
        // 无空白长串是超长单元：按字消费，不许整
        // 单元憋住、也不许整吞
        var queue = StreamingSmoothQueue()
        _ = queue.offer(
            String(repeating: "a", count: 100), now: 0
        )
        XCTAssertEqual(queue.publishedText.count, 24)
        let snapshot = queue.tick(now: 0.032)
        // rate(76)＝95.6 字/秒 × 0.032 ≈ 3 字
        XCTAssertEqual(snapshot?.count, 27)
    }

    // MARK: - 突发积压匀速吐字（2026-12-02 新钉：
    // 旧跳尾窗 ≥180→留 100 的整段追上不许复活）

    func testBurstDrainsUniformlyWithoutSkip() {
        var queue = StreamingSmoothQueue()
        let full = text(1000)
        _ = queue.offer(full, now: 0)
        XCTAssertEqual(queue.publishedText, text(1))
        var now = 0.0
        var lastCount = 1
        var ticks = 0
        while queue.hasUnpublished, ticks < 300 {
            now += 0.032
            let snapshot = queue.tick(now: now)
            XCTAssertNotNil(snapshot)
            let count = snapshot?.count ?? lastCount
            let advanced = count - lastCount
            XCTAssertGreaterThan(advanced, 0)
            XCTAssertLessThanOrEqual(
                advanced, 20,
                "单拍步长受速率×dt 上界约束（600 字/秒"
                + " ×32ms ≈ 19.2＋预算零头），不许跳窗")
            XCTAssertTrue(
                full.hasPrefix(snapshot ?? ""),
                "快照恒为全文前缀")
            if ticks == 2 {
                XCTAssertLessThan(
                    count, 100,
                    "突发第三拍仍应匀速（旧跳尾窗此刻已在 900）")
            }
            lastCount = count
            ticks += 1
        }
        XCTAssertFalse(queue.hasUnpublished)
        XCTAssertEqual(queue.publishedText, full)
        XCTAssertGreaterThan(ticks, 30, "千字积压须多拍匀速排空")
    }

    // MARK: - 封段 drain 不整块跳（2026-12-02 新钉）

    func testSealDrainDoesNotJumpInOneTick() {
        var queue = StreamingSmoothQueue()
        let full = text(200)
        _ = queue.offer(full, now: 0)
        var now = 0.0
        for _ in 0..<10 {
            now += 0.032
            _ = queue.tick(now: now)
        }
        XCTAssertTrue(queue.hasUnpublished)
        let preSealCount = queue.publishedText.count
        XCTAssertGreaterThan(preSealCount, 1)
        XCTAssertLessThan(preSealCount, 200)
        queue.beginDrain()
        XCTAssertTrue(queue.isDraining)
        var drainTicks = 0
        while queue.hasUnpublished, drainTicks < 100 {
            now += 0.032
            let snapshot = queue.tick(now: now)
            XCTAssertNotNil(snapshot)
            XCTAssertTrue(full.hasPrefix(snapshot ?? ""))
            drainTicks += 1
        }
        XCTAssertGreaterThanOrEqual(
            drainTicks, 3,
            "封段余量须多拍排空，不许一拍整段到位")
        XCTAssertEqual(queue.publishedText, full)
        XCTAssertFalse(queue.isDraining)
    }

    // MARK: - 速率函数（2026-12-02 新钉）

    func testRateGrowsWithBacklogAndCaps() {
        let queue = StreamingSmoothQueue()
        XCTAssertEqual(
            queue.currentRate(backlog: 0),
            StreamingSmoothQueue.baseRatePerSecond)
        XCTAssertEqual(
            queue.currentRate(backlog: 100), 110,
            accuracy: 0.001)
        XCTAssertEqual(
            queue.currentRate(backlog: 100_000),
            StreamingSmoothQueue.maxRatePerSecond)
    }

    func testDrainRateTargetsBoundedDrain() {
        var queue = StreamingSmoothQueue()
        _ = queue.offer(text(1000), now: 0)
        queue.beginDrain()
        // drain 档：max(600, 积压/0.35) 钳 1500
        XCTAssertEqual(
            queue.currentRate(backlog: 100),
            StreamingSmoothQueue.maxRatePerSecond)
        XCTAssertEqual(
            queue.currentRate(backlog: 1000),
            StreamingSmoothQueue.drainRateCapPerSecond)
    }

    // MARK: - 闲置不囤预算（2026-12-02 新钉）

    func testIdleDoesNotHoardBudget() {
        var queue = StreamingSmoothQueue()
        _ = queue.offer(text(10), now: 0)
        var now = 0.0
        var guardTicks = 0
        while queue.hasUnpublished, guardTicks < 100 {
            now += 0.032
            _ = queue.tick(now: now)
            guardTicks += 1
        }
        XCTAssertEqual(queue.publishedText, text(10))
        // 长闲置（100 秒无新文本）：心跳只清预算
        XCTAssertNil(queue.tick(now: 100))
        // 新文本到达：从基础速率起步，不许把闲置
        // 时长折算成预算暴吐
        let first = queue.offer(text(100), now: 100)
        XCTAssertTrue(
            first == nil || (first?.count ?? 0) <= 11)
        let second = queue.tick(now: 100.032)
        XCTAssertLessThanOrEqual(second?.count ?? 0, 15)
        XCTAssertTrue(queue.hasUnpublished)
    }

    // MARK: - 前缀单调＋落定逐字一致（§494 平移）

    func testSnapshotsArePrefixesAndFinalFlushMatchesAssembler() {
        var assembler = StreamSegmentAssembler()
        var queue = StreamingSmoothQueue()
        let deltas = [
            "第一段", "继续生长", "，直到工具打断",
            "新段开始", "，收尾",
        ]
        var now = 0.0
        var snapshots: [String] = []
        for (index, delta) in deltas.enumerated() {
            assembler.offer(delta)
            now += 0.1
            if let snapshot = queue.offer(
                assembler.mergedFullText, now: now
            ) {
                snapshots.append(snapshot)
            }
            if index == 2 {
                XCTAssertNotNil(assembler.sealCurrentSegment())
                // 2026-12-02 改判：封段不再 flush——
                // drain 排空后已显与封段全文一致
                queue.beginDrain()
                var drainGuard = 0
                while queue.hasUnpublished, drainGuard < 500 {
                    now += 0.032
                    if let snapshot = queue.tick(now: now) {
                        snapshots.append(snapshot)
                    }
                    drainGuard += 1
                }
                XCTAssertEqual(
                    queue.publishedText, "第一段继续生长，直到工具打断")
            }
        }
        if let final = queue.flush() {
            snapshots.append(final)
        }
        let expected = assembler.mergedFullText
        XCTAssertEqual(snapshots.last, expected)
        XCTAssertEqual(
            expected, "第一段继续生长，直到工具打断\n\n新段开始，收尾")
        for snapshot in snapshots {
            XCTAssertTrue(
                expected.hasPrefix(snapshot),
                "快照必须是最终全文的前缀：\(snapshot)")
        }
        for pair in zip(snapshots, snapshots.dropFirst()) {
            XCTAssertTrue(
                pair.1.hasPrefix(pair.0),
                "快照序列必须单调生长")
        }
        XCTAssertEqual(queue.publishedText, expected)
    }

    // MARK: - 断流恢复回放拼接（§494 平移）

    func testReplaySpliceAfterRestoreConvergesToSameText() {
        var continuous = StreamSegmentAssembler()
        var continuousQueue = StreamingSmoothQueue()
        let partA = ["甲段起手", "，继续"]
        let partB = ["，工具后新段", "，收尾"]
        for delta in partA { continuous.offer(delta) }
        continuous.sealCurrentSegment()
        for delta in partB { continuous.offer(delta) }
        _ = continuousQueue.offer(continuous.mergedFullText, now: 0)
        _ = continuousQueue.flush()

        var restored = StreamSegmentAssembler()
        restored.restore(
            sealed: ["甲段起手，继续"], current: "")
        _ = restored.sealCurrentSegment()
        for delta in partB { restored.offer(delta) }
        var restoredQueue = StreamingSmoothQueue()
        _ = restoredQueue.offer(restored.mergedFullText, now: 0)
        _ = restoredQueue.flush()

        XCTAssertEqual(
            restored.mergedFullText, continuous.mergedFullText)
        XCTAssertEqual(
            restoredQueue.publishedText,
            continuousQueue.publishedText)
    }

    func testQueueKeepsPrefixAcrossRehangContinuation() {
        var queue = StreamingSmoothQueue()
        _ = queue.offer("前半段", now: 0)
        // 首拍只一字「前」
        XCTAssertEqual(queue.publishedText, "前")
        let snapshot = queue.offer("前半段后半段", now: 0.1)
        XCTAssertNotNil(snapshot)
        XCTAssertTrue("前半段后半段".hasPrefix(queue.publishedText))
        XCTAssertTrue(queue.publishedText.hasPrefix("前"))
        _ = queue.flush()
        XCTAssertEqual(queue.publishedText, "前半段后半段")
    }

    // MARK: - 非追加形态自重置（§494 平移）

    func testDivergentTargetResetsAndRepublishes() {
        var queue = StreamingSmoothQueue()
        _ = queue.offer("原文一段", now: 0)
        let snapshot = queue.offer("完全不同的新文", now: 0.01)
        XCTAssertEqual(snapshot, "完")
        XCTAssertEqual(queue.publishedText, "完")
        XCTAssertTrue(queue.hasUnpublished)
    }

    func testResetClearsEverything() {
        var queue = StreamingSmoothQueue()
        _ = queue.offer(text(50), now: 0)
        queue.beginDrain()
        queue.reset()
        XCTAssertEqual(queue.publishedText, "")
        XCTAssertEqual(queue.publishCount, 0)
        XCTAssertFalse(queue.hasUnpublished)
        XCTAssertFalse(queue.isDraining)
        XCTAssertEqual(queue.offer("新轮", now: 1), "新")
    }
}
