import Foundation

/// 忙时三选：一轮在飞时再发消息的处置——打断旧轮
/// 并用新消息重开（默认）／转向注入当前轮／排队等
/// 轮终自动发。词表与服务端
/// POST /v1/runs 的 busy_mode 逐字同（steer/queue/
/// interrupt）。客户端默认打断。旧服务端未广告忙时
/// 能力时，客户端不带字段并沿用服务端旧行为。
public enum BusyInputMode: String, Codable, CaseIterable, Sendable, Equatable {
    case steer
    case queue
    case interrupt

    public static let `default`: BusyInputMode = .interrupt
}
