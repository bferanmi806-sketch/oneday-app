import Foundation
import OneDayCore
import SwiftData

/// 删除全域收口（§223）：服务端会话删除落定
/// （ServerSessionActions.Outcome.verified）之后
/// 的本地物理收尾，全 App 唯一实现——清侧账＋共
/// 享目录摘行＋按 serverSessionID 删绑定本地线程。
/// §232 起删除时序改乐观：用户确认后先由 Sessi-
/// onDeletionCoordinator 打墓碑＋摘目录行（呈现
/// 层消失），本件改在后台落定后被协调器调用做物
/// 理收尾；名单对账与点开 404 防御仍直调本件
/// （那两路面对的是服务端已消失的既成事实）。
///
/// 沿革：0.50.30 抽屉删除流是全仓唯一做本地收口
/// 的路（performDeleteThread 私有实现）；管理页
/// 单删/批删、频道页行删除只删服务端，本地线程
/// 与目录行残留、点开撞 404（2026-11-14 用户真
/// 机实报，定因见诊断报告题一）。本件把抽屉那份
/// 收口提成共享件：落定收口的任何面都调它，未
/// 落定不许物理删（乐观期的隐藏靠墓碑、不靠本
/// 件，与抽屉流同纪律）。
@MainActor
enum DeletedSessionCloseout {

    /// 单条收口：sessionID 对应的本地投影全清。
    /// 线程删除双重保护——钦定主线会话本体与主线
    /// 线程永不许被本收口带走（管理页批删/prune/
    /// 对账都可能把主线 id 递进来，保护在收口内兜
    /// 死，不靠调用方自觉）
    static func apply(
        sessionID: String,
        appState: AppState,
        threads: [ChatThread],
        modelContext: ModelContext
    ) {
        // 钦定主线会话 id 递进来＝整件不动（侧账/目
        // 录/线程全不碰）：主线在任何删除面都没有入
        // 口，此为收口内的最后兜底
        guard sessionID != appState.sessionLedger.mainServerSessionID
        else { return }
        appState.sessionLedger.purgeServerSessionRecords(
            sessionID, appState: appState
        )
        appState.sessionLedger.removeSession(sessionID: sessionID)
        for thread in threads
        where thread.serverSessionID == sessionID {
            guard !SideChatClassifier.isMain(
                localThreadID: thread.id,
                linkedServerSessionID: thread.serverSessionID,
                mainThreadID: appState.sessionLedger.mainThreadID,
                mainServerSessionID: appState.sessionLedger
                    .mainServerSessionID
            ) else { continue }
            deleteLocalThread(
                thread, appState: appState, modelContext: modelContext
            )
        }
    }

    /// 名单对账回收（大厂：服务端是唯一真源）：
    /// 存活集之外的一切本地会话缓存一律物理清除——
    /// 旁聊 / 导入 / 主线绑定 / 无绑定却有正文的幽灵，
    /// 全部以 `/api/sessions` 为准。合并桶（历史本地合成 id）除外。
    /// 返回被清掉的服务端会话 id（无绑定幽灵用本地 threadUUID 字符串占位）。
    @discardableResult
    static func reconcileLocalThreads(
        threads: [ChatThread],
        liveSessionIDs: Set<String>,
        appState: AppState,
        modelContext: ModelContext
    ) -> [String] {
        let mainID = appState.sessionLedger.mainServerSessionID
        let mainThreadID = appState.sessionLedger.mainThreadID
        var purgedSessionIDs = Set<String>()
        var deletedThreadIDs = Set<UUID>()

        // ① 主线钦定 id 已不在服务端 → 清绑定（线程本体下面统一删）
        if let mainID, !liveSessionIDs.contains(mainID) {
            appState.sessionLedger.clearDeadMainBinding()
            purgedSessionIDs.insert(mainID)
        }

        for thread in threads {
            if deletedThreadIDs.contains(thread.id) { continue }

            if let sessionID = thread.serverSessionID,
               !sessionID.isEmpty {
                if liveSessionIDs.contains(sessionID) { continue }
                // 合并桶：本地合成历史 id，不在服务端名单属正常
                if SideChatLink.isMergeBucket(sessionID) { continue }

                // 服务端已无 → 本机凡绑此 id 的线程全删（含主线/导入/旁聊）
                appState.sessionLedger.purgeServerSessionRecords(
                    sessionID, appState: appState
                )
                appState.sessionLedger.removeSession(sessionID: sessionID)
                for sibling in threads
                where sibling.serverSessionID == sessionID
                    && !deletedThreadIDs.contains(sibling.id) {
                    if sibling.id == mainThreadID {
                        appState.sessionLedger.clearMainThreadID()
                    }
                    deleteLocalThread(
                        sibling, appState: appState, modelContext: modelContext
                    )
                    deletedThreadIDs.insert(sibling.id)
                }
                purgedSessionIDs.insert(sessionID)
                continue
            }

            // ② 无服务端绑定：不是服务端真源上的会话
            let isMainShell = thread.id == mainThreadID
            if isMainShell {
                // 主线空壳保留；有幽灵正文则清空条目，等主线恢复链重认领
                if !thread.entries.isEmpty {
                    for entry in thread.entries {
                        modelContext.delete(entry)
                    }
                    thread.entries = []
                    thread.serverSessionID = nil
                    thread.serverSeeded = false
                    thread.historyUnsynced = false
                    try? modelContext.save()
                    ChatDiagTrace.record("会话对账清空主线本地幽灵正文")
                }
                continue
            }
            // 旁聊 / 其它无绑定线程：有正文＝重建前残留 → 删；空草稿也删，避免幽灵列表
            deleteLocalThread(
                thread, appState: appState, modelContext: modelContext
            )
            deletedThreadIDs.insert(thread.id)
            purgedSessionIDs.insert("local:\(thread.id.uuidString)")
        }

        let purged = Array(purgedSessionIDs)
        if !purged.isEmpty {
            ChatDiagTrace.record(
                "会话对账已清幽灵 \(purged.count) 项（服务端真源 \(liveSessionIDs.count) 条）"
            )
        }
        return purged
    }

    /// 点开已消失会话的防御收口（§223）：导入路撞
    /// 404 时调用——该会话本地没有线程（有线程走切
    /// 换路、到不了导入），要清的是侧账与目录行，
    /// 清完行即消失、不会再被点第二次
    static func handleOpenedSessionMissing(
        sessionID: String,
        appState: AppState
    ) {
        appState.sessionLedger.purgeServerSessionRecords(
            sessionID, appState: appState
        )
        appState.sessionLedger.removeSession(sessionID: sessionID)
    }

    /// 删本地线程本体（自抽屉 deleteLocalThread 提
    /// 成共享件，语义一字不变）：删的若是用户正在
    /// 看的线程，先经 drawerDeletedThreadID 通知
    /// ChatView 置空当前线程并清其草稿/滚动锚/附件
    /// 格（0.4.5 通道）。「正在看」判定读 AppState
    /// 当前对象引用＋频道观看出处（抽屉旧实现读它
    /// 自家的 drawerSelection，其中对象引用即同一
    /// 本账；呈现层在上层覆盖时对象引用仍是 Chat-
    /// View 正在显示的那条，按它判才对得上）
    static func deleteLocalThread(
        _ thread: ChatThread,
        appState: AppState,
        modelContext: ModelContext
    ) {
        if isCurrentThread(thread, appState: appState) {
            appState.router.drawerDeletedThreadID = thread.id
        }
        appState.runLedger.remove(threadID: thread.id)
        appState.sideChats.setScrollAnchor(nil, for: thread.id)
        modelContext.delete(thread)
        try? modelContext.save()
    }

    /// 当前线程判定：对象引用指向本线程（旁聊直
    /// 指/主线且本线程是主线），或本线程正是从频
    /// 道点开正在看的那条（0.36.29 频道出处）
    static func isCurrentThread(
        _ thread: ChatThread, appState: AppState
    ) -> Bool {
        switch appState.router.currentDrawerObject {
        case .side(let id) where id == thread.id:
            return true
        case .main:
            if SideChatClassifier.isMain(
                localThreadID: thread.id,
                linkedServerSessionID: thread.serverSessionID,
                mainThreadID: appState.sessionLedger.mainThreadID,
                mainServerSessionID: appState.sessionLedger
                    .mainServerSessionID
            ) {
                return true
            }
        case .channel, .side, nil:
            break
        }
        if let sessionID = thread.serverSessionID,
           sessionID == appState.router.channelViewingOrigin?.sessionID {
            return true
        }
        return false
    }
}
