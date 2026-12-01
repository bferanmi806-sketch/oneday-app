import Foundation

/// 反馈工单状态同步（2026-12-02 反馈闭环最小版）：
/// 本机留底（FeedbackHistoryStore）是唯一真源，本
/// 文件只负责「拉服务端状态 → 纯函数对账 → 落盘」。
/// 服务端契约（主线定死）：GET <反馈端点>/feedback/
/// status?id=<工单号> → `{id, status, updated_at}`，
/// status ∈ received|fixed|closed；查无此单 404。
/// 404/离线/解码失败一律按「未知」处理：留底状态不
/// 变、页面以 lastStatus 兜底显示（出生值 received
/// ＝已收到），绝不报错、绝不把单标成异常。
enum FeedbackStatusSync {

    /// 一次状态推进（供横幅呈现）：只收推进到
    /// fixed/closed 的变化，received 恒定不报
    struct Change: Equatable, Sendable {
        let ticketID: String
        let newStatus: FeedbackTicketStatus
    }

    struct Outcome: Equatable, Sendable {
        let entries: [FeedbackHistoryEntry]
        let changes: [Change]
    }

    /// 待刷新名单：未关闭（received/fixed）的工单号；
    /// closed 是终态、不再问服务端
    static func refreshableIDs(
        from entries: [FeedbackHistoryEntry]
    ) -> [String] {
        entries.filter { !$0.lastStatus.isClosed }.map(\.ticketID)
    }

    /// 纯对账：fetched 只含成功拿到的状态（404/失败
    /// 的单不入字典＝保持留底原状）。状态与留底相同
    /// → 条目逐字不变、不产生 change、不置未读标记
    /// （「状态未变不重复落通知」的钉点在此）。
    static func apply(
        entries: [FeedbackHistoryEntry],
        fetched: [String: FeedbackTicketStatus]
    ) -> Outcome {
        var changes: [Change] = []
        let updated = entries.map { entry -> FeedbackHistoryEntry in
            guard !entry.lastStatus.isClosed,
                  let remote = fetched[entry.ticketID],
                  remote != entry.lastStatus
            else { return entry }
            var next = entry
            next.lastStatus = remote
            if remote == .fixed || remote == .closed {
                next.hasUnseenStatusChange = true
                changes.append(
                    Change(ticketID: entry.ticketID, newStatus: remote)
                )
            }
            return next
        }
        return Outcome(entries: updated, changes: changes)
    }

    /// 用户已确认状态变化（点掉横幅）：只清未读标记，
    /// 状态本身保留
    static func acknowledge(
        entries: [FeedbackHistoryEntry]
    ) -> [FeedbackHistoryEntry] {
        entries.map { entry in
            guard entry.hasUnseenStatusChange else { return entry }
            var next = entry
            next.hasUnseenStatusChange = false
            return next
        }
    }
}

/// 状态端点客户端：只读 GET，无鉴权（工单号本身即
/// 凭据，与提交端点同源同配置）
enum FeedbackStatusClient {
    private struct StatusResponse: Decodable {
        let id: String?
        let status: String?
        let updated_at: String?
    }

    /// 拉单张工单状态；404 及其它任何失败回 nil
    /// （未知），由 FeedbackStatusSync 兜底
    static func fetchStatus(
        ticketID: String,
        baseURL: URL,
        session: URLSession = .shared
    ) async -> FeedbackTicketStatus? {
        var components = URLComponents(
            url: baseURL.appendingPathComponent("feedback/status"),
            resolvingAgainstBaseURL: false
        )
        components?.queryItems = [
            URLQueryItem(name: "id", value: ticketID)
        ]
        guard let url = components?.url else { return nil }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 12
        request.setValue("OneDay-iOS", forHTTPHeaderField: "X-OneDay-Client")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  http.statusCode == 200,
                  let decoded = try? JSONDecoder().decode(
                      StatusResponse.self, from: data
                  ),
                  let raw = decoded.status
            else { return nil }
            return FeedbackTicketStatus(rawValue: raw)
        } catch {
            return nil
        }
    }
}

/// 编排：读留底 → 逐单拉状态 → 对账 → 有变才落盘。
/// 端点未配置（endpointURL 为 nil）时原样返回、不
/// 发请求
@MainActor
enum FeedbackStatusService {
    static func refresh(
        entries: [FeedbackHistoryEntry]
    ) async -> FeedbackStatusSync.Outcome {
        let ids = FeedbackStatusSync.refreshableIDs(from: entries)
        guard !ids.isEmpty, let baseURL = FeedbackEndpointConfig.endpointURL
        else {
            return FeedbackStatusSync.Outcome(entries: entries, changes: [])
        }
        var fetched: [String: FeedbackTicketStatus] = [:]
        for id in ids {
            if let status = await FeedbackStatusClient.fetchStatus(
                ticketID: id, baseURL: baseURL
            ) {
                fetched[id] = status
            }
        }
        let outcome = FeedbackStatusSync.apply(
            entries: entries, fetched: fetched
        )
        if outcome.entries != entries {
            FeedbackHistoryStore.save(outcome.entries)
        }
        return outcome
    }
}
