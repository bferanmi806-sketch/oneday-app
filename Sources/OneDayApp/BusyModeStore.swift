import Foundation
import OneDayCore

/// 忙时三选的本地账（2026-12-05）：模式选择持久化
/// （输入区开关写、发送链读，键与 @AppStorage 共用
/// BusyInputMode.storageKey）、每条消息发送时捕获的
/// 模式（进程重启后排队条目仍按原模式处置）、气泡
/// 徽标（已注入／已降级排队／已打断上一轮）。全走
/// UserDefaults 小账——条目本体不加 SwiftData 字段、
/// 不动 schema；账丢了只丢徽标与模式记忆，不丢消息。
enum BusyModeStore {
    private static let entryModesKey = "busyMode.entryModes"
    private static let badgesKey = "busyMode.badges"
    private static let cap = 300

    enum Badge: String {
        case steered
        case degradedQueue
        case interrupted
    }

    static var selectedMode: BusyInputMode {
        get {
            BusyInputMode(
                rawValue: UserDefaults.standard.string(
                    forKey: BusyInputMode.storageKey
                ) ?? ""
            ) ?? .default
        }
        set {
            UserDefaults.standard.set(
                newValue.rawValue,
                forKey: BusyInputMode.storageKey
            )
        }
    }

    /// 单次覆盖（发送键长按菜单写入、下一条发送时
    /// 消费即清）：忙时模式不再靠常驻开关，默认动作
    /// 走 selectedMode，另两种从长按菜单单次选
    @MainActor static var oneShotOverride: BusyInputMode?

    @MainActor static func consumeOneShotOverride() -> BusyInputMode? {
        defer { oneShotOverride = nil }
        return oneShotOverride
    }

    static func entryMode(_ entryID: UUID) -> BusyInputMode? {
        let map = UserDefaults.standard.dictionary(
            forKey: entryModesKey
        ) as? [String: String] ?? [:]
        return map[entryID.uuidString].flatMap(BusyInputMode.init)
    }

    static func setEntryMode(_ mode: BusyInputMode, for entryID: UUID) {
        var map = UserDefaults.standard.dictionary(
            forKey: entryModesKey
        ) as? [String: String] ?? [:]
        map[entryID.uuidString] = mode.rawValue
        if map.count > cap {
            map = Dictionary(
                uniqueKeysWithValues: Array(map.suffix(cap))
            )
        }
        UserDefaults.standard.set(map, forKey: entryModesKey)
    }

    static func badge(for entryID: UUID) -> Badge? {
        let map = UserDefaults.standard.dictionary(
            forKey: badgesKey
        ) as? [String: String] ?? [:]
        return map[entryID.uuidString].flatMap(Badge.init)
    }

    static func isSteered(_ entryID: UUID) -> Bool {
        badge(for: entryID) == .steered
    }

    static func setBadge(_ badge: Badge, for entryID: UUID) {
        var map = UserDefaults.standard.dictionary(
            forKey: badgesKey
        ) as? [String: String] ?? [:]
        map[entryID.uuidString] = badge.rawValue
        if map.count > cap {
            map = Dictionary(
                uniqueKeysWithValues: Array(map.suffix(cap))
            )
        }
        UserDefaults.standard.set(map, forKey: badgesKey)
    }
}
