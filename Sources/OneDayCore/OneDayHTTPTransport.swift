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

    public var onTransportSuccess: (@Sendable () -> Void)? {
        get { callbackState.withLock { $0 } }
        set { callbackState.withLock { $0 = newValue } }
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

    /// 统一 HTTP 执行入口：自动记录性能区间、校验 HTTPURLResponse 并在非 `/health` 响应时触发通道可达回调
    public func performHTTP(
        _ request: URLRequest,
        using customSession: URLSession? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        let activeSession = customSession ?? standardSession
        let method = request.httpMethod ?? "GET"
        let path = request.url?.path ?? "/"
        let startedAt = ContinuousClock.now
        let span = OneDayTelemetry.beginNetworkSpan(method: method, path: path)

        do {
            let (data, response) = try await activeSession.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                OneDayTelemetry.endNetworkSpanFailed(span, errorDescription: "NonHTTPResponse")
                throw URLError(.badServerResponse)
            }
            let elapsed = startedAt.duration(to: .now)
            let durationMs = Int(elapsed.components.seconds * 1000)
                + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
            OneDayTelemetry.endNetworkSpan(span, statusCode: http.statusCode, durationMs: durationMs)
            if path != "/health" {
                onTransportSuccess?()
            }
            return (data, http)
        } catch {
            OneDayTelemetry.endNetworkSpanFailed(span, errorDescription: String(describing: type(of: error)))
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
