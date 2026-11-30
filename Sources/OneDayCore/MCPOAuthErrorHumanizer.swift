import Foundation

/// MCP OAuth 失败文案人话门：Hermes 常把运维英文
/// （DCR / RFC 7591 / CLI）塞进 `error` 字段；连接
/// 器弹窗只许出中文引导，不许整段英文上屏。
/// 不改 Hermes 本体，只做客户端呈现裁切。
public enum MCPOAuthErrorHumanizer: Sendable {
    public static func userMessage(
        raw: String?,
        displayName: String
    ) -> String {
        let text = (raw ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        let name = displayName.isEmpty ? "该服务" : displayName

        // GitHub 等：不支持 RFC 7591 动态客户端注册
        // （registration 404）——App 一键授权走不通
        if looksLikeDynamicClientRegistrationFailure(lower) {
            return "\(name) 不支持一键自动授权：对方不提供动态 OAuth 客户端注册，Hermes 拿不到授权页。\n\n可改用「自定义连接器」以个人访问令牌等方式接入；若必须官方 OAuth，需由服务器管理员预先登记客户端——App 无法代办。"
        }

        if lower.contains("invalid_redirect_uri")
            || lower.contains("plaintext http")
            || lower.contains("loopback") {
            return "当前 Hermes 服务器通过 HTTP 地址访问，\(name) 官方 OAuth 强制要求回调使用 HTTPS。\n\n请为 Hermes 配置 HTTPS 公网域名后重试。"
        }
        if lower.contains("already in progress") || lower.contains("409") {
            return "\(name) 的授权流程正在进行中，请稍等片刻后重试。"
        }
        if lower.contains("pre-approved")
            || lower.contains("registration failed")
            || (lower.contains("403") && lower.contains("register"))
            || lower.contains("failed to register oauth client") {
            return "\(name) 拒绝了自动 OAuth 客户端注册（常见于 Figma／Vercel 等白名单策略）。请改用「自定义连接器」，或由服务器管理员预先登记客户端后再试。"
        }
        if lower.contains("timeout") || lower.contains("timed out") {
            return "连接 \(name) 授权服务超时，请检查网络后重试。"
        }
        if lower.contains("authorization received")
            || lower.contains("return to hermes")
            || lower.contains("close this tab") {
            return "\(name) 网页授权已送达 Hermes。请关闭该页返回 App，下拉刷新连接器确认是否已显示「查看」；不要重复点连接。"
        }
        if lower.contains("cancel") {
            return "你已取消 \(name) 授权，连接未生效。若网页其实已显示 Authorization received，请关闭后返回连接器下拉刷新再确认。"
        }
        if text.isEmpty
            || text.contains("{\"error\"")
            || text.contains("Registration failed") {
            return "未能完成 \(name) 授权，请稍后重试。"
        }

        // 已是短中文人话可原样；长英文 / 技术串改通用句
        if text.unicodeScalars.contains(where: isHan),
           text.count <= 160,
           !lower.contains("traceback"),
           !lower.contains("exception") {
            return text
        }
        return "未能完成 \(name) 授权，请稍后重试。"
    }

    public static func looksLikeDynamicClientRegistrationFailure(
        _ lowercased: String
    ) -> Bool {
        if lowercased.contains("automatic client registration")
            || lowercased.contains("dynamic client registration")
            || lowercased.contains("rfc 7591")
            || lowercased.contains("hermes mcp login") {
            return true
        }
        if lowercased.contains("registration request returned")
            && lowercased.contains("404") {
            return true
        }
        if lowercased.contains("client_id")
            && lowercased.contains("client_secret")
            && lowercased.contains("config.yaml") {
            return true
        }
        return false
    }

    private static func isHan(_ scalar: Unicode.Scalar) -> Bool {
        (0x4E00...0x9FFF).contains(Int(scalar.value))
    }
}
