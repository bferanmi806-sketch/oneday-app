import Foundation

/// 忙时三选（2026-12-05 先生定版）：一轮在飞时再发
/// 消息的处置——转向注入当前轮（默认）／排队等轮终
/// 自动发／打断旧轮以新消息重开。词表与服务端
/// POST /v1/runs 的 busy_mode 逐字同（steer/queue/
/// interrupt），capabilities 以 busy_modes 广告、
/// busy_mode_default 给默认；旧服务端无此广告时客户
/// 端不带字段、回旧排队行为。
public enum BusyInputMode: String, Codable, CaseIterable, Sendable, Equatable {
    case steer
    case queue
    case interrupt

    /// 输入区模式开关的持久化键（@AppStorage 与
    /// BusyModeStore 共用一处，不许两处写死）
    public static let storageKey = "busyInputMode"
    public static let `default`: BusyInputMode = .steer
}
