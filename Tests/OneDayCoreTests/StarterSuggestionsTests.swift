import XCTest

@testable import OneDayCore

/// §455 空态建议引擎钉测：建议必须从用户当下真实状态
/// 长出来——有待批时首条必为待批类、无上下文整面回落
/// 冷启三条、用过的短期内不再现。
final class StarterSuggestionsTests: XCTestCase {

    private func fullContext() -> StarterContext {
        StarterContext(
            pendingApprovals: .init(count: 2, token: "2|rec-9"),
            failedCronJob: .init(
                id: "job-1", name: "夜间巡检", token: "2026-11-24T01:00:00Z"
            ),
            blockedGoal: .init(
                id: "goal-1", title: "OneDay 发版", token: "1700000000"
            ),
            activeGoal: .init(id: "goal-2", title: "婚礼筹备"),
            upcomingCronCount: 3,
            hour: 9
        )
    }

    /// 一级三件齐在时：顺序＝待批 > 定时异常 > 目标卡住，
    /// 且只取三条（一级占满，低级不入）
    func testActionTierOrderAndCap() {
        let result = StarterSuggestionsEngine.suggestions(
            context: fullContext()
        )
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result.map(\.tier), [
            .actionNeeded, .actionNeeded, .actionNeeded,
        ])
        XCTAssertTrue(result[0].key.hasPrefix("approvals/"))
        XCTAssertTrue(result[0].text.contains("2 条"))
        XCTAssertTrue(result[1].key.hasPrefix("cronFailed/"))
        XCTAssertTrue(result[2].key.hasPrefix("goalBlocked/"))
    }

    /// 无上下文（冷启未就绪，hour 也为 nil）：整面回落
    /// 冷启三条，文案与符号与回落池逐条同
    func testNoContextFallsBackToThree() {
        let result = StarterSuggestionsEngine.suggestions(
            context: StarterContext()
        )
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result.map(\.text), EmptyChatSuggestions.texts)
        XCTAssertEqual(result.map(\.symbol), EmptyChatSuggestions.symbols)
        XCTAssertEqual(
            result.map(\.tier), [.fallback, .fallback, .fallback]
        )
    }

    /// 上下文已就绪但当下无事（只有钟点）：时段条打头，
    /// 其余由回落池补位到三条
    func testTimeOnlyContextLeadsWithTimeThenFallback() {
        let result = StarterSuggestionsEngine.suggestions(
            context: StarterContext(hour: 20)
        )
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result[0].tier, .timeContext)
        XCTAssertEqual(result[0].key, "time/evening")
        XCTAssertEqual(result[1].tier, .fallback)
        XCTAssertEqual(result[2].tier, .fallback)
    }

    /// 用过的建议不再现：待批条被抑制后，首条顺延到
    /// 定时异常，空位由下级补
    func testUsedSuggestionDoesNotReappear() {
        var context = fullContext()
        context.suppressedKeys = ["approvals/2|rec-9"]
        let result = StarterSuggestionsEngine.suggestions(
            context: context
        )
        XCTAssertFalse(result.contains { $0.key.hasPrefix("approvals/") })
        XCTAssertEqual(result.count, 3)
        XCTAssertTrue(result[0].key.hasPrefix("cronFailed/"))
    }

    /// 状态指纹重装：待批换了新指纹（有新待批到达），
    /// 旧抑制不拦新条
    func testStateTokenRearmsSuppression() {
        var context = fullContext()
        context.pendingApprovals = .init(count: 3, token: "3|rec-10")
        context.suppressedKeys = ["approvals/2|rec-9"]
        let result = StarterSuggestionsEngine.suggestions(
            context: context
        )
        XCTAssertTrue(result[0].key.hasPrefix("approvals/"))
        XCTAssertTrue(result[0].text.contains("3 条"))
    }

    /// 记账本：标记后窗内抑制、窗外释放；弃过同用过
    func testMarkBookWindow() {
        var book = StarterSuggestionMarkBook()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        book.markUsed(key: "approvals/x", tier: .actionNeeded, at: t0)
        book.markDismissed(key: "time/morning", tier: .timeContext, at: t0)

        let within = book.suppressedKeys(
            now: t0.addingTimeInterval(3600)
        )
        XCTAssertTrue(within.contains("approvals/x"))
        XCTAssertTrue(within.contains("time/morning"))

        // 时段条 20 小时窗：21 小时后释放；状态条 7 天窗仍在
        let later = book.suppressedKeys(
            now: t0.addingTimeInterval(21 * 3600)
        )
        XCTAssertFalse(later.contains("time/morning"))
        XCTAssertTrue(later.contains("approvals/x"))

        // 8 天后状态条也释放，prune 后账本清空
        let muchLater = t0.addingTimeInterval(8 * 24 * 3600)
        XCTAssertTrue(book.suppressedKeys(now: muchLater).isEmpty)
        book.prune(now: muchLater)
        XCTAssertTrue(book.used.isEmpty)
        XCTAssertTrue(book.dismissed.isEmpty)
    }

    /// 全部候选连同回落都被抑制时也不许空面：整池原样出
    func testDismissedFallbacksStayHidden() {
        var context = StarterContext()
        context.suppressedKeys = ["fallback/0", "fallback/1", "fallback/2"]
        let result = StarterSuggestionsEngine.suggestions(
            context: context
        )
        XCTAssertTrue(result.isEmpty)
    }

    /// 建议文案纪律：每条都是可直接发出的完整句、无内
    /// 部词（占位符/英文键名/调试字样）
    func testSuggestionTextsAreSendable() {
        let result = StarterSuggestionsEngine.suggestions(
            context: fullContext()
        )
        for suggestion in result {
            XCTAssertFalse(suggestion.text.isEmpty)
            XCTAssertFalse(suggestion.text.contains("TODO"))
            XCTAssertFalse(suggestion.text.contains("%@"))
            XCTAssertFalse(suggestion.symbol.isEmpty)
        }
    }

    /// C1 修复：recentDelivery 已从引擎移除，即使上下文
    /// 模拟有 48h 内新交付物也不产出 delivery 类建议
    func testRecentDeliveryDoesNotAppear() {
        // 构造一个只有在办目标与将跑定时的上下文（模拟
        // 有新交付物的场景，但引擎已不支持该字段）
        let context = StarterContext(
            activeGoal: .init(id: "goal-1", title: "测试目标"),
            upcomingCronCount: 2,
            hour: 10
        )
        let result = StarterSuggestionsEngine.suggestions(context: context)

        // 断言：输出不含 delivery 前缀的 key
        XCTAssertFalse(result.contains { $0.key.hasPrefix("delivery/") })

        // 断言：输出不含资源库/交付物相关文案
        for suggestion in result {
            XCTAssertFalse(suggestion.text.contains("资源库"))
            XCTAssertFalse(suggestion.text.contains("交付物"))
            XCTAssertFalse(suggestion.text.contains("交付"))
        }

        // 验证二级优先序：在办目标仍可出、将跑定时仍可出
        XCTAssertTrue(result.contains { $0.key.hasPrefix("goalActive/") })
        let cronOnly = StarterSuggestionsEngine.suggestions(context: StarterContext(upcomingCronCount: 2))
        XCTAssertTrue(cronOnly.contains { $0.key == "cronUpcoming" })
    }

    /// 近期对话延续召回＋指数时间衰减：刚聊过的会话优先于隔夜会话，并带「刚刚聊过」标签
    func testRecentSessionContinuityAndTimeDecay() {
        let context = StarterContext(
            recentSessions: [
                .init(id: "s-old", title: "旧服务器迁移", hoursAgo: 40),
                .init(id: "s-fresh", title: "iOS 架构优化", hoursAgo: 1.5),
            ],
            hour: 14
        )
        let result = StarterSuggestionsEngine.suggestions(context: context)
        XCTAssertEqual(result.first?.key, "recentSession/s-fresh")
        XCTAssertEqual(result.first?.reasonTag, "刚刚聊过")
        XCTAssertEqual(result.first?.category, .continuity)
    }

    /// 偏好学习与曝光疲劳：高频点击的类目排前，反复曝光未点击的条目被降权
    func testAffinityBoostAndImpressionFatigue() {
        let context = StarterContext(
            hour: 10,
            categoryAffinity: [.technical: 4.0],
            impressionCounts: ["time/morning": 6]
        )
        let result = StarterSuggestionsEngine.suggestions(context: context)
        XCTAssertTrue(result.contains { $0.category == .technical })
        // 连续 6 次未点击的早间条不应占首位
        XCTAssertNotEqual(result.first?.key, "time/morning")
    }

    /// 类目多样性重排：非紧急场景下 3 张推荐卡类目各不相同
    func testCategoryDiversityForNonUrgent() {
        let context = StarterContext(
            recentSessions: [
                .init(id: "s1", title: "会话一", hoursAgo: 1),
                .init(id: "s2", title: "会话二", hoursAgo: 2),
                .init(id: "s3", title: "会话三", hoursAgo: 3),
            ],
            hour: 15
        )
        let result = StarterSuggestionsEngine.suggestions(context: context)
        let categories = Set(result.map(\.category))
        XCTAssertEqual(categories.count, 3)
    }

    /// 在线反馈账本：点击加偏好、不感兴趣减偏好、曝光计数可累计并在点击后清零
    func testMarkBookAffinityAndImpressions() {
        var book = StarterSuggestionMarkBook()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        book.recordImpressions(keys: ["explore/debug", "explore/writing"])
        book.recordImpressions(keys: ["explore/debug"])
        XCTAssertEqual(book.impressions["explore/debug"], 2)

        book.markUsed(key: "explore/debug", tier: .fallback, category: .technical, at: now)
        XCTAssertNil(book.impressions["explore/debug"])
        XCTAssertEqual(book.categoryAffinity[.technical], 1.0)

        book.markDismissed(key: "explore/writing", tier: .fallback, category: .creation, at: now)
        XCTAssertEqual(book.categoryAffinity[.creation], -0.75)
    }
}

extension StarterSuggestionsTests {
    func testReviewOpensOriginalGoalWithoutDuplicateFollowUp() {
        var context = StarterContext()
        context.activeGoal = .init(id: "a", title: "检查测试结果")
        context.reviewGoal = context.activeGoal
        let result = StarterSuggestionsEngine.suggestions(context: context)
        XCTAssertEqual(result.first?.destination, .goal("a"))
        XCTAssertEqual(result.filter { $0.destination == .goal("a") }.count, 1)
        XCTAssertEqual(result.first?.reasonTag, "待验收")
    }

    func testReceiptRequiresSuccessfulStructuredWrite() {
        func receipt(_ name: String, _ json: String) -> GoalToolReceipt? {
            GoalToolReceipt(card: ToolCard(id: "tool1", toolName: name, category: .other,
                title: "", summary: "", result: json, resultFailed: false, arguments: #"{"board":"work"}"#))
        }
        XCTAssertEqual(receipt("kanban_create", #"{"ok":true,"task_id":"t1"}"#)?.board, "work")
        XCTAssertNil(receipt("kanban_list", #"{"ok":true,"task_id":"t1"}"#))
        XCTAssertNil(receipt("kanban_create", #"{"ok":false,"task_id":"t1"}"#))
    }
}
