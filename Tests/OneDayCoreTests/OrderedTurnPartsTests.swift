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
        guard items.count == 5 else { return XCTFail("意外的部件顺序：\(items)") }
        guard case .processFold(let folded, let expanded) = items[0]
        else { return XCTFail("过程应收 fold，实得 \(items)") }
        XCTAssertFalse(expanded)
        XCTAssertEqual(
            folded.map(\.kind), [.thinking])
        guard case .part(let narration) = items[1],
              case .processFold(let tools, _) = items[2],
              case .part(let interactive) = items[3],
              case .part(let final) = items[4]
        else { return XCTFail("交互卡与终条应在折叠外") }
        XCTAssertEqual(narration.text, "我先查")
        XCTAssertEqual(tools.map(\.kind), [.tool])
        XCTAssertEqual(interactive.kind, .interactive)
        XCTAssertEqual(final.kind, .final)
        XCTAssertEqual(final.text, "查完了")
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
        guard items.count == 2, case .part(let first) = items[0], case .part(let answer) = items[1]
        else { return XCTFail("Missing segment") }
        XCTAssertEqual([first.text, answer.text], ["第一段", "第二段"])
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

    func testFinalStepOnlyTranscriptKeepsEarlierVisibleTextAndServerAnchor() {
        var turn = SettledRunTurn(found: true, toolCards: [], reasoning: nil, finalText: "choose B", failed: false, failureText: nil, assistantRowID: 42)
        let observed = ["A cannot work offline", "choose"]
        turn.retainObservedPrefix(observed, fallbackDate: Date())
        XCTAssertEqual(turn.displayTexts, ["A cannot work offline", "choose B"])
        XCTAssertEqual(turn.textOrigins.map(\.rowID), [nil, 42])
        turn.retainObservedPrefix(observed, fallbackDate: Date())
        XCTAssertEqual(turn.displayTexts.count, 2)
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
        guard items.count == 4, case .processFold = items[0],
              case .part(let first) = items[1], case .processFold = items[2],
              case .part(let final) = items[3]
        else { return XCTFail("历史应同 fold 口径：\(items)") }
        XCTAssertEqual([first.text, final.text], ["我先查", "查完了"])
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

/// 旧时间线/段装配钉测迁移（2026-12-05 有序部件
/// 重构）：顺序守恒、段身份、快照对账、恢复往返
/// 语义逐条保留，载体换有序部件。
final class OrderedTurnPartsLegacySemanticsTests: XCTestCase {
    private func toolCard(_ id: String, failed: Bool = false) -> ToolCard {
        ToolCard(
            id: id, toolName: "shell", category: .terminal,
            title: "执行命令", summary: "ls",
            result: failed ? "err" : nil, resultFailed: failed
        )
    }

    func testAlternatingSequenceKeepsArrivalOrder() {
        var turn = OrderedTurnParts()
        turn.appendThinking("先想一下", now: 0)
        turn.appendThinking("再想一下", now: 0.1)
        turn.appendTool(card: toolCard("t1"), interactive: false, now: 1)
        turn.updateTool(
            card: ToolCard(
                id: "t1", toolName: "shell", category: .terminal,
                title: "执行命令", summary: "ls", result: "ok",
                resultFailed: false
            ),
            interactive: false, now: 2.2
        )
        turn.openTextSegment(index: 0, now: 2.3)
        turn.appendTextDelta("旁白", now: 2.4)
        turn.appendThinking("又想了想", now: 5)
        turn.openTextSegment(index: 1, now: 6)
        XCTAssertEqual(
            turn.parts.map(\.kind),
            [.thinking, .tool, .narration, .thinking, .narration])
    }

    func testThinkingDeltasMergeAndTextInterruptResumes() {
        var turn = OrderedTurnParts()
        let first = turn.appendThinking("第一句", now: 0)
        let second = turn.appendThinking("，第二句", now: 0.05)
        XCTAssertEqual(first, second)
        XCTAssertEqual(turn.parts[0].text, "第一句，第二句")
        let textID = turn.openTextSegment(index: 0, now: 1)
        turn.appendThinking("插队想想", now: 2)
        XCTAssertTrue(
            turn.parts.first { $0.id == textID }?.isOpen ?? false,
            "思考插队不许收掉正在写的正文部件")
        let resumed = turn.openTextSegment(index: 0, now: 3)
        XCTAssertEqual(resumed, textID)
    }

    func testToolCompletesInPlaceAndReplayDoesNotDuplicate() {
        var turn = OrderedTurnParts()
        turn.appendThinking("想", now: 0)
        let row = turn.appendTool(
            card: toolCard("t1"), interactive: false, now: 1)
        let replay = turn.appendTool(
            card: toolCard("t1"), interactive: false, now: 5)
        XCTAssertEqual(row, replay)
        XCTAssertEqual(turn.parts.count, 2)
        XCTAssertEqual(turn.parts.last?.startedAt, 1)
        turn.updateTool(
            card: toolCard("t1", failed: true),
            interactive: false, now: 3.5)
        XCTAssertEqual(turn.parts.count, 2)
        XCTAssertEqual(turn.parts.last?.toolFailed, true)
        XCTAssertEqual(
            turn.parts.last?.elapsedSeconds(now: 99) ?? 0,
            2.5, accuracy: 0.001)
        turn.updateTool(
            card: toolCard("nope"), interactive: false, now: 4)
        XCTAssertEqual(turn.parts.count, 2, "未知工具完成忽略")
    }

    func testSegmentSwitchClosesPreviousAndEmptySealIsNil() {
        var turn = OrderedTurnParts()
        XCTAssertNil(turn.sealCurrentText(now: 0))
        turn.appendTextDelta("甲", now: 0)
        XCTAssertEqual(turn.sealCurrentText(now: 1), "甲")
        XCTAssertNil(turn.sealCurrentText(now: 1))
        turn.appendTextDelta("乙", now: 2)
        XCTAssertEqual(turn.currentText, "乙")
        XCTAssertEqual(turn.fullTextSegments, ["甲", "乙"])
        XCTAssertEqual(turn.mergedFullText, "甲\n\n乙")
    }

    func testIncidentReplaySegmentsDoNotCarryOver() {
        let segmentA = "好，我换个更可靠的方式——用 Replicate 的公开 "
            + "DeOldify 模型，不需要 API key 的那种，或者直接调一个免费的彩色化服务。"
        let segmentB = "好，我直接用 colorize.cc 或 DeepAI 的免费接口，不需要注册。先试 DeepAI。"
        var turn = OrderedTurnParts()
        for chunk in ["好，我换个", "更可靠的方式——用 Replicate 的公开 ",
                      "DeOldify 模型，不需要 API key 的那种，",
                      "或者直接调一个免费的彩色化服务。"] {
            turn.appendTextDelta(chunk, now: 0)
        }
        XCTAssertEqual(turn.sealCurrentText(now: 1), segmentA)
        for chunk in ["好，我直接用 colorize.cc 或 ",
                      "DeepAI 的免费接口，不需要注册。先试 DeepAI。"] {
            turn.appendTextDelta(chunk, now: 2)
        }
        XCTAssertEqual(turn.currentText, segmentB)
        XCTAssertEqual(turn.sealedTextSegments, [segmentA])
        XCTAssertEqual(turn.mergedFullText, segmentA + "\n\n" + segmentB)
    }

    func testSnapshotWhitespaceAndTerminalOutputLastMessage() {
        var turn = OrderedTurnParts()
        let original = "    first  \n    "
        XCTAssertTrue(turn.applyCumulativeSnapshot(original, now: 0))
        XCTAssertEqual(turn.currentText, original)
        _ = turn.sealCurrentText(now: 1)
        // 2026-12-06：新段首换行剥除（Hermes 工具后前置
        // "\n\n"，客户端已分泡）
        turn.appendTextDelta("\nnext", now: 2)
        XCTAssertEqual(turn.currentText, "next")

        var other = OrderedTurnParts()
        other.appendTextDelta("我查一下", now: 0)
        _ = other.sealCurrentText(now: 1)
        other.appendTextDelta("查到", now: 2)
        other.applyTerminalOutput("查到了", now: 3)
        XCTAssertEqual(other.fullTextSegments, ["我查一下", "查到了"])
    }

    func testRestoreRoundTripAndReset() {
        var turn = OrderedTurnParts()
        turn.restoreTextSegments(
            sealed: ["第一段"], current: "第二段半截", now: 0)
        turn.appendTextDelta("续", now: 1)
        XCTAssertEqual(turn.fullTextSegments, ["第一段", "第二段半截续"])
        turn.reset()
        XCTAssertTrue(turn.isEmpty)
        let id = turn.appendThinking("新一轮", now: 10)
        XCTAssertEqual(id, "thinking-1")
    }

}
