import Foundation

/// 连接器一键接入策略（客户端单源）：按 Hermes optional-mcps
/// 全量目录的真实鉴权能力分流，避免「目录里一键、点了才炸」。
/// 不改 Hermes 本体。
public enum MCPConnectorConnectPolicy: Sendable {
    /// 一键网页 OAuth（Hermes DCR 通常能起授权页）
    case oneTapOAuth
    /// 无需 OAuth：auth:none 公开远程 MCP，安装后即可测连
    case openInstall
    /// 应用内填个人令牌／密钥后登记（stdio 或带 env）
    case personalAccessToken(PersonalAccessTokenSpec)
    /// 禁止一键 OAuth：对方不支持或限制 DCR
    case blockedOneTap(reason: String)

    public struct PersonalAccessTokenSpec: Sendable, Equatable {
        public let envKey: String
        public let prompt: String
        public let transport: String
        public let command: String
        public let args: [String]

        public init(
            envKey: String,
            prompt: String,
            transport: String = "stdio",
            command: String,
            args: [String]
        ) {
            self.envKey = envKey
            self.prompt = prompt
            self.transport = transport
            self.command = command
            self.args = args
        }
    }

    /// 已知不支持／限制 RFC 7591 动态注册的远程 MCP
    /// （行业实测 + Hermes 实锤：GitHub / Google 系等）
    public static let noDynamicRegistrationNames: Set<String> = [
        "github", "githubcopilot", "github-copilot",
        "slack", "box", "hubspot", "pagerduty", "render",
        "gmail", "google-drive", "google-calendar",
        "google-sheets", "google_drive", "google_calendar",
    ]

    /// DCR 端点存在但对匿名注册常 403／仅白名单
    public static let restrictedDynamicRegistrationNames: Set<String> = [
        "figma", "vercel",
    ]

    /// 需本机可达的 MCP（Hermes 与服务同机才有意义）
    public static let localhostOnlyNames: Set<String> = [
        "unreal-engine",
    ]

    public static func normalizedName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    public static func path(forConnectorName raw: String) -> MCPConnectorConnectPolicy {
        let key = normalizedName(raw)

        if key == "github" || key.contains("github") {
            return .personalAccessToken(
                PersonalAccessTokenSpec(
                    envKey: "GITHUB_PERSONAL_ACCESS_TOKEN",
                    prompt: "GitHub 个人访问令牌（PAT）",
                    command: "npx",
                    args: ["-y", "@modelcontextprotocol/server-github"]
                )
            )
        }

        if noDynamicRegistrationNames.contains(where: { key == $0 || key.contains($0) }) {
            let name = displayHint(for: key)
            return .blockedOneTap(
                reason: "\(name) 的远程 MCP 不支持一键自动授权。请用「自定义连接器」填令牌或密钥接入；App 无法代办服务端 OAuth 客户端登记。"
            )
        }

        // Hermes optional-mcps 里 auth:none 的公开 MCP：直接安装，不走 OAuth
        // 仅精确匹配目录名，避免 microsoft ↔ microsoft-learn 等误伤
        if HermesMCPBrandCatalog.openAuthNames.contains(key) {
            return .openInstall
        }

        if restrictedDynamicRegistrationNames.contains(where: { key == $0 || key.contains($0) }) {
            // 仍允许尝试一键，失败由人话门承接
            return .oneTapOAuth
        }

        return .oneTapOAuth
    }

    /// 一键前风险说明（空＝无需额外警告）
    public static func oneTapCaveat(forConnectorName raw: String) -> String? {
        let key = normalizedName(raw)
        if localhostOnlyNames.contains(key) {
            return "此服务跑在本机（127.0.0.1）。仅当 Hermes 与 Unreal Editor 在同一台机器上时才能连通；远程 Hermes 无法访问你的本机端口。"
        }
        if restrictedDynamicRegistrationNames.contains(where: { key == $0 || key.contains($0) }) {
            let name = displayHint(for: key)
            return "\(name) 对自动 OAuth 注册常有限制，若授权页起不来，请改用「自定义连接器」或联系服务器管理员预先登记客户端。"
        }
        if key == "n8n-official" || key == "n8n" {
            return "请先填写可被 Hermes 访问的 n8n MCP Server URL（通常以 /mcp-server/http 结尾），再完成网页授权。"
        }
        return nil
    }

    public static func allowsOneTapOAuth(forConnectorName raw: String) -> Bool {
        if case .oneTapOAuth = path(forConnectorName: raw) { return true }
        return false
    }

    public static func allowsOpenInstall(forConnectorName raw: String) -> Bool {
        if case .openInstall = path(forConnectorName: raw) { return true }
        return false
    }

    private static func displayHint(for key: String) -> String {
        if let entry = HermesMCPBrandCatalog.entry(for: key) {
            return entry.displayName
        }
        if key.contains("github") { return "GitHub" }
        if key.contains("figma") { return "Figma" }
        if key.contains("vercel") { return "Vercel" }
        if key.contains("slack") { return "Slack" }
        if key.contains("gmail") || key.contains("google") { return "Google" }
        return "该服务"
    }

    /// 详情页／底弹：不可一键 OAuth 时的固定说明
    public func blockedOrTokenHint(displayName: String) -> String {
        switch self {
        case .personalAccessToken(let spec):
            return "\(displayName) 请用个人访问令牌接入（填写 \(spec.envKey)），不走网页 OAuth。"
        case .blockedOneTap(let reason):
            return reason
        case .openInstall:
            return "\(displayName) 无需网页授权，点连接即可安装并测通。"
        case .oneTapOAuth:
            return ""
        }
    }
}
