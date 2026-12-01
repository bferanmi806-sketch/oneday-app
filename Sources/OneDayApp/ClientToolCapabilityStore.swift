import Foundation
import OneDayCore

/// 客户端工具协议的能力缓存（设计稿 §3.1）：按服
/// 务器记「202 回执里 client_tools.accepted 的结
/// 论」，供发送链在组装注入前做分流判定（优先调
/// 用、注入仅作回落，口径见 ClientToolRouting）。
///
/// 落账时机只有两个，都是实测回执、不许猜：
/// - submitRun 每次回执后 record：字段在席＝支持
///   （accepted 可能是空集），字段缺席＝不支持；
/// - health 回执带回版本号时 noteServerVersion：
///   与落账时盖的版本戳不一致＝服务器已换版，旧
///   结论作废（回未知态，下一轮 submit 的回执重
///   新落账）——设计稿 §3.1「服务器版本变化失效」。
///
/// 内存＋UserDefaults 双层：进程内判定走内存，冷
/// 启后首轮发送前先从持久层恢复，避免每次冷启都
/// 用第一轮试探（第一轮按未知＝全量注入，与原装
/// 行为一致、不断供）。
final class ClientToolCapabilityStore: @unchecked Sendable {
    static let shared = ClientToolCapabilityStore()

    struct Entry: Codable, Equatable {
        /// 回执字段是否在席（在席但 accepted 为空＝
        /// 支持协议、本轮一件不收）
        var receiptSeen: Bool
        var accepted: [String]
        /// 落账时已知的服务器版本（health 口径）；
        /// 未知时为 nil——版本只在「前后都已知且不
        /// 一致」时才作废结论，不许拿未知当变化
        var serverVersion: String?
        var recordedAt: TimeInterval
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    /// 最近一次 health 报过的版本（按服务器）：落
    /// 账盖戳与变化比对的另一头
    private var lastSeenVersions: [String: String] = [:]
    private let defaults: UserDefaults
    private let storageKey = "clientToolCapability.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(
               [String: Entry].self, from: data
           ) {
            entries = decoded
        }
    }

    /// submitRun 回执落账：accepted 非 nil＝字段在
    /// 席（支持，含空集）；nil＝字段缺席（不支持）
    func recordSubmitReceipt(
        serverKey: String, accepted: [String]?
    ) {
        lock.lock()
        defer { lock.unlock() }
        entries[serverKey] = Entry(
            receiptSeen: accepted != nil,
            accepted: accepted ?? [],
            serverVersion: lastSeenVersions[serverKey],
            recordedAt: Date().timeIntervalSince1970
        )
        persistLocked()
    }

    /// health 回执的版本信标：落账戳与当前版本不
    /// 一致即作废该服务器的结论（进程内换版、或重
    /// 启后首次见到与落账时不同的版本，同此口径）
    func noteServerVersion(_ version: String?, serverKey: String) {
        guard let version, !version.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        lastSeenVersions[serverKey] = version
        if let entry = entries[serverKey],
           let stamped = entry.serverVersion,
           stamped != version {
            entries[serverKey] = nil
            persistLocked()
        }
    }

    /// 分流判定材料：该服务器当前 accepted 集。
    /// nil＝未知（从未落账/已作废）——调用方按空集
    /// 处理＝全量注入回落；非 nil 空集＝已知支持
    /// 但一件不收，同样全量注入（结论同、账不同）
    func acceptedTools(serverKey: String?) -> Set<String>? {
        guard let serverKey, !serverKey.isEmpty else { return nil }
        lock.lock()
        defer { lock.unlock() }
        guard let entry = entries[serverKey], entry.receiptSeen
        else { return nil }
        return Set(entry.accepted)
    }

    /// 诊断/测试用：原始落账
    func entry(serverKey: String) -> Entry? {
        lock.lock()
        defer { lock.unlock() }
        return entries[serverKey]
    }

    private func persistLocked() {
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
