import XCTest
@testable import OneDayCore

/// 287 件四口径：看门狗已收回处决权——策略只剩「软
/// 提示到点」（hintDue）与阈值常数，旧 timedOut 判死
/// 与 remainingBudget 预算面随旧口径一并作废（定因
/// 与新口径全文见 Core ClientRunHangPolicy 文件头）。
final class ClientRunHangPolicyTests: XCTestCase {
    func testFirstProgressHintWithoutAnyProgress() {
        let started = Date(timeIntervalSince1970: 1_000)
        XCTAssertFalse(
            ClientRunHangPolicy.hintDue(
                watchStartedAt: started,
                lastProgressAt: nil,
                now: started.addingTimeInterval(59)
            )
        )
        XCTAssertTrue(
            ClientRunHangPolicy.hintDue(
                watchStartedAt: started,
                lastProgressAt: nil,
                now: started.addingTimeInterval(60)
            )
        )
    }

    func testSilenceHintAfterProgress() {
        let started = Date(timeIntervalSince1970: 1_000)
        let progress = started.addingTimeInterval(10)
        XCTAssertFalse(
            ClientRunHangPolicy.hintDue(
                watchStartedAt: started,
                lastProgressAt: progress,
                now: progress.addingTimeInterval(89)
            )
        )
        XCTAssertTrue(
            ClientRunHangPolicy.hintDue(
                watchStartedAt: started,
                lastProgressAt: progress,
                now: progress.addingTimeInterval(90)
            )
        )
    }

    /// 阈值与 SSE 重订阅窗口钉死：软提示两阈值（60/
    /// 90）与重订阅窗口（90）是 287 件四定版数，漂移
    /// 即红；停止重试常数只服务用户显式停止路径
    func testThresholdsAndFollowWindowArePinned() {
        XCTAssertEqual(ClientRunHangPolicy.firstProgressSeconds, 60)
        XCTAssertEqual(ClientRunHangPolicy.silenceSeconds, 90)
        XCTAssertEqual(ClientRunHangPolicy.followWindowSeconds, 90)
        XCTAssertEqual(ClientRunHangPolicy.stopRetryCount, 3)
    }
}
