import Foundation
import os

/// 跨平台统一网络传输底座（iOS OneDayApp 与 macOS OneDayMac 共用）：
/// - 统一 HTTP/2 连接池与共享 Cookie 存储，杜绝各业务 Client / View 各自创建孤立 `URLSession`；
/// - 基于 `OSAllocatedUnfairLock` 实现 Swift 6 严格并发安全的状态与回调管理；
/// - 内置 `OneDayTelemetry` 性能区间打点与通道可达性回执。
public final class OneDayHTTPTransport: Sendable {
    public static let shared = OneDayHTTPTransport()

    /// 统一短请求会话（标准 API 与桥请求共用同一连接池与共享 Cookie）
    public let standardSession: URLSession
    /// 统一长连接/流式会话（SSE 与流式生成专用，600s 空闲超时，不等待连通）
    public let streamSession: URLSession
    /// 统一静态资源会话（品牌图标、远端头像等外链资源，带系统缓存与短超时）
    public let assetSession: URLSession

    private let callbackState = OSAllocatedUnfairLock<(@Sendable () -> Void)?>(initialState: nil)
    private let authRejectedState = OSAllocatedUnfairLock<(@Sendable (_ endpoint: String) -> Void)?>(initialState: nil)
    private static let logger = Logger(
        subsystem: "site.didichou.oneday",
        category: "network"
    )

    public var onTransportSuccess: (@Sendable () -> Void)? {
        get { callbackState.withLock { $0 } }
        set { callbackState.withLock { $0 = newValue } }
    }

    /// 全局网关鉴权失效拦截回调（大厂统一 Auth Circuit Breaker）：
    /// 任一 Bearer 网关通道（聊天流 / Run 提交 / 能力发现 / 审批等）确认收到
    /// Hermes 自身鉴权拒绝（非上游模型商错误）时触发，由 AppState 统一熔断登出。
    public var onGatewayAuthRejected: (@Sendable (_ endpoint: String) -> Void)? {
        get { authRejectedState.withLock { $0 } }
        set { authRejectedState.withLock { $0 = newValue } }
    }

    public func notifyGatewayAuthRejected(endpoint: String) {
        Self.logger.warning("Gateway auth rejected on endpoint=\(endpoint, privacy: .public)")
        authRejectedState.withLock { $0 }?(endpoint)
    }

    private init() {
        standardSession = Self.makeSession(timeout: 30, waitsForConnectivity: true)
        streamSession = Self.makeSession(timeout: 600, waitsForConnectivity: false)
        let assetConfig = URLSessionConfiguration.default
        assetConfig.timeoutIntervalForRequest = 12
        assetConfig.timeoutIntervalForResource = 20
        assetConfig.requestCachePolicy = .returnCacheDataElseLoad
        assetConfig.waitsForConnectivity = false
        assetSession = URLSession(configuration: assetConfig)
    }

    public static func makeSession(
        timeout: TimeInterval,
        waitsForConnectivity: Bool = false,
        delegate: URLSessionDelegate? = nil
    ) -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.httpCookieStorage = .shared
        configuration.httpShouldSetCookies = true
        configuration.httpCookieAcceptPolicy = .always
        configuration.timeoutIntervalForRequest = timeout
        configuration.waitsForConnectivity = waitsForConnectivity
        if let delegate {
            return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        }
        return URLSession(configuration: configuration)
    }

    /// 统一 HTTP 执行入口：自动注入 X-Request-ID 链路追踪、记录性能区间、
    /// 输出结构化 OSLog 错误诊断并在非 `/health` 响应时触发通道可达回调。
    public func performHTTP(
        _ request: URLRequest,
        using customSession: URLSession? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        let activeSession = customSession ?? standardSession
        var tracedRequest = request
        let requestID: String
        if let existing = tracedRequest.value(forHTTPHeaderField: "X-Request-ID"),
           !existing.isEmpty {
            requestID = existing
        } else {
            requestID = UUID().uuidString.lowercased()
            tracedRequest.setValue(requestID, forHTTPHeaderField: "X-Request-ID")
        }
        let method = tracedRequest.httpMethod ?? "GET"
        let path = tracedRequest.url?.path ?? "/"
        let startedAt = ContinuousClock.now
        let span = OneDayTelemetry.beginNetworkSpan(method: method, path: path)

        do {
            let (data, response) = try await activeSession.data(for: tracedRequest)
            guard let http = response as? HTTPURLResponse else {
                OneDayTelemetry.endNetworkSpanFailed(span, errorDescription: "NonHTTPResponse")
                Self.logger.error("HTTP non-response method=\(method, privacy: .public) path=\(path, privacy: .public) rid=\(requestID, privacy: .public)")
                throw URLError(.badServerResponse)
            }
            let elapsed = startedAt.duration(to: .now)
            let durationMs = Int(elapsed.components.seconds * 1000)
                + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
            OneDayTelemetry.endNetworkSpan(span, statusCode: http.statusCode, durationMs: durationMs)
            if !(200...299).contains(http.statusCode) {
                Self.logger.notice(
                    "HTTP \(http.statusCode) \(method, privacy: .public) \(path, privacy: .public) \(durationMs)ms rid=\(requestID, privacy: .public)"
                )
            }
            if path != "/health" {
                onTransportSuccess?()
            }
            return (data, http)
        } catch {
            OneDayTelemetry.endNetworkSpanFailed(span, errorDescription: String(describing: type(of: error)))
            Self.logger.error(
                "HTTP failed \(method, privacy: .public) \(path, privacy: .public) err=\(error.localizedDescription, privacy: .public) rid=\(requestID, privacy: .public)"
            )
            throw error
        }
    }

    /// 统一外链静态资源拉取（用于品牌 Logo / 技能图标等，走独立 `assetSession`，不污染业务 Cookie）
    public func fetchAssetData(from url: URL) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.cachePolicy = .returnCacheDataElseLoad
        let (data, response) = try await assetSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (data, http)
    }
}

// MARK: - 物理沙箱级服务器存储隔离（Scoped Storage）

/// 大厂多服务器 / 多工作区物理隔离底座：
/// 按规范化服务器地址的稳定 64 位 FNV-1a 哈希划分独立 Caches 与 ApplicationSupport 子目录，
/// 彻底消除不同服务器之间缩略图、聊天文件、文件库快照等磁盘缓存互相污染。
public final class ServerStorageScope: Sendable {
    public static let shared = ServerStorageScope()

    private static let defaultsKey = "oneday.activeServerStorageHash"
    private let hashLock: OSAllocatedUnfairLock<String>

    private init() {
        let initial = UserDefaults.standard.string(forKey: Self.defaultsKey) ?? "default"
        hashLock = OSAllocatedUnfairLock(initialState: initial.isEmpty ? "default" : initial)
    }

    /// 当前激活服务器的目录命名空间（如 `s_8f3a1c...`）
    public var activeHash: String {
        hashLock.withLock { $0 }
    }

    /// 切换激活服务器命名空间（连接落盘 / 启动恢复时调用）
    public func activate(baseURL: String) {
        let next = Self.serverHash(for: baseURL)
        hashLock.withLock { $0 = next }
        UserDefaults.standard.set(next, forKey: Self.defaultsKey)
    }

    /// 计算服务器规范化地址的稳定哈希（跨进程、跨版本恒定，不依赖 CryptoKit）
    public static func serverHash(for baseURL: String) -> String {
        let normalized = baseURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .lowercased()
        guard !normalized.isEmpty else { return "default" }
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in normalized.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return "s_" + String(hash, radix: 16)
    }

    /// 当前服务器专属 Caches 子目录：`Caches/Servers/<hash>/<subdirectory>`
    public func cachesDirectory(subdirectory: String) -> URL {
        let root = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask
        )[0]
        return root
            .appendingPathComponent("Servers", isDirectory: true)
            .appendingPathComponent(activeHash, isDirectory: true)
            .appendingPathComponent(subdirectory, isDirectory: true)
    }

    /// 当前服务器专属 ApplicationSupport 子目录：`ApplicationSupport/Servers/<hash>/<subdirectory>`
    public func applicationSupportDirectory(subdirectory: String) -> URL {
        let root = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask
        )[0]
        return root
            .appendingPathComponent("Servers", isDirectory: true)
            .appendingPathComponent(activeHash, isDirectory: true)
            .appendingPathComponent(subdirectory, isDirectory: true)
    }

    /// 清理指定服务器的全部磁盘缓存目录（切换或卸载旧服数据时调用）
    public func purgeCaches(forBaseURL baseURL: String) {
        let targetHash = Self.serverHash(for: baseURL)
        let root = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask
        )[0]
        let dir = root
            .appendingPathComponent("Servers", isDirectory: true)
            .appendingPathComponent(targetHash, isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
    }

    /// 清理历史遗留的全局未隔离共享缓存目录（切服时调用，防止旧版残留串数据）
    public func purgeLegacySharedCaches() {
        let fm = FileManager.default
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        for name in ["FileThumbnails", "ChatFileCache", "LibraryListSnapshot-v1.json"] {
            let url = caches.appendingPathComponent(name)
            if fm.fileExists(atPath: url.path) {
                try? fm.removeItem(at: url)
            }
        }
    }
}
