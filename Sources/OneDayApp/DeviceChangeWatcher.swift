import EventKit
import Foundation
import OneDayCore

/// 系统变更观察（0.36.18，自动同步触发②；2026-12-02
/// 随数据集收敛）：只剩日历/提醒的
/// EKEventStoreChanged——数据在 App 活着时变了，落
/// 一个记号给同步控制器防抖对账（通讯录/照片观察
/// 已随对应数据源删除）。
///
/// 回调隔离铁律的落点：本类 nonisolated、不继承
/// 任何 actor 隔离。EK 的块观察注册时指定主队列投
/// 递；onChange 因此只在主队列被调用；赋值只在控
/// 制器初始化时发生一次、之后不再改
final class DeviceChangeWatcher: NSObject, @unchecked Sendable {
    var onChange: ((DeviceSyncDataset) -> Void)?
    private var tokens: [NSObjectProtocol] = []

    override init() {
        super.init()
        let center = NotificationCenter.default
        tokens.append(center.addObserver(
            forName: .EKEventStoreChanged, object: nil, queue: .main
        ) { [weak self] _ in
            // 日历与提醒同属一个 EventStore：一次变
            // 更两个数据集都落记，对账时各自判节流
            self?.onChange?(.calendar)
            self?.onChange?(.reminders)
        })
    }

    deinit {
        for token in tokens {
            NotificationCenter.default.removeObserver(token)
        }
    }
}
