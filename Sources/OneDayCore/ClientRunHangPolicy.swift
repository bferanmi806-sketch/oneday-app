import Foundation

/// 客户端 hang 策略（大厂壳口径，不依赖改 Hermes）：
/// 首包超时 / 静默超时由 App 本地判死，UI 先终局，
/// `/stop` 仅尽力通知服务端。
public enum ClientRunHangPolicy: Sendable {
    /// 受理后一直无任何进度（正文/思考/工具/审批）的上限
    public static let firstProgressSeconds: TimeInterval = 60
    /// 曾有进度后，长时间无新进度的上限
    public static let silenceSeconds: TimeInterval = 90
    /// 停止接口后台重试次数
    public static let stopRetryCount = 3
    public static let stopRetryDelaySeconds: TimeInterval = 1.2

    public static func timedOut(
        watchStartedAt: Date,
        lastProgressAt: Date?,
        now: Date = Date()
    ) -> Bool {
        if let lastProgressAt {
            return now.timeIntervalSince(lastProgressAt) >= silenceSeconds
        }
        return now.timeIntervalSince(watchStartedAt) >= firstProgressSeconds
    }

    /// 距下一次 hang 判死还剩多少秒（用于掐断 SSE 等待）
    public static func remainingBudget(
        watchStartedAt: Date,
        lastProgressAt: Date?,
        now: Date = Date()
    ) -> TimeInterval {
        if let lastProgressAt {
            return max(0, silenceSeconds - now.timeIntervalSince(lastProgressAt))
        }
        return max(
            0, firstProgressSeconds - now.timeIntervalSince(watchStartedAt)
        )
    }
}
