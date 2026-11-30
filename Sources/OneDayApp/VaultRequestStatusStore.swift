import Foundation
import OneDayCore

/// 凭据请求按号缓存（标记兜底路）：行高与卡面共用，
/// 拉到 meta / 404 后 revision 递增，名单行重算不再
/// 按 pending 虚高留白。
@MainActor
@Observable
final class VaultRequestStatusStore {
    static let shared = VaultRequestStatusStore()

    enum Result: Equatable {
        case loaded(MessageVaultRequest)
        case missing
        case failed
    }

    private(set) var results: [String: Result] = [:]
    private(set) var revision: Int = 0

    func result(for id: String) -> Result? {
        results[id]
    }

    func record(id: String, _ result: Result) {
        if results[id] == result { return }
        results[id] = result
        revision &+= 1
    }
}
