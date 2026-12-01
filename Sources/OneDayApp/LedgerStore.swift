import Foundation
import OneDayCore

/// 工作台账数据中枢：§259 起由 AppState 持有单例
/// （sharedLedgerStore），枢纽「活动」段与进展胶囊
/// 消费同一份（段内 .task 驱动，进页全量拉、可见
/// 时 10 秒增量轮询；轮询有在飞守卫，多面共用安
/// 全）。口径：
/// ①台账未上线如实露「还没上线」态——判据是 /ledger
/// 读面 404（旧伴生无此面），伴生探测只作旁证把话
/// 说准，绝不拿空列表或假数据冒充已上线；②失败保
/// 旧快照＋标陈旧（规格 §2.5：新鲜度独立露面，不许
/// 同字重同位置冒充现值）；③页首计数与列表同 payload
/// （桥 counts 优先，缺失才现算），不另拉计数接口。
@MainActor
@Observable
final class LedgerStore {
    /// 加载态与错误映射走 Core 共用定义（§139，与
    /// KanbanStore 同一口）：还没上线＝.unavailable(说明)
    /// （文案由 notLiveMessage / notLiveMessage(for:) 按
    /// 情形提供），失败＝StoreLoadState 映射
    private(set) var loadState: StoreLoadState = .loading
    private(set) var items: [LedgerItem] = []
    private(set) var summary: LedgerSummary?
    private(set) var snapshotSeq: Int?
    private(set) var ledgerUpdatedAt: Double?
    private(set) var collectorHeartbeatAt: Double?
    /// 服务端−本地时钟偏移（每次成功回执以 serverNow
    /// 校准）：已耗时与新鲜度一律在服务端时间轴上算
    private(set) var clockOffset: Double = 0
    /// 最近一次拉取成功后，我方与桥的联系中断（有旧
    /// 快照顶着）：与「采集器停更」分开露面（§2.5）
    private(set) var connectionLost = false
    /// 伴生探测旁证（仅未上线态用到）
    private(set) var probe: CompanionProbe?

    private(set) var detail: LedgerItem?
    private(set) var detailLoading = false
    private(set) var detailGone = false
    /// 线程详情回执（真步序列）与它对应的条目 id：
    /// 换条目即作废防串用；拉不到时为 nil＋itemID
    /// 照记（＝已试过、走回落），视图据此分流
    private(set) var threadDetail: LedgerThreadDetail?
    private(set) var threadDetailItemID: String?
    private var threadLoadInFlightFor: String?

    /// 桥逐轮条目缓存（287 件一）：只留 turn: 运行
    /// 条目，按账序增量合并。桥不在/拉不到时保旧缓
    /// 存静默降级——列表本体是原生会话面，逐轮面只
    /// 是给会话组补「最近一轮」的代表
    private var turnItemsByID: [String: LedgerItem] = [:]
    private var turnSnapshotSeq: Int?

    private let client = LedgerBridgeClient()
    /// 伴生探测走 front 客户端（桥-1 归位：探针本属
    /// front 面，本店只在台账未上线时借它作旁证）
    private let frontClient = CompanionFrontClient()
    private var loadInFlight = false

    // MARK: - 呈现派生（口径收口在 Core LedgerBoard）

    /// 当前服务端时刻（本地钟＋校准偏移）
    var serverNow: Double {
        Date().timeIntervalSince1970 + clockOffset
    }

    /// 任意本地时刻对应的服务端时刻（逐秒重算的副题
    /// 以 TimelineView 的 context.date 喂入走本口）
    func displayServerNow(at date: Date) -> Double {
        date.timeIntervalSince1970 + clockOffset
    }

    var freshness: LedgerFreshness {
        LedgerFreshness.evaluate(
            heartbeatAge: collectorHeartbeatAt.map {
                serverNow - $0
            }
        )
    }

    var headerCounts: (inProgress: Int, blockedApproval: Int) {
        LedgerBoard.headerCounts(items: items, summary: summary)
    }

    /// 全流（服务端单流：监测变化由服务端台账直供
    /// kind=monitor 条目、与工作条目同账同序，A-05
    /// 起客户端不再拼第二源）：分组呈现走全流；页
    /// 首计数同走本账（计数是「工作」的口径，监测
    /// 条目恒 completed、不冒充工作件数）
    var allItems: [LedgerItem] {
        LedgerMerge.sorted(items)
    }

    var dayGroups: [LedgerDayGroup] {
        LedgerBoard.dayGroups(
            allItems, now: Date(timeIntervalSince1970: serverNow)
        )
    }

    var hasActiveItems: Bool {
        items.contains { $0.status.isActive }
    }

    // MARK: - 加载

    /// 首次加载／重试／下拉刷新共用：100% 官方原生 Hermes `/api/sessions` 驱动（零服务端补丁）
    func load(appState: AppState) async {
        guard !loadInFlight else { return }
        guard appState.config != nil else {
            loadState = .notConnected
            return
        }
        loadInFlight = true
        defer { loadInFlight = false }
        do {
            let page = try await appState.performAdmin { client, config in
                try await client.serverSessions(config: config, limit: 30, includeChildren: false)
            }
            // 标题员/短语员会话自带可用标题，标题补齐
            // 口径轮不到它们——先无条件补首条消息，
            // 下方辅助会话识别才有据（287 件一）
            await appState.sessionTitles.ensureFirstMessages(
                for: page.sessions.filter {
                    $0.id.hasPrefix("run_")
                },
                appState: appState, budget: 20
            )
            // 活动条标题：走全 App 统一管线（服务端标题
            // ＞首条用户消息派生＞人话名），绝不落
            // 「api_server 会话」这类来源字面量
            await appState.sessionTitles.ensureTitles(
                for: page.sessions, appState: appState, budget: 12
            )
            let now = Date().timeIntervalSince1970
            // 进行中不再挂会话行（287 件一）：新任务在
            // 长命会话里没有自己的行、进度只能亮在旧任
            // 务标题下——进行中自此归本轮行（桥 turn 条
            // 目／本地未落定轮行），会话行只记会话本体
            let mapped = page.sessions.enumerated().compactMap { idx, session -> LedgerItem? in
                // 定时任务会话不进活动流水（2026-11-26
                // 定版回归，287 件三）：按服务端 source
                // 本体剔除——cron 会话在预定任务节已有
                // 其位；不许拿 id 前缀当键（本地 CLI 正
                // 常会话也以 local- 开头）
                if Self.isCronSession(session) {
                    return nil
                }
                let firstUser = appState.sessionTitles
                    .firstUserMessages[session.id]
                // 标题员/短语员等辅助会话：消毒后常成
                // 「未命名会话」，整行剔除不进工作流水
                if session.isInternalHelperSession(
                    firstUserMessage: firstUser
                ) {
                    return nil
                }
                return Self.ledgerItem(
                    from: session,
                    seq: idx + 1,
                    fallbackNow: now,
                    displayTitle: appState.sessionLedger.title(
                        for: session, appState: appState
                    ),
                    isActivelyRunning: false
                )
            }
            // 逐轮条目并入（287 件一）：桥 turn 条目是
            // 本轮的正身——同会话组里它开始最晚，自然
            // 成为代表（§477 代表取最近一次运行），进
            // 行中挂它、完结后以定稿标题原地落定；标
            // 题员/短语员会话本体已在上方按辅助会话剔
            // 除，不再另冒 #2/#3。桥还没跟上的本地未
            // 落定轮用本地账补一行，桥跟上后按 runId
            // 让位、不双行
            await refreshTurnItems(appState: appState)
            var combined = mapped
            let pageSessionIDs = Set(page.sessions.map { $0.id })
            let bridgedRunIDs = Set(
                turnItemsByID.values.compactMap { $0.runId }
            )
            for turnItem in turnItemsByID.values {
                let sid = turnItem.sessionId ?? ""
                guard pageSessionIDs.contains(sid)
                        || turnItem.status.isActive
                else { continue }
                combined.append(turnItem)
            }
            for entry in appState.runLedger.entries {
                guard !entry.sessionID.isEmpty else { continue }
                if let runID = entry.runID,
                   bridgedRunIDs.contains(runID) {
                    continue
                }
                combined.append(
                    Self.localTurnItem(from: entry)
                )
            }
            items = LedgerMerge.sorted(combined)
            ledgerUpdatedAt = now
            collectorHeartbeatAt = now
            clockOffset = 0
            connectionLost = false
            loadState = .ready
        } catch {
            if loadState != .ready {
                loadState = .failed(L10n.string("工作记录没读出来，可能是网络或服务暂时没响应"))
            } else {
                connectionLost = true
            }
        }
    }

    /// 服务端会话是否定时任务本体：source 原文判定
    /// （与副题来源标签 sessionSourceLabel 同表口径）
    static func isCronSession(_ session: ServerSession) -> Bool {
        switch session.source?.lowercased() {
        case "cron", "cron_job", "scheduler":
            return true
        default:
            return false
        }
    }

    /// 会话来源透传（287 件三）：旧映射写死 .app 把
    /// 服务端 source 整段丢弃，过滤谓词永不成立；现
    /// 按原文归一，cron 三形同归 .cron
    private static func ledgerSource(
        from session: ServerSession
    ) -> LedgerSource {
        if isCronSession(session) {
            return .cron
        }
        return LedgerSource(rawValue: session.source)
    }

    /// 将官方 Hermes 会话映射为中枢「工作」活动条
    private static func ledgerItem(
        from session: ServerSession,
        seq: Int,
        fallbackNow: Double,
        displayTitle: String,
        isActivelyRunning: Bool
    ) -> LedgerItem {
        let start = session.startedDate?.timeIntervalSince1970 ?? fallbackNow
        let end = session.endedDate?.timeIntervalSince1970
        let status: LedgerStatus
        if isActivelyRunning {
            status = .running
        } else if let end {
            status = .completed
            _ = end
        } else {
            // 无结束时间 ≠ 进行中：按已结束活动条呈现
            status = .completed
        }
        let summaryText = session.humanSubtitle(now: Date(timeIntervalSince1970: fallbackNow))
        var counts: [String: Int] = [:]
        if let tools = session.toolCallCount, tools > 0 {
            counts["toolCalls"] = tools
        }
        return LedgerItem(
            id: "session:\(session.id)",
            kind: .run,
            source: Self.ledgerSource(from: session),
            title: displayTitle,
            titleSource: session.titleSource ?? "session",
            titleHuman: displayTitle,
            summary: summaryText,
            status: status,
            startedAt: start,
            endedAt: isActivelyRunning ? nil : (end ?? start),
            lastEvidenceAt: end ?? start,
            origin: "hermes_native",
            link: LedgerLink(kind: "session", targetId: session.id),
            counts: counts,
            failReason: nil,
            evidenceLagging: false,
            lastSeq: seq,
            sessionId: session.id,
            runId: nil,
            correctedBy: nil,
            history: [],
            detailSummary: session.lastActivityDescription
        )
    }

    /// 桥逐轮条目增量补齐：since 之后有变更才回条
    /// 目；失败（含台账未上线 404）静默保旧缓存——
    /// 补面失败不许翻整页（列表本体是原生会话面）
    private func refreshTurnItems(appState: AppState) async {
        guard let config = appState.config else { return }
        do {
            let response = try await client.list(
                config: config, since: turnSnapshotSeq
            )
            turnSnapshotSeq = response.snapshotSeq
            for item in response.items
            where item.id.hasPrefix("turn:") && item.kind == .run {
                turnItemsByID[item.id] = item
            }
            // 防胀：逐轮缓存只留最近 200 条（按开始时刻）
            if turnItemsByID.count > 200 {
                let kept = turnItemsByID.values
                    .sorted { $0.startedAt > $1.startedAt }
                    .prefix(200)
                turnItemsByID = Dictionary(
                    uniqueKeysWithValues: kept.map { ($0.id, $0) }
                )
            }
        } catch {
            // 静默降级：本地未落定轮行与会话行仍在
        }
    }

    /// 本地未落定轮的本轮行（287 件一）：任务一发出
    /// 就立起来——标题用用户消息摘句、进行中挂本
    /// 行、时刻取本轮时刻；桥 turn 条目到达后按
    /// runId 让位（见 load 并入段）
    private static func localTurnItem(
        from entry: RunLedgerEntry
    ) -> LedgerItem {
        let rawText = entry.userText?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = ServerSession.contentSummaryTitle(rawText)
            ?? (rawText.isEmpty
                ? L10n.string("正在进行的任务")
                : String(rawText.prefix(40)))
        let started = entry.submittedAt.timeIntervalSince1970
        return LedgerItem(
            id: "turn:\(entry.sessionID):run:\(entry.runID ?? entry.idempotencyKey)",
            kind: .run,
            source: .app,
            title: title,
            titleSource: "user_excerpt",
            titleHuman: title,
            summary: nil,
            status: .running,
            startedAt: started,
            endedAt: nil,
            lastEvidenceAt: started,
            origin: "local_run",
            link: LedgerLink(kind: "session", targetId: entry.sessionID),
            counts: [:],
            failReason: nil,
            evidenceLagging: false,
            lastSeq: 0,
            sessionId: entry.sessionID,
            runId: entry.runID,
            correctedBy: nil,
            history: []
        )
    }

    /// 可见轮询（每 15 秒轻量刷新一次官方会话列表）
    func runVisibleLoop(appState: AppState) async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(15))
            if Task.isCancelled { break }
            await load(appState: appState)
        }
    }

    private func poll(appState: AppState) async {
        await load(appState: appState)
    }

    /// summary 面尽力而为：拿不到不影响列表主面（降级
    /// 位只是露面信息，缺了按列表 counts 顶）
    private func summaryOrNil(
        config: ServerConfig
    ) async -> LedgerSummary? {
        try? await client.summary(config: config)
    }

    private func apply(
        _ response: LedgerListResponse,
        summaryOverride: LedgerSummary?
    ) {
        // 防空硬化（2026-11-28 真机报「活动页退出重进
        // 就没有了」）：全量拉回空表而手头已有条目时，
        // 不许整表盖空——保旧列表、只标联系中断（呈现
        // 层自有陈旧弱化），等下一轮全量/增量对账
        if response.items.isEmpty, !items.isEmpty {
            snapshotSeq = response.snapshotSeq
            connectionLost = true
            return
        }
        items = LedgerMerge.sorted(response.items)
        snapshotSeq = response.snapshotSeq
        ledgerUpdatedAt = response.ledgerUpdatedAt
        collectorHeartbeatAt = response.collectorHeartbeatAt
        summary = summaryOverride ?? response.counts
        if let now = response.serverNow {
            clockOffset = now - Date().timeIntervalSince1970
        }
        connectionLost = false
        probe = nil
    }

    /// 错误落态走 Core 共用映射（§139）：钥匙类归
    /// unavailable（文案 notLiveMessage(for:)）、记录
    /// 消失与桥侧失败归 failed（已就绪时保旧快照不翻
    /// 态）；bridgeMissing 是本面专属语义——/ledger
    /// 读面不存在＝台账未上线，探测作旁证把说明说准
    /// （探测本身失败不改变结论），仍只产出共用态
    private func handleLoadError(
        _ error: OneDayBridgeError, config: ServerConfig
    ) async {
        if case .bridgeMissing = error {
            loadState = .unavailable(Self.notLiveMessage(probe: nil))
            let result = await frontClient.probeCompanion(config: config)
            probe = result
            if loadState != .ready {
                loadState = .unavailable(
                    Self.notLiveMessage(probe: result)
                )
            }
            return
        }
        switch error {
        case .recordGone, .failed:
            guard loadState != .ready else { return }
        case .noKey, .unauthorized:
            break
        case .bridgeMissing:
            return // 已在上方处理
        }
        loadState = StoreLoadState.from(
            bridgeError: error,
            unavailableMessage: Self.notLiveMessage(for:),
            recordGoneMessage: L10n.string("台账没读出来，可能是网络或服务暂时没响应")
        )
    }

    /// 钥匙类错误的「还没上线／还没连接」说明（共用
    /// 映射的文案供给口）：说清是登录信息缺失还是被
    /// 拒，不编时间不编版本
    static func notLiveMessage(
        for error: OneDayBridgeError
    ) -> String {
        switch error {
        case .noKey:
            return L10n.string("还没有可用的登录信息：台账用的是你的 Hermes 登录。先到「设置」里确认已经连接并登录，就能用了。")
        case .unauthorized:
            return L10n.string("服务器拒绝了这次登录。请到「设置」里检查登录是否还有效。")
        case .bridgeMissing, .recordGone, .failed:
            return L10n.string("台账功能还没开通。开通后，这里会自动开始记录每件工作的进度。")
        }
    }

    /// 「还没上线」说明：探测到版本就点名版本，探测
    /// 不到就只说事实，不编版本不编时间
    static func notLiveMessage(probe: CompanionProbe?) -> String {
        switch probe {
        case .detected(let info):
            if let version = info.companionVersion,
               !version.isEmpty {
                return L10n.format("现在的服务是 %@ 版，还没有台账功能。等它升级后，这里会自动开始记录每件工作的进度。", version)
            }
            return L10n.string("服务还没有台账功能。等它升级后，这里会自动开始记录每件工作的进度。")
        case .missing:
            return L10n.string("还没有连上带台账功能的服务。台账开通后，这里会自动开始记录每件工作的进度。")
        case .unreadable, .unreachable, nil:
            return L10n.string("台账功能还没开通。开通后，这里会自动开始记录每件工作的进度。")
        }
    }

    // MARK: - 详情

    func loadDetail(appState: AppState, id: String) async {
        guard let config = appState.config else { return }
        detailLoading = true
        detailGone = false
        defer { detailLoading = false }
        // 会话条目不问桥（287 件二）：桥台账里从来没
        // 有 session: id，问它必然 404 并误置
        // detailGone——详情面曾据此对好端端的会话误
        // 报「记录已不在」。会话条目的详情由会话本
        // 体 transcript 拼（视图的会话步拉取），本
        // 函数只服务桥条目
        guard !id.hasPrefix("session:") else { return }
        do {
            detail = try await client.detail(config: config, id: id)
        } catch let error as OneDayBridgeError {
            if error == .recordGone {
                detailGone = true
            }
        } catch {
            // 详情拉不到不翻整页：列表快照的行数据还在
            // 详情面顶着，history 区以缺失如实呈现
        }
    }

    /// 详情页真步拉取：threadId 由 Core
    /// LedgerThreading 按服务端 classify/thread_key
    /// 同规反算。算不出（不组线程的条目）与拉不到
    /// （404/网络）都静默收口——步区自有 history
    /// 派生回落链，本拉取失败不翻任何态、不清已有
    /// 回执（同条目刷新失败保旧步，不许把已渲染的
    /// 真步打回回落态）
    func loadThreadDetail(appState: AppState, item: LedgerItem) async {
        guard let threadID = LedgerThreading.threadID(for: item)
        else {
            if threadDetailItemID != item.id {
                threadDetail = nil
                threadDetailItemID = item.id
            }
            return
        }
        guard let config = appState.config else { return }
        guard threadLoadInFlightFor != item.id else { return }
        threadLoadInFlightFor = item.id
        defer {
            if threadLoadInFlightFor == item.id {
                threadLoadInFlightFor = nil
            }
        }
        do {
            let fetched = try await client.threadDetail(
                config: config, threadId: threadID
            )
            threadDetail = fetched
            threadDetailItemID = item.id
        } catch {
            if threadDetailItemID != item.id {
                threadDetail = nil
                threadDetailItemID = item.id
            }
        }
    }
}
