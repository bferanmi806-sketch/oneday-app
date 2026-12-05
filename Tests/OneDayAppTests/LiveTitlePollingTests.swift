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

    /// 间隔钉：成功半秒（提速后）、失败退避两秒
    /// 不变——改间隔必须同步改此钉，不许静默漂移
    func testDefaultIntervalsArePinned() {
        XCTAssertEqual(
            LiveTitlePolling.defaultInterval,
            .milliseconds(500)
        )
        XCTAssertEqual(
            LiveTitlePolling.defaultFailureBackoff,
            .seconds(2)
        )
    }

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
            apply: { response, _ in applied.append(response.status) }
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
            apply: { response, _ in titles.append(response.title) }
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
                apply: { _, _ in }
            )
        }
        try? await Task.sleep(for: .milliseconds(30))
        task.cancel()
        await task.value
        let calls = await script.calls
        XCTAssertGreaterThan(calls, 0)
    }

    /// session-current 补环：窗口开启先问到上一轮
    /// 终态行（历史）——不上屏、不停轮询；本轮活
    /// 行到达才认领，终态停
    @MainActor
    func testHistoryTerminalIgnoredUntilLiveTurn() async {
        let script = Script([
            .success(ThinkingLiveTitleResponse(
                turnID: "old", status: .superseded,
                title: "上一轮标题", seq: 8
            )),
            .success(ThinkingLiveTitleResponse(
                status: .absent
            )),
            .success(ThinkingLiveTitleResponse(
                turnID: "new", status: .generating
            )),
            .success(ThinkingLiveTitleResponse(
                turnID: "new", status: .ready,
                title: "本轮标题", seq: 1
            )),
            .success(ThinkingLiveTitleResponse(
                turnID: "new", status: .superseded,
                title: "本轮标题", seq: 1
            )),
            .success(ThinkingLiveTitleResponse(
                turnID: "new", status: .ready,
                title: "不该被问到", seq: 2
            )),
        ])
        var applied: [(String?, String?)] = []
        await LiveTitlePolling.run(
            interval: .milliseconds(1),
            failureBackoff: .milliseconds(1),
            fetch: { try await script.next() },
            apply: { response, _ in
                applied.append((response.turnID, response.title))
            }
        )
        XCTAssertEqual(applied.map(\.0), ["new", "new", "new"])
        XCTAssertEqual(
            applied.map(\.1), [nil, "本轮标题", "本轮标题"]
        )
        let calls = await script.calls
        XCTAssertEqual(calls, 5)
    }

    /// 中途换轮（同会话新一轮活行出现）：认领新轮
    /// 并以 resettingSeq=true 落账，seq 基线重置
    @MainActor
    func testTurnSwitchResetsSeq() async {
        let script = Script([
            .success(ThinkingLiveTitleResponse(
                turnID: "a", status: .ready,
                title: "甲轮", seq: 5
            )),
            .success(ThinkingLiveTitleResponse(
                turnID: "b", status: .ready,
                title: "乙轮", seq: 1
            )),
            .success(ThinkingLiveTitleResponse(
                turnID: "b", status: .superseded,
                title: "乙轮", seq: 1
            )),
        ])
        var resets: [Bool] = []
        await LiveTitlePolling.run(
            interval: .milliseconds(1),
            failureBackoff: .milliseconds(1),
            fetch: { try await script.next() },
            apply: { _, resetting in resets.append(resetting) }
        )
        XCTAssertEqual(resets, [false, true, false])
    }
}
