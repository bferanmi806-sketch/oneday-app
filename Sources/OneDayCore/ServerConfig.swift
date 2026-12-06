import CryptoKit
import Foundation

/// 用户在连接页填入的服务器地址归一化与端点拼装。
///
/// 归一化规则（连接页「测试并连接」前先行，单测覆盖）：
/// - 去首尾空白；未写协议时补 https://；
/// - 只保留 scheme / host / port / path，去掉 query 与 fragment；
/// - 去掉 path 尾斜杠，根地址形如 https://your-hermes.example.com；
/// - host 为空、协议非 http/https、无法解析 → 返回 nil（连接页报
///   「服务器地址看起来不对」）。
public struct ServerConfig: Equatable, Sendable {
    /// 归一化后的根地址字符串（无尾斜杠）
    public let baseString: String
    /// 登录账号（可选）：密码登录时填入，重连/重登时回显
    public var username: String?

    public init?(rawInput: String) {
        var text = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") {
            text = "https://" + text
        }
        guard var components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty else {
            return nil
        }
        components.query = nil
        components.fragment = nil
        var path = components.path
        while path.hasSuffix("/") {
            path.removeLast()
        }
        components.path = path
        guard let normalized = components.string else { return nil }
        baseString = normalized
    }

    /// 只折叠协议、主机和默认端口。工作区路径和账号保持大小写。
    /// Hermes 本体分端口部署（仪表盘 19119/网关 18642、
    /// 9119/8642）时，网关端口归一到仪表盘端口：用户
    /// 填任一端口，本地账号与数据命名空间都一致。
    public var canonicalAddress: String {
        guard var address = URLComponents(string: baseString) else { return baseString }
        address.scheme = address.scheme?.lowercased()
        address.host = address.host?.lowercased()
        if (address.scheme == "https" && address.port == 443) || (address.scheme == "http" && address.port == 80) {
            address.port = nil
        }
        if let port = address.port,
           let dashboard = Self.dashboardPort(forGatewayPort: port) {
            address.port = dashboard
        }
        return address.string ?? baseString
    }

    private static func dashboardPort(forGatewayPort port: Int) -> Int? {
        switch port {
        case 18642: return 19119
        case 8642: return 9119
        default: return nil
        }
    }

    private static func gatewayPort(forDashboardPort port: Int) -> Int? {
        switch port {
        case 19119: return 18642
        case 9119: return 8642
        default: return nil
        }
    }

    private enum Surface { case dashboard, gateway }

    private func surfaceURL(_ path: String, surface: Surface) -> URL {
        guard var components = URLComponents(string: baseString),
              let port = components.port else {
            return URL(string: baseString + path)!
        }
        switch surface {
        case .gateway:
            if let gateway = Self.gatewayPort(forDashboardPort: port) {
                components.port = gateway
            }
        case .dashboard:
            if let dashboard = Self.dashboardPort(forGatewayPort: port) {
                components.port = dashboard
            }
        }
        // 分端口本体按根地址部署；同源反代与未知端口
        // 不改端口，只在已知端口对内互换。
        let prefix = components.path == "/" ? "" : components.path
        components.path = prefix + path
        components.query = nil
        components.fragment = nil
        return components.url ?? URL(string: baseString + path)!
    }

    public func localAccountID(gatewayKey: String) -> String {
        let name = username?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let principal = name.isEmpty ? "key\u{0}\(gatewayKey.trimmingCharacters(in: .whitespacesAndNewlines))" : "user\u{0}\(name)"
        let digest = SHA256.hash(data: Data("\(canonicalAddress)\u{0}\(principal)".utf8))
        return "account_" + digest.map { String(format: "%02x", $0) }.joined()
    }

    public var baseURL: URL {
        // baseString 由 URLComponents 拼成，恒可解析
        URL(string: baseString)! // swiftlint:disable:this force_unwrapping
    }

    /// 显示用 host（如 your-hermes.example.com）
    public var host: String {
        URLComponents(string: baseString)?.host ?? baseString
    }

    /// 由根地址拼端点：path 以 / 开头，如 /health、/v1/models。
    /// 已知 Hermes 分端口对自动分流：/health、/v1/*
    /// 去网关端口，/auth/* 与 /api/* 去仪表盘端口；
    /// 生产同源域名与未知端口保持原样。/api/sessions*
    /// 默认仪表盘面，网关写口须显式走 gatewayEndpoint。
    public func endpoint(_ path: String) -> URL {
        let clean = path.hasPrefix("/") ? path : "/" + path
        if clean == "/health" || clean.hasPrefix("/health/")
            || clean == "/v1" || clean.hasPrefix("/v1/") {
            return surfaceURL(clean, surface: .gateway)
        }
        return surfaceURL(clean, surface: .dashboard)
    }

    /// 显式网关面端点（/api/sessions 建行、模型切换等
    /// Bearer 写口）：分端口时去网关端口，同源不变。
    public func gatewayEndpoint(_ path: String) -> URL {
        let clean = path.hasPrefix("/") ? path : "/" + path
        return surfaceURL(clean, surface: .gateway)
    }

    /// 服务端文件部件 download_url 的绝对化（文件发送
    /// 契约）：服务端只下发相对地址（/api/files/stream
    /// ?ticket=…，无 scheme/host），相对地址直接喂
    /// URLSession 必 -1002，须先按本配置拼成绝对地址。
    /// 已是 http(s) 绝对地址的原样返回；相对地址拆
    /// path＋query——path 走 gatewayEndpoint（分端口自
    /// 动落网关面），query 原样保留（ticket 是不透明
    /// 串，不经 queryItems 重编码）；拼不出带 host 的
    /// 绝对地址返回 nil，调用方须置明确失败态，不许
    /// 静默吞、更不许拿相对地址硬发请求。
    public func absoluteFileURL(from url: URL) -> URL? {
        if let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https",
           url.host != nil {
            return url
        }
        let path = url.path
        guard !path.isEmpty else { return nil }
        var components = URLComponents(
            url: gatewayEndpoint(path), resolvingAgainstBaseURL: false
        )
        if let query = URLComponents(
            url: url, resolvingAgainstBaseURL: false
        )?.percentEncodedQuery, !query.isEmpty {
            components?.percentEncodedQuery = query
        }
        guard let resolved = components?.url, resolved.host != nil else {
            return nil
        }
        return resolved
    }
}
