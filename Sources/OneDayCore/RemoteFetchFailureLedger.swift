import Foundation

/// 远端自动取数失败账（2026-12-02 卡顿卡死批）：
/// 聊天图卡/文件缩略这类「视图出现即自动取数」的
/// 消费面，旧口径只缓存成功、失败不落任何账——
/// 服务端文件已不存在（404）时，视图每次重建/
/// 出现都重新发一趟下载，永远收敛不了（工单
/// OD-20261202-BC00 聊天留痕实证：同一文件在 2
/// 分钟内被打 404 四次，每次发送落定/列表重渲
/// 后再来一轮）。
///
/// 本账按 DeliveryStore 已验证的纪律收编：失败
/// 必记账、自动重试必退避——404（文件不存在，
/// 短时间内不会凭空出现）长退避，其余失败（网
/// 络抖动类）短退避，连续失败按倍数放大并封顶；
/// 成功即销账。账只活在进程内：进程重启全量复
/// 核（文件被重新上传/服务端恢复后自然能取回），
/// 用户显式重试（点按重试）走 force 口、不经本
/// 账。纯逻辑＋注入时钟，可单测。
public final class RemoteFetchFailureLedger: @unchecked Sendable {

    /// 全仓自动取数面共用一本账（键由各消费面自
    /// 带命名空间前缀，不同面互不串账）
    public static let shared = RemoteFetchFailureLedger()

    public struct Policy: Equatable, Sendable {
        /// 404 的首次退避（秒）：文件不存在是稳定
        /// 状态，给长窗不在分钟级反复敲门
        public var notFoundBase: TimeInterval
        /// 其余失败的首次退避（秒）
        public var transientBase: TimeInterval
        /// 连续失败的放大倍数
        public var multiplier: Double
        /// 退避封顶（秒）
        public var cap: TimeInterval

        public init(
            notFoundBase: TimeInterval = 300,
            transientBase: TimeInterval = 60,
            multiplier: Double = 4,
            cap: TimeInterval = 3_600
        ) {
            self.notFoundBase = notFoundBase
            self.transientBase = transientBase
            self.multiplier = multiplier
            self.cap = cap
        }
    }

    private struct Record {
        var consecutiveFailures: Int
        var lastFailureAt: TimeInterval
        var notFound: Bool
    }

    private let policy: Policy
    private let lock = NSLock()
    private var records: [String: Record] = [:]

    public init(policy: Policy = Policy()) {
        self.policy = policy
    }

    /// 第 n 次连续失败（n 从 1 起）后的退避时长：
    /// base × multiplier^(n-1)，封顶 cap。纯函
    /// 数，钉测直测
    public func backoffInterval(
        consecutiveFailures: Int, notFound: Bool
    ) -> TimeInterval {
        let base = notFound
            ? policy.notFoundBase : policy.transientBase
        let steps = max(0, consecutiveFailures - 1)
        var interval = base
        for _ in 0..<steps {
            interval *= policy.multiplier
            if interval >= policy.cap { return policy.cap }
        }
        return min(interval, policy.cap)
    }

    /// 自动取数前问账：无记录/已过退避窗 → 放行；
    /// 退避窗内 → 不许再发网络请求（调用方按取
    /// 不到收尾，呈现失败态即可）
    public func shouldFetch(
        key: String, now: TimeInterval
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let record = records[key] else { return true }
        let blockedUntil = record.lastFailureAt
            + backoffInterval(
                consecutiveFailures:
                    record.consecutiveFailures,
                notFound: record.notFound
            )
        return now >= blockedUntil
    }

    /// 记一次失败：同键连续失败累加（退避随之放
    /// 大）；notFound 以最近一次的分型为准
    public func recordFailure(
        key: String, notFound: Bool, now: TimeInterval
    ) {
        lock.lock()
        defer { lock.unlock() }
        let previous = records[key]?.consecutiveFailures ?? 0
        records[key] = Record(
            consecutiveFailures: previous + 1,
            lastFailureAt: now,
            notFound: notFound
        )
    }

    /// 成功即销账：下次失败重新从首次退避起算
    public func recordSuccess(key: String) {
        lock.lock()
        defer { lock.unlock() }
        records.removeValue(forKey: key)
    }

    /// 当前连续失败数（诊断/钉测用）
    public func failureCount(key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return records[key]?.consecutiveFailures ?? 0
    }
}
