import XCTest
@testable import OneDayCore

/// §494 流式发布门钉测。学 OpenBot：32ms／CJK 至
/// 多 3 字一拍（2026-12-02 流式体感小修由一字放
/// 宽）／积压 ≥600 跳尾窗、尾窗按时间预算留约
/// 188 字（同日由 ≥180 留 100 字修订）；首拍只
/// 发首组字。
final class StreamingPublishGateTests: XCTestCase {

    private func text(_ n: Int) -> String {
        String(repeating: "字", count: n)
    }

    // MARK: - 首拍：立刻有字，非整段甩出

    func testFirstPublishReleasesFirstWordOnly() {
        var gate = StreamingPublishGate()
        let snapshot = gate.offer("你好世界", now: 100)
        // CJK 至多 3 字一拍（2026-12-02 修订，原
        // 一字一拍）：首拍只「你好世」
        XCTAssertEqual(snapshot, "你好世")
        XCTAssertEqual(gate.publishedText, "你好世")
        XCTAssertEqual(gate.publishCount, 1)
        XCTAssertTrue(gate.hasUnpublished)
    }

    func testFirstPublishDoesNotDumpLongChunk() {
        var gate = StreamingPublishGate()
        let snapshot = gate.offer(text(40), now: 0)
        XCTAssertEqual(snapshot, text(3))
        XCTAssertTrue(gate.hasUnpublished)
    }

    // MARK: - 节流

    func testSmallBacklogWaitsForTimeTrigger() {
        var gate = StreamingPublishGate()
        _ = gate.offer(text(10), now: 0)
        XCTAssertEqual(gate.publishedText, text(3))
        // 距上拍 <32ms：不发布
        XCTAssertNil(gate.offer(text(20), now: 0.016))
        XCTAssertEqual(gate.publishedText, text(3))
        // 满一拍：CJK 至多 3 字（2026-12-02 修订）
        let snapshot = gate.tick(now: 0.032)
        XCTAssertEqual(snapshot, text(6))
    }

    func testCharTriggerNeedsMinInterval() {
        var gate = StreamingPublishGate()
        _ = gate.offer(text(10), now: 0)
        XCTAssertNil(gate.offer(text(200), now: 0.016))
        // 2026-12-02 修订：跳尾窗阈值 180→600，积
        // 压 197 不再跳——满一拍只按步长推进 3 字
        let snapshot = gate.offer(text(200), now: 0.032)
        XCTAssertEqual(snapshot, text(6))
    }

    func testBacklogSkipKeepsTimeBudgetTail() {
        var gate = StreamingPublishGate()
        _ = gate.offer(text(700), now: 0)
        XCTAssertEqual(gate.publishedText, text(3))
        // 积压 697 ≥600：跳尾窗。尾窗按时间预算派
        // 生（2026-12-02）：最慢滴速 3 字/0.032s≈
        // 93.75 字/秒 × 2 秒＝187.5→188 字，
        // 跳至 700−188＝512，尖端继续滴约 2 秒
        let snapshot = gate.offer(text(700), now: 0.032)
        XCTAssertEqual(snapshot, text(512))
        XCTAssertEqual(gate.publishedText.count, 512)
        XCTAssertTrue(gate.hasUnpublished)
    }

    func testNoBacklogNoPublish() {
        var gate = StreamingPublishGate()
        _ = gate.offer("abc", now: 0)
        // 英文：首拍吃到空格或 maxStep=4；"abc" 整词
        XCTAssertEqual(gate.publishedText, "abc")
        XCTAssertNil(gate.tick(now: 10))
        XCTAssertNil(gate.offer("abc", now: 10))
        XCTAssertEqual(gate.publishCount, 1)
    }

    // MARK: - 步进上限与追赶

    func testBurstBacklogCatchesUpByCappedSteps() {
        var gate = StreamingPublishGate()
        _ = gate.offer(text(5), now: 0)
        XCTAssertEqual(gate.publishedText, text(3))
        var now = 0.032
        _ = gate.offer(text(1005), now: now)
        // 积压大 → 跳至全文−188（时间预算尾窗，
        // 2026-12-02 修订，原为 −100）
        XCTAssertEqual(gate.publishedText.count, 1005 - 188)
        var lastCount = gate.publishedText.count
        var steps = 0
        while gate.hasUnpublished, steps < 120 {
            // 心跳按生产步长 50ms 驱动（ChatView 心跳
            // 拍实测口径，门槛 32ms 错开一档）：等门槛
            // 步长是合成时间刀锋——浮点累加可略低于门
            // 槛回 nil，nil 只是未到拍、积压不丢（分
            // 诊 G4 改判，2026-11-30）
            now += 0.05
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
        // 首拍至多 3 字：「前半段」整段即首组
        // （2026-12-02 修订，原首拍只一字「前」）
        XCTAssertEqual(gate.publishedText, "前半段")
        let snapshot = gate.offer("前半段后半段", now: 0.1)
        XCTAssertNotNil(snapshot)
        XCTAssertTrue("前半段后半段".hasPrefix(gate.publishedText))
        XCTAssertTrue(gate.publishedText.hasPrefix("前半段"))
        _ = gate.flush()
        XCTAssertEqual(gate.publishedText, "前半段后半段")
    }

    // MARK: - 非追加形态自重置

    func testDivergentTargetResetsAndRepublishes() {
        var gate = StreamingPublishGate()
        _ = gate.offer("原文一段", now: 0)
        let snapshot = gate.offer("完全不同的新文", now: 0.01)
        // 重置后按首拍重发：至多 3 字（2026-12-02
        // 修订，原为一字「完」）
        XCTAssertEqual(snapshot, "完全不")
        XCTAssertEqual(gate.publishedText, "完全不")
        XCTAssertTrue(gate.hasUnpublished)
    }

    func testResetClearsEverything() {
        var gate = StreamingPublishGate()
        _ = gate.offer(text(50), now: 0)
        gate.reset()
        XCTAssertEqual(gate.publishedText, "")
        XCTAssertEqual(gate.publishCount, 0)
        XCTAssertFalse(gate.hasUnpublished)
        // 首拍至多 3 字：「新轮」2 字整组发出
        // （2026-12-02 修订，原为一字「新」）
        XCTAssertEqual(gate.offer("新轮", now: 1), "新轮")
    }
}

// MARK: - StreamWordReveal

final class StreamWordRevealTests: XCTestCase {

    func testCJKAdvancesUpToThreeCharsPerTick() {
        var reveal = StreamWordReveal()
        reveal.setTarget("你好世界")
        // CJK 一词至多 3 字（2026-12-02 由一字一
        // 词放宽，与发布门 cjkStep 同源对齐）
        XCTAssertTrue(reveal.tick())
        XCTAssertEqual(reveal.revealed, "你好世")
        XCTAssertTrue(reveal.tick())
        XCTAssertEqual(reveal.revealed, "你好世界")
    }

    func testLatinAdvancesByWhitespaceWord() {
        var reveal = StreamWordReveal()
        reveal.setTarget("hello world")
        XCTAssertTrue(reveal.tick())
        XCTAssertEqual(reveal.revealed, "hello ")
        XCTAssertTrue(reveal.tick())
        XCTAssertEqual(reveal.revealed, "hello world")
    }

    func testBacklogOverTenSkipsToLeaveTenWords() {
        var reveal = StreamWordReveal()
        // 60 个汉字＝20 词（2026-12-02 起 3 字一
        // 词，原 20 字＝20 词口径已不成立）；>10
        // 词时 skip 留 10 词待揭 → 已揭 30 字
        let target = String(repeating: "字", count: 60)
        reveal.setTarget(target)
        XCTAssertEqual(reveal.revealed.count, 30)
        XCTAssertTrue(reveal.hasPending)
        XCTAssertTrue(target.hasPrefix(reveal.revealed))
    }

    func testFlushAlignsToTarget() {
        var reveal = StreamWordReveal()
        reveal.setTarget("abcdef")
        reveal.flush()
        XCTAssertEqual(reveal.revealed, "abcdef")
        XCTAssertFalse(reveal.hasPending)
    }

    func testDivergentTargetResets() {
        var reveal = StreamWordReveal()
        reveal.setTarget("原文")
        _ = reveal.tick()
        reveal.setTarget("新文完全不同")
        XCTAssertEqual(reveal.revealed, "")
        XCTAssertEqual(reveal.target, "新文完全不同")
    }
}
