import XCTest
@testable import OneDayCore

/// §494 流式发布门钉测。2026-11-30 改钉：对标
/// OpenBot 词级尾窗体感——首拍只发首组字（不再
/// 全量直出）、48ms／CJK 两字／积压 ≥96 跳尾窗
/// 留 40 字。
final class StreamingPublishGateTests: XCTestCase {

    private func text(_ n: Int) -> String {
        String(repeating: "字", count: n)
    }

    // MARK: - 首拍：立刻有字，非整段甩出

    func testFirstPublishReleasesFirstWordOnly() {
        var gate = StreamingPublishGate()
        // 「你好」恰两字＝一拍 CJK 上限，首拍发完
        let snapshot = gate.offer("你好", now: 100)
        XCTAssertEqual(snapshot, "你好")
        XCTAssertEqual(gate.publishedText, "你好")
        XCTAssertEqual(gate.publishCount, 1)
        XCTAssertFalse(gate.hasUnpublished)
    }

    func testFirstPublishDoesNotDumpLongChunk() {
        var gate = StreamingPublishGate()
        let snapshot = gate.offer(text(40), now: 0)
        // 首拍只推两字，剩余进积压
        XCTAssertEqual(snapshot, text(2))
        XCTAssertTrue(gate.hasUnpublished)
    }

    // MARK: - 节流

    func testSmallBacklogWaitsForTimeTrigger() {
        var gate = StreamingPublishGate()
        _ = gate.offer(text(10), now: 0)
        XCTAssertEqual(gate.publishedText, text(2))
        // 距上拍 <48ms：不发布
        XCTAssertNil(gate.offer(text(20), now: 0.024))
        XCTAssertEqual(gate.publishedText, text(2))
        // 满一拍：CJK 两字一拍
        let snapshot = gate.tick(now: 0.048)
        XCTAssertEqual(snapshot, text(4))
    }

    func testCharTriggerNeedsMinInterval() {
        var gate = StreamingPublishGate()
        _ = gate.offer(text(10), now: 0)
        XCTAssertNil(gate.offer(text(100), now: 0.016))
        // 满一拍且积压 98 ≥96：跳尾窗 → max(2+6, 100−40)=60
        let snapshot = gate.offer(text(100), now: 0.048)
        XCTAssertEqual(snapshot, text(60))
    }

    func testNoBacklogNoPublish() {
        var gate = StreamingPublishGate()
        _ = gate.offer("abc", now: 0)
        // 英文词边界：首拍可一次吃完 "abc"（遇不到空格前
        // 最多 6 字）
        XCTAssertEqual(gate.publishedText, "abc")
        XCTAssertNil(gate.tick(now: 10))
        XCTAssertNil(gate.offer("abc", now: 10))
        XCTAssertEqual(gate.publishCount, 1)
    }

    // MARK: - 步进上限与追赶

    func testBurstBacklogCatchesUpByCappedSteps() {
        var gate = StreamingPublishGate()
        _ = gate.offer(text(5), now: 0)
        XCTAssertEqual(gate.publishedText, text(2))
        var now = 0.0
        var lastCount = gate.publishedText.count
        var steps = 0
        // 0.01 未满节拍，先推进时钟再喂突发
        now = 0.048
        _ = gate.offer(text(1005), now: now)
        // 首拍追赶：积压大 → 跳至全文−40
        XCTAssertEqual(gate.publishedText.count, 1005 - 40)
        lastCount = gate.publishedText.count
        while gate.hasUnpublished, steps < 80 {
            now += 0.048
            let snapshot = gate.tick(now: now)
            XCTAssertNotNil(snapshot)
            let advanced = (snapshot?.count ?? 0) - lastCount
            XCTAssertLessThanOrEqual(
                advanced, StreamingPublishGate.maxStep,
                "尾窗后单拍步进不许超上限"
            )
            XCTAssertGreaterThan(advanced, 0)
            lastCount = snapshot?.count ?? lastCount
            steps += 1
        }
        XCTAssertFalse(gate.hasUnpublished)
        XCTAssertEqual(gate.publishedText, text(1005))
        XCTAssertGreaterThan(steps, 5, "尾窗后须多拍滴完")
    }

    // MARK: - 前缀单调＋落定逐字一致

    func testSnapshotsArePrefixesAndFinalFlushMatchesAssembler() {
        var assembler = StreamSegmentAssembler()
        var gate = StreamingPublishGate()
        let deltas = [
            "第一段", "继续生长", "，直到工具打断",
            "新段开始", "，收尾",
        ]
        var now = 0.0
        var snapshots: [String] = []
        for (index, delta) in deltas.enumerated() {
            assembler.offer(delta)
            if index == 2 {
                XCTAssertNotNil(assembler.sealCurrentSegment())
                if let sealed = gate.flush() {
                    snapshots.append(sealed)
                }
            }
            now += 0.1
            if let snapshot = gate.offer(
                assembler.mergedFullText, now: now
            ) {
                snapshots.append(snapshot)
            }
        }
        if let final = gate.flush() {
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
        XCTAssertEqual(gate.publishedText, expected)
    }

    // MARK: - 断流恢复回放拼接

    func testReplaySpliceAfterRestoreConvergesToSameText() {
        var continuous = StreamSegmentAssembler()
        var continuousGate = StreamingPublishGate()
        let partA = ["甲段起手", "，继续"]
        let partB = ["，工具后新段", "，收尾"]
        for delta in partA { continuous.offer(delta) }
        continuous.sealCurrentSegment()
        for delta in partB { continuous.offer(delta) }
        _ = continuousGate.offer(continuous.mergedFullText, now: 0)
        _ = continuousGate.flush()

        var restored = StreamSegmentAssembler()
        restored.restore(
            sealed: ["甲段起手，继续"], current: "")
        _ = restored.sealCurrentSegment()
        for delta in partB { restored.offer(delta) }
        var restoredGate = StreamingPublishGate()
        _ = restoredGate.offer(restored.mergedFullText, now: 0)
        _ = restoredGate.flush()

        XCTAssertEqual(
            restored.mergedFullText, continuous.mergedFullText)
        XCTAssertEqual(
            restoredGate.publishedText,
            continuousGate.publishedText)
    }

    func testGateKeepsPrefixAcrossRehangContinuation() {
        var gate = StreamingPublishGate()
        _ = gate.offer("前半段", now: 0)
        // 首拍只两字「前半」
        XCTAssertEqual(gate.publishedText, "前半")
        // 续长全文：节拍到后继续推进，前缀不变量保持
        let snapshot = gate.offer("前半段后半段", now: 0.1)
        XCTAssertNotNil(snapshot)
        XCTAssertTrue("前半段后半段".hasPrefix(gate.publishedText))
        XCTAssertTrue(gate.publishedText.hasPrefix("前半"))
        _ = gate.flush()
        XCTAssertEqual(gate.publishedText, "前半段后半段")
    }

    // MARK: - 非追加形态自重置

    func testDivergentTargetResetsAndRepublishes() {
        var gate = StreamingPublishGate()
        _ = gate.offer("原文一段", now: 0)
        // 改写：重置后首拍只发新文首组字
        let snapshot = gate.offer("完全不同的新文", now: 0.01)
        XCTAssertEqual(snapshot, "完全")
        XCTAssertEqual(gate.publishedText, "完全")
        XCTAssertTrue(gate.hasUnpublished)
    }

    func testResetClearsEverything() {
        var gate = StreamingPublishGate()
        _ = gate.offer(text(50), now: 0)
        gate.reset()
        XCTAssertEqual(gate.publishedText, "")
        XCTAssertEqual(gate.publishCount, 0)
        XCTAssertFalse(gate.hasUnpublished)
        XCTAssertEqual(gate.offer("新轮", now: 1), "新轮")
    }
}
