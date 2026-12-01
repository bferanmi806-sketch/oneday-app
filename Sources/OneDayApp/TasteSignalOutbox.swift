import Foundation
import OneDayCore

/// 口味信号待发条目（C4 可靠性治理，2026-12-02，审计 7c）：
/// 点赞/取消/讨论产生的口味信号先落本地待发箱、再由投递环
/// 落账工作区 taste/signals.md。id 是幂等键：文件里已有同 id
/// 标记即视为已落账（写回执丢失后重投在此收敛、不重复记）；
/// serverKey 按服务器隔离，换服务器不许串投到别家工作区
struct TasteSignalEntry: Codable, Equatable, Sendable {
    let id: String
    let serverKey: String
    /// 已渲染好的人读整行（不含 sig 标记；标记由落账合并时拼）
    let line: String
    let createdAt: TimeInterval
}

/// 口味信号本地待发箱（生产路径复用 OneDayCore.DurableOutbox<TasteSignalEntry>，
/// 按服务器 ScopedUserDefaults 隔离落盘；测试可注入独立 UserDefaults）：
/// 入箱即持久化；投递确认落账才出箱，失败留箱等下个触发点重投。
final class TasteSignalOutboxStore: @unchecked Sendable {
    static let shared = TasteSignalOutboxStore()

    private static let defaultsKey = "native.taste.outbox.v1"
    private static let capacity = 200

    private let durableOutbox: DurableOutbox<TasteSignalEntry>?
    private let defaults: UserDefaults?
    private let lock = NSLock()

    init(defaults: UserDefaults? = nil) {
        if let defaults {
            self.defaults = defaults
            self.durableOutbox = nil
        } else {
            self.defaults = nil
            self.durableOutbox = DurableOutbox<TasteSignalEntry>(
                storageKey: Self.defaultsKey,
                capacity: Self.capacity
            )
        }
    }

    /// 入箱（同 id 已在箱则跳过，防重复登记）
    func enqueue(_ entry: TasteSignalEntry) {
        if let durableOutbox {
            _ = durableOutbox.enqueue(id: entry.id, payload: entry)
            return
        }
        lock.lock()
        defer { lock.unlock() }
        var all = loadAll()
        guard !all.contains(where: { $0.id == entry.id }) else { return }
        all.append(entry)
        if all.count > Self.capacity {
            let dropped = all.count - Self.capacity
            all.removeFirst(dropped)
            ChatDiagTrace.record(
                "taste-outbox 待发箱超容量，丢最旧 \(dropped) 条"
            )
        }
        saveAll(all)
    }

    /// 某服务器的待发条目（入箱序 FIFO）
    func pendingEntries(serverKey: String) -> [TasteSignalEntry] {
        if let durableOutbox {
            return durableOutbox.pendingItems().map(\.payload).filter { $0.serverKey == serverKey }
        }
        lock.lock()
        defer { lock.unlock() }
        return loadAll().filter { $0.serverKey == serverKey }
    }

    /// 确认落账后出箱
    func remove(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        if let durableOutbox {
            durableOutbox.remove(ids: ids)
            return
        }
        lock.lock()
        defer { lock.unlock() }
        saveAll(loadAll().filter { !ids.contains($0.id) })
    }

    var pendingCount: Int {
        if let durableOutbox {
            return durableOutbox.pendingItems().count
        }
        lock.lock()
        defer { lock.unlock() }
        return loadAll().count
    }

    private func loadAll() -> [TasteSignalEntry] {
        guard let defaults,
              let data = defaults.data(forKey: Self.defaultsKey),
              let decoded = try? JSONDecoder().decode(
                [TasteSignalEntry].self, from: data
              ) else { return [] }
        return decoded
    }

    private func saveAll(_ entries: [TasteSignalEntry]) {
        guard let defaults,
              let data = try? JSONEncoder().encode(entries) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }
}

/// 口味账文件合并（纯函数，无网络无状态）：
/// - 文件里已含某条 id 标记 → 该条判已落账（alreadyPresent），
///   不再重记——写回执丢失、或上轮写成但出箱前进程被杀，都
///   在这里收敛成「恰好一次」；
/// - 其余条目逐行追加到**本轮刚读到的现文**末尾并盖标记：
///   并发写者刚写进的行已在现文里现形，本轮覆写带的是现文
///   全量＋新增行，不拿旧快照盖人（旧整文件读-改-写丢更新
///   的口子在此收窄到「读→写」一瞬，且被盖掉的信号仍在
///   对方待发箱里、下轮按标记对账自愈）
enum TasteSignalFileSync {
    /// 文件表头（与旧 appendTasteSignal 首写文案逐字一致）
    static let fileHeader =
        "# 口味信号（OneDay 客户端自动追加，生成技能每轮先读）\n\n"

    /// 文件内去重标记：Markdown 注释，渲染不可见、人读
    /// 原行一字不动，生成技能按行读信号不受影响
    static func marker(for id: String) -> String {
        "<!-- sig:\(id) -->"
    }

    struct MergeResult: Equatable {
        /// 合并后的文件全文（needsWrite 时才写回）
        var content: String
        /// 已在文件里的条目 id（可直接出箱）
        var alreadyPresentIDs: [String]
        /// 本次新追加的条目 id（写成功才可出箱）
        var appendedIDs: [String]
        var needsWrite: Bool { !appendedIDs.isEmpty }
    }

    static func mergedContent(
        existing: String?, pending: [TasteSignalEntry]
    ) -> MergeResult {
        var content = existing ?? ""
        if content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            content = fileHeader
        }
        if !content.hasSuffix("\n") { content += "\n" }
        var alreadyPresent: [String] = []
        var appended: [String] = []
        for entry in pending {
            let mark = marker(for: entry.id)
            if content.contains(mark) {
                alreadyPresent.append(entry.id)
            } else {
                content += entry.line + " " + mark + "\n"
                appended.append(entry.id)
            }
        }
        return MergeResult(
            content: content,
            alreadyPresentIDs: alreadyPresent,
            appendedIDs: appended
        )
    }
}

/// 口味信号投递环（算法本体，与桥客户端解耦以便钉测）：
/// 读现文 → 合并 → 写回 → 按确认出箱；读/写任一失败即止、
/// 条目整批留箱并留痕，等下个触发点重投。read 的 nil 表示
/// 「文件确不存在」（404 由调用方分流），其余读失败必须抛
/// 错——不许把读失败当空文件覆写（防盖掉账上已有信号）
enum TasteSignalDelivery {
    static func drain(
        store: TasteSignalOutboxStore,
        serverKey: String,
        read: () async throws -> String?,
        write: (String) async throws -> Void
    ) async {
        while true {
            let pending = store.pendingEntries(serverKey: serverKey)
            guard !pending.isEmpty else { return }
            let existing: String?
            do {
                existing = try await read()
            } catch {
                ChatDiagTrace.record(
                    "taste-outbox 读口味账失败，\(pending.count) 条留箱待重投："
                        + error.localizedDescription
                )
                return
            }
            let merge = TasteSignalFileSync.mergedContent(
                existing: existing, pending: pending
            )
            if !merge.alreadyPresentIDs.isEmpty {
                store.remove(ids: Set(merge.alreadyPresentIDs))
                ChatDiagTrace.record(
                    "taste-outbox 对账收敛 \(merge.alreadyPresentIDs.count) 条"
                        + "（文件已有标记，回执丢失重投不重记）"
                )
            }
            guard merge.needsWrite else { continue }
            do {
                try await write(merge.content)
            } catch {
                ChatDiagTrace.record(
                    "taste-outbox 写口味账失败，\(merge.appendedIDs.count) 条留箱待重投："
                        + error.localizedDescription
                )
                return
            }
            store.remove(ids: Set(merge.appendedIDs))
        }
    }
}

/// 全局投递协调（actor）：各 Store 各持一个桥实例，共用
/// 一道闸——同一时刻只跑一个投递环；在飞期间的新入箱经
/// rerunRequested 旗在本轮后补跑一轮，不丢触发
actor TasteSignalFlushCoordinator {
    static let shared = TasteSignalFlushCoordinator()

    private var running = false
    private var rerunRequested = false

    func requestFlush(drain: @Sendable () async -> Void) async {
        if running {
            rerunRequested = true
            return
        }
        running = true
        repeat {
            rerunRequested = false
            await drain()
        } while rerunRequested
        running = false
    }
}
