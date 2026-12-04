import Foundation
import OneDayCore

/// §455 空态建议装配（App 侧）：
/// 把 AppState 已同步的真数据（待审批、定时任务、近期对话会话、时段/星期、
/// 在线偏好权重与曝光疲劳计数）装成 Core 引擎的 `StarterContext`，
/// 并管理点击、不感兴趣、曝光记账与「换一批」探索种子。
@MainActor
enum StarterSuggestionsAssembly {

    // MARK: - 现算现排

    static func currentSuggestions(
        appState: AppState,
        explorationSeed: Int = 0
    ) -> [StarterSuggestion] {
        StarterSuggestionsEngine.suggestions(
            context: currentContext(
                appState: appState,
                explorationSeed: explorationSeed
            )
        )
    }

    static func currentContext(
        appState: AppState,
        now: Date = Date(),
        explorationSeed: Int = 0
    ) -> StarterContext {
        let suppressed = StarterSuggestionMarks.suppressedKeys(now: now)
        let affinity = StarterSuggestionMarks.categoryAffinity()
        let impressions = StarterSuggestionMarks.impressionCounts()

        let cronStore = appState.sharedCronStore()
        let goalsStore = appState.sharedGoalsStore()
        let sessions = appState.sessionLedger.visibleSessions
        let liveApprovals = appState.hubLiveToolApprovals

        let anyReady = cronStore.hasLoaded
            || goalsStore.loadState == .ready
            || !sessions.isEmpty
            || !liveApprovals.isEmpty
            || explorationSeed > 0
        guard anyReady else {
            return StarterContext(
                suppressedKeys: suppressed,
                categoryAffinity: affinity,
                impressionCounts: impressions,
                explorationSeed: explorationSeed
            )
        }

        // 0) 真实目标/看板信号（卡住目标 > 进行中目标）
        let activeGoals = goalsStore.goals.filter { $0.status == .active }.sorted { $0.updatedAt > $1.updatedAt }
        let review = goalsStore.awaitingReview.first
        let blockedGoalItem = activeGoals.first { goal in
            goal.id != review?.id && goal.activity?.state == .blocked
        }
        let blockedGoal = blockedGoalItem.map { goal in
            StarterContext.BlockedGoal(
                id: goal.id,
                title: goal.title,
                token: goal.entriesFingerprint ?? String(Int(goal.updatedAt))
            )
        }
        let activeGoalItem = activeGoals
            .filter { $0.id != blockedGoalItem?.id && $0.id != review?.id }
            .first
        let activeGoal = activeGoalItem.map { goal in
            StarterContext.ActiveGoal(id: goal.id, title: goal.title)
        }

        // 1) 待审批（实时在途工具审批）
        let pendingApprovals: StarterContext.PendingApprovals?
        if !liveApprovals.isEmpty {
            let latestID = liveApprovals.first?.requestID ?? ""
            pendingApprovals = StarterContext.PendingApprovals(
                count: liveApprovals.count,
                token: "\(liveApprovals.count)|\(latestID)"
            )
        } else {
            pendingApprovals = nil
        }

        // 2) 定时任务：最近异常＋未来 24 小时将跑个数
        let userJobs = cronStore.hubGroups.flatMap { $0.items.map(\.job) }
        let failed = userJobs
            .filter { $0.enabled && !($0.lastError ?? "").isEmpty }
            .max {
                (AdminFormat.iso($0.lastRunAt) ?? .distantPast)
                    < (AdminFormat.iso($1.lastRunAt) ?? .distantPast)
            }
        let failedContext = failed.map {
            StarterContext.FailedCronJob(
                id: $0.id,
                name: $0.name ?? $0.scheduleText,
                token: $0.lastRunAt ?? ""
            )
        }
        let upcomingCount = userJobs.filter { job in
            guard job.enabled,
                  let next = AdminFormat.iso(job.nextRunAt)
            else { return false }
            return next >= now
                && next <= now.addingTimeInterval(24 * 3600)
        }.count

        // 3) 近期活跃会话上下文（最近 72h 内有真实标题的非归档会话，按最近活跃排序）
        let nowEpoch = now.timeIntervalSince1970
        let recentSessions: [StarterContext.RecentSession] = sessions
            .filter { !($0.isArchived ?? false) }
            .compactMap { session -> StarterContext.RecentSession? in
                let rawTitle = (session.serverTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !rawTitle.isEmpty,
                      rawTitle != SideChatStore.mainTitle,
                      let ts = session.endedAt ?? session.startedAt else {
                    return nil
                }
                let hoursAgo = max(0, (nowEpoch - ts) / 3600.0)
                guard hoursAgo <= 72 else { return nil }
                return StarterContext.RecentSession(
                    id: session.id,
                    title: rawTitle,
                    hoursAgo: hoursAgo,
                    messageCount: session.messageCount ?? 2
                )
            }
            .sorted { $0.hoursAgo < $1.hoursAgo }

        let calendar = Calendar.current
        var context = StarterContext(
            pendingApprovals: pendingApprovals,
            failedCronJob: failedContext,
            blockedGoal: blockedGoal,
            activeGoal: activeGoal,
            upcomingCronCount: upcomingCount,
            recentSessions: Array(recentSessions.prefix(4)),
            hour: calendar.component(.hour, from: now),
            weekday: calendar.component(.weekday, from: now),
            suppressedKeys: suppressed,
            categoryAffinity: affinity,
            impressionCounts: impressions,
            explorationSeed: explorationSeed
        )
        let goalsByID = Dictionary(uniqueKeysWithValues: activeGoals.map { ($0.id, $0) })
        let linked = appState.sharedIdeasStore().pendingIdeas
            .filter { idea in
                guard let id = idea.goalId, goalsByID[id] != nil else { return false }
                return (idea.expiresAt ?? .greatestFiniteMagnitude) > now.timeIntervalSince1970
            }
            .max { $0.createdAt < $1.createdAt }
        if let linked, let id = linked.goalId, let goal = goalsByID[id] {
            context.linkedIdea = .init(id: linked.id, title: linked.title, goalTitle: goal.title)
        }
        context.reviewGoal = review.map { .init(id: $0.id, title: $0.title) }
        return context
    }

    // MARK: - 加载触发（纯原生 Hermes：并发加载官方定时任务与可见会话目录）

    static func loadContextIfNeeded(appState: AppState) async {
        async let schedules: Void = appState.sharedCronStore().loadIfNeeded()
        async let goals: Void = appState.sharedGoalsStore().loadIfNeeded(appState: appState)
        async let ideas: Void = appState.sharedIdeasStore().loadIfNeeded(appState: appState)
        _ = await (schedules, goals, ideas)
    }

    // MARK: - 闭环反馈记账（点击正反馈 / 不感兴趣负反馈 / 曝光疲劳）

    static func markUsed(_ suggestion: StarterSuggestion) {
        StarterSuggestionMarks.markUsed(suggestion)
    }

    static func markDismissed(_ suggestion: StarterSuggestion) {
        StarterSuggestionMarks.markDismissed(suggestion)
    }

    static func recordImpressions(_ suggestions: [StarterSuggestion]) {
        StarterSuggestionMarks.recordImpressions(
            keys: suggestions.map(\.key)
        )
    }

    /// 切换服务器时清空上一台服务器的推荐反馈账本（防跨服偏好串味）
    static func resetForServerSwitch() {
        StarterSuggestionMarks.resetForServerSwitch()
    }
}

/// 已用/已弃＋偏好权重＋曝光计数的本地落盘（UserDefaults 一份 JSON）
@MainActor
enum StarterSuggestionMarks {
    private static let defaultsKey = "starterSuggestionMarks.v1"
    private static var cached: StarterSuggestionMarkBook?
    /// 本次进程内已记过曝光的批次指纹，防 SwiftUI 重绘重复累计曝光
    private static var lastRecordedBatchKey: String?

    private static var book: StarterSuggestionMarkBook {
        if let cached { return cached }
        let loaded: StarterSuggestionMarkBook
        if let data = ScopedUserDefaults.shared.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode(
               StarterSuggestionMarkBook.self, from: data
           ) {
            loaded = decoded
        } else {
            loaded = StarterSuggestionMarkBook()
        }
        cached = loaded
        return loaded
    }

    static func suppressedKeys(now: Date) -> Set<String> {
        book.suppressedKeys(now: now)
    }

    static func categoryAffinity() -> [StarterSuggestionCategory: Double] {
        book.categoryAffinity
    }

    static func impressionCounts() -> [String: Int] {
        book.impressions
    }

    static func markUsed(
        _ suggestion: StarterSuggestion, now: Date = Date()
    ) {
        var updated = book
        updated.markUsed(
            key: suggestion.key,
            tier: suggestion.tier,
            category: suggestion.category,
            at: now
        )
        updated.prune(now: now)
        save(updated)
    }

    static func markDismissed(
        _ suggestion: StarterSuggestion, now: Date = Date()
    ) {
        var updated = book
        updated.markDismissed(
            key: suggestion.key,
            tier: suggestion.tier,
            category: suggestion.category,
            at: now
        )
        updated.prune(now: now)
        save(updated)
    }

    static func recordImpressions(keys: [String]) {
        let batchKey = keys.joined(separator: "|")
        guard !batchKey.isEmpty, batchKey != lastRecordedBatchKey else { return }
        lastRecordedBatchKey = batchKey
        var updated = book
        updated.recordImpressions(keys: keys)
        save(updated)
    }

    static func resetForServerSwitch() {
        cached = nil
        lastRecordedBatchKey = nil
    }

    private static func save(_ updated: StarterSuggestionMarkBook) {
        cached = updated
        if let data = try? JSONEncoder().encode(updated) {
            ScopedUserDefaults.shared.set(data, forKey: defaultsKey)
        }
    }
}
