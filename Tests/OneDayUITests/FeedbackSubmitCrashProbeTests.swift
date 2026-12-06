import XCTest

/// 探针：提交反馈闪退。先生 2026-12-06 16:04 报真机 315 包「提交反馈也闪退」。
/// 两步分辨：① 点「帮助 → 提交反馈」进页是否闪退（进页 onAppear 即采诊断）；
/// ② 填 4 字以上点「提交反馈」按钮是否闪退（提交链路：采诊断＋压图＋组包＋POST＋留底）。
/// 与服务器页闪退线对位：同走 Settings navigationDestination value 栈，
/// 若两处都在进页时崩，根因极可能在共用导航／目的地求值；若只在点提交时崩，
/// 根因在反馈提交链路本身。
final class FeedbackSubmitCrashProbeTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testOpenFeedbackPage() {
        let app = openFeedbackPage()
        XCTAssertTrue(
            app.navigationBars["意见反馈"].waitForExistence(timeout: 10),
            "点「提交反馈」后 10 秒未见「意见反馈」导航栏（可能已闪退）"
        )
        print("DIAG_FEEDBACK_OPEN state=\(app.state.rawValue) bars=\(app.navigationBars.allElementsBoundByIndex.map { $0.identifier })")
    }

    func testSubmitFeedback() {
        let app = openFeedbackPage()
        XCTAssertTrue(
            app.navigationBars["意见反馈"].waitForExistence(timeout: 10),
            "点「提交反馈」后 10 秒未见「意见反馈」导航栏（可能已闪退）"
        )
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 10), "反馈描述输入框未出现")
        editor.tap()
        editor.typeText("探针复现：提交反馈闪退测试文本")
        Thread.sleep(forTimeInterval: 0.5)
        let submit = app.buttons["提交反馈"].firstMatch
        XCTAssertTrue(submit.waitForExistence(timeout: 10), "提交反馈按钮未出现")
        print("DIAG_BEFORE_SUBMIT enabled=\(submit.isEnabled) state=\(app.state.rawValue)")
        submit.tap()
        // 提交最长 18 秒超时＋一次对账往返，25 秒内看生死
        for i in 0..<10 {
            Thread.sleep(forTimeInterval: 2.5)
            print("DIAG_SUBMIT_SAMPLE \(i) state=\(app.state.rawValue) bars=\(app.navigationBars.allElementsBoundByIndex.map { $0.identifier })")
            if app.staticTexts["已收到你的反馈"].exists
                || app.buttons["系统邮件发送"].exists
                || app.buttons["复制脱敏报告"].exists {
                break
            }
        }
        XCTAssertEqual(app.state, .runningForeground, "提交后 App 不在前台（已闪退或被杀）")
        let settled = app.staticTexts["已收到你的反馈"].exists
            || app.buttons["系统邮件发送"].exists
            || app.buttons["复制脱敏报告"].exists
        print("DIAG_SUBMIT_SETTLED=\(settled)")
        XCTAssertTrue(settled, "提交后 25 秒未见成功／兜底／未确认任一终态")
    }

    /// 抽屉 → 设置 → 帮助 → 提交反馈，返回已进反馈页的 app。
    @discardableResult
    private func openFeedbackPage() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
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
        tapSettingsRow("帮助", app: app)
        XCTAssertTrue(app.navigationBars["帮助"].waitForExistence(timeout: 10), "帮助页未打开")
        tapSettingsRow("提交反馈", app: app)
        return app
    }

    private func tapSettingsRow(_ name: String, app: XCUIApplication) {
        // NavigationLink 行：按 label 找按钮；找不到就滑动找
        for _ in 0..<9 {
            let row = app.buttons[name].firstMatch
            if row.exists, row.isHittable {
                row.tap()
                return
            }
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.4)
        }
        for _ in 0..<18 {
            let row = app.buttons[name].firstMatch
            if row.exists, row.isHittable {
                row.tap()
                return
            }
            app.swipeDown()
            Thread.sleep(forTimeInterval: 0.4)
        }
        XCTFail("27 次滑动都没找到可点的「\(name)」行")
    }
}
