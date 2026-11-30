import Foundation
import OneDayCore

/// 中枢「电脑」段当前选中的云电脑：设置页与中枢共用同一键。
/// 大厂口径＝设置管名单／凭据，工作区跟「当前这台」；不许写死某一台。
enum HubActiveComputer {
    static let storageKey = "hub.activeCloudComputerID"

    /// 从已登记列表里解析当前台：用户选择 → 在线托管 Box → 任意在线 → 列表首台
    static func resolve(
        preferredID: String,
        from computers: [CompanionConnection]
    ) -> CompanionConnection? {
        guard !computers.isEmpty else { return nil }
        if !preferredID.isEmpty,
           let match = computers.first(where: { $0.id == preferredID }) {
            return match
        }
        if let box = computers.first(where: {
            $0.provider == "simular_box" && $0.isActive
        }) {
            return box
        }
        if let active = computers.first(where: \.isActive) {
            return active
        }
        if let box = computers.first(where: { $0.provider == "simular_box" }) {
            return box
        }
        return computers.first
    }

    static func supportsDesktopTakeover(_ computer: CompanionConnection) -> Bool {
        computer.provider == "simular_box"
    }
}
