import XCTest
@testable import OneDayCore

/// 有序部件钉测（2026-12-05 架构重构）：一轮一数组、
/// 活动纯派生、终条下无活动行、整轮过程折叠、历史同序。
final class OrderedTurnPartsTests: XCTestCase {
    private func card(
        _ id: String, result: String? = nil, failed: Bool = false
    ) -> ToolCard {
        ToolCard(
            id: id, toolName: "terminal", category: .terminal,
            title: "运行命令", summary: "docker ps",
            result: result, resultFailed: failed
        )
    }

    func testThinkingStateActivityRow() {
        var turn = OrderedTurnParts()
        turn.appendThinking("先查网关", now: 0)
        XCTAssertEqual(turn.parts.map(\.kind), [.thinking])
        XCTAssertEqual(
            turn.activity(liveTitle: "核验网关"),
            .thinking(title: "核验网关"))
        let items = turn.renderItems(liveTitle: "核验网关")
        XCTAssertEqual(items.count, 2)
        guard case .activity(let activity) = items[1] else {
            return XCTFail("思考中应派生活动行，实得 \(items)")
        }
        XCTAssertTrue(activity.rendersAsRow)
    }

    func testToolStateBeatsTitle() {
        var turn = OrderedTurnParts()
        turn.appendThinking("先查", now: 0)
        turn.appendTextDelta("我先查一下", now: 1)
        turn.appendTool(card: card("t1"), interactive: false, now: 2)
        XCTAssertEqual(
            turn.parts.map(\.kind), [.thinking, .narration, .tool])
        XCTAssertEqual(turn.parts[1].status, .completed)
        guard case .tool = turn.activity(liveTitle: "标题") else {
            return XCTFail("工具期应派生工具活动")
        }
    }

    func testFinalStreamingHasNoActivityRowBelowBubble() {
        var turn = OrderedTurnParts()
        turn.appendThinking("想", now: 0)
        turn.appendTool(
            card: card("t1", result: "ok"), interactive: false, now: 1)
        turn.appendTextDelta("最终答复", now: 2)
        XCTAssertEqual(
            turn.activity(hasPublishedText: true), .replying)
        let items = turn.renderItems(hasPublishedText: true)
        XCTAssertFalse(items.contains {
            if case .activity = $0 { return true }
            return false
        }, "终条气泡下不许挂活动行：\(items)")
        XCTAssertEqual(items.last?.id, turn.parts.last?.id)
    }

    func testSettledFoldKeepsFinalAndInteractiveOutside() {
        var turn = OrderedTurnParts()
        turn.appendThinking("先想", now: 0)
        turn.appendTextDelta("我先查", now: 1)
        turn.appendTool(
            card: card("t1", result: "ok"), interactive: false, now: 2)
        turn.appendTool(
            card: card("ask", result: "ok"), interactive: true, now: 3)
        turn.appendTextDelta("查完了", now: 4)
        turn.settle(now: 5)

        XCTAssertEqual(turn.activity(), .none)
        XCTAssertEqual(
            turn.parts.map(\.kind),
            [.thinking, .narration, .tool, .interactive, .final])
        let items = turn.renderItems()
        XCTAssertEqual(items.count, 3)
        guard case .processFold(let folded, let expanded) = items[0]
        else { return XCTFail("过程应收 fold，实得 \(items)") }
        XCTAssertFalse(expanded)
        XCTAssertEqual(
            folded.map(\.kind), [.thinking, .narration, .tool])
        XCTAssertEqual(OrderedTurnParts.processStepCount(folded), 2)
        guard case .part(let interactive) = items[1],
              case .part(let final) = items[2]
        else { return XCTFail("交互卡与终条应在折叠外") }
        XCTAssertEqual(interactive.kind, .interactive)
        XCTAssertEqual(final.kind, .final)
        // 用户展开过不强行折：投影带 expanded
        guard case .processFold(_, let expandedAgain) =
            turn.renderItems(userExpandedProcess: true)[0]
        else { return XCTFail("展开投影应仍为 fold 项") }
        XCTAssertTrue(expandedAgain)
    }

    func testNarrationOnlyDoesNotManufactureProcessHeader() {
        var turn = OrderedTurnParts()
        turn.appendTextDelta("第一段", now: 0)
        _ = turn.sealCurrentText(now: 1)
        turn.appendTextDelta("第二段", now: 2)
        turn.settle(now: 3)
        let items = turn.renderItems()
        XCTAssertEqual(items.count, 2)
        XCTAssertFalse(items.contains {
            if case .processFold = $0 { return true }
            return false
        })
    }

    func testCumulativeSnapshotKeepsSegmentIdentity() {
        var turn = OrderedTurnParts()
        turn.appendTextDelta("第一段", now: 0)
        _ = turn.sealCurrentText(now: 1)
        turn.appendTextDelta("第二", now: 2)
        XCTAssertTrue(
            turn.applyCumulativeSnapshot("第一段第二段全文", now: 3))
        XCTAssertEqual(turn.sealedTextSegments, ["第一段"])
        XCTAssertEqual(turn.currentText, "第二段全文")
        XCTAssertFalse(
            turn.applyCumulativeSnapshot("分叉文本", now: 4))
        XCTAssertEqual(turn.currentText, "第二段全文")
    }

    func testHistoryMappingPromotesLastTextToFinal() {
        let turn = OrderedTurnParts(history: [
            .init(
                kind: .thinking, id: "think-1", text: "想",
                sourceID: "e1", startedAt: 0, endedAt: 1),
            .init(
                kind: .narration, id: "text-1", text: "我先查",
                sourceID: "e1", serverRowID: 11,
                startedAt: 1, endedAt: 1),
            .init(
                kind: .tool, id: "tool-1", toolCard: card("t1", result: "ok"),
                sourceID: "e2", startedAt: 2, endedAt: 3),
            .init(
                kind: .narration, id: "text-2", text: "查完了",
                sourceID: "e3", serverRowID: 14,
                startedAt: 4, endedAt: 4),
        ])
        XCTAssertTrue(turn.isSettled)
        XCTAssertEqual(
            turn.parts.map(\.kind),
            [.thinking, .narration, .tool, .final])
        XCTAssertEqual(turn.parts.last?.serverRowID, 14)
        let items = turn.renderItems()
        XCTAssertEqual(items.count, 2)
        guard case .processFold = items[0],
              case .part(let final) = items[1]
        else { return XCTFail("历史应同 fold 口径：\(items)") }
        XCTAssertEqual(final.text, "查完了")
    }

    func testRestoreKeepsArrivalOrder() {
        var turn = OrderedTurnParts()
        turn.restore([
            .thinking("想"),
            .text(segmentIndex: 0, text: "旁白"),
            .tool(card("t1", result: "ok"), interactive: false),
            .text(segmentIndex: 1, text: "终条"),
        ], now: 10)
        XCTAssertEqual(
            turn.parts.map(\.kind),
            [.thinking, .narration, .tool, .narration])
        XCTAssertEqual(turn.currentText, "终条")
    }
}
