import OneDayCore
import XCTest

@testable import OneDayApp

/// 滚动标题轮询环钉测：terminal 停轮询、失败静默
/// 续问、取消即退。取数脚本化、间隔压到毫秒。
final class LiveTitlePollingTests: XCTestCase {

    private actor Script {
        private var steps: [Result<ThinkingLiveTitleResponse, Error>]
        private(set) var calls = 0

        init(_ steps: [Result<ThinkingLiveTitleResponse, Error>]) {
            self.steps = steps
        }

        func next() throws -> ThinkingLiveTitleResponse {
            calls += 1
            guard !steps.isEmpty else {
                return ThinkingLiveTitleResponse(status: .generating)
            }
            return try steps.removeFirst().get()
        }
    }

    private struct Boom: Error {}

    @MainActor
    func testTerminalStopsPolling() async {
        let script = Script([
            .success(ThinkingLiveTitleResponse(
                status: .generating, title: nil, seq: 0
            )),
            .success(ThinkingLiveTitleResponse(
                status: .ready, title: "核验状态", seq: 1
            )),
            .success(ThinkingLiveTitleResponse(
                status: .superseded, title: "核验状态", seq: 1
            )),
            .success(ThinkingLiveTitleResponse(
                status: .ready, title: "不该被问到", seq: 2
            )),
        ])
        var applied: [ThinkingLiveTitleStatus] = []
        await LiveTitlePolling.run(
            interval: .milliseconds(1),
            failureBackoff: .milliseconds(1),
            fetch: { try await script.next() },
            apply: { applied.append($0.status) }
        )
        XCTAssertEqual(applied, [.generating, .ready, .superseded])
        let calls = await script.calls
        XCTAssertEqual(calls, 3)
    }

    @MainActor
    func testFailureIsSilentAndContinues() async {
        let script = Script([
            .failure(Boom()),
            .failure(Boom()),
            .success(ThinkingLiveTitleResponse(
                status: .ready, title: "整理风险", seq: 1
            )),
            .success(ThinkingLiveTitleResponse(
                status: .failed, title: nil, seq: 1
            )),
        ])
        var titles: [String?] = []
        await LiveTitlePolling.run(
            interval: .milliseconds(1),
            failureBackoff: .milliseconds(1),
            fetch: { try await script.next() },
            apply: { titles.append($0.title) }
        )
        XCTAssertEqual(titles, ["整理风险", nil])
    }

    @MainActor
    func testCancellationExits() async {
        let script = Script([])
        let task = Task { @MainActor in
            await LiveTitlePolling.run(
                interval: .milliseconds(5),
                failureBackoff: .milliseconds(5),
                fetch: { try await script.next() },
                apply: { _ in }
            )
        }
        try? await Task.sleep(for: .milliseconds(30))
        task.cancel()
        await task.value
        let calls = await script.calls
        XCTAssertGreaterThan(calls, 0)
    }
}
