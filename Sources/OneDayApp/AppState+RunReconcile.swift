import Foundation
import SwiftData
import OneDayCore

/// App 级对账驱动（同步归 App 不归页面）：回前台/
/// 网络恢复/后台哨兵回铃三处触发（RootView），把
/// 账本里全部未落定 run 在数据层逐条落定＋拉尾
/// ——用户停在任何页面（动态/点子/目标/资源库）都
/// 先落齐，点进聊天页时成品已在本地，聊天页只渲
/// 染已落定状态（大厂口径：同步是 App 的义务、不
/// 是页面的义务）。
///
/// 与前台 ChatView 的分工（认领集在 AppState）：
/// - 前台 reconcileRun 是「正在看的那条线程」的唯
///   一驱动（直播呈现/审批卡/朗读只在那儿成立），
///   在席期间整线程认领，App 级整线程跳过；
/// - App 级落定在途的条目有条目级认领，前台
///   driveAcceptedTurn 据此跳过本轮（消费环见账
///   仍在即停环，落定完成后下次触发自会续驱）。
/// 落定语义与前台同源：状态只报命运、transcript
/// 才是成品（共用 transcriptAnchorRowID/
/// healMissingUserEntries/RunTranscriptSettle/
/// RunFailureClassifier）；查不到保持未知——不记
/// missing 访问、不下终局裁决（归前台跨访问累
/// 计）、不定性失败/中断；绝不自动重发——runID
/// 缺失的条目（提交回执丢失）归前台同 key 重演
/// 取回路径（提交面动作），本面不碰。
extension AppState {

    /// 单轮结果：settled＝本轮已落定（可续驱下一
    /// 轮）；deferred＝未落定（保持未知/仍在生成/
    /// 无从处置——本线程就此停，与消费环同序纪律）
    private enum AppRunReconcileOutcome {
        case settled
        case deferred
    }

    // MARK: - 触发面（一轮全账）

    /// App 级对账一轮：账本全部未落定 run 按线程
    /// 分组、线程内按提交序逐轮对账；本轮有落定
    /// 的线程收尾补一轮尾对账拉齐尾行。触发源在
    /// RootView（scenePhase 回前台/networkPath-
    /// Epoch/backgroundRunTerminalTick/冷启 .task）
    func reconcileAllRunsAtAppLevel(
        context: ModelContext
    ) async {
        guard !isDemo, config != nil,
              let apiKey, !apiKey.isEmpty else { return }
        guard !appRunReconcilePassInFlight else { return }
        let generation = accountGeneration
        appRunReconcilePassInFlight = true
        defer { if accountGeneration == generation { appRunReconcilePassInFlight = false } }
        // 与回前台同口径：先轻验对话网关（401 自
        // 动用密码静默换票），免得整轮撞失效钥白跑
        await verifyGatewayReadinessIfNeeded()
        guard accountGeneration == generation else { return }
        let snapshot = runLedger.entries
        guard !snapshot.isEmpty else { return }
        let threads = (
            try? context.fetch(FetchDescriptor<ChatThread>())
        ) ?? []
        let threadsByID = Dictionary(
            threads.map { ($0.id, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        // 线程序＝账本首次出现序、线程内逐轮按账
        // 本序（提交序），与前台消费环同纪律
        var threadOrder: [UUID] = []
        var entriesByThread: [UUID: [RunLedgerEntry]] = [:]
        for entry in snapshot {
            guard let tid = UUID(uuidString: entry.threadID)
            else { continue }
            if entriesByThread[tid] == nil {
                threadOrder.append(tid)
            }
            entriesByThread[tid, default: []].append(entry)
        }
        var settledThreadIDs: [UUID] = []
        for threadID in threadOrder {
            // 前台正在驱动的线程整线程让行
            if foregroundRunThreadIDs.contains(threadID) {
                continue
            }
            guard let thread = threadsByID[threadID],
                  let entries = entriesByThread[threadID]
            else { continue }
            var threadSettled = false
            for entry in entries {
                if appSettlingEntryIDs.contains(
                    entry.userEntryID
                ) { break }
                claimAppSettlingEntry(entry.userEntryID)
                let outcome =
                    await reconcileOneRunAtAppLevel(
                        thread: thread, entry: entry,
                        context: context
                    )
                guard accountGeneration == generation else { return }
                releaseAppSettlingEntry(entry.userEntryID)
                if outcome == .settled {
                    threadSettled = true
                } else {
                    // 队首未落定即停本线程：后轮不许
                    // 越过头条（与消费环同序纪律）
                    break
                }
            }
            if threadSettled {
                settledThreadIDs.append(threadID)
            }
        }
        // 拉尾：本轮有落定的线程补一轮尾对账——
        // 服务端主动写入/尾行修正随之到齐。与
        // ChatView 的 syncTailIfIdle 共用在飞登记
        // （beginTailSync），同线程同时只许一轮
        for threadID in settledThreadIDs {
            guard let thread = threadsByID[threadID],
                  beginTailSync(threadID) else { continue }
            let backfiller = SessionHistoryBackfiller(
                appState: self
            )
            _ = await backfiller.syncTail(
                thread: thread, context: context
            )
            guard accountGeneration == generation else { return }
            endTailSync(threadID)
        }
    }

    // MARK: - 单轮对账（数据层）

    private func reconcileOneRunAtAppLevel(
        thread: ChatThread, entry: RunLedgerEntry,
        context: ModelContext
    ) async -> AppRunReconcileOutcome {
        // runID 缺失＝提交回执丢失：取回靠前台同
        // key 重演（提交面动作、幂等不双跑），App
        // 级不碰提交面——账本保留待前台处置
        guard let runID = entry.runID else {
            return .deferred
        }
        let generation = accountGeneration
        let status: RunStatusResponse?
        do {
            status = try await performGateway { client, cfg, key in
                try await client.runStatus(
                    config: cfg, apiKey: key,
                    runID: runID
                )
            }
        } catch {
            // 查询抛错＝无证据（网络抖动/鉴权/5xx
            // 同罪）：保持未知，不定性
            return .deferred
        }
        // 落定前最后一道分工复核：状态查询在途期
        // 间前台可能已接管本线程（认领在席→让行，
        // 成品归前台落）或已落定摘账（账已摘→本轮
        // 已有着落，按已落定收口触发拉尾即可）
        guard accountGeneration == generation else { return .deferred }
        if foregroundRunThreadIDs.contains(thread.id) {
            return .deferred
        }
        if let uid = UUID(uuidString: entry.userEntryID),
           runLedger.entry(forUserEntryID: uid) == nil {
            return .settled
        }
        if let status { reconcileRunApprovals(status, entry: entry) }
        switch RunReconcileDecision.decide(
            status: status?.status
        ) {
        case .settleTerminal:
            guard let value = status else {
                return .deferred
            }
            if let pending = value.pendingSteer?.trimmingCharacters(in: .whitespacesAndNewlines), !pending.isEmpty {
                // Prepare the durable outbox entry only; background reconciliation never submits.
                _ = BusyModeStore.prepareUnconsumedSteer(thread: thread, runID: runID, text: pending, context: context)
            }
            if await settleRunFromTranscriptAtAppLevel(
                thread: thread, entry: entry,
                statusHint: value, context: context
            ) {
                return .settled
            }
            guard accountGeneration == generation else { return .deferred }
            return settleRunFromStatusOutputAtAppLevel(
                thread: thread, entry: entry,
                status: value, context: context
            ) ? .settled : .deferred
        case .watchWhileRunning:
            // 仍在生成：挂后台哨兵续跟——终态到达
            // 时哨兵回铃（backgroundRunTerminal-
            // Tick）触发下一轮 App 级对账落定
            watchBackgroundThreadRun(
                threadID: thread.id, runID: runID,
                sessionID: entry.sessionID
            )
            return .deferred
        case .transcriptOrKeepUnknown:
            // 状态记录查不到（404）：transcript 单
            // 独定性；无段保持未知——不记 missing
            // 访问、不下终局裁决（归前台跨访问累计）
            if await settleRunFromTranscriptAtAppLevel(
                thread: thread, entry: entry,
                statusHint: nil, context: context
            ) {
                return .settled
            }
            return .deferred
        case .keepUnknown:
            return .deferred
        }
    }

    // MARK: - transcript 落定（数据层）

    /// 前台 settleRunFromTranscript 的数据层同构：
    /// 拉服务端会话历史→补缺→锚定本轮段→整段落
    /// 定。段未出现（服务端还没 flush 完/无证据）
    /// 回 false，调用方按保持未知处置
    func settleRunFromTranscriptAtAppLevel(
        thread: ChatThread, entry: RunLedgerEntry,
        statusHint: RunStatusResponse?,
        context: ModelContext
    ) async -> Bool {
        guard let messages = try? await performAdmin(
            { client, cfg in
                try await client.sessionMessages(
                    config: cfg, id: entry.sessionID
                )
            }
        ) else { return false }
        // 与前台落定同序：段落定之前先对账补缺
        healMissingUserEntries(
            thread: thread, sessionID: entry.sessionID,
            messages: messages, context: context
        )
        // §451（App-4 硬门）同口径：锚解析不到且
        // 同线程还有别的未落定轮时不许走无锚口径
        let anchorRowID = transcriptAnchorRowID(
            thread: thread, entry: entry,
            messages: messages
        )
        if anchorRowID == nil,
           runLedger.entries(
               forThreadID: thread.id
           ).count > 1 {
            return false
        }
        let settled = RunTranscriptSettle.settle(
            messages: messages, anchorRowID: anchorRowID
        )
        guard settled.found else { return false }
        if settled.failed, entry.stopRequested || statusHint?.status == .interrupted || statusHint?.status == .cancelled {
            return false // A failed-turn marker contains no answer. Keep the local partials via the status path.
        }
        applySettledTurnAtAppLevel(
            thread: thread, entry: entry,
            settled: settled, statusHint: statusHint,
            context: context
        )
        return true
    }

    /// 状态合成兜底（transcript 无段但状态已终
    /// 局）：与前台 settleRunFromStatusOutput 同分
    /// 型——failed 判失败（停止意图在场按被取消关
    /// 账）；interrupted/cancelled 静默关账（删半
    /// 截、摘账，不冒充完成、不判失败）；completed
    /// 只认状态 output 本体合成（数据层无直播装
    /// 配器可作 fallbackText），无 output 保持未知
    private func settleRunFromStatusOutputAtAppLevel(
        thread: ChatThread, entry: RunLedgerEntry,
        status: RunStatusResponse,
        context: ModelContext
    ) -> Bool {
        if let config, [.failed, .interrupted, .cancelled].contains(status.status) {
            let outcome: LedgerStatus = entry.stopRequested || status.status == .interrupted ? .other("interrupted")
                : (status.status == .cancelled ? .cancelled : .failed)
            sharedLedgerStore().archiveTermination(entry, status: outcome, config: config)
        }
        if status.status == .failed,
           !entry.stopRequested {
            let failure = RunFailureClassifier.classify(
                errorText: status.error,
                outputText: status.output
            )
            deleteTurnPartialsAtAppLevel(
                thread: thread, entry: entry,
                context: context
            )
            if let uid = UUID(
                uuidString: entry.userEntryID
            ) {
                runLedger.remove(userEntryID: uid)
            }
            markRunFailedAtAppLevel(
                thread: thread, entry: entry,
                failure: failure, context: context
            )
            finishThreadRun(
                thread.id, currentVisibleThreadID: nil,
                failed: true
            )
            return true
        }
        if status.status == .interrupted
            || status.status == .cancelled
            || (status.status == .failed
                && entry.stopRequested) {
            // These are the only remaining copies of an interrupted reply.
            // Promote owned partials in place; never erase them on cancellation.
            for row in thread.entries where row.turnOwnerID?.uuidString == entry.userEntryID {
                switch row.turnPartRole {
                case "partialText": row.turnPartRole = "narration"
                case "partialAnswer": row.turnPartRole = "answer"
                case "partialTool": row.turnPartRole = "tool"
                case "partialFile": row.turnPartRole = "file"
                default: break
                }
            }
            try? context.save()
            if let uid = UUID(
                uuidString: entry.userEntryID
            ) {
                runLedger.remove(userEntryID: uid)
            }
            finishThreadRun(
                thread.id, currentVisibleThreadID: nil,
                failed: false
            )
            return true
        }
        if status.status == .completed,
           let output = status.output,
           !output.trimmingCharacters(
               in: .whitespacesAndNewlines
           ).isEmpty {
            let settled = SettledRunTurn(
                found: true, toolCards: [],
                reasoning: nil, finalText: output,
                failed: false, failureText: nil,
                finalTexts: [output]
            )
            applySettledTurnAtAppLevel(
                thread: thread, entry: entry,
                settled: settled, statusHint: status,
                context: context
            )
            // 回复完成通知（回前台对账路）：在看这轮与否
            // 以 ChatView 维护的 viewingThreadID 为准。
            Task { @MainActor in
                await ReplyCompletedNotifier.notifyIfNeeded(
                    sessionID: entry.sessionID, threadID: thread.id,
                    runID: entry.runID,
                    finalText: settled.failed ? nil : settled.finalText,
                    appIsActive: true
                )
            }
            return true
        }
        return false
    }

    /// 落定数据效果（前台 applySettledTurn 的数据
    /// 层同集）：整段替换半截、失败挂标记、成功钉
    /// 桩＋送达＋清重试账、工具卡/正文/附件落盘、
    /// 摘账本、收尾标记。呈现面不在本层（无直播
    /// 状态/触感/朗读——§140 静默口径：回来已落
    /// 定，只在侧边栏点未读蓝点）
    private func applySettledTurnAtAppLevel(
        thread: ChatThread, entry: RunLedgerEntry,
        settled incoming: SettledRunTurn,
        statusHint: RunStatusResponse?,
        context: ModelContext
    ) {
        var settled = incoming
        let observed = thread.sortedEntries.filter { row in
            row.turnOwnerID?.uuidString == entry.userEntryID && (row.turnPartRole == "partialText" || row.turnPartRole == "partialAnswer")
        }.map(\.content)
        settled.retainObservedPrefix(observed, fallbackDate: Date(), finalStepOnly: incoming.textOrigins.isEmpty && statusHint?.output == incoming.finalText)
        deleteTurnPartialsAtAppLevel(
            thread: thread, entry: entry,
            context: context
        )
        let userStopped = entry.stopRequested
        if !isDemo, let config = config {
            let status: LedgerStatus = userStopped || statusHint?.status == .interrupted ? .other("interrupted") : statusHint?.status == .cancelled ? .cancelled
                : (settled.failed || statusHint?.status == .failed || statusHint?.status == .interrupted ? .failed : .completed)
            sharedLedgerStore().archive(entry, settled: settled, status: status, config: config)
        }
        if settled.failed && !userStopped {
            // 失败定性同前台：服务端明示 interrupted
            // 终态优先于文本分型——是被打断，不是
            // 生成失败（文案口径见 SendFailure 六档）
            let failure: HermesError =
                statusHint?.status == .interrupted
                ? .runInterrupted
                : RunFailureClassifier.classify(
                    errorText: statusHint?.error,
                    outputText: statusHint?.output
                        ?? settled.failureText
                )
            ChatDiagTrace.record(
                "run 失败分型（App 级落定）kind=\(failure)"
                    + " run=\(entry.runID ?? "-")"
            )
            if let uid = UUID(
                uuidString: entry.userEntryID
            ) {
                runLedger.remove(userEntryID: uid)
            }
            markRunFailedAtAppLevel(
                thread: thread, entry: entry,
                failure: failure, context: context
            )
            finishThreadRun(
                thread.id, currentVisibleThreadID: nil,
                failed: true
            )
            return
        }
        if let userEntry = thread.entries.first(
            where: { $0.id.uuidString == entry.userEntryID }
        ) {
            // 落定同点钉桩＋时刻校正（与前台同口径）
            if let rowID = settled.userRowID,
               userEntry.serverRowID == nil {
                userEntry.serverRowID = rowID
                if let rowDate = settled.userRowDate {
                    userEntry.createdAt = rowDate
                }
            }
            userEntry.markSendState(.delivered, in: context)
            // 落定成功清本条重试记账（单点、按条目）
            outboxRetry.clear(entryID: userEntry.id)
        }
        let endDate = Date()
        for (index, card) in settled.toolCards.enumerated() {
            let cardEntry = ChatEntry(
                role: "tool", content: "", thread: thread,
                toolCard: card
            )
            cardEntry.createdAt =
                (index < settled.toolCardDates.count
                    ? settled.toolCardDates[index] : nil)
                ?? endDate.addingTimeInterval(
                    Double(index) * 0.001
                )
            context.insert(cardEntry)
            cardEntry.turnOwnerID = UUID(uuidString: entry.userEntryID)
            cardEntry.turnPartRole = "tool"
        }
        if !settled.attachments.isEmpty {
            DeliveryStore.shared.ingest(settled.attachments)
        }
        let texts = settled.displayTexts
        if ChatView.settledTurnAffectsFileLibrary(
            attachments: settled.attachments, texts: texts
        ) {
            noteFileLibraryChanged()
        }
        for (textIndex, text) in texts.enumerated() {
            let isFirst = textIndex == 0
            let isLast = textIndex == texts.count - 1
            let assistantEntry = ChatEntry(
                role: "assistant", content: text,
                thread: thread,
                reasoning: isFirst ? settled.reasoning : nil,
                reasoningSeconds: nil
            )
            let origin = settled.textOrigins.indices.contains(textIndex) ? settled.textOrigins[textIndex] : nil
            assistantEntry.turnOwnerID = UUID(uuidString: entry.userEntryID)
            assistantEntry.turnPartRole = isLast ? "answer" : "narration"
            assistantEntry.serverRowID = origin?.rowID ?? (texts.count == 1 ? settled.assistantRowID : nil)
            // 选择框 / 凭据块挂末段（段末行落点）
            if isLast {
                if assistantEntry.serverRowID == nil,
                   let optionsRowID = settled.optionsRowID {
                    assistantEntry.serverRowID = optionsRowID
                }
                if let options = settled.options,
                   let optionsRowID = settled.optionsRowID {
                    optionsOverlay.seed(
                        threadID: thread.id,
                        card: .init(
                            serverRowID: optionsRowID,
                            options: options
                        )
                    )
                }
                if assistantEntry.serverRowID == nil,
                   let vaultRowID =
                    settled.vaultRequestRowID {
                    assistantEntry.serverRowID = vaultRowID
                }
                if let vaultRequest = settled.vaultRequest,
                   let vaultRowID =
                    settled.vaultRequestRowID {
                    vaultRequestOverlay.seed(
                        threadID: thread.id,
                        serverRowID: vaultRowID,
                        block: vaultRequest
                    )
                }
            }
            let baseDate = settled.assistantRowDate
                ?? endDate.addingTimeInterval(
                    Double(settled.toolCards.count) * 0.001
                        + 0.001
                )
            assistantEntry.createdAt = origin?.date ?? baseDate
                .addingTimeInterval(
                    Double(textIndex) * 0.001
                )
            context.insert(assistantEntry)
            // 无服务端行号＝待核验（与前台落定同口
            // 径）：尾对账按行覆写自愈，不许半截与
            // 全文双份并存
            if assistantEntry.serverRowID == nil {
                UnverifiedEntryStore.shared.mark(
                    assistantEntry.id
                )
            }
            thread.updatedAt = Date()
        }
        if !settled.toolCards.isEmpty || !texts.isEmpty {
            ChatSaveCoalescer.shared.flushNow(
                context: context,
                reason: "runSettledAppLevel"
            )
        }
        if let uid = UUID(uuidString: entry.userEntryID) {
            // 清账只清本轮这条（§451 同口径）
            runLedger.remove(userEntryID: uid)
        }
        // 已链接旁聊一轮完整落地：顶刷新令牌等服
        // 务端 AI 标题（与前台落定同点）
        if thread.serverSessionID != nil,
           thread.id != sessionLedger.mainThreadID {
            noteLinkedSideChatTurnFinished()
        }
        finishThreadRun(
            thread.id, currentVisibleThreadID: nil,
            failed: false
        )
        // 回合落定后跟一次 Hermes 身份（与前台同点）
        Task {
            await refreshIdentitySurfaces(force: true)
        }
    }

    /// 整段替换的删除面（数据层）：本轮半截候选
    /// （turnPartialCandidates 单点谓词，与前台整
    /// 段替换共用）；直播条目不在本层（无直播态）
    private func deleteTurnPartialsAtAppLevel(
        thread: ChatThread, entry: RunLedgerEntry,
        context: ModelContext
    ) {
        guard let userEntry = thread.entries.first(
            where: { $0.id.uuidString == entry.userEntryID }
        ) else { return }
        for candidate in ChatView.turnPartialCandidates(
            in: thread, userEntry: userEntry
        ) {
            context.delete(candidate)
        }
        try? context.save()
    }

    /// run 落定失败的标记落点（数据层）：与前台
    /// markRunFailure 同效果——用户条目挂失败标记
    /// ＋成因落重试账（点标记重发时载荷走暂存店按
    /// 条目 id 重建，本层无在飞载荷可补）
    private func markRunFailedAtAppLevel(
        thread: ChatThread, entry: RunLedgerEntry,
        failure: HermesError, context: ModelContext
    ) {
        guard let userEntry = thread.entries.first(
            where: { $0.id.uuidString == entry.userEntryID }
        ) else { return }
        userEntry.markSendState(.failed, in: context)
        outboxRetry.setFailureKind(
            entryID: userEntry.id,
            kind: SendFailureKind.classify(run: failure)
        )
    }

    // MARK: - 落定共用件（自 ChatView 迁来，前台与 App 级共用一份）

    /// §451（App-4）落定锚解析：条目已钉 server-
    /// RowID 直用；未钉（本进程新发条目落定前恒未
    /// 钉）走 Core 配对图按本地序位查（与落定补缺
    /// 同一配对、判同口径单源）。解析不到回 nil，
    /// 由落定方按在账轮数裁决（多轮并存时不许走
    /// 无锚口径）
    func transcriptAnchorRowID(
        thread: ChatThread, entry: RunLedgerEntry,
        messages: [SessionMessage]
    ) -> Int? {
        guard let userEntry = thread.entries.first(
            where: { $0.id.uuidString == entry.userEntryID }
        ) else { return nil }
        if let pinned = userEntry.serverRowID {
            return pinned
        }
        let localUsers = thread.entries.filter {
            $0.role == "user"
        }
        guard let position = localUsers.firstIndex(
            where: { $0.id == userEntry.id }
        ) else { return nil }
        let pairs = RunTranscriptSettle.pairedRowIDs(
            messages: messages,
            localUserEntries: localUsers.map {
                (content: $0.content,
                 createdAt: $0.createdAt,
                 filePaths: $0.remoteFilePaths,
                 imagePaths: $0.remoteImagePaths)
            }
        )
        return pairs[position]
    }

    /// 落定对账补缺（0.36.29，题 B 自愈）：新建旁聊
    /// 首发出现过「服务端存档完好、本地线程只剩助
    /// 手回复」的首句消失——静态审计已排除发送/落
    /// 盘/导入/落定四链的删除与过滤路径，剩余嫌疑
    /// 在新建＋切换＋首发同瞬间的本地时序缝（未证
    /// 死，定案等级中）。修法不赌竞态细节：以已拉
    /// 取的 transcript 为锚，Core 对账判缺（内容＋
    /// 时间窗、只认 user 条目），缺的补回呈现层；
    /// 发送链与落盘删除面一律不动。补缺发生时记
    /// 一条诊断读数（会话 id＋补回条数）留证，供
    /// 后续升格定案
    func healMissingUserEntries(
        thread: ChatThread, sessionID: String,
        messages: [SessionMessage],
        context: ModelContext
    ) {
        let localUsers = thread.entries
            .filter { $0.role == "user" }
            .map {
                (content: $0.content, createdAt: $0.createdAt,
                 filePaths: $0.remoteFilePaths,
                 imagePaths: $0.remoteImagePaths)
            }
        let reconcile = RunTranscriptSettle.reconcileUserMessages(
            messages: messages, localUserEntries: localUsers
        )
        // §121 题二 a（对账回填）：配上对但本地条目缺
        // 服务端附件路径的，把路径集回填落盘——发送
        // 回填（sendTask）管新消息，本路管存量（发送
        // 回填上线前已发的消息在本线程下一次落定自
        // 动补牌）。定位键＝规范正文＋createdAt（与
        // Core 配对同锚）；回填只补缺字段、不动正文
        if !reconcile.pathBackfills.isEmpty {
            var backfilled = 0
            for backfill in reconcile.pathBackfills {
                guard let entry = thread.entries.first(where: {
                    $0.role == "user"
                        && $0.createdAt == backfill.createdAt
                        && SessionHistoryImport
                            .normalizedUserContent($0.content)
                            .text.trimmingCharacters(
                                in: .whitespacesAndNewlines
                            ) == backfill.text
                }) else { continue }
                if !backfill.filePaths.isEmpty,
                   entry.remoteFilePaths.isEmpty {
                    entry.remoteFilePathsData =
                        try? JSONEncoder().encode(backfill.filePaths)
                    backfilled += 1
                }
                if !backfill.imagePaths.isEmpty,
                   entry.remoteImagePaths.isEmpty {
                    entry.remoteImagePathsData =
                        try? JSONEncoder().encode(backfill.imagePaths)
                    backfilled += 1
                }
            }
            if backfilled > 0 {
                try? context.save()
                ChatDiagTrace.record(
                    "落定回填附件路径 session=\(sessionID) fields=\(backfilled)"
                )
            }
        }
        let knownUserIDs = Set(thread.entries.compactMap { $0.role == "user" ? $0.serverRowID : nil })
        let missing = SessionHistoryImport.visibleTranscript(reconcile.missing).filter { message in
            guard let id = Int(exactly: message.id), id > 0 else { return true }
            return !knownUserIDs.contains(id)
        }
        guard !missing.isEmpty else { return }
        for message in missing {
            // 0.46.1（§116）：补回也走规范化——展开块
            // 还原成干净正文＋附件路径落盘，不把给模型
            // 的脚手架原文补进气泡
            let normalized = SessionHistoryImport
                .normalizedUserContent(message.content)
            let healed = ChatEntry(
                role: "user", content: normalized.text,
                thread: thread,
                sourceQuote: normalized.sourceQuote,
                remoteImagePaths: normalized.imagePaths,
                remoteFilePaths: normalized.fileRefs
            )
            // 时刻以服务端存档为准（排序锚）；存档
            // 无时刻时保留插入时刻（落定助手条目随
            // 后以当前时刻落位，相对序仍成立）
            if let date = message.date {
                healed.createdAt = date
            }
            // 台账 187：补回条目出自服务端行——同点
            // 钉桩＋镜像（与导入落盘同口径）
            if message.id > 0 {
                healed.serverRowID = Int(exactly: message.id)
            }
            healed.applyReactions(message.reactions)
            context.insert(healed)
        }
        try? context.save()
        ChatDiagTrace.record(
            "落定补缺 session=\(sessionID) healed=\(missing.count)"
        )
    }
}

// MARK: - Run-scoped tool approvals

extension AppState {
    /// 对话流里抛出的待确认工具审批（中枢「审核」段
    /// 聚合用）：本机当前见过的 pending；与可选的
    /// GET /v1/approvals 投影合并去重。裁决后或终态
    /// 清掉对应 requestID。
    var hubLiveToolApprovals: [ExecApprovalRecord] {
        runLedger.entries.flatMap { entry in
            entry.pendingApprovals.map { pending in
                let prompt = pending.prompt
                return ExecApprovalRecord(requestID: prompt.requestID, runID: entry.runID, sessionID: entry.sessionID,
                    answerable: entry.runID != nil && !prompt.requestID.hasPrefix("fallback:"),
                    command: prompt.command, description: prompt.description, choices: prompt.choices,
                    status: "pending", createdAt: pending.createdAt.timeIntervalSince1970)
            }
        }
    }
    func reconcileRunApprovals(_ status: RunStatusResponse, entry: RunLedgerEntry) {
        guard let runID = entry.runID, status.runID == nil || status.runID == runID,
              let live = runLedger.entries.first(where: { $0.runID == runID }) else { return }
        guard status.status.isTerminal || (entry.approvalEventSeq == live.approvalEventSeq && entry.pendingApprovals == live.pendingApprovals) else { return }
        let controls = status.pendingControls.filter { $0.kind == "approval" }
        let knownIDs = Set(controls.compactMap(\.promptID) + [status.approvalRequestID].compactMap { $0 })
        for pending in live.pendingApprovals {
            let prompt = pending.prompt
            if (prompt.requestID.hasPrefix("fallback:") && !knownIDs.isEmpty) || RunControlReceiptReconcile.promptStillPending(
                kind: .approval, promptRequestID: prompt.requestID, promptGeneration: prompt.executionGeneration,
                status: status
            ) == false {
                runLedger.clearApproval(runID: runID, requestID: prompt.requestID)
            }
        }
        guard status.status == .waitingForApproval else { return }
        let current = runLedger.entries.first { $0.runID == runID }?.pendingApprovals ?? []
        let ids = knownIDs.isEmpty && current.isEmpty ? ["fallback:" + runID] : knownIDs.sorted()
        for id in ids {
            if hubRecentToolDecisions.contains(where: { $0.runID == runID && $0.requestID == id }) { continue }
            let previous = current.first { $0.prompt.requestID == id }?.prompt
            let primary = id == status.approvalRequestID || knownIDs.count <= 1
            let generation = controls.first { $0.promptID == id }?.executionGeneration ?? (primary ? status.approvalExecutionGeneration : nil)
            let prompt = RunApprovalPrompt(requestID: id, command: (primary ? status.approvalCommand : nil) ?? previous?.command ?? "",
                description: (primary ? status.approvalDescription : nil) ?? previous?.description ?? L10n.string("任务正在等待确认"),
                choices: id.hasPrefix("fallback:") ? [] : (primary ? status.approvalChoices : nil) ?? previous?.choices ?? [],
                executionGeneration: generation ?? previous?.executionGeneration)
            runLedger.setApproval(prompt, runID: runID)
        }
        if let config { sharedLedgerStore().noteAction("请求审批", entry: entry, config: config) }
    }

    func submitToolApproval(_ record: ExecApprovalRecord, choice: String, serverListed: Bool = false) async -> ChatSyncEngine.ControlSendOutcome {
        let ledger = runLedger
        guard record.isPending, record.answerable, record.choices.contains(choice),
              !hubRecentToolDecisions.contains(where: { $0.runRequestKey == record.runRequestKey }),
              ledger.beginApprovalSubmission(record.runRequestKey) else {
            return .unconfirmed(originalError: CancellationError())
        }
        let owner = accountGeneration
        defer { ledger.endApprovalSubmission(record.runRequestKey) }
        let outcome: ChatSyncEngine.ControlSendOutcome
        var submittedPrompt: RunApprovalPrompt?
        if let run = record.runID, let pending = runLedger.entries.first(where: { $0.runID == run })?.pendingApprovals.first(where: { $0.prompt.requestID == record.id }) {
            submittedPrompt = pending.prompt
            guard pending.prompt.choices.contains(choice) else { return .unconfirmed(originalError: CancellationError()) }
            outcome = await ChatSyncEngine.submitRunControlWithReconcile(appState: self, kind: .approval,
                traceTag: "run_approval", runID: run, promptRequestID: record.id,
                promptGeneration: pending.prompt.executionGeneration) {
                try await self.postRunApprovalWithFallbacks(runID: run, requestID: record.id,
                    generation: pending.prompt.executionGeneration, primaryChoice: choice)
            }
        } else {
            guard serverListed else { return .unconfirmed(originalError: CancellationError()) }
            do {
                try await performGateway { client, config, key in
                    try await client.resolveApproval(config: config, apiKey: key, requestID: record.id, choice: choice, reason: nil)
                }
                outcome = .sent
            } catch { outcome = .unconfirmed(originalError: error) }
        }
        guard owner == accountGeneration else { return .unconfirmed(originalError: CancellationError()) }
        if let run = record.runID, let submittedPrompt,
           let current = runLedger.entries.first(where: { $0.runID == run })?.pendingApprovals.first(where: { $0.prompt.requestID == record.id }),
           current.prompt.executionGeneration != submittedPrompt.executionGeneration {
            return .deliveredAfterReconcile
        }
        switch outcome {
        case .sent:
            clearHubLiveToolApproval(requestID: record.id, runID: record.runID, decidedChoice: choice, confirmedRecord: record)
        case .deliveredAfterReconcile:
            if let run = record.runID { runLedger.clearApproval(runID: run, requestID: record.id) }
        case .stillPending, .unconfirmed: break
        }
        return outcome
    }

    private func postRunApprovalWithFallbacks(
        runID: String,
        requestID: String?,
        generation: Int?,
        primaryChoice: String
    ) async throws {
        let owner = accountGeneration
        let choices = approvalChoiceCandidates(for: primaryChoice)
        var lastError: Error?
        for candidate in choices {
            guard owner == accountGeneration else { throw CancellationError() }
            do {
                try await performGateway { client, cfg, key in
                    try await client.respondRunApproval(
                        config: cfg,
                        apiKey: key,
                        runID: runID,
                        requestID: requestID,
                        choice: candidate,
                        executionGeneration: generation
                    )
                }
                return
            } catch {
                lastError = error
                // 仅对 400 做候选重试；鉴权/网络等直接抛出
                if !isHTTP400(error) {
                    throw error
                }
            }
        }
        if let lastError {
            throw lastError
        }
    }

    private func approvalChoiceCandidates(for primary: String) -> [String] {
        let normalized = primary.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "once":
            return ["once", "allow", "approve", "allow_once", "approve_once"]
        case "session":
            return ["session", "allow_session", "approve_session"]
        case "deny":
            return ["deny", "reject", "refuse", "disallow"]
        default:
            return [normalized]
        }
    }

    private func isHTTP400(_ error: Error) -> Bool {
        guard let hermes = error as? HermesError else { return false }
        switch hermes {
        case .unexpectedStatus(_, let status):
            return status == 400
        case .serverError(_, let status, _):
            return status == 400
        default:
            return false
        }
    }

}

// MARK: - System 4: 无头 Run 控制与对账引擎（ChatSyncEngine，脱离 SwiftUI View 独立运行）

@MainActor
enum ChatSyncEngine {
    enum ControlSendOutcome {
        case sent
        case deliveredAfterReconcile
        case stillPending(originalError: Error)
        case unconfirmed(originalError: Error)
    }

    /// 查一次 run 状态并三分成对账口的 StatusLookup（供 ChatView 与无头控制面共用）
    static func fetchRunStatusLookup(
        appState: AppState,
        runID: String
    ) async -> RunControlReceiptReconcile.StatusLookup {
        do {
            let fresh = try await appState.performGateway { client, cfg, key in
                try await client.runStatus(config: cfg, apiKey: key, runID: runID)
            }
            if let fresh {
                return .some(fresh)
            }
            return .runGone
        } catch {
            return .queryFailed
        }
    }

    /// 统一 run 控制面回执提交 + 失败对账（审批 / 澄清 / 停止共用）
    static func submitRunControlWithReconcile(
        appState: AppState,
        kind: RunControlPromptKind,
        traceTag: String,
        runID: String,
        promptRequestID: String?,
        promptGeneration: Int?,
        post: () async throws -> Void
    ) async -> ControlSendOutcome {
        let generation = appState.accountGeneration
        do {
            try await post()
            return .sent
        } catch {
            guard generation == appState.accountGeneration else { return .unconfirmed(originalError: CancellationError()) }
            if RunControlReceiptReconcile.errorProvesResolved(error) {
                ChatDiagTrace.record("\(traceTag)_reconciled_by_error: \(error.localizedDescription)")
                return .deliveredAfterReconcile
            }
            let lookup = await fetchRunStatusLookup(appState: appState, runID: runID)
            switch RunControlReceiptReconcile.verdictAfterSendFailure(
                kind: kind,
                promptRequestID: promptRequestID,
                promptGeneration: promptGeneration,
                lookup: lookup
            ) {
            case .delivered:
                ChatDiagTrace.record("\(traceTag)_reconciled_by_status: \(error.localizedDescription)")
                return .deliveredAfterReconcile
            case .stillPending:
                return .stillPending(originalError: error)
            case .unconfirmed:
                return .unconfirmed(originalError: error)
            }
        }
    }

    /// 无头尽力停止服务端 Run（带重试与状态对账回执）
    static func requestBestEffortStopRun(
        appState: AppState,
        runID: String?,
        onStillActive: @escaping @MainActor () -> Void
    ) {
        guard let runID else { return }
        Task { @MainActor in
            for attempt in 1...ClientRunHangPolicy.stopRetryCount {
                do {
                    try await appState.performGateway { client, cfg, key in
                        try await client.stopRun(config: cfg, apiKey: key, runID: runID)
                    }
                    return
                } catch {
                    if attempt < ClientRunHangPolicy.stopRetryCount {
                        try? await Task.sleep(
                            for: .seconds(ClientRunHangPolicy.stopRetryDelaySeconds)
                        )
                    }
                }
            }
            let lookup = await fetchRunStatusLookup(appState: appState, runID: runID)
            switch RunControlReceiptReconcile.stopVerdict(lookup: lookup) {
            case .confirmedStopped:
                ChatDiagTrace.record("run_stop_reconciled_stopped: \(runID)")
            case .unconfirmed:
                ChatDiagTrace.record("run_stop_unconfirmed: \(runID)")
            case .stillActive:
                ChatDiagTrace.record("run_stop_not_landed: \(runID)")
                onStillActive()
            }
        }
    }
}
