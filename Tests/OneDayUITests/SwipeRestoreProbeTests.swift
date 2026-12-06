import XCTest

/// 侧滑修复探针（2026-12-06）：动态/点子两页左滑真机验证。
/// 判据＝左滑后动作胶囊真的露出来（截图）＋点删除真的有反应；
/// 截图与日志直写 Mac /tmp/swipe-probe/，不走 xcresult 附件。
/// 注意：演示模式下两页先出骨架屏、内容异步加载，必须等行
/// 真正出现再滑（2026-12-06 首轮探针只等 2 秒，撞上骨架屏、cells=0）。
final class SwipeRestoreProbeTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    func testFeedSwipeRevealsDelete() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode"]
        app.launch()
        defer { app.terminate() }
        let capsule = app.buttons["topbar.identityCapsule"]
        guard capsule.waitForExistence(timeout: 30) else {
            log("FEED VERDICT=APP-NOT-UP")
            XCTFail("app not up")
            return
        }
        tapTab(app, index: 1, label: "动态")
        guard let row = waitForRow(app) else {
            shot(app, name: "feed-no-row")
            log("FEED VERDICT=NO-ROW")
            XCTFail("no post row after 60s")
            return
        }
        log("FEED row frame=\(fmt(row.frame))")
        shot(app, name: "feed-before")
        row.swipeLeft()
        Thread.sleep(forTimeInterval: 1)
        shot(app, name: "feed-after-swipe")
        // 点最右的删除胶囊：种子帖直接删、实帖弹二次确认
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 1)
        shot(app, name: "feed-after-tap-delete")
        log("FEED alerts=\(app.alerts.count) buttons=\(app.buttons.allElementsBoundByIndex.map { $0.label }.prefix(12))")
        log("FEED VERDICT=DONE")
    }

    func testIdeasSwipeRevealsActions() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode"]
        app.launch()
        defer { app.terminate() }
        let capsule = app.buttons["topbar.identityCapsule"]
        guard capsule.waitForExistence(timeout: 30) else {
            log("IDEAS VERDICT=APP-NOT-UP")
            XCTFail("app not up")
            return
        }
        tapTab(app, index: 2, label: "点子")
        guard let row = waitForRow(app) else {
            shot(app, name: "ideas-no-row")
            log("IDEAS VERDICT=NO-ROW")
            XCTFail("no idea row after 60s")
            return
        }
        log("IDEAS row frame=\(fmt(row.frame))")
        shot(app, name: "ideas-before")
        row.swipeLeft()
        Thread.sleep(forTimeInterval: 1)
        shot(app, name: "ideas-after-swipe")
        // 点最右的删除胶囊：点子删除走 deleteCandidate 二次确认
        row.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 1)
        shot(app, name: "ideas-after-tap-delete")
        log("IDEAS alerts=\(app.alerts.count) buttons=\(app.buttons.allElementsBoundByIndex.map { $0.label }.prefix(12))")
        let cancel = app.buttons["取消"].firstMatch
        if cancel.exists { cancel.tap() }
        Thread.sleep(forTimeInterval: 1)
        shot(app, name: "ideas-after-cancel")
        log("IDEAS VERDICT=DONE")
    }

    // MARK: - helpers

    /// 等行真正出现（骨架屏过去、内容加载完），最多 60 秒。
    private func waitForRow(_ app: XCUIApplication, timeout: TimeInterval = 60) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        var waited = 0
        while Date() < deadline {
            if let row = firstTallRow(app.cells) {
                log("WAIT row found after \(waited)s cells=\(app.cells.count)")
                return row
            }
            Thread.sleep(forTimeInterval: 2)
            waited += 2
        }
        log("WAIT timeout cells=\(app.cells.count)")
        return nil
    }

    private func firstTallRow(_ cells: XCUIElementQuery) -> XCUIElement? {
        for i in 0..<min(cells.count, 12) {
            let c = cells.element(boundBy: i)
            if c.exists && c.frame.height > 120 { return c }
        }
        return nil
    }

    private func tapTab(_ app: XCUIApplication, index: Int, label: String) {
        let tabBar = app.tabBars.firstMatch
        _ = tabBar.waitForExistence(timeout: 10)
        let byLabel = tabBar.buttons[label]
        if byLabel.exists {
            byLabel.tap()
        } else {
            tabBar.buttons.element(boundBy: index).tap()
        }
    }

    private func shot(_ app: XCUIApplication, name: String) {
        let png = app.screenshot().pngRepresentation
        let dir = "/tmp/swipe-probe"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try? png.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func fmt(_ r: CGRect) -> String {
        "(\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width))x\(Int(r.height)))"
    }

    private func log(_ line: String) {
        let dir = "/tmp/swipe-probe"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let url = URL(fileURLWithPath: "\(dir)/log.txt")
        let data = (line + "\n").data(using: .utf8) ?? Data()
        if FileManager.default.fileExists(atPath: url.path) {
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile()
                h.write(data)
                try? h.close()
            }
        } else {
            try? data.write(to: url)
        }
        print("SWIPE-PROBE \(line)")
    }
}
