import XCTest
@testable import OneDayCore

/// 直播行时间线钉测（2026-12-04 P2-1）。
///
/// 钉三件事：
/// 1. 行序＝事件到达顺序，思考/工具/正文可任意次交替，
///    绝不把不同段合并；
/// 2. 同一段的增量并入同一行，行 id 全程恒定；
/// 3. 工具只改自己那一行，位置不动，重放不重起。
final class LiveTurnTimelineTests: XCTestCase {

    // MARK: - 顺序守恒

    func testAlternatingSequenceKeepsArrivalOrder() {
        var timeline = LiveTurnTimeline()
        timeline.appendReasoning("先想一下", now: 0)
        timeline.appendReasoning("再想一下", now: 0.1)
        timeline.appendTool(
            id: "t1", name: "read_file",
            title: "读取文件", summary: "a.txt", now: 1.0
        )
        timeline.completeTool(id: "t1", failed: false, now: 2.2)
        timeline.openTextSegment(index: 0, now: 2.3)
        timeline.appendReasoning("又想了想", now: 5.0)
        timeline.openTextSegment(index: 1, now: 6.0)

        XCTAssertEqual(
            timeline.parts.map(\.kind),
            [.reasoning, .tool, .text, .reasoning, .text],
            "四类事件交替必须逐条成行，不许合并")
    }

    func testReasoningDeltasMergeIntoOneRow() {
        var timeline = LiveTurnTimeline()
        let first = timeline.appendReasoning("第一句", now: 0)
        let second = timeline.appendReasoning("，第二句", now: 0.05)
        XCTAssertEqual(first, second, "同一段思考的增量落同一行")
        XCTAssertEqual(timeline.parts.count, 1)
        XCTAssertEqual(timeline.parts[0].text, "第一句，第二句")
        XCTAssertTrue(timeline.parts[0].isOpen)
    }

    func testReasoningAfterTextOpensNewRow() {
        var timeline = LiveTurnTimeline()
        timeline.appendReasoning("想", now: 0)
        timeline.openTextSegment(index: 0, now: 1)
        let id = timeline.appendReasoning("再想", now: 2)
        XCTAssertEqual(timeline.parts.count, 3)
        XCTAssertEqual(timeline.parts.last?.id, id)
        XCTAssertEqual(timeline.parts.last?.text, "再想")
        XCTAssertEqual(
            timeline.parts.map(\.kind),
            [.reasoning, .text, .reasoning])
    }

    // MARK: - 工具行

    func testToolCompletesInPlaceWithoutMoving() {
        var timeline = LiveTurnTimeline()
        timeline.appendReasoning("想", now: 0)
        let toolRow = timeline.appendTool(
            id: "t1", name: "shell", title: "执行命令",
            summary: "ls", now: 1)
        XCTAssertEqual(toolRow, timeline.parts.last?.id)
        timeline.completeTool(id: "t1", failed: true, now: 3.5)
        XCTAssertEqual(timeline.parts.count, 2, "完成不许新增行")
        XCTAssertEqual(timeline.parts.last?.toolFailed, true)
        XCTAssertEqual(timeline.parts.last?.isOpen, false)
        XCTAssertEqual(
            timeline.parts.last?.elapsedSeconds(now: 99) ?? 0,
            2.5, accuracy: 0.001,
            "完成后耗时定格，不再随 now 增长")
    }

    func testToolReplayDoesNotDuplicateRow() {
        var timeline = LiveTurnTimeline()
        let first = timeline.appendTool(
            id: "t1", name: "shell", title: "执行命令",
            summary: "ls", now: 1)
        let replay = timeline.appendTool(
            id: "t1", name: "shell", title: "执行命令",
            summary: "ls", now: 5)
        XCTAssertEqual(first, replay)
        XCTAssertEqual(timeline.parts.count, 1)
        XCTAssertEqual(
            timeline.parts[0].startedAt, 1,
            "重放不许改写起始时刻")
    }

    func testUnknownToolCompletionIsIgnored() {
        var timeline = LiveTurnTimeline()
        timeline.appendTool(
            id: "t1", name: "shell", title: "执行命令",
            summary: "ls", now: 1)
        timeline.completeTool(id: "nope", failed: false, now: 2)
        XCTAssertEqual(timeline.parts.count, 1)
        XCTAssertTrue(timeline.parts[0].isOpen)
    }

    // MARK: - 正文段

    func testOpenTextSegmentIsIdempotentWithinSegment() {
        var timeline = LiveTurnTimeline()
        let first = timeline.openTextSegment(index: 0, now: 0)
        let second = timeline.openTextSegment(index: 0, now: 1)
        XCTAssertEqual(first, second)
        XCTAssertEqual(timeline.parts.count, 1)
    }

    func testTextSegmentSwitchClosesPrevious() {
        var timeline = LiveTurnTimeline()
        timeline.openTextSegment(index: 0, now: 0)
        timeline.openTextSegment(index: 1, now: 2)
        XCTAssertEqual(timeline.parts.count, 2)
        XCTAssertEqual(timeline.parts[0].isOpen, false)
        XCTAssertEqual(timeline.parts[0].endedAt, 2)
        XCTAssertEqual(timeline.parts[1].segmentIndex, 1)
    }

    func testToolClosesOpenTextAndReasoning() {
        var timeline = LiveTurnTimeline()
        timeline.appendReasoning("想", now: 0)
        timeline.appendTool(
            id: "t1", name: "shell", title: "执行命令",
            summary: "ls", now: 1)
        XCTAssertEqual(timeline.parts[0].isOpen, false)
        XCTAssertEqual(timeline.parts[0].endedAt, 1)
    }

    // MARK: - 收尾与重置

    func testDropReasoningKeepsToolAndTextRows() {
        var timeline = LiveTurnTimeline()
        timeline.appendReasoning("想", now: 0)
        timeline.appendTool(
            id: "t1", name: "shell", title: "执行命令",
            summary: "ls", now: 1)
        timeline.appendReasoning("再想", now: 2)
        timeline.openTextSegment(index: 0, now: 3)
        timeline.dropReasoningParts()
        XCTAssertEqual(
            timeline.parts.map(\.kind), [.tool, .text],
            "思考随落盘条目移交，工具与正文行必须留下")
        XCTAssertEqual(timeline.parts[0].toolID, "t1")
    }

    func testCloseAllFreezesEveryOpenRow() {
        var timeline = LiveTurnTimeline()
        timeline.appendReasoning("想", now: 0)
        timeline.appendTool(
            id: "t1", name: "shell", title: "执行命令",
            summary: "ls", now: 1)
        timeline.openTextSegment(index: 0, now: 2)
        timeline.closeAll(now: 4)
        XCTAssertTrue(timeline.parts.allSatisfy { !$0.isOpen })
        XCTAssertEqual(
            timeline.parts[0].endedAt, 1,
            "已被工具边界收掉的思考行保留自己的结束时刻")
        XCTAssertEqual(timeline.parts[1].endedAt, 4)
        XCTAssertEqual(timeline.parts[2].endedAt, 4)
    }

    func testResetClearsRowsAndSerial() {
        var timeline = LiveTurnTimeline()
        timeline.appendReasoning("想", now: 0)
        timeline.reset()
        XCTAssertTrue(timeline.isEmpty)
        let id = timeline.appendReasoning("新一轮", now: 10)
        XCTAssertEqual(id, "reasoning-1", "重置后编号从头起")
    }

    func testRowIDsAreUniqueAcrossOneTurn() {
        var timeline = LiveTurnTimeline()
        for index in 0..<20 {
            timeline.appendReasoning("想", now: Double(index))
            timeline.openTextSegment(index: index, now: Double(index))
        }
        let ids = timeline.parts.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "行 id 整轮唯一")
    }

    // MARK: - 思考与正文互不打断

    func testReasoningDoesNotCloseOpenTextRow() {
        var timeline = LiveTurnTimeline()
        timeline.openTextSegment(index: 0, now: 0)
        timeline.appendReasoning("插队想想", now: 1)
        XCTAssertTrue(
            timeline.parts[0].isOpen,
            "思考插队不许把正在写的正文行收掉")
        XCTAssertNil(timeline.parts[0].endedAt)
    }

    func testTextResumesIntoSameRowAfterReasoningInterrupt() {
        var timeline = LiveTurnTimeline()
        let textID = timeline.openTextSegment(index: 0, now: 0)
        timeline.appendReasoning("插队想想", now: 1)
        let resumed = timeline.openTextSegment(index: 0, now: 2)
        XCTAssertEqual(
            resumed, textID,
            "同一段正文被思考插队后回到同一行，不许切成两条")
        XCTAssertEqual(timeline.parts.count, 2)
        XCTAssertEqual(
            timeline.parts.map(\.kind), [.text, .reasoning])
    }

    func testTextRowReopensAndStaysAboveLaterReasoning() {
        var timeline = LiveTurnTimeline()
        timeline.openTextSegment(index: 0, now: 0)
        timeline.appendReasoning("想", now: 1)
        timeline.openTextSegment(index: 0, now: 2)
        XCTAssertTrue(timeline.parts[0].isOpen)
        XCTAssertFalse(
            timeline.parts[1].isOpen,
            "回到正文段时把中间那条思考行收掉")
        XCTAssertEqual(timeline.parts[1].endedAt, 2)
    }
}
