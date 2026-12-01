import Foundation
import OneDayCore
import UserNotifications

/// App 全局通知权限引擎（2026-12-02 自 DeviceAlarmAndNotifyPlugin 拆出）：
/// 原文件里的闹钟/通知投递/拉起三组设备桥执行器已随对应数据源整批删除，
/// 只留通知「权限状态」这一件全 App 共用的部分——推送注册
/// （PushRegistrationStore）、通知权限口（NotificationPermissionGate）与
/// 设备会话激活时的状态刷新都在用它。
///
/// 本地通知走 UNUserNotificationCenter。UN 没有同步
/// 读授权状态的 API（只有带回调的
/// getNotificationSettings）：状态读数缓存最近一次
/// 异步刷新值，进前台/进页时刷新，绝不拿陈缓存冒充
/// 现读。回调闭包只 resume continuation（照 EK
/// fetchReminders 的 nonisolated 先例），不碰引擎
/// 其他状态。
final class NotificationEngine: @unchecked Sendable {

    static let maxPending = 64
    static let identifierPrefix = "oneday-notify-"

    // MARK: 授权状态（缓存＋异步刷新）

    /// 锁盒：静态缓存值与锁同居一盒（Swift 6 并发安全形态，
    /// 与本仓锁盒先例同式），外部只经存取口进出
    private final class StateCacheBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value: DevicePermissionState = .notDetermined

        func get() -> DevicePermissionState {
            lock.lock()
            defer { lock.unlock() }
            return value
        }

        func set(_ newValue: DevicePermissionState) {
            lock.lock()
            defer { lock.unlock() }
            value = newValue
        }
    }

    private static let stateCache = StateCacheBox()

    static var cachedState: DevicePermissionState {
        stateCache.get()
    }

    private static func updateCache(
        _ state: DevicePermissionState
    ) {
        stateCache.set(state)
    }

    static func translate(
        _ status: UNAuthorizationStatus
    ) -> DevicePermissionState {
        switch status {
        // provisional/ephemeral 都是「能发」的临时授
        // 权形态，如实归可用档（呈现文案不夸大为完
        // 全授权——状态字仍走 granted 的「已授权」）
        case .authorized, .provisional, .ephemeral:
            return .granted
        case .denied: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .notDetermined
        }
    }

    /// 异步刷新真状态并回填缓存（呈现与分发共用）
    @discardableResult
    static func readSystemState() async -> DevicePermissionState {
        // 只把 Sendable 的状态枚举带出回调：设置对象本身
        // 不跨越并发边界（Swift 6 区域隔离会拦）
        let status = await withCheckedContinuation {
            (continuation:
                CheckedContinuation<UNAuthorizationStatus, Never>
            ) in
            UNUserNotificationCenter.current()
                .getNotificationSettings { settings in
                    continuation.resume(
                        returning: settings.authorizationStatus
                    )
                }
        }
        let state = translate(status)
        updateCache(state)
        return state
    }

    /// 详情页权限开关动作的引擎侧：先读真状态过门
    /// ——只有未决定才发那一次请求；已决定不重走异
    /// 步请求（铁律在异步读框架上的等价落法）
    func requestAccess() async -> DevicePermissionState {
        let current = await Self.readSystemState()
        guard OneDayCore.DevicePermissionGate.decision(for: current)
            == .requestOnce else { return current }
        _ = try? await UNUserNotificationCenter.current()
            .requestAuthorization(
                options: [.alert, .sound, .badge]
            )
        return await Self.readSystemState()
    }

}
