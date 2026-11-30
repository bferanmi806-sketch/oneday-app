import Foundation
import OneDayCore

/// 会话供给单门面（大厂口径）：业务只问「会话行在不在 / 如何分支」，
/// 不许再自己挑 performAdmin / performGateway / Bearer / cookie。
///
/// ## 双面事实（Hermes 源码＋公网 nginx 实测）
/// - **Gateway Bearer（:8642）**：`/v1/*`；源码里还有
///   `POST /api/sessions`、`…/fork`、`…/model`、`…/chat`——
///   公网若 nginx 只把 `/api/*` 打到 Dashboard，这些会是 401/404/405。
/// - **Dashboard cookie（:9119）**：`GET/PATCH/DELETE /api/sessions*`、
///   `POST /api/sessions/import`（唯一可靠的「落会话行」写口，空 messages 亦可）。
///
/// ## 统一策略
/// - 确保会话存在 / 分支克隆 → **一律 import**（cookie）
/// - 模型重锁 → 尽力 Bearer，失败不挡发送（逐请求 model 仍有效）
enum HermesSessionProvisioner {
    /// 确保服务端存在 `id` 会话行；`seed` 空则只落行（可带 model 锁）。
    static func ensureSessionRow(
        appState: AppState,
        id: String,
        title: String?,
        model: String?,
        seed: [SeedEntry],
        expectedRevision: Int
    ) async throws {
        let body = SideChatLink.importSessionBody(
            id: id,
            title: title,
            model: model,
            messages: seed,
            lockUpdatedAt: Date().timeIntervalSince1970
        )
        try await appState.performAdmin { client, config in
            try await client.importServerSession(
                config: config,
                requestID: SideChatLink.seedRequestID(
                    sessionID: id, messages: seed
                ),
                expectedRevision: expectedRevision,
                sessionBody: body
            )
        }
        ChatDiagTrace.record(
            "会话供给 import 落行 id=\(id) seed=\(seed.count) model=\(model ?? "nil")"
        )
    }

    /// 分支克隆：Dashboard 可靠路径——读源消息 → import 新 id。
    /// 不走网关 `POST …/fork`（公网常 404）。
    static func forkSession(
        appState: AppState,
        sourceID: String,
        title: String?
    ) async throws -> ServerSession {
        let newID = "oneday-fork-\(UUID().uuidString.lowercased())"
        let (messages, source): ([SessionMessage], ServerSession?) =
            try await appState.performAdmin { client, config in
                let msgs = try await client.sessionMessages(
                    config: config, id: sourceID
                )
                let src = try? await client.serverSession(
                    config: config, id: sourceID
                )
                return (msgs, src)
            }
        let seeds = SideChatLink.seedTranscript(
            from: messages.map {
                SeedEntry(
                    role: $0.role,
                    content: $0.content,
                    timestamp: $0.timestamp
                )
            }
        )
        let forkTitle = title
            ?? source?.serverTitle.map { "\($0)（分支）" }
        try await ensureSessionRow(
            appState: appState,
            id: newID,
            title: forkTitle,
            model: source?.model,
            seed: seeds,
            expectedRevision: 0
        )
        let created = try await appState.performAdmin { client, config in
            try await client.serverSession(config: config, id: newID)
        }
        ChatDiagTrace.record(
            "会话分支 import 落成 from=\(sourceID) to=\(newID) msgs=\(seeds.count)"
        )
        return created
    }

    /// 会话模型重锁：源码在网关面；公网常不可达。尽力 Bearer，失败不抛给发送链。
    @discardableResult
    static func tryRelockModel(
        appState: AppState,
        sessionID: String,
        model: String
    ) async -> Bool {
        do {
            try await appState.performGateway { client, config, apiKey in
                try await client.updateServerSessionModel(
                    config: config, apiKey: apiKey,
                    id: sessionID, model: model
                )
            }
            return true
        } catch {
            // cookie 打 Dashboard 也会挂——重锁失败不挡发送（逐请求 model 仍有效）
            ChatDiagTrace.record(
                "会话重锁未达网关 \(sessionID)：\((error as? HermesError)?.diagnosticDetail ?? error.localizedDescription)"
            )
            return false
        }
    }
}
