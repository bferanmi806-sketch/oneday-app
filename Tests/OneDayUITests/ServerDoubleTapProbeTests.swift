import XCTest

/// 探针：服务器行「点两下」复现（先生 2026-12-06 16:26 精确复现）。
/// 第一下点按无反应，第二下闪退；.ips 顶帧 boundPathChange。
/// 本用例：对照行先行（账号授权应推入再返回），再对服务器行连点两下，
/// 每步采样导航栏；第二下若崩，运行器会报应用终止并附崩溃日志。
final class ServerDoubleTapProbeTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testServerRowDoubleTap() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-odDiagNavPath", "-appLanguage", "zh-Hans"]
        app.launch()
        openSettings(app)

        // 对照：账号授权行应推入（同机制 Button + path.append）。
        tapSettingsRow("账号授权", app: app)
        XCTAssertTrue(
            app.navigationBars["账号授权"].waitForExistence(timeout: 10),
            "对照：点「账号授权」后未见导航栏"
        )
        print("DIAG_CONTROL pushed 账号授权")
        // 返回设置根页：取导航栏内第一个钮（即返回钮）。
        // 注意：app.buttons["设置"] 会先命中抽屉里被 sheet 盖住的齿轮钮
        // （hit point {-1,-1}，点不到），上一轮即因此误判。
        let backButton = app.navigationBars["账号授权"].buttons.firstMatch
        if backButton.exists {
            backButton.tap()
        } else {
            let window = app.windows.firstMatch
            let edge = window.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.45))
            let far = window.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.45))
            edge.press(forDuration: 0.08, thenDragTo: far, withVelocity: .fast, thenHoldForDuration: 0)
        }
        // 返回 5 秒未果再补一次左缘右滑（pop 的第二种手势）。
        if !app.navigationBars["设置"].waitForExistence(timeout: 5) {
            print("DIAG_CONTROL back-tap did not pop, retrying edge swipe")
            let window = app.windows.firstMatch
            let edge = window.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.45))
            let far = window.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.45))
            edge.press(forDuration: 0.08, thenDragTo: far, withVelocity: .fast, thenHoldForDuration: 0)
        }
        XCTAssertTrue(
            app.navigationBars["设置"].waitForExistence(timeout: 10),
            "对照：返回设置根页失败"
        )

        // 第一下：服务器行。
        tapSettingsRow("服务器", app: app)
        for i in 0..<10 {
            Thread.sleep(forTimeInterval: 0.5)
            print("DIAG_TAP1 \(i) bars=\(app.navigationBars.allElementsBoundByIndex.map { $0.identifier }) state=\(app.state.rawValue)")
        }
        // 第二下：行还在（没推走）就再点一次；行没了说明第一下其实推了。
        if app.buttons["服务器"].firstMatch.exists {
            print("DIAG_TAP2 row still there, tapping again")
            tapSettingsRow("服务器", app: app)
        } else {
            print("DIAG_TAP2 row gone (pushed after tap1?), bars=\(app.navigationBars.allElementsBoundByIndex.map { $0.identifier })")
        }
        for i in 0..<10 {
            Thread.sleep(forTimeInterval: 0.5)
            print("DIAG_TAP2 \(i) bars=\(app.navigationBars.allElementsBoundByIndex.map { $0.identifier }) state=\(app.state.rawValue)")
        }
        XCTAssertEqual(app.state, .runningForeground, "第二下后应用不在前台（可能已闪退）")
        print("DIAG_DONE bars=\(app.navigationBars.allElementsBoundByIndex.map { $0.identifier })")
    }

    private func openSettings(_ app: XCUIApplication) {
        let drawerButton = app.buttons["drawer.open"].firstMatch
        XCTAssertTrue(drawerButton.waitForExistence(timeout: 15), "抽屉钮未出现")
        if drawerButton.isHittable {
            drawerButton.tap()
        } else {
            let window = app.windows.firstMatch
            let edge = window.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.45))
            let far = window.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.45))
            edge.press(forDuration: 0.08, thenDragTo: far, withVelocity: .fast, thenHoldForDuration: 0)
        }
        XCTAssertTrue(app.buttons["设置"].firstMatch.waitForExistence(timeout: 10), "设置入口未出现")
        app.buttons["设置"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 10), "设置页未打开")
    }

    private func tapSettingsRow(_ name: String, app: XCUIApplication) {
        let row = app.buttons[name].firstMatch
        func attempt() -> Bool {
            guard row.exists, row.isHittable else { return false }
            let y = row.frame.midY
            guard y > app.frame.minY + 174,
                  y < app.frame.maxY - 72 else { return false }
            Thread.sleep(forTimeInterval: 0.8)
            guard row.exists, row.isHittable, abs(row.frame.midY - y) < 1 else { return false }
            row.tap()
            return true
        }
        for _ in 0..<9 {
            if attempt() { return }
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.4)
        }
        for _ in 0..<18 {
            if attempt() { return }
            app.swipeDown()
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTFail("设置根页里 27 次滑动都没找到可点的「\(name)」行")
    }
}
