import XCTest

/// 通知/灵动岛截图探针：点允许通知，抓待批准/
/// 完成两态岛面与深链落点（演示模式＋DEBUG
/// 探针启动参数，2026-12-05 验收留痕）。
final class NotifyLiveActivityProbeUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    private func shot(_ name: String) {
        let att = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        att.name = name
        att.lifetime = .keepAlways
        add(att)
    }

    private func tapAllowIfPresent() {
        let springboard = XCUIApplication(
            bundleIdentifier: "com.apple.springboard"
        )
        for label in ["允许", "Allow"] {
            let button = springboard.buttons[label]
            if button.waitForExistence(timeout: 3) {
                button.tap()
                return
            }
        }
    }

    func testApprovalAndCompletedIsland() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "-odDemoMode", "-odNotifyProbe",
            "-odNotifyProbeApproval",
        ]
        app.launch()
        Thread.sleep(forTimeInterval: 4)
        tapAllowIfPresent()
        Thread.sleep(forTimeInterval: 2)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        shot("approval-island")

        app.terminate()
        app.launchArguments = [
            "-odDemoMode", "-odNotifyProbe",
            "-odNotifyProbeCompleted",
        ]
        app.launch()
        Thread.sleep(forTimeInterval: 6)
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1)
        shot("completed-island")

        app.activate()
        Thread.sleep(forTimeInterval: 1)
        if let url = URL(string: "oneday://feed") {
            app.open(url)
        }
        Thread.sleep(forTimeInterval: 2)
        shot("deeplink-feed")
    }
}
