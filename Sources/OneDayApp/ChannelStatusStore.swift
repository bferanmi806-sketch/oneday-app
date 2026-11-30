import Foundation
import OneDayCore

/// 频道配对状态店（频道扩展一期）：抽屉频道行与配
/// 对引导页共用的状态读口——状态只来自网关自家记
/// 录的回读（API 直连 B 包起经 Dashboard 原生面
/// /api/messaging/platforms），读不到就报读不到，
/// 绝不在本地猜一个状态出来。演示模式给本地合成
/// 态（Telegram、飞书均未配对，与真机零接入基线
/// 同形），不发网络请求。
@MainActor
@Observable
final class ChannelStatusStore {
    private(set) var statuses: [String: ChannelPlatformStatus] = [:]
    /// Hermes 官方 GET /api/messaging/platforms 原始全量平台列表（不写死、服务端新增自动呈现）
    private(set) var officialPlatforms: [MessagingPlatformEntry] = []
    private(set) var gatewayRunning = false
    private(set) var isLoading = false
    private(set) var loadError: String?

    private let client = ChannelsDirectClient()

    func status(for platform: String) -> ChannelPlatformStatus? {
        statuses[platform]
    }

    func officialPlatform(for id: String) -> MessagingPlatformEntry? {
        officialPlatforms.first { $0.id == id }
    }

/// §416 新鲜度普查豁免：状态面——事实只认 status 现读，凭据写后即回读（判定表见 DESIGN §416）
    func load(appState: AppState) async {
        if appState.isDemo {
            statuses = Self.demoStatuses
            officialPlatforms = Self.demoOfficialPlatforms
            gatewayRunning = true
            loadError = nil
            return
        }
        guard appState.config != nil else {
            loadError = L10n.string("还没有连上服务器")
            return
        }
        isLoading = true
        do {
            let rawResponse = try await appState.performAdmin { hermes, config in
                try await hermes.messagingPlatforms(config: config)
            }
            officialPlatforms = rawResponse.platforms
            let mapped = MessagingStatusMapping.map(rawResponse)
            statuses = Dictionary(
                uniqueKeysWithValues: mapped.statuses.map {
                    (
                        $0.platform,
                        ChannelPlatformStatus(
                            platform: $0.platform, kind: $0.kind, open: $0.open,
                            configured: $0.configured, connected: $0.connected,
                            needsIdentity: $0.needsIdentity, state: $0.state,
                            sessionCount: $0.sessionCount, message: $0.message
                        )
                    )
                }
            )
            gatewayRunning = mapped.gatewayRunning
            loadError = nil
        } catch let error as HermesError {
            loadError = Self.message(
                for: ChannelsDirectClient.bridgeError(
                    for: error, endpoint: L10n.string("频道状态")
                )
            )
        } catch let error as ChannelsBridgeError {
            loadError = Self.message(for: error)
        } catch {
            loadError = L10n.string("频道状态没读下来，请稍后再试")
        }
        isLoading = false
    }

    /// 通用动态模板写口：直接把表单收集到的 env / clearEnv 与启用开关
    /// 写入 Hermes 官方 PUT /api/messaging/platforms/{id} 并触发网关重启。
    func submitDynamicConfig(
        appState: AppState,
        platform: String,
        enabled: Bool,
        env: [String: String],
        clearEnv: [String]
    ) async throws -> ChannelCredentialsReceipt {
        guard appState.config != nil else {
            throw ChannelsBridgeError.failed(
                L10n.string("还没有连上服务器"))
        }
        do {
            try await appState.performAdmin { hermes, config in
                try await hermes.updateMessagingPlatform(
                    config: config,
                    platform: platform,
                    enabled: enabled,
                    env: env,
                    clearEnv: clearEnv
                )
            }
        } catch let error as HermesError {
            throw ChannelsDirectClient.bridgeError(
                for: error, endpoint: L10n.string("频道配对")
            )
        }
        var applyError: String?
        do {
            try await appState.performAdmin { hermes, config in
                try await hermes.gatewayRestart(config: config)
            }
        } catch {
            applyError = L10n.string("即时生效没触发成功，将在网关下次重启时生效")
        }
        await load(appState: appState)
        return ChannelCredentialsReceipt(
            platform: platform,
            configured: enabled,
            state: enabled ? "pending_restart" : "disabled",
            restartRequired: true,
            applyTriggered: applyError == nil,
            applyError: applyError,
            botUsername: nil,
            botName: nil,
            message: applyError == nil
                ? L10n.string("配置已保存，网关正在生效")
                : L10n.string("配置已保存，将在网关下次重启时生效")
        )
    }

    func submitTelegram(
        appState: AppState, token: String, allowedUserIds: [String]?
    ) async throws -> ChannelCredentialsReceipt {
        guard appState.config != nil else {
            throw ChannelsBridgeError.failed(
                L10n.string("还没有连上服务器"))
        }
        let receipt = try await client.submitCredentials(
            appState: appState, platform: "telegram",
            fields: ["botToken": token],
            allowedUserIds: allowedUserIds
        )
        // 保存落定后立刻回读一次状态，让页面与抽屉行
        // 都按网关记录说话（回执的 pending 是流程态，
        // status 才是事实源）
        await load(appState: appState)
        return receipt
    }

    /// 通用凭据提交（二期令牌四家）：字段逐家不同、
    /// 白名单走 fields 内 allowedUsers（顶层
    /// allowedUserIds 的纯数字口径是 Telegram 专用，
    /// 钉钉员工 ID/QQ OpenID/Slack 成员 ID 均非纯数
    /// 字，见令牌批报告 §1.5）。提交后同样立刻回读
    /// 状态，事实只认 status
    func submitCredentials(
        appState: AppState, platform: String,
        fields: [String: String]
    ) async throws -> ChannelCredentialsReceipt {
        guard appState.config != nil else {
            throw ChannelsBridgeError.failed(
                L10n.string("还没有连上服务器"))
        }
        let receipt = try await client.submitCredentials(
            appState: appState, platform: platform,
            fields: fields, allowedUserIds: nil
        )
        await load(appState: appState)
        return receipt
    }

    /// 飞书提交（二期）：字段是应用凭证两项（App ID
    /// ＋App Secret），白名单填的是 open_id——与 TG
    /// 的数字 ID 不同，校验在 App 侧编排层按平台分型
    /// （OneDayCore MessagingCredentialsComposer）
    func submitFeishu(
        appState: AppState, appID: String, appSecret: String,
        allowedUserIds: [String]?
    ) async throws -> ChannelCredentialsReceipt {
        guard appState.config != nil else {
            throw ChannelsBridgeError.failed(
                L10n.string("还没有连上服务器"))
        }
        let receipt = try await client.submitCredentials(
            appState: appState, platform: "feishu",
            fields: ["appId": appID, "appSecret": appSecret],
            allowedUserIds: allowedUserIds
        )
        await load(appState: appState)
        return receipt
    }

    static func message(for error: ChannelsBridgeError) -> String {
        switch error {
        case .noKey, .unauthorized:
            return L10n.string("频道服务还没连上，请稍后再试")
        case .failed(let message):
            return message
        }
    }

    static let demoOfficialPlatforms: [MessagingPlatformEntry] = [
        MessagingPlatformEntry(
            id: "telegram", name: "Telegram", description: "Telegram Bot 接入",
            enabled: false, configured: false, gatewayRunning: true,
            state: "not_configured", errorMessage: nil,
            envVars: [
                MessagingEnvVar(key: "TELEGRAM_BOT_TOKEN", label: "Bot Token", required: true, isSet: false, secret: true),
                MessagingEnvVar(key: "TELEGRAM_ALLOWED_USERS", label: "允许的用户 ID", required: false, isSet: false, secret: false),
            ]
        ),
        MessagingPlatformEntry(
            id: "feishu", name: "飞书", description: "飞书 / Lark 机器人接入",
            enabled: false, configured: false, gatewayRunning: true,
            state: "not_configured", errorMessage: nil,
            envVars: [
                MessagingEnvVar(key: "FEISHU_APP_ID", label: "App ID", required: true, isSet: false, secret: false),
                MessagingEnvVar(key: "FEISHU_APP_SECRET", label: "App Secret", required: true, isSet: false, secret: true),
            ]
        ),
        MessagingPlatformEntry(
            id: "discord", name: "Discord", description: "Discord 机器人接入",
            enabled: false, configured: false, gatewayRunning: true,
            state: "not_configured", errorMessage: nil,
            envVars: [
                MessagingEnvVar(key: "DISCORD_BOT_TOKEN", label: "Bot Token", required: true, isSet: false, secret: true),
            ]
        ),
    ]

    /// 演示合成态：与生产零接入基线同形
    static let demoStatuses: [String: ChannelPlatformStatus] = [
        "telegram": ChannelPlatformStatus(
            platform: "telegram", kind: "token", open: true,
            configured: false, connected: false,
            needsIdentity: false, state: "not_configured",
            sessionCount: 0, message: nil
        ),
        "feishu": ChannelPlatformStatus(
            platform: "feishu", kind: "token", open: true,
            configured: false, connected: false,
            needsIdentity: false, state: "not_configured",
            sessionCount: 0, message: nil
        ),
        "dingtalk": ChannelPlatformStatus(
            platform: "dingtalk", kind: "token", open: true,
            configured: false, connected: false,
            needsIdentity: false, state: "not_configured",
            sessionCount: 0, message: nil
        ),
        "qqbot": ChannelPlatformStatus(
            platform: "qqbot", kind: "token", open: true,
            configured: false, connected: false,
            needsIdentity: false, state: "not_configured",
            sessionCount: 0, message: nil
        ),
        "discord": ChannelPlatformStatus(
            platform: "discord", kind: "token", open: true,
            configured: false, connected: false,
            needsIdentity: false, state: "not_configured",
            sessionCount: 0, message: nil
        ),
        "slack": ChannelPlatformStatus(
            platform: "slack", kind: "token", open: true,
            configured: false, connected: false,
            needsIdentity: false, state: "not_configured",
            sessionCount: 0, message: nil
        ),
    ]
}
