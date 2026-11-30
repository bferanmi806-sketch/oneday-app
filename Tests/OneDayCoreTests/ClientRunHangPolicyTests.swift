import XCTest
@testable import OneDayCore

final class ClientRunHangPolicyTests: XCTestCase {
    func testFirstProgressTimeoutWithoutAnyProgress() {
        let started = Date(timeIntervalSince1970: 1_000)
        XCTAssertFalse(
            ClientRunHangPolicy.timedOut(
                watchStartedAt: started,
                lastProgressAt: nil,
                now: started.addingTimeInterval(59)
            )
        )
        XCTAssertTrue(
            ClientRunHangPolicy.timedOut(
                watchStartedAt: started,
                lastProgressAt: nil,
                now: started.addingTimeInterval(60)
            )
        )
    }

    func testSilenceTimeoutAfterProgress() {
        let started = Date(timeIntervalSince1970: 1_000)
        let progress = started.addingTimeInterval(10)
        XCTAssertFalse(
            ClientRunHangPolicy.timedOut(
                watchStartedAt: started,
                lastProgressAt: progress,
                now: progress.addingTimeInterval(89)
            )
        )
        XCTAssertTrue(
            ClientRunHangPolicy.timedOut(
                watchStartedAt: started,
                lastProgressAt: progress,
                now: progress.addingTimeInterval(90)
            )
        )
    }

    func testRemainingBudget() {
        let started = Date(timeIntervalSince1970: 2_000)
        XCTAssertEqual(
            ClientRunHangPolicy.remainingBudget(
                watchStartedAt: started,
                lastProgressAt: nil,
                now: started.addingTimeInterval(20)
            ),
            40,
            accuracy: 0.01
        )
        let progress = started.addingTimeInterval(5)
        XCTAssertEqual(
            ClientRunHangPolicy.remainingBudget(
                watchStartedAt: started,
                lastProgressAt: progress,
                now: progress.addingTimeInterval(30)
            ),
            60,
            accuracy: 0.01
        )
    }
}
