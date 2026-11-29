import Foundation
import OneDayCore

/// §455 空态建议装配（App 侧）：把 AppState 已同步的
/// 真数据装成 Core 引擎的快照，并管已用/已弃记账的本
/// 地落盘。引擎只认快照（StarterSuggestions.swift），
/// 本层只管取数与记账，不新造服务端接口、不另拉数据。
@MainActor
enum StarterSuggestionsAssembly {

    // MARK: - 现算现排

    static func currentSuggestions(
        appState: AppState
    ) -> [StarterSuggestion] {
        StarterSuggestionsEngine.suggestions(
            context: currentContext(appState: appState)
        )
    }

    static func currentContext(
        appState: AppState, now: Date = Date()
    ) -> StarterContext {
        let suppressed = StarterSuggestionMarks.suppressedKeys(now: now)
        let cronStore = appState.sharedCronStore()
        let libraryStore = appState.sharedLibraryListStore()

        let anyReady = cronStore.hasLoaded
            || libraryStore.deliverables != nil
        guard anyReady else {
            return StarterContext(suppressedKeys: suppressed)
        }

        // 定时：最近异常＝enabled 且 last_error 非空，
        // 取最近一次运行的那条；将跑＝24 小时内有
        // next_run_at 的个数
        let failed = cronStore.jobs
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
        let upcomingCount = cronStore.jobs.filter { job in
            guard job.enabled,
                  let next = AdminFormat.iso(job.nextRunAt)
            else { return false }
            return next >= now
                && next <= now.addingTimeInterval(24 * 3600)
        }.count

        return StarterContext(
            pendingApprovals: nil,
            failedCronJob: failedContext,
            blockedGoal: nil,
            activeGoal: nil,
            upcomingCronCount: upcomingCount,
            hour: Calendar.current.component(.hour, from: now),
            suppressedKeys: suppressed
        )
    }

    // MARK: - 加载触发（纯原生 Hermes：仅加载官方定时任务）

    static func loadContextIfNeeded(appState: AppState) async {
        await appState.sharedCronStore().loadIfNeeded()
    }

    // MARK: - 记账

    static func markUsed(_ suggestion: StarterSuggestion) {
        StarterSuggestionMarks.markUsed(suggestion)
    }
}

/// 已用/已弃记账的本地落盘（UserDefaults 一份 JSON）：
/// 点过一条即记账，抑制窗内不再出；状态类建议的 key
/// 带状态指纹，状态变了自然重装，不靠窗长兜底。
@MainActor
enum StarterSuggestionMarks {
    private static let defaultsKey = "starterSuggestionMarks.v1"
    private static var cached: StarterSuggestionMarkBook?

    private static var book: StarterSuggestionMarkBook {
        if let cached { return cached }
        let loaded: StarterSuggestionMarkBook
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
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

    static func markUsed(
        _ suggestion: StarterSuggestion, now: Date = Date()
    ) {
        var updated = book
        updated.markUsed(
            key: suggestion.key, tier: suggestion.tier, at: now
        )
        updated.prune(now: now)
        cached = updated
        if let data = try? JSONEncoder().encode(updated) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }
}
