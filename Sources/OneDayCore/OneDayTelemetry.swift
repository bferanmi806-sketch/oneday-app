import Foundation
import os

/// 大厂级轻量可观测性底座（零第三方依赖，基于 Apple Unified Logging + OSSignposter）：
/// - 统一 subsystem (`site.didichou.oneday`) 与按域分类的 `Logger`；
/// - 使用 `OSSignposter` 对关键路径（冷启动、网络请求耗时、聊天首字延迟 TTFB）打结构化性能区间，
///   可直接在 Xcode Instruments / MetricKit 中聚合分析。
public enum OneDayTelemetry {
    public static let subsystem = "site.didichou.oneday"

    public static let networkLogger = Logger(subsystem: subsystem, category: "Network")
    public static let chatLogger = Logger(subsystem: subsystem, category: "Chat")
    public static let lifecycleLogger = Logger(subsystem: subsystem, category: "Lifecycle")
    public static let storageLogger = Logger(subsystem: subsystem, category: "Storage")

    private static let signposter = OSSignposter(subsystem: subsystem, category: "PointsOfInterest")

    public static func beginNetworkSpan(method: String, path: String) -> OSSignpostIntervalState {
        let id = signposter.makeSignpostID()
        return signposter.beginInterval("HTTPRequest", id: id, "\(method, privacy: .public) \(path, privacy: .public)")
    }

    public static func endNetworkSpan(
        _ state: OSSignpostIntervalState,
        statusCode: Int,
        durationMs: Int
    ) {
        signposter.endInterval("HTTPRequest", state, "status=\(statusCode) ms=\(durationMs)")
        if durationMs >= 1500 {
            networkLogger.notice("Slow HTTP request: status=\(statusCode, privacy: .public) durationMs=\(durationMs, privacy: .public)")
        }
    }

    public static func endNetworkSpanFailed(
        _ state: OSSignpostIntervalState,
        errorDescription: String
    ) {
        signposter.endInterval("HTTPRequest", state, "error=\(errorDescription, privacy: .public)")
    }

    public static func recordChatTTFB(model: String, ttfbMs: Int) {
        chatLogger.info("Chat TTFB model=\(model, privacy: .public) ttfbMs=\(ttfbMs, privacy: .public)")
        signposter.emitEvent("ChatTTFB", "\(model, privacy: .public) \(ttfbMs)ms")
    }

    public static func recordColdStart(durationMs: Int) {
        lifecycleLogger.info("Cold start ready durationMs=\(durationMs, privacy: .public)")
        signposter.emitEvent("ColdStartReady", "\(durationMs)ms")
    }

    // MARK: - 网络指标与 X-Request-ID 环形缓冲区（System 5: Observability）

    public struct NetworkMetricSample: Sendable, Identifiable {
        public let id: String
        public let method: String
        public let path: String
        public let statusCode: Int?
        public let durationMs: Int
        public let errorDescription: String?
        public let timestamp: Date
    }

    public struct NetworkMetricsSummary: Sendable {
        public let totalRequests: Int
        public let failedRequests: Int
        public let avgDurationMs: Int
        public let p95DurationMs: Int
    }

    private static let metricsBuffer = OSAllocatedUnfairLock<[NetworkMetricSample]>(initialState: [])
    private static let metricsCapacity = 60

    public static func recordNetworkSample(
        requestID: String,
        method: String,
        path: String,
        statusCode: Int?,
        durationMs: Int,
        errorDescription: String? = nil
    ) {
        let sample = NetworkMetricSample(
            id: requestID,
            method: method,
            path: path,
            statusCode: statusCode,
            durationMs: durationMs,
            errorDescription: errorDescription,
            timestamp: Date()
        )
        metricsBuffer.withLock { buffer in
            buffer.append(sample)
            if buffer.count > metricsCapacity {
                buffer.removeFirst(buffer.count - metricsCapacity)
            }
        }
    }

    public static func recentNetworkSamples() -> [NetworkMetricSample] {
        metricsBuffer.withLock { $0 }
    }

    public static func networkMetricsSummary() -> NetworkMetricsSummary {
        let samples = metricsBuffer.withLock { $0 }
        guard !samples.isEmpty else {
            return NetworkMetricsSummary(totalRequests: 0, failedRequests: 0, avgDurationMs: 0, p95DurationMs: 0)
        }
        let failed = samples.filter { sample in
            if sample.errorDescription != nil { return true }
            guard let code = sample.statusCode else { return true }
            return !(200...299).contains(code)
        }.count
        let sortedDurations = samples.map(\.durationMs).sorted()
        let avg = sortedDurations.reduce(0, +) / sortedDurations.count
        let p95Index = min(sortedDurations.count - 1, Int(Double(sortedDurations.count) * 0.95))
        return NetworkMetricsSummary(
            totalRequests: samples.count,
            failedRequests: failed,
            avgDurationMs: avg,
            p95DurationMs: sortedDurations[p95Index]
        )
    }
}
