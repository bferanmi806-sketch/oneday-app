import Foundation
import OneDayCore

/// 滚动标题轮询环（直播期）：每秒问一次插件
/// /live，terminal 即停。失败静默——不报错面、
/// 不清已上屏标题，退避一拍再问（不重试风暴）；
/// 任务取消即退出。取数与落账注入，环本体可测。
enum LiveTitlePolling {
    static func run(
        interval: Duration = .seconds(1),
        failureBackoff: Duration = .seconds(2),
        fetch: @MainActor () async throws -> ThinkingLiveTitleResponse,
        apply: @MainActor (ThinkingLiveTitleResponse) -> Void
    ) async {
        while !Task.isCancelled {
            do {
                let response = try await fetch()
                await apply(response)
                if response.terminal { return }
                try? await Task.sleep(for: interval)
            } catch {
                if Task.isCancelled { return }
                try? await Task.sleep(for: failureBackoff)
            }
        }
    }
}
