import Foundation
import OneDayCore

/// 滚动标题轮询环（直播期）：每半秒问一次插件
/// /live/current，LiveTitleGate 认领本轮——历史
/// 终态行不上屏不停、本轮 terminal 即停、换轮
/// 重置 seq 基线。失败静默——不报错面、不清已上
/// 屏标题，退避两秒再问（不重试风暴，提速只改
/// 成功间隔、失败退避不变）；任务取消即退出。
/// 取数与落账注入，环本体可测。
enum LiveTitlePolling {
    /// 成功间隔：问完睡半秒再问（周期＝取数耗时＋
    /// 半秒，串行单飞）。标题落后推理的客户端份额
    /// 由最坏约一秒压到最坏约半秒
    static let defaultInterval: Duration = .milliseconds(500)
    /// 失败退避：与提速前逐字不变，防重试风暴
    static let defaultFailureBackoff: Duration = .seconds(2)

    static func run(
        interval: Duration = LiveTitlePolling.defaultInterval,
        failureBackoff: Duration = LiveTitlePolling
            .defaultFailureBackoff,
        fetch: @MainActor () async throws -> ThinkingLiveTitleResponse,
        apply: @MainActor (ThinkingLiveTitleResponse, Bool) -> Void
    ) async {
        var gate = LiveTitleGate()
        while !Task.isCancelled {
            do {
                let response = try await fetch()
                guard !Task.isCancelled else { return }
                switch gate.ingest(response) {
                case .ignore:
                    break
                case .apply:
                    await apply(response, false)
                case .applyResettingSeq:
                    await apply(response, true)
                case .applyAndStop:
                    await apply(response, false)
                    return
                }
                try? await Task.sleep(for: interval)
            } catch {
                if Task.isCancelled { return }
                try? await Task.sleep(for: failureBackoff)
            }
        }
    }
}
