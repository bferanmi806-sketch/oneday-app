import Foundation
import CryptoKit
import FoundationModels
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

    struct TaskReceipt: Codable {
        var id: String
        var session: String
        var run: String?
        var anchor: Int?
        var request: String
        var result: String
        var status: String
        var started: Double
        var ended: Double
        var stepIDs: [String]
        var latestActionID: String?
        var lastProgressSequence: Int?
        var savedSteps: [ActivityStepRecord]?
        var aiOutcome: String?
        var aiTitle: String?
        var aiSummary: String?

        var deliveredFiles: [String]?
        var interaction: String?
        var hasDeliverable: Bool?
        var isTask: Bool { !stepIDs.isEmpty || savedSteps?.isEmpty == false || hasDeliverable == true || interaction != nil }

        /// 列表从回执投影；动作行的状态只读对应工具结果。
        func eventRows() -> [LedgerItem] {
            func event(_ key: String, _ origin: String, _ title: String, _ summary: String,
                       _ state: LedgerStatus, _ time: Double, _ end: Double?) -> LedgerItem {
                LedgerItem(id: id + "/" + key, kind: .run, source: .app, title: title,
                    titleSource: "event", titleHuman: title, summary: summary, status: state,
                    startedAt: time, endedAt: end, lastEvidenceAt: end ?? time, origin: origin,
                    link: item.link, counts: [:], failReason: nil, evidenceLagging: false,
                    lastSeq: 0, sessionId: session, runId: run, correctedBy: nil, history: [])
            }
            var rows: [LedgerItem] = []
            if let files = deliveredFiles, !files.isEmpty {
                rows.append(event("files", "activity_files", "交付了 \(files.count) 个文件",
                                  files.joined(separator: "、"), .completed, ended, ended))
            }
            for step in savedSteps ?? [] {
                let short = ToolCardClassifier.shortName(forToolName: step.toolName)
                let search = ["web_search", "search", "memory_search"].contains(short)
                let delegated = ["delegate_task", "delegate", "subagent"].contains(short)
                guard search || delegated else { continue }
                let state: LedgerStatus = step.status == .failed ? .failed :
                    (step.status == .succeeded ? .completed : status == "running" ? .running : .other("已记录"))
                rows.append(event("step/" + step.id, search ? "activity_search" : "activity_subtask",
                                  step.title, step.contentLine, state, step.startedAt ?? started, step.endedAt))
            }
            return rows
        }

        var currentStep: ActivityStepRecord? {
            guard status == "running", let steps = savedSteps else { return nil }
            return steps.last(where: { $0.status == .running }) ??
                steps.first(where: { $0.id == latestActionID }) ?? steps.last
        }

        var item: LedgerItem { presentedItem(waitingForApproval: false) }

        func presentedItem(waitingForApproval: Bool) -> LedgerItem {
            // 回复列出能力或选项时，取实际小标题组成概览，避免整段问答进入活动页。
            let labels = result.split(separator: "\n").compactMap { line -> String? in
                let row = line.trimmingCharacters(in: .whitespaces)
                guard row.hasPrefix("- **") || row.hasPrefix("* **"),
                      let end = row.dropFirst(4).range(of: "**") else { return nil }
                let label = String(row.dropFirst(4)[..<end.lowerBound])
                return (2...18).contains(label.count) ? label : nil
            }
            let tools = savedSteps?.count ?? stepIDs.count
            let capabilityQuestion = request.contains("能做什么") || request.contains("能干什么")
                || request.contains("会干什么") || request.contains("会做什么")
            let firstStep = savedSteps?.first?.title
            let title = aiTitle ?? (capabilityQuestion ? "了解助手能力" : ServerSession.contentSummaryTitle(request) ?? firstStep ?? interaction ?? "任务记录")
            let outcome = aiOutcome ?? (labels.count > 1 ? "列出了 \(labels.count) 类内容"
                : tools > 0 ? "记录了 \(tools) 次工具调用" : interaction ?? LedgerText.statusWord(LedgerStatus(rawValue: status)))
            let paragraph = aiOutcome != nil ? aiSummary :
                (labels.count > 1 ? labels.prefix(8).joined(separator: "、") + "。" : nil)
            return LedgerItem(id: id, kind: .run, source: .app, title: title,
                titleSource: aiTitle == nil ? "activity" : "local_llm",
                titleHuman: title, summary: waitingForApproval && status == "running" ? L10n.string("需要批准") :
                    (currentStep.map { $0.status == .running || $0.contentLine.isEmpty ? $0.title : $0.contentLine } ?? outcome),
                status: status == "running" && waitingForApproval ? .blockedApproval : LedgerStatus(rawValue: status),
                startedAt: started, endedAt: status == "running" ? nil : ended,
                lastEvidenceAt: ended, origin: "task_receipt",
                link: LedgerLink(kind: "session", targetId: session), counts: ["toolCalls": stepIDs.count],
                failReason: nil, evidenceLagging: false, lastSeq: 0, sessionId: session,
                runId: run, correctedBy: nil, history: [], detailSummary: paragraph)
        }
    }

    private(set) var receipts: [String: TaskReceipt] = [:]
    private(set) var liveSteps: [String: [ActivityStepRecord]] = [:]
    private let archiveEnabled: Bool
    private let accountID: String?

    private let runLedger: RunLedgerStore?

    init(accountID: String? = nil, runLedger: RunLedgerStore? = nil, archiveEnabled: Bool = true) {
        self.archiveEnabled = archiveEnabled
        self.accountID = accountID
        self.runLedger = runLedger
    }

    /// Entries awaiting execution evidence are visible while pending, but never enter activity history.
    var pendingTurns: [RunLedgerEntry] {
        (runLedger?.entries ?? []).filter { receipts[Self.localTurnItem(from: $0).id] == nil }
            .sorted { $0.submittedAt > $1.submittedAt }
    }

    private var waitingRunIDs: Set<String> {
        Set((runLedger?.entries ?? []).compactMap { $0.pendingApprovals.isEmpty ? nil : $0.runID })
    }

    func receiptItem(id: String) -> LedgerItem? {
        guard let receipt = receipts[id] else { return nil }
        return receipt.presentedItem(waitingForApproval: receipt.run.map(waitingRunIDs.contains) ?? false)
    }

    private var projectedTasks: [LedgerItem] {
        let waiting = waitingRunIDs
        guard !waiting.isEmpty else { return items }
        return items.map { item in
            guard let run = item.runId, waiting.contains(run), let receipt = receipts[item.id] else { return item }
            return receipt.presentedItem(waitingForApproval: true)
        }
    }

    private var receiptKey = ""
    private var receiptFile: URL?
    private var sessionVersions: [String: String] = [:]
    private var summarizing = Set<String>()

    func openArchive(_ config: ServerConfig) {
        let legacyKey = "taskReceipts.v1." + config.baseString + "|" + (config.username ?? "")
        // Named-account archives already included the login name. Anonymous archives used only the host.
        let key = config.username?.isEmpty != false ? accountID.map { "taskReceipts.v2." + $0 } ?? legacyKey : legacyKey
        guard key != receiptKey else { return }
        receiptKey = key
        sessionVersions = [:]
        liveSteps = [:]
        let hash = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        receiptFile = archiveEnabled ? URL.applicationSupportDirectory.appending(path: "OneDay-activities-\(hash).json") : nil
        receipts = receiptFile.flatMap { try? Data(contentsOf: $0) }.flatMap {
            try? JSONDecoder().decode([String: TaskReceipt].self, from: $0)
        } ?? [:]
        if Self.reconcileArchive(&receipts) { saveArchive() }
        items = LedgerMerge.sorted(receipts.values.filter(\.isTask).map(\.item))
        if !items.isEmpty { loadState = .ready }
    }

    /// Match history to the live run only with identity evidence from the same session.
    static func reconcileArchive(_ records: inout [String: TaskReceipt]) -> Bool {
        let live = Dictionary(grouping: records.values.filter { $0.run != nil }, by: \.session)
        var changed = false
        for row in Array(records.values) where row.run == nil && row.anchor != nil {
            let candidates = (live[row.session] ?? []).filter { candidate in
                if let anchor = candidate.anchor { return anchor == row.anchor }
                return candidate.request == row.request && !row.stepIDs.isEmpty
                    && Set(candidate.stepIDs) == Set(row.stepIDs)
                    && abs(candidate.started - row.started) < 5
            }
            guard candidates.count == 1, var match = candidates.first else { continue }
            match.anchor = row.anchor
            if match.result.isEmpty { match.result = row.result }
            match.deliveredFiles = Array(Set((match.deliveredFiles ?? []) + (row.deliveredFiles ?? []))).sorted()
            match.hasDeliverable = match.hasDeliverable == true || row.hasDeliverable == true
            records[match.id] = match
            records.removeValue(forKey: row.id)
            changed = true
        }
        return changed
    }

    private func saveArchive() {
        guard let receiptFile else { return }
        do {
            try FileManager.default.createDirectory(at: receiptFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(receipts).write(to: receiptFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            ChatDiagTrace.record("任务归档写入失败：\(error.localizedDescription)")
        }
    }

    func recordProgress(_ envelope: RunEventEnvelope, entry: RunLedgerEntry, config: ServerConfig) {
        let callID: String
        let name: String
        let preview: String
        let result: String?
        let failed: Bool
        var childSession: String?
        var uncertain = false
        if let child = envelope.child, case .other(let type) = envelope.event {
            callID = "child:" + child.id
            name = "delegate_task"
            preview = child.goal
            result = type == "subagent.complete" ? child.summary ?? "" : nil
            failed = ["error", "failed", "cancelled", "interrupted", "timeout", "timed_out"].contains(child.state ?? "")
            uncertain = type == "subagent.complete" && !failed && !["completed", "success", "succeeded"].contains(child.state ?? "")
            childSession = child.sessionID
        } else {
            switch envelope.event {
            case let .toolStarted(identifier, tool, text):
                (callID, name, preview, result, failed) = (identifier, tool, text, nil, false)
            case let .toolCompleted(identifier, tool, text, error):
                let output = ToolResultUnwrap.unwrap(text)
                (callID, name, preview, result, failed) = (identifier, tool, "", output.text, error || output.failed)
            case .approvalRequest: noteAction("请求审批", entry: entry, config: config); return
            case .clarifyRequest: noteAction("提供了选项", entry: entry, config: config); return
            case .clientToolRequest: noteAction("请求本机操作", entry: entry, config: config); return
            default: return
            }
        }
        openArchive(config)
        let id = Self.localTurnItem(from: entry).id
        if let seq = envelope.seq, let last = receipts[id]?.lastProgressSequence, seq <= last { return }
        let key = callID.isEmpty ? envelope.seq.map { "live-\($0)" } : callID
        guard let key else { return }
        let old = receipts[id]?.savedSteps?.first { $0.id == key }
        let title = old?.title ?? (childSession != nil && !preview.isEmpty ? String(preview.prefix(60)) : ToolCardClassifier.capsuleStatusPhrase(forToolName: name, preview: preview))
        let card = ToolCard(id: key, toolName: name, category: ToolCardClassifier.category(forToolName: name),
            title: title, summary: ToolCardClassifier.sanitizedSummary(preview), result: result, resultFailed: failed)
        noteStep(card, entry: entry, config: config, sequence: envelope.seq, timestamp: envelope.timestamp, childSession: childSession, uncertain: uncertain)
    }

    func noteStep(_ card: ToolCard, entry: RunLedgerEntry, config: ServerConfig,
                  sequence: Int? = nil, timestamp: Double? = nil, childSession: String? = nil, uncertain: Bool = false) {
        openArchive(config)
        let item = Self.localTurnItem(from: entry)
        var records = liveSteps[item.id] ?? receipts[item.id]?.savedSteps ?? []
        if let prior = receipts[item.id], prior.status != "running" { return }
        let index = records.firstIndex { $0.id == card.id }
        if let index, records[index].endedAt != nil, card.result == nil { return }
        let now = timestamp ?? Date().timeIntervalSince1970
        let started = index.flatMap { records[$0].startedAt } ?? (card.result == nil ? now : nil)
        let record = ActivityStepFactory.record(from: card, sessionID: childSession ?? entry.sessionID, parentSessionID: childSession == nil ? nil : entry.sessionID,
            startedAt: started, endedAt: card.result == nil ? nil : (index.flatMap { records[$0].endedAt } ?? now)).withUnconfirmedResult(uncertain)
        if let index, records[index] == record { return }
        if let index { records[index] = record } else { records.append(record) }
        liveSteps[item.id] = records
        noteAction(nil, entry: entry, config: config, latestStep: card.id, sequence: sequence, evidenceAt: now)
    }

    /// 第一项执行证据到达时立条，重放和终态共同使用同一 run 身份。
    func noteAction(_ action: String?, entry: RunLedgerEntry, config: ServerConfig, latestStep: String? = nil, sequence: Int? = nil, evidenceAt: Double? = nil) {
        openArchive(config)
        let item = Self.localTurnItem(from: entry)
        var receipt = receipts[item.id] ?? TaskReceipt(id: item.id, session: entry.sessionID,
            run: entry.runID, request: String((entry.userText ?? "").prefix(400)),
            result: "", status: "running", started: item.startedAt, ended: item.startedAt, stepIDs: [])
        guard receipt.status == "running" else { return }
        if let action {
            if receipt.interaction == action { return }
            receipt.interaction = action
        }
        receipt.latestActionID = latestStep ?? receipt.latestActionID
        receipt.lastProgressSequence = sequence ?? receipt.lastProgressSequence
        receipt.ended = max(receipt.ended, evidenceAt ?? Date().timeIntervalSince1970)
        if let steps = liveSteps[item.id] {
            receipt.savedSteps = steps
            receipt.stepIDs = steps.map(\.id)
        }
        loadState = .ready
        collectorHeartbeatAt = Date().timeIntervalSince1970
        ledgerUpdatedAt = receipt.ended
        receipts[item.id] = receipt
        items = LedgerMerge.sorted(items.filter { $0.id != item.id } + [receipt.item])
        saveArchive()
    }

    func archiveTermination(_ entry: RunLedgerEntry, status: LedgerStatus, config: ServerConfig) {
        openArchive(config)
        let id = Self.localTurnItem(from: entry).id
        guard var receipt = receipts[id], receipt.status == "running" else { return }
        receipt.status = status.rawValue
        receipt.ended = Date().timeIntervalSince1970
        receipts[id] = receipt
        liveSteps.removeValue(forKey: id)
        items = LedgerMerge.sorted(items.filter { $0.id != id } + [receipt.item])
        saveArchive()
    }

    func archive(_ entry: RunLedgerEntry, settled: SettledRunTurn, status: LedgerStatus, config: ServerConfig) {
        openArchive(config)
        let id = Self.localTurnItem(from: entry).id
        var receipt = TaskReceipt(id: id, session: entry.sessionID, run: entry.runID,
            anchor: settled.userRowID, request: String((entry.userText ?? "").prefix(400)),
            result: String((settled.failureText ?? settled.finalTexts.last ?? settled.finalText ?? "").prefix(1200)),
            status: status.rawValue, started: entry.submittedAt.timeIntervalSince1970,
            ended: Date().timeIntervalSince1970, stepIDs: settled.toolCards.map(\.id),
            savedSteps: settled.toolCards.enumerated().map { index, card in
                let live = (liveSteps[id] ?? receipts[id]?.savedSteps)?.first { $0.id == card.id }
                return ActivityStepFactory.record(from: card, sessionID: entry.sessionID,
                    startedAt: live?.startedAt ?? (settled.toolCardDates.indices.contains(index) ? settled.toolCardDates[index]?.timeIntervalSince1970 : nil),
                    endedAt: live?.endedAt)
            })
        let previous = receipts[id]
        receipt.latestActionID = previous?.latestActionID
        receipt.lastProgressSequence = previous?.lastProgressSequence
        receipt.interaction = settled.options != nil ? "提供了选项" :
            (settled.vaultRequest != nil ? "请求凭据确认" : previous?.interaction)
        if let saved = previous?.savedSteps {
            let transcript = receipt.savedSteps ?? []
            let byID = Dictionary(transcript.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            var seen = Set<String>()
            var merged = saved.compactMap { step -> ActivityStepRecord? in
                guard seen.insert(step.id).inserted else { return nil }
                guard let enriched = byID[step.id] else { return step }
                return enriched.status == .running && step.status != .running ? step : enriched
            }
            merged.append(contentsOf: transcript.filter { seen.insert($0.id).inserted })
            receipt.savedSteps = merged
            receipt.stepIDs = merged.map(\.id)
        }
        receipt.anchor = receipt.anchor ?? previous?.anchor
        if settled.attachments.isEmpty {
            receipt.deliveredFiles = previous?.deliveredFiles
            receipt.hasDeliverable = previous?.hasDeliverable
        } else {
            receipt.deliveredFiles = settled.attachments.map(\.name)
            receipt.hasDeliverable = true
        }
        if let previous, previous.status == receipt.status, previous.item.status.isTerminal {
            receipt.ended = previous.ended
            if receipt.result.isEmpty { receipt.result = previous.result }
            if receipt.result == previous.result && receipt.savedSteps == previous.savedSteps {
                receipt.aiTitle = previous.aiTitle
                receipt.aiSummary = previous.aiSummary
                receipt.aiOutcome = previous.aiOutcome
            }
        }
        if !receipt.isTask, let steps = liveSteps[id], !steps.isEmpty {
            receipt.savedSteps = steps
            receipt.stepIDs = steps.map(\.id)
        }
        guard receipt.isTask else {
            items.removeAll { $0.id == id }
            return
        }
        if let anchor = receipt.anchor {
            let historicalID = "turn:\(entry.sessionID):row:\(anchor)"
            receipts.removeValue(forKey: historicalID)
            items.removeAll { $0.id == historicalID }
        }
        liveSteps.removeValue(forKey: id)
        receipts[id] = receipt
        items = LedgerMerge.sorted(items.filter { $0.id != id } + [receipt.item])
        saveArchive()
        summarize(receipt)
    }

    func summarize(_ receipt: TaskReceipt) {
        guard receipt.aiOutcome == nil, !receipt.result.isEmpty,
              SystemLanguageModel.default.availability == .available,
              summarizing.insert(receipt.id).inserted else { return }
        let key = receiptKey
        Task {
            defer { summarizing.remove(receipt.id) }
            let model = LanguageModelSession(instructions: "根据提供的一项任务原文，title 使用用户语言写简短任务名称。outcome 用用户语言写一句已观测到的结果。summary 用用户语言写一到两句完成说明，说明做了什么、有何证据或异常。三个字段不要重复，不用 Markdown，不补编动作。")
            guard let response = try? await model.respond(
                to: "用户请求：\(receipt.request)\n实际回执：\(receipt.result)\n最终状态：\(receipt.status)\n已记录步骤：\(receipt.savedSteps?.suffix(15).map { "\($0.status.rawValue) · \($0.contentLine)" }.joined(separator: "\n") ?? "")",
                generating: ActivityReceiptCopy.self
            ), key == receiptKey, var latest = receipts[receipt.id],
               latest.request == receipt.request, latest.stepIDs == receipt.stepIDs,
               latest.status == receipt.status, latest.result == receipt.result else { return }
            latest.aiTitle = String(response.content.title.prefix(32))
            latest.aiOutcome = String(response.content.outcome.prefix(60))
            latest.aiSummary = String(response.content.summary.prefix(200))
            receipts[latest.id] = latest
            saveArchive()
            if let index = items.firstIndex(where: { $0.id == latest.id }) { items[index] = latest.item }
        }
    }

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
        LedgerBoard.headerCounts(items: projectedTasks, summary: summary)
    }

    /// 全流（服务端单流：监测变化由服务端台账直供
    /// kind=monitor 条目、与工作条目同账同序，A-05
    /// 起客户端不再拼第二源）：分组呈现走全流；页
    /// 首计数同走本账（计数是「工作」的口径，监测
    /// 条目恒 completed、不冒充工作件数）
    var allItems: [LedgerItem] {
        LedgerMerge.sorted(projectedTasks + receipts.values.filter(\.isTask).flatMap { $0.eventRows() })
    }

    func eventStep(for item: LedgerItem) -> ActivityStepRecord? {
        guard item.origin == "activity_search" || item.origin == "activity_subtask" else { return nil }
        for receipt in receipts.values where item.id.hasPrefix(receipt.id + "/step/") {
            return receipt.savedSteps?.first { receipt.id + "/step/" + $0.id == item.id }
        }
        return nil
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
        guard let config = appState.config else {
            loadState = .notConnected
            return
        }
        let owner = appState.accountGeneration
        openArchive(config)
        items = LedgerMerge.sorted(receipts.values.filter(\.isTask).map(\.item))
        if !items.isEmpty { loadState = .ready }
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
            guard owner == appState.accountGeneration, !Task.isCancelled else { return }
            let now = Date().timeIntervalSince1970
            var archiveChanged = false
            for session in page.sessions where !Self.isCronSession(session) {
                guard !session.isInternalHelperSession(firstUserMessage: appState.sessionTitles.firstUserMessages[session.id]) else { continue }
                let version = "\(session.messageCount ?? -1)|\(session.endedAt ?? 0)|\(session.lastActivityDescription ?? "")"
                if sessionVersions[session.id] == version, session.messageCount != nil,
                   !appState.runLedger.entries.contains(where: { $0.sessionID == session.id }) { continue }
                guard owner == appState.accountGeneration, !Task.isCancelled else { return }
                guard let messages = try? await appState.performAdmin({ client, config in
                    try await client.sessionMessages(config: config, id: session.id)
                }), owner == appState.accountGeneration, appState.config == config, !Task.isCancelled else { continue }
                let anchors = messages.indices.filter { messages[$0].role == "user" }
                for (index, start) in anchors.enumerated() {
                    let question = messages[start]
                    guard let anchor = Int(exactly: question.id), anchor > 0,
                          let startTime = question.date?.timeIntervalSince1970,
                          !receipts.values.contains(where: { $0.session == session.id && $0.anchor == anchor && $0.run != nil })
                    else { continue }
                    let end = index + 1 < anchors.count ? anchors[index + 1] : messages.endIndex
                    let turn = Array(messages[start..<end])
                    let id = "turn:\(session.id):row:\(anchor)"
                    if appState.runLedger.entries.contains(where: {
                        $0.sessionID == session.id && $0.userText == question.content
                            && abs($0.submittedAt.timeIntervalSince1970 - startTime) < 600
                    }) { continue }
                    guard let receipt = Self.historicalReceipt(turn, sessionID: session.id, previous: receipts[id]) else { continue }
                    receipts[id] = receipt
                    archiveChanged = true
                }
                sessionVersions[session.id] = version
            }
            guard owner == appState.accountGeneration, appState.config == config, !Task.isCancelled else { return }
            if Self.reconcileArchive(&receipts) || archiveChanged { saveArchive() }
            items = LedgerMerge.sorted(receipts.values.filter(\.isTask).map(\.item))
            for receipt in receipts.values.filter({ $0.isTask && $0.aiOutcome == nil }).sorted(by: { $0.started > $1.started }).prefix(2) {
                summarize(receipt)
            }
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
    /// Reconstruct a turn only when the transcript contains evidence of work by the assistant.
    static func historicalReceipt(_ turn: [SessionMessage], sessionID: String, previous: TaskReceipt? = nil) -> TaskReceipt? {
        guard let question = turn.first, question.role == "user", let anchor = Int(exactly: question.id),
              anchor > 0, let started = question.date?.timeIntervalSince1970 else { return nil }
        let assistant = turn.filter { $0.role == "assistant" && $0.displayKind != "hidden" }
        let delivered = assistant.flatMap(\.attachments)
        let interaction = assistant.contains { $0.options != nil } ? "提供了选项" :
            (assistant.contains { $0.vaultRequest != nil } ? "请求凭据确认" : nil)
        let steps = ActivityStepFactory.records(from: turn, sessionID: sessionID)
        guard !steps.isEmpty || !delivered.isEmpty || interaction != nil else { return nil }
        let result = String((assistant.last { !$0.content.isEmpty }?.content ?? "").prefix(1200))
        let status: LedgerStatus = assistant.last?.displayKind == "failed_turn" ? .failed : .other("已记录")
        let keepCopy = previous?.result == result && previous?.savedSteps == steps && previous?.status == status.rawValue
        return TaskReceipt(id: "turn:\(sessionID):row:\(anchor)", session: sessionID, run: nil,
            anchor: anchor, request: String(question.content.prefix(400)), result: result, status: status.rawValue,
            started: started, ended: turn.compactMap(\.date).last?.timeIntervalSince1970 ?? started,
            stepIDs: steps.map(\.id), savedSteps: steps, aiOutcome: keepCopy ? previous?.aiOutcome : nil,
            aiTitle: keepCopy ? previous?.aiTitle : nil, aiSummary: keepCopy ? previous?.aiSummary : nil,
            deliveredFiles: delivered.map(\.name), interaction: interaction, hasDeliverable: !delivered.isEmpty)
    }

    static func isCronSession(_ session: ServerSession) -> Bool {
        switch session.source?.lowercased() {
        case "cron", "cron_job", "scheduler":
            return true
        default:
            return false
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
        guard !id.hasPrefix("session:"), !id.hasPrefix("turn:") else { return }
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

@Generable
private struct ActivityReceiptCopy {
    var title: String
    var outcome: String
    var summary: String
}
