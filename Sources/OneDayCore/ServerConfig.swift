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
    public var canonicalAddress: String {
        guard var address = URLComponents(string: baseString) else { return baseString }
        address.scheme = address.scheme?.lowercased()
        address.host = address.host?.lowercased()
        if (address.scheme == "https" && address.port == 443) || (address.scheme == "http" && address.port == 80) {
            address.port = nil
        }
        return address.string ?? baseString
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

    /// 由根地址拼端点：path 以 / 开头，如 /health、/v1/models
    public func endpoint(_ path: String) -> URL {
        URL(string: baseString + path)! // swiftlint:disable:this force_unwrapping
    }
}
