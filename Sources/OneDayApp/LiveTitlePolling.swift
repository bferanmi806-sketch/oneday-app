import Foundation
import OneDayCore

/// 滚动标题轮询环（直播期）：每秒问一次插件
/// /live/current，LiveTitleGate 认领本轮——历史
/// 终态行不上屏不停、本轮 terminal 即停、换轮
/// 重置 seq 基线。失败静默——不报错面、不清已上
/// 屏标题，退避一拍再问（不重试风暴）；任务取消
/// 即退出。取数与落账注入，环本体可测。
enum LiveTitlePolling {
    static func run(
        interval: Duration = .seconds(1),
        failureBackoff: Duration = .seconds(2),
        fetch: @MainActor () async throws -> ThinkingLiveTitleResponse,
        apply: @MainActor (ThinkingLiveTitleResponse, Bool) -> Void
    ) async {
        var gate = LiveTitleGate()
        while !Task.isCancelled {
            do {
                let response = try await fetch()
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
