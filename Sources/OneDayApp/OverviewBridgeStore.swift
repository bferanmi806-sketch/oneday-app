import Foundation
import OneDayCore
import SwiftData

/// 连接探活与通知状态持有（纯原生 Hermes 模式）：
/// - 在线状态只直探官方 `/health`（带 3 次迟滞防抖与业务成功即时回写）；
/// - 通知中心合并两源：工作区简报与服务端中枢通知
///   账本（/api/notifications，动态/点子成功失败与
///   审批待办同源，旧服无账本时优雅降级）；
/// - 已彻底停用已废除的 `/api/overview-bridge/*` 私有轮询接口。
@MainActor
@Observable
final class OverviewBridgeStore {
    private(set) var snapshot: OverviewSnapshot?
    private(set) var notifications: [OverviewNotification] = []
    private(set) var notificationsLoaded = false
    private(set) var notificationsFailed = false
    private(set) var hermesChannelUp: Bool?

    private var liveness = ConnectionLiveness()
    private var isRefreshing = false
    private var isLoadingNotifications = false

    @ObservationIgnored private var archive: [OverviewNotification] = []
    @ObservationIgnored private var archiveLoaded = false
    @ObservationIgnored private var demoMode = false

    var historyNotifications: [OverviewNotification] {
        guard !demoMode else { return notifications }
        loadArchiveIfNeeded()
        return ReportCardHistory.merge(live: notifications, archived: archive)
    }

    private static var archiveFileURL: URL {
        let dir = ServerStorageScope.shared.applicationSupportDirectory(subdirectory: "ReportCards")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("archive.json")
    }

    func resetForServerSwitch() {
        snapshot = nil
        notifications = []
        notificationsLoaded = false
        notificationsFailed = false
        hermesChannelUp = nil
        liveness = ConnectionLiveness()
        archive = []
        archiveLoaded = false
    }

    private func loadArchiveIfNeeded() {
        guard !archiveLoaded else { return }
        archiveLoaded = true
        guard let data = try? Data(contentsOf: Self.archiveFileURL),
              let items = try? JSONDecoder().decode([OverviewNotification].self, from: data)
        else { return }
        archive = items
    }

    private static let archiveWriteQueue = DispatchQueue(label: "site.didichou.oneday.notification-archive", qos: .utility)

    private func persistArchive() {
        let snapshot = archive
        let url = Self.archiveFileURL
        Self.archiveWriteQueue.async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }

    private func absorbIntoArchive(_ items: [OverviewNotification]) {
        loadArchiveIfNeeded()
        let merged = ReportCardHistory.merge(live: items, archived: archive)
        guard merged != archive else { return }
        archive = merged
        persistArchive()
    }

    private func markArchiveRead(id: String) {
        loadArchiveIfNeeded()
        guard let index = archive.firstIndex(where: { $0.id == id }),
              !archive[index].read else { return }
        archive[index].read = true
        persistArchive()
    }

    var channelUp: Bool? {
        hermesChannelUp ?? snapshot?.hermesUp
    }

    var statusLine: String {
        OverviewStatusLine.resolve(
            channelUp: channelUp,
            pendingApprovals: snapshot?.pendingApprovals ?? 0
        )
    }

    var statusTone: OverviewStatusLine.Tone {
        OverviewStatusLine.tone(
            channelUp: channelUp,
            pendingApprovals: snapshot?.pendingApprovals ?? 0
        )
    }

    var badgeCount: Int {
        OverviewBadge.count(snapshot: snapshot)
    }

    func poll(appState: AppState) async {
        while !Task.isCancelled {
            await refresh(appState: appState)
            // 通知账本随探活同轮拉取：回前台即刷新、
            // 前台每 30 秒一轮，不再只靠聊天页快照变化
            // 间接触发（停在动态/目标格时失败通知也要到）
            await loadNotifications(appState: appState)
            try? await Task.sleep(for: .seconds(30))
        }
    }

    func refresh(appState: AppState) async {
        guard !isRefreshing else { return }
        guard appState.phase == .connected, let config = appState.config else {
            snapshot = nil
            hermesChannelUp = nil
            liveness = ConnectionLiveness()
            updateConnectionStatus(in: appState) {
                $0.markNotConnected(at: Date())
            }
            return
        }
        if appState.isDemo {
            snapshot = OverviewSnapshot(
                hermesUp: true, activeSessions: 0, pendingApprovals: 0,
                unreadNotifications: 0,
                generatedAt: SharedFormatterPool.shared.formatISO8601()
            )
            liveness.recordSuccess()
            hermesChannelUp = true
            updateConnectionStatus(in: appState) {
                $0.probeSucceeded(at: Date())
            }
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        await probeChannel(appState: appState, config: config)
        let unreadCount = notifications.filter { !$0.read }.count
        snapshot = OverviewSnapshot(
            hermesUp: hermesChannelUp ?? true,
            activeSessions: appState.sessionLedger.visibleSessions.count,
            pendingApprovals: notifications.filter {
                $0.kind == "approval_pending" && !$0.read
            }.count,
            unreadNotifications: unreadCount,
            generatedAt: SharedFormatterPool.shared.formatISO8601()
        )
    }

    private func probeChannel(
        appState: AppState, config: ServerConfig
    ) async {
        var failuresThisRound = 0
        updateConnectionStatus(in: appState) {
            $0.beginProbe(at: Date())
        }
        while true {
            do {
                let health = try await appState.client.health(config: config)
                guard ServiceHealth.from(health: health) == .up else {
                    throw HermesError.healthCheckFailed(status: 200)
                }
                liveness.recordSuccess()
                hermesChannelUp = true
                updateConnectionStatus(in: appState) {
                    $0.probeSucceeded(at: Date())
                }
                return
            } catch {
                if Task.isCancelled { return }
                failuresThisRound += 1
                let verdict = liveness.recordFailure()
                updateConnectionStatus(in: appState) {
                    $0.probeFailed(
                        attempt: failuresThisRound,
                        reason: ConnectionSelfCheckStore.classify(error).reasonText,
                        settledOffline: verdict == false,
                        at: Date()
                    )
                }
                if verdict == false {
                    hermesChannelUp = false
                    return
                }
                let wait = RetryBackoff.delay(
                    afterFailure: failuresThisRound,
                    base: 1.0, cap: 4.0,
                    jitterUnit: Double.random(in: 0...1)
                )
                if wait > 0 {
                    try? await Task.sleep(for: .seconds(wait))
                }
                if Task.isCancelled { return }
            }
        }
    }

    private func updateConnectionStatus(
        in appState: AppState,
        _ mutate: (inout ConnectionStatus) -> Void
    ) {
        var next = appState.connectionStatus
        mutate(&next)
        if next != appState.connectionStatus {
            appState.connectionStatus = next
        }
    }

    func noteBusinessSuccess(appState: AppState) {
        liveness.recordSuccess()
        if hermesChannelUp != true {
            hermesChannelUp = true
        }
        updateConnectionStatus(in: appState) {
            $0.probeSucceeded(at: Date())
        }
    }

    func loadNotifications(
        appState: AppState,
        foregroundServerSessionID: String? = nil,
        userSessionIDs: Set<String> = []
    ) async {
        let scope = ServerStorageScope.shared.activeHash
        notificationsFailed = false
        demoMode = appState.isDemo
        guard let sourceConfig = appState.config else {
            notifications = []
            notificationsLoaded = true
            notificationsFailed = true
            return
        }
        if appState.isDemo {
            notifications = []
            notificationsLoaded = true
            return
        }
        guard !isLoadingNotifications else { return }
        isLoadingNotifications = true
        defer { isLoadingNotifications = false }
        loadArchiveIfNeeded()
        let readIDs = Set(archive.filter(\.read).map(\.id))
        var briefings: [OverviewNotification] = []
        var briefingsOK = false
        do {
            let listing = try await appState.performAdmin { client, config in
                let root = try await HermesWorkspaceRoot.resolve(using: client, config: config)
                let briefingsPath = root.isEmpty ? "briefings" : "\(root)/briefings"
                return try await client.files(config: config, path: briefingsPath)
            }
            guard appState.config == sourceConfig else { return }
            let mdFiles = listing.entries
                .filter { !$0.isDirectory && $0.name.lowercased().hasSuffix(".md") }
                .sorted { ($0.mtime ?? 0) > ($1.mtime ?? 0) }
                .prefix(20)
            let formatter = ISO8601DateFormatter()
            briefings = mdFiles.map { entry in
                let id = "briefing:\(entry.path)"
                let title = entry.name.replacingOccurrences(of: ".md", with: "")
                let createdAt: String
                if let mtime = entry.mtime {
                    createdAt = formatter.string(from: Date(timeIntervalSince1970: mtime))
                } else {
                    createdAt = formatter.string(from: Date())
                }
                return OverviewNotification(
                    id: id,
                    kind: "briefing",
                    title: title,
                    body: L10n.string("工作区简报已生成，可在「动态」或「资源库」查看全文。"),
                    createdAt: createdAt,
                    read: readIDs.contains(id),
                    refId: entry.path
                )
            }
            briefingsOK = true
        } catch {
            briefingsOK = false
        }
        // 服务端账本：旧服无 /api/notifications 时只降级
        // 为简报单源，不把通知页打成失败态
        var ledger: [OverviewNotification] = []
        var ledgerOK = false
        do {
            let response = try await appState.performAdmin { client, config in
                try await client.serverNotifications(config: config)
            }
            guard appState.config == sourceConfig else { return }
            ledger = response.notifications.map(\.overviewNotification)
            ledgerOK = true
        } catch {
            ledgerOK = false
        }
        guard appState.config == sourceConfig else { return }
        if !briefingsOK && !ledgerOK {
            if !notificationsLoaded {
                installLoadedNotifications([])
            }
            notificationsLoaded = true
            notificationsFailed = true
            return
        }
        // 合并去重：同 id 以账本为准（已读真值在服务端），
        // 按创建时间倒序；本地已读存档只兜简报与旧条目
        var byID: [String: OverviewNotification] = [:]
        for item in briefings { byID[item.id] = item }
        for item in ledger {
            var merged = item
            if readIDs.contains(item.id) { merged.read = true }
            byID[item.id] = merged
        }
        let loaded = byID.values.sorted {
            $0.createdAt > $1.createdAt
        }
        installLoadedNotifications(loaded)
        notificationsLoaded = true
        notificationsFailed = false
        absorbIntoArchive(notifications)
        syncUnreadSnapshot()
        await NotificationTierAlerter.consume(items: notifications, scope: scope)
    }

    /// 全部已读：按历史面（现行∪存档）清未读——
    /// 面板列表读的是 historyNotifications，不能只扫
    /// 现行窗口；archive 为 ObservationIgnored，写完
    /// 必须碰一下被观察的 notifications 才会重绘。
    func markAllRead(appState: AppState) async -> Bool {
        let pending = historyNotifications.filter { !$0.read }.map(\.id)
        guard !pending.isEmpty else { return true }
        for id in pending {
            _ = applyLocalRead(id: id)
            if !appState.isDemo { markArchiveRead(id: id) }
        }
        pokeNotificationObservation()
        syncUnreadSnapshot()
        await writeBackLedgerRead(appState: appState, ids: pending)
        return true
    }

    /// 账本条目（hub:<id>）已读回写服务端，网页中枢
    /// 与 App 同消；失败不回滚本地（下轮拉取以服务端
    /// 为准会如实恢复未读，不假装已同步）
    private func writeBackLedgerRead(
        appState: AppState, ids: [String]
    ) async {
        let ledgerIDs = ids.compactMap { id -> Int? in
            guard id.hasPrefix("hub:") else { return nil }
            return Int(id.dropFirst(4))
        }
        guard !ledgerIDs.isEmpty, !appState.isDemo else { return }
        _ = try? await appState.performAdmin { client, config in
            try await client.markServerNotificationsRead(
                config: config, ids: ledgerIDs
            )
        }
    }

    @discardableResult
    func applyLocalRead(id: String) -> Bool {
        guard let index = notifications.firstIndex(where: { $0.id == id }),
              !notifications[index].read else { return false }
        // 整组替换，避免数组元素原地改写漏触发 Observation
        var next = notifications
        next[index].read = true
        notifications = next
        if var current = snapshot, current.unreadNotifications > 0 {
            current.unreadNotifications -= 1
            snapshot = current
        }
        return true
    }

    func installLoadedNotifications(_ loaded: [OverviewNotification]) {
        notifications = loaded
    }

    func markRead(appState: AppState, id: String) async {
        let touchedLive = applyLocalRead(id: id)
        if !appState.isDemo {
            markArchiveRead(id: id)
        }
        // 仅存档里的条目：applyLocalRead 是 no-op，
        // 必须主动 poke，否则历史面未读数不动
        if !touchedLive {
            pokeNotificationObservation()
            syncUnreadSnapshot()
        }
        await writeBackLedgerRead(appState: appState, ids: [id])
    }

    private func pokeNotificationObservation() {
        notifications = Array(notifications)
    }

    private func syncUnreadSnapshot() {
        guard var current = snapshot else { return }
        let unread = historyNotifications.filter { !$0.read }.count
        guard current.unreadNotifications != unread else { return }
        current.unreadNotifications = unread
        snapshot = current
    }
}

@MainActor
enum ChatSessionScope {
    static func userSessionIDs(from context: ModelContext) -> Set<String> {
        let threads = (try? context.fetch(FetchDescriptor<ChatThread>())) ?? []
        return Set(threads.compactMap(\.serverSessionID).filter { !$0.isEmpty })
    }
}
