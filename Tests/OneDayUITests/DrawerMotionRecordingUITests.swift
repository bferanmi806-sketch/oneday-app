import XCTest

/// §351 验收专用临时驱动（不入仓、验后删）：录屏
/// 逐帧差分用——生产装配（-odDemoMode）开/合抽
/// 屉各 3 次，每次落定后停 0.9s 让录屏可分段
final class DrawerMotionRecordingUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testDrawerShortDragReturnsThenFastSwipeOpens() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        let open = app.buttons["drawer.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        let window = app.windows.firstMatch
        let edge = window.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.45))
        let short = window.coordinate(withNormalizedOffset: CGVector(dx: 0.20, dy: 0.45))
        edge.press(forDuration: 0.08, thenDragTo: short, withVelocity: .slow, thenHoldForDuration: 0.3)
        XCTAssertTrue(open.isHittable)
        let far = window.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.45))
        edge.press(forDuration: 0.08, thenDragTo: far, withVelocity: .fast, thenHoldForDuration: 0)
        XCTAssertTrue(app.buttons["设置"].firstMatch.waitForExistence(timeout: 6))
        XCTAssertFalse(open.isHittable)
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.45)).tap()
        XCTAssertTrue(open.waitForExistence(timeout: 6))
        XCTAssertTrue(open.isHittable)
    }

    func testDrawerEdgeReopensAfterSwitchingToScrollingTabs() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        let open = app.buttons["drawer.open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        open.tap()

        let settings = app.buttons["设置"].firstMatch
        let window = app.windows.firstMatch
        let edge = window.coordinate(withNormalizedOffset: CGVector(dx: 0.025, dy: 0.43))
        let far = window.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.43))

        for title in ["动态", "点子", "目标", "资源库"] {
            let row = app.buttons[title].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 8), title)
            row.tap()
            XCTAssertTrue(open.waitForExistence(timeout: 8), title)
            let closed = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "isHittable == true"), object: open
            )
            XCTAssertEqual(XCTWaiter.wait(for: [closed], timeout: 8), .completed, title)
            edge.press(forDuration: 0.05, thenDragTo: far, withVelocity: .fast, thenHoldForDuration: 0)
            XCTAssertTrue(settings.waitForExistence(timeout: 6), title)
            XCTAssertFalse(open.isHittable, title)
        }
    }

    func testDriveDrawerOpenCloseThreeTimes() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode"]
        app.launch()
        let openButton = app.buttons["drawer.open"]
        XCTAssertTrue(
            openButton.waitForExistence(timeout: 20), "生产抽屉入口未出现")
        let row = app.buttons["设置"].firstMatch
        let strip = app.windows.firstMatch.coordinate(
            withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5))
        for round in 1...3 {
            if openButton.isHittable { openButton.tap() }
            XCTAssertTrue(
                row.waitForExistence(timeout: 10),
                "第 \(round) 次抽屉未打开")
            Thread.sleep(forTimeInterval: 0.9)
            strip.tap()
            let closed = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "isHittable == true"),
                object: openButton)
            XCTAssertEqual(
                XCTWaiter.wait(for: [closed], timeout: 10), .completed,
                "第 \(round) 次抽屉未关闭")
            Thread.sleep(forTimeInterval: 0.9)
        }
    }
}
