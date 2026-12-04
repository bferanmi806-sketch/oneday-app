import XCTest
import SwiftData
@testable import OneDayApp
@testable import OneDayCore

/// 目标创建引用的落盘往返（§238，2026-11-14）：带
/// .goal 引用的用户消息落盘后，goalQuoteCategory 一
/// 字段足以重组引用（呈现与回放拼装走 ChatEntry.
/// sourceQuote 统一读口）；不带引用的消息读口为 nil，
/// 不许凭空组出引用
@MainActor
final class GoalQuoteEntryTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext!
    /// §184：容器租约——见 SwiftDataTestMount（容器进进程级
    /// 持有、永不释放）。本类不挂载视图，但其容器若在进程内
    /// 先死，残留观察者在别测 save 时仍可被唤醒；永不释放
    /// 即杜绝（第二轮余 1 崩的兜底收编）。
    private var swiftDataMount = SwiftDataTestMount()

    override func setUp() async throws {
        try await super.setUp()
        let schema = Schema([ChatThread.self, ChatEntry.self])
        let config = ModelConfiguration(
            isStoredInMemoryOnly: true
        )
        container = try ModelContainer(
            for: schema, configurations: [config]
        )
        swiftDataMount.retain(container)
        context = ModelContext(container)
    }

    override func tearDown() async throws {
        context = nil
        await swiftDataMount.release()
        container = nil
        try await super.tearDown()
    }

    func testGoalQuoteRoundTripsThroughEntry() throws {
        let thread = ChatThread()
        context.insert(thread)
        let entry = ChatEntry(
            role: "user", content: "亲笔",
            thread: thread,
            sourceQuote: .goal(GoalQuote(category: .health))
        )
        context.insert(entry)
        try context.save()
        XCTAssertEqual(entry.goalQuoteCategory, "health")
        XCTAssertEqual(
            entry.sourceQuote,
            .goal(GoalQuote(category: .health))
        )
        // 与其他族互斥：目标引用在场时 idea/file 字段恒空
        XCTAssertNil(entry.ideaQuoteID)
        XCTAssertNil(entry.fileQuoteName)
        XCTAssertNil(entry.feedPostID)
    }

    func testPlainEntryHasNoSourceQuote() throws {
        let entry = ChatEntry(role: "user", content: "亲笔")
        context.insert(entry)
        try context.save()
        XCTAssertNil(entry.goalQuoteCategory)
        XCTAssertNil(entry.sourceQuote)
    }

    func testUnknownCategoryRawValueReadsAsNoQuote() throws {
        let entry = ChatEntry(role: "user", content: "亲笔")
        entry.goalQuoteCategory = "not-a-category"
        context.insert(entry)
        try context.save()
        XCTAssertNil(entry.goalQuote)
        XCTAssertNil(entry.sourceQuote)
    }
}

extension GoalQuoteEntryTests {
    func testReflectionSurvivesMarkdownRoundTripWithLegacyEntries() {
        let legacy = NativeWorkspaceBridgeClient.parseGoalEntriesMarkdown("# 进展\n\n- 旧记录", goalID: "g")
        let reflection = BridgeGoalEntry(id: "stable-id", goalId: "g", body: "**我的思路**\n\n- 一步\n下一行",
                                         source: .agent, createdAt: 1234)
        let entries = [reflection] + legacy
        let document = NativeWorkspaceBridgeClient.renderGoalEntriesMarkdown(entries)
        XCTAssertEqual(NativeWorkspaceBridgeClient.parseGoalEntriesMarkdown(document, goalID: "g"), entries)
        XCTAssertEqual(legacy.first?.createdAt, 0)
    }
}

extension GoalQuoteEntryTests {
    func testGenerationScheduleSelectionRejectsAmbiguityAndUnrelatedJobs() throws {
        func job(_ id: String, _ name: String) throws -> CronJob {
            let data = try JSONSerialization.data(withJSONObject: ["id": id, "name": name])
            return try JSONDecoder().decode(CronJob.self, from: data)
        }
        let own = try job("ours", "OneDay 每日动态")
        let old = try job("old", "每日早报")
        let unrelated = try job("other", "Client feedback")
        XCTAssertNil(ProactiveFeatureKind.feed.scheduledJob(in: [unrelated]))
        XCTAssertNil(ProactiveFeatureKind.feed.scheduledJob(in: [old, try job("dup", "每日早报")]))
        XCTAssertEqual(ProactiveFeatureKind.feed.scheduledJob(in: [old, own])?.id, own.id)
    }

    func testLegacyFeedTopicsExcludeNotificationPolicy() {
        let topics = "## 1. 我最关注的主题\n- 科技"
        XCTAssertEqual(NativeWorkspaceBridgeClient.legacyFeedTopics(topics + "\n## 2. 噪音预算\n- 每天一次"), topics)
    }
}

extension GoalQuoteEntryTests {
    func testRefreshFeedbackCoalescesPullsAndIgnoresOldReplies() throws {
        let feedback = ContentRefreshFeedback()
        let first = try XCTUnwrap(feedback.begin())
        XCTAssertNil(feedback.begin())
        feedback.update(.reading, token: first)
        XCTAssertNil(feedback.begin())
        feedback.update(.failed("离线"), token: first)
        let retry = try XCTUnwrap(feedback.begin())
        feedback.update(.finished(3), token: first)
        XCTAssertEqual(feedback.phase, .requesting)
        feedback.clear()
        feedback.update(.finished(1), token: retry)
        XCTAssertNil(feedback.phase)
    }

    func testTimedOutRefreshDoesNotRestoreSpinnerFromLateReply() throws {
        let feedback = ContentRefreshFeedback()
        let timedOut = try XCTUnwrap(feedback.begin())
        feedback.update(.reading, token: timedOut)

        feedback.failIfHung(token: timedOut)
        feedback.update(.finished(4), token: timedOut)

        guard case .failed = feedback.phase else {
            return XCTFail("A late response must not replace the timeout state")
        }
        XCTAssertNotEqual(feedback.token, timedOut)
        _ = try XCTUnwrap(feedback.begin())
        XCTAssertEqual(feedback.phase, .requesting)
    }
}

extension GoalQuoteEntryTests {
    func testSeparateClientsKeepIndependentPlacementsAndPreventCycles() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var client = ScriptedToolsetsClient()
        client.temporaryWorkspace = root
        let app = AppState(client: client, demoMode: .connected)
        let first = GoalOrganizer(), second = GoalOrganizer()
        let board = "board-test"
        await first.load(app: app, board: board)
        await second.load(app: app, board: board)
        let folder = GoalPlacement(id: "folder-test", position: 0, folderName: "项目")
        let goal = GoalPlacement(id: "goal-test", parent: folder.id, position: 1)
        let savedFolder = await first.save(folder, app: app, board: board)
        let savedGoal = await second.save(goal, app: app, board: board)
        XCTAssertTrue(savedFolder)
        XCTAssertTrue(savedGoal)
        await first.load(app: app, board: board)
        XCTAssertEqual(first.records, [goal.id: goal, folder.id: folder])
        XCTAssertFalse(first.canMove(folder.id, into: goal.id))
        await first.load(app: app, board: "other")
        XCTAssertTrue(first.records.isEmpty)
    }

    func testIdeaSourceAndCreatedGoalKeepDistinctLinksAcrossReads() throws {
        let idea = BridgeIdea(id: "idea1", title: "测试", detail: "", goalId: "origin", createdAt: 10000,
                              status: .adopted, resultGoalID: "new", resultBoard: "work")
        let document = NativeWorkspaceBridgeClient.renderIdeasMarkdown([idea])
        let read = try XCTUnwrap(NativeWorkspaceBridgeClient.parseIdeasMarkdown(document).first)
        XCTAssertEqual(read.goalId, "origin")
        XCTAssertEqual(read.resultGoalID, "new")
        XCTAssertEqual(read.resultBoard, "work")
    }
}
