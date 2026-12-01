import Foundation
import OneDayCore

/// 工作台账客户端（纯原生 Hermes 静默收口，零 `/api/oneday-bridge` 404）：
/// 对话内工具审批已全面走原生 `POST /v1/runs/{run_id}/approval`，
/// 本客户端保留类型签名供旧视图安全降级，不再向已删除的伴生层发请求。
final class LedgerBridgeClient: @unchecked Sendable {
    func list(
        config: ServerConfig, since: Int?
    ) async throws -> LedgerListResponse {
        throw OneDayBridgeError.bridgeMissing
    }

    func summary(
        config: ServerConfig
    ) async throws -> LedgerSummary {
        throw OneDayBridgeError.bridgeMissing
    }

    func detail(
        config: ServerConfig, id: String
    ) async throws -> LedgerItem {
        throw OneDayBridgeError.recordGone
    }

    func threadDetail(
        config: ServerConfig, threadId: String
    ) async throws -> LedgerThreadDetail {
        throw OneDayBridgeError.recordGone
    }

    func agentStatus(
        config: ServerConfig
    ) async throws -> AgentStatusResponse {
        AgentStatusResponse(
            state: "idle",
            label: "就绪",
            since: nil,
            active: 0,
            taskTitle: nil
        )
    }

    func report(
        config: ServerConfig, body: LedgerReportRequest
    ) async throws -> Int {
        0
    }
}

struct AgentStatusResponse: Decodable {
    let state: String
    let label: String
    let since: Double?
    let active: Int
    let taskTitle: String?
}
