import OneDayCore
import OneDayDesign
import SwiftUI
import UIKit
import XCTest

@testable import OneDayApp

/// 思考原地展开钉测（2026-12-05 先生给图定版）：
/// 直播步派生序、失败文字呈现、展开区行高合成、
/// 摘要账本身份。呈现形态由装配截图另验。
final class ProcessInlineTests: XCTestCase {

    func testLiveStepsKeepArrivalOrderAndSkipText() {
        var timeline = LiveTurnTimeline()
        timeline.appendReasoning("先想想从哪查", now: 0)
        timeline.appendTool(
            id: "t1", name: "terminal",
            title: "执行命令", summary: "docker ps", now: 1
        )
        timeline.completeTool(id: "t1", failed: true, now: 2)
        timeline.openTextSegment(index: 0, now: 3)
        timeline.appendReasoning("再想想下一步", now: 4)

        let steps = ProcessInlineStep.liveSteps(from: timeline.parts)
        XCTAssertEqual(steps.map(\.kind), [.thought, .progress, .thought])
        XCTAssertEqual(steps[0].text, "先想想从哪查")
        XCTAssertEqual(steps[1].text, "执行命令")
        // 失败只以文字呈现，不标红
        XCTAssertEqual(steps[1].detail, "docker ps · 未成功")
        XCTAssertEqual(steps[2].text, "再想想下一步")
    }

    func testLiveStepsDropBlankReasoning() {
        var timeline = LiveTurnTimeline()
        timeline.appendReasoning("   \n  ", now: 0)
        XCTAssertTrue(
            ProcessInlineStep.liveSteps(from: timeline.parts).isEmpty
        )
    }

    @MainActor
    func testInlineContentHeightGrowsWithContent() {
        let composer = ChatNativeRowHeightComposer(
            screenWidth: 402,
            horizontalPadding: 20,
            sizeCategory: .large,
            boldText: false,
            displayScale: 3,
            ledger: ChatRowStateLedger(),
            hubStore: AppState().sharedHubStore(),
            agentDisplayName: "天天",
            emptyStateAvatarSize: 40
        )
        let short = [
            ProcessInlineStep(
                id: "a", kind: .thought, text: "想一下",
                detail: nil, at: nil
            )
        ]
        let long = [
            ProcessInlineStep(
                id: "a", kind: .thought,
                text: String(repeating: "这是一段较长的思考文字。", count: 12)
                    + "\n\n第二段继续展开说明理由与取舍。",
                detail: nil, at: nil
            ),
            ProcessInlineStep(
                id: "b", kind: .progress, text: "执行命令",
                detail: "docker ps · 未成功", at: nil
            ),
        ]
        let shortHeight = composer.processInlineContentHeight(
            steps: short, summarySections: nil
        )
        let longHeight = composer.processInlineContentHeight(
            steps: long, summarySections: nil
        )
        XCTAssertGreaterThan(shortHeight, 0)
        XCTAssertGreaterThan(longHeight, shortHeight)

        // 摘要就绪：节数组替思考原文，工具步仍计高
        let summaryHeight = composer.processInlineContentHeight(
            steps: long,
            summarySections: [
                ThinkingSummarySection(
                    title: "先查状态", body: "确认容器都活着。"
                )
            ]
        )
        XCTAssertGreaterThan(summaryHeight, 0)
        XCTAssertLessThan(summaryHeight, longHeight)

        // 空步给一行高（「思考中…」占位）
        let emptyHeight = composer.processInlineContentHeight(
            steps: [], summarySections: nil
        )
        XCTAssertGreaterThan(emptyHeight, 0)
        XCTAssertLessThan(emptyHeight, shortHeight + 40)
    }

    @MainActor
    func testSummaryLedgerIdentity() {
        let ledger = ChatRowStateLedger()
        ledger.setThinkingSummary(
            ThinkingSummaryState(
                sessionID: "s1", replyMessageID: 42,
                phase: .ready,
                sections: [
                    ThinkingSummarySection(title: "一节", body: "正文")
                ]
            ),
            for: "thinking-x"
        )
        let state = ledger.thinkingSummary(for: "thinking-x")
        XCTAssertEqual(state?.sessionID, "s1")
        XCTAssertEqual(state?.replyMessageID, 42)
        XCTAssertEqual(state?.phase, .ready)
        XCTAssertEqual(state?.sections.count, 1)
        XCTAssertNil(ledger.thinkingSummary(for: "thinking-y"))
    }
}
