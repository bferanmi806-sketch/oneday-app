import Foundation

/// Hermes 本体密码会话（password管全部）：登录 cookie
/// 下发的 access/refresh 对。access 直接作网关与仪表盘
/// Bearer，refresh 只走 /auth/native/refresh 轮换；本
/// 类型只进 Keychain，不进日志与普通文件。
public struct PasswordSessionTokens: Codable, Equatable, Sendable {
    public let accessToken: String
    public let refreshToken: String
    /// access 过期时刻（epoch 秒）；旧 cookie 无过期时为 nil
    public let expiresAt: Double?
    public let provider: String
    public let userID: String?
    /// 服务端实际下发的 cookie 名（含 __Host-/__Secure-
    /// 前缀或 gateway 后缀），续期后同步 cookie 存储与
    /// 登出整链吊销都按原名回写，不猜裸名。
    public let accessCookieName: String?
    public let refreshCookieName: String?
    public let providerCookieName: String?

    public init(
        accessToken: String,
        refreshToken: String,
        expiresAt: Double? = nil,
        provider: String = "basic",
        userID: String? = nil,
        accessCookieName: String? = nil,
        refreshCookieName: String? = nil,
        providerCookieName: String? = nil
    ) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.provider = provider.isEmpty ? "basic" : provider
        self.userID = userID
        self.accessCookieName = accessCookieName
        self.refreshCookieName = refreshCookieName
        self.providerCookieName = providerCookieName
    }

    public func needsRefresh(
        now: Date = Date(), leeway: TimeInterval = 120
    ) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt <= now.timeIntervalSince1970 + leeway
    }

    public func preservingCookieNames(
        from previous: PasswordSessionTokens?
    ) -> PasswordSessionTokens {
        guard let previous else { return self }
        return PasswordSessionTokens(
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: expiresAt,
            provider: provider,
            userID: userID ?? previous.userID,
            accessCookieName: accessCookieName ?? previous.accessCookieName,
            refreshCookieName: refreshCookieName ?? previous.refreshCookieName,
            providerCookieName: providerCookieName ?? previous.providerCookieName
        )
    }
}
