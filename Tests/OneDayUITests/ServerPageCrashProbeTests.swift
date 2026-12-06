import XCTest

/// 探针：设置 → 服务与安全 →「服务器」行，点开是否闪退。
/// 先生 2026-12-06 15:29 报真机 315/314 包点开此页即卡退。
/// 已证实：对照行「账号授权」点按可进，服务器行点按后 5 秒采样
/// 10 次导航栏始终是「设置」（从没推上去，不是推后弹回）。
/// 本轮加启动参数直开法，绕开行点按，直接验目的地本身：
/// -odOpenServerPage → App 内置钩子置 pendingSettingsRoute +
/// settingsSheetRequested，设置 sheet 打开即落位服务器页。
final class ServerPageCrashProbeTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// 直开法：不点抽屉、不点行，只看服务器页本身能不能起来。
    func testOpenServerPageViaLaunchArg() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-odOpenServerPage", "-appLanguage", "zh-Hans"]
        app.launch()
        for i in 0..<10 {
            Thread.sleep(forTimeInterval: 1)
            print("DIAG_DIRECT \(i) bars=\(app.navigationBars.allElementsBoundByIndex.map { $0.identifier }) state=\(app.state.rawValue)")
            if app.navigationBars["服务器"].exists { break }
        }
        XCTAssertTrue(
            app.navigationBars["服务器"].waitForExistence(timeout: 10),
            "直开法：15 秒未见「服务器」导航栏"
        )
        XCTAssertGreaterThan(app.cells.count, 0, "服务器页打开但无任何行")
        print("DIAG_DIRECT_PAGE cells=\(app.cells.count)")
    }

    /// 行点按法：保留作对照——服务器行点按不导航的原始现象。
    func testOpenCurrentServerPage() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        // 315 主线顶栏有叠卡（「完成 取消 完成 关闭」）压住抽屉钮，
        // drawer.open 存在但一直点不到（topbar-send-fix 另线在修）；
        // 点不到时改走左缘滑开抽屉（DrawerMotionRecordingUITests 同式）。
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
        if !app.buttons["设置"].firstMatch.waitForExistence(timeout: 10) {
            print("DIAG_DRAWER_FAIL debug=\(app.debugDescription)")
            XCTFail("设置入口未出现")
        }
        app.buttons["设置"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 10), "设置页未打开")
        tapSettingsRow("服务器", app: app)
        for i in 0..<10 {
            Thread.sleep(forTimeInterval: 0.5)
            print("DIAG_SAMPLE \(i) bars=\(app.navigationBars.allElementsBoundByIndex.map { $0.identifier }) state=\(app.state.rawValue)")
        }
        let serverBar = app.navigationBars["服务器"]
        let appeared = serverBar.waitForExistence(timeout: 10)
        XCTAssertTrue(appeared, "点「服务器」后 10 秒未见「服务器」导航栏（可能已闪退）")
        XCTAssertGreaterThan(app.cells.count, 0, "服务器页打开但无任何行")
        print("DIAG_SERVER_PAGE cells=\(app.cells.count)")
    }

    private func tapSettingsRow(_ name: String, app: XCUIApplication) {
        let row = app.buttons[name].firstMatch
        func attempt() -> Bool {
            guard row.exists, row.isHittable else { return false }
            let y = row.frame.midY
            guard y > app.frame.minY + 174,
                  y < app.frame.maxY - 72 else { return false }
            // 等列表停稳：两次读帧 midY 一致才点，否则坐标点会打到滑走的行上。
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
