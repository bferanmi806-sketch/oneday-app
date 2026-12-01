import XCTest
@testable import OneDayCore

final class SessionTitleSanitizerTests: XCTestCase {
    func testDetectsHermesTitlerAndPhrasePrompts() {
        XCTAssertTrue(
            SessionTitleSanitizer.looksLikeInternalPrompt(
                "你是一个活动记录的标题员。下面给你一件已经完成的事。"
            )
        )
        XCTAssertTrue(
            SessionTitleSanitizer.looksLikeInternalPrompt(
                "你是一个任务短语员。用户刚刚给助手下了一条指令。"
            )
        )
        XCTAssertTrue(
            SessionTitleSanitizer.looksLikeInternalPrompt(
                "You are a title writer for activity logs."
            )
        )
        XCTAssertTrue(
            SessionTitleSanitizer.looksLikeInternalPrompt(
                "你是 OneDay，用户的长期个人协作伙伴。"
            )
        )
        XCTAssertTrue(
            SessionTitleSanitizer.looksLikeInternalPrompt("feed_const")
        )
        XCTAssertTrue(
            SessionTitleSanitizer.looksLikeInternalPrompt(
                "OneDay 动态报社宪法 (feed_const…"
            )
        )
        XCTAssertTrue(
            SessionTitleSanitizer.looksLikeInternalPrompt(
                "你是 OneDay 的点子生成器。OneDay…"
            )
        )
        XCTAssertTrue(
            SessionTitleSanitizer.looksLikeInternalPrompt(
                "你是 OneDay 的会话摘要器。下面给出最近…"
            )
        )
    }

    func testKeepsNormalUserTitles() {
        XCTAssertFalse(
            SessionTitleSanitizer.looksLikeInternalPrompt("帮我看看还有什么没收尾的事")
        )
        XCTAssertFalse(
            SessionTitleSanitizer.looksLikeInternalPrompt("查看运行中的定时任务")
        )
        XCTAssertFalse(
            SessionTitleSanitizer.looksLikeInternalPrompt("这是一个普通标题")
        )
        XCTAssertFalse(
            SessionTitleSanitizer.looksLikeInternalPrompt("你是大宝吗")
        )
    }

    func testPipelineSkipsPromptShapedServerTitle() {
        let title = SessionTitlePipeline.resolve(
            manualLocalTitle: nil,
            serverTitle: "你是一个任务短语员。用户刚刚给助手下了一条…",
            localSnapshotTitle: nil,
            derivedTitle: nil,
            humanFallback: "未命名会话"
        )
        XCTAssertEqual(title, "未命名会话")
    }

    func testInternalSystemTaskHidesPromptRows() {
        let item = LedgerItem(
            id: "s1",
            kind: .run,
            source: .app,
            title: "你是一个活动记录的标题员。下面给你一件已经…",
            titleSource: "derived",
            titleHuman: nil,
            summary: nil,
            status: .completed,
            startedAt: 0,
            endedAt: nil,
            lastEvidenceAt: nil,
            origin: "hermes_native",
            link: nil,
            counts: [:],
            failReason: nil,
            evidenceLagging: false,
            lastSeq: 0,
            sessionId: "s1",
            runId: nil,
            correctedBy: nil,
            history: []
        )
        XCTAssertTrue(item.isInternalSystemTask)
    }

    func testHelperSessionDetectedFromTitleOrFirstUser() {
        XCTAssertTrue(
            SessionTitleSanitizer.isInternalHelperSession(
                serverTitle: "你是一个任务短语员。用户刚刚给助手下了一条指令。",
                firstUserMessage: nil
            )
        )
        XCTAssertTrue(
            SessionTitleSanitizer.isInternalHelperSession(
                serverTitle: nil,
                firstUserMessage: "你是一个活动记录的标题员。下面给你一件已经完成的事。"
            )
        )
        XCTAssertFalse(
            SessionTitleSanitizer.isInternalHelperSession(
                serverTitle: "查看运行中的定时任务",
                firstUserMessage: "还有哪些 cron 在跑"
            )
        )
    }

    func testPromptShapedServerTitleIsNotUsable() {
        XCTAssertNil(
            SessionTitleSanitizer.usableTitle(
                "你是一个活动记录的标题员。下面给你一件已经完成的事。"
            )
        )
        XCTAssertEqual(
            SessionTitleSanitizer.usableTitle("查看运行中的定时任务"),
            "查看运行中的定时任务"
        )
    }

    /// 路径形标题（审计 L6，2026-12-02）：服务端以
    /// cwd 为题的会话不许以路径进标题位——usable-
    /// Title 拒收、管线回落下一层；含斜杠的人话标
    /// 题（带空格）不误伤
    func testPathShapedTitleIsNotUsable() {
        XCTAssertNil(
            SessionTitleSanitizer.usableTitle(
                "/Users/yangminjie/build/oneday-deploy291"
            )
        )
        XCTAssertNil(
            SessionTitleSanitizer.usableTitle(
                "Users/yangminjie/build/oneday"
            )
        )
        XCTAssertNil(
            SessionTitleSanitizer.usableTitle("~/build/oneday")
        )
        XCTAssertEqual(
            SessionTitleSanitizer.usableTitle("iOS/Android 双端方案"),
            "iOS/Android 双端方案"
        )
        XCTAssertEqual(
            SessionTitleSanitizer.usableTitle("a/b 测试复盘"),
            "a/b 测试复盘"
        )
    }

    func testPipelineSkipsPathShapedServerTitle() {
        let title = SessionTitlePipeline.resolve(
            manualLocalTitle: nil,
            serverTitle: "/Users/yangminjie/build/oneday-deploy291",
            localSnapshotTitle: nil,
            derivedTitle: nil,
            humanFallback: "未命名会话"
        )
        XCTAssertEqual(title, "未命名会话")
    }
}
