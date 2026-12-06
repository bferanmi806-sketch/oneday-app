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

        // 平案对照：纯 case 行「档案」(.profiles) 应推入再返回。
        tapSettingsRow("档案", app: app)
        XCTAssertTrue(
            app.navigationBars["档案"].waitForExistence(timeout: 10),
            "平案对照：点「档案」后未见导航栏"
        )
        print("DIAG_CONTROL pushed 档案")
        app.navigationBars["档案"].buttons.firstMatch.tap()
        XCTAssertTrue(
            app.navigationBars["设置"].waitForExistence(timeout: 10),
            "平案对照：返回设置根页失败"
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

    /// 反馈入口推页：设置 → 帮助 →「提交反馈」(NavigationLink) → 意见反馈页。
    /// 16:09 真机 .ips 就是反馈流程的崩溃，须定是进页推炸了还是提交后才炸。
    /// 提交本身不改 path（已静态证实），故本用例只验进页推。
    func testFeedbackEntryPush() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-odDiagNavPath", "-appLanguage", "zh-Hans"]
        app.launch()
        openSettings(app)
        tapSettingsRow("帮助", app: app)
        XCTAssertTrue(
            app.navigationBars["帮助"].waitForExistence(timeout: 10),
            "反馈入口：点「帮助」后未见导航栏"
        )
        // 帮助页默认是「使用指南」主题，反馈节在「反馈与支持」主题下——先切主题。
        let supportSegment = app.buttons["反馈与支持"].firstMatch
        XCTAssertTrue(supportSegment.waitForExistence(timeout: 10), "帮助页未见「反馈与支持」主题切换")
        supportSegment.tap()
        Thread.sleep(forTimeInterval: 0.8)
        tapRowDirect("提交反馈", app: app)
        for i in 0..<10 {
            Thread.sleep(forTimeInterval: 0.5)
            print("DIAG_FEEDBACK \(i) bars=\(app.navigationBars.allElementsBoundByIndex.map { $0.identifier }) state=\(app.state.rawValue)")
        }
        XCTAssertTrue(
            app.navigationBars["意见反馈"].waitForExistence(timeout: 5),
            "反馈入口：点「提交反馈」后未见「意见反馈」导航栏"
        )
        XCTAssertEqual(app.state, .runningForeground, "反馈进页后应用不在前台")
        print("DIAG_FEEDBACK pushed 意见反馈")
    }

    /// 深度二判别：设置 → 档案（深 1，已证可推）→ 身份「形象与名称」（NavigationLink，深 2）。
    /// 若深 2 也崩，则触发口径是「path 长度到 2」，与目的页无关；若不崩，则病在目的页本体。
    func testDepthTwoProfileIdentity() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-odDiagNavPath", "-appLanguage", "zh-Hans"]
        app.launch()
        openSettings(app)
        tapSettingsRow("档案", app: app)
        XCTAssertTrue(app.navigationBars["档案"].waitForExistence(timeout: 10), "深 1：点「档案」后未见导航栏")
        let identityText = app.staticTexts["形象与名称"].firstMatch
        XCTAssertTrue(identityText.waitForExistence(timeout: 10), "档案页未见「形象与名称」行")
        if !identityText.isHittable {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.5)
        }
        identityText.tap()
        for i in 0..<10 {
            Thread.sleep(forTimeInterval: 0.5)
            print("DIAG_DEPTH2 \(i) bars=\(app.navigationBars.allElementsBoundByIndex.map { $0.identifier }) state=\(app.state.rawValue)")
        }
        XCTAssertTrue(app.navigationBars["形象与名称"].waitForExistence(timeout: 5), "深 2：点「形象与名称」后未见导航栏")
        XCTAssertEqual(app.state, .runningForeground, "深 2 进页后应用不在前台")
        print("DIAG_DEPTH2 pushed 形象与名称")
    }

    /// 判别二（带参值）：设置 → 部署包（深 1）→「查看已装技能」（NavigationLink .agent(.skills)，深 2，带参）。
    /// 若也崩，触发口径指向「带参路由值」；若不崩，带参值无罪，病在反馈目的页／帮助源页。
    func testAgentPayloadDepthTwo() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-odDiagNavPath", "-appLanguage", "zh-Hans"]
        app.launch()
        openSettings(app)
        tapSettingsRow("部署包", app: app)
        let skillsLink = app.buttons["查看已装技能"].firstMatch
        XCTAssertTrue(skillsLink.waitForExistence(timeout: 10), "部署包页未见「查看已装技能」")
        if !skillsLink.isHittable {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.5)
        }
        skillsLink.tap()
        for i in 0..<10 {
            Thread.sleep(forTimeInterval: 0.5)
            print("DIAG_AGENT \(i) bars=\(app.navigationBars.allElementsBoundByIndex.map { $0.identifier }) state=\(app.state.rawValue)")
        }
        XCTAssertEqual(app.state, .runningForeground, "深 2 带参推页后应用不在前台")
        print("DIAG_AGENT survived 部署包→技能")
    }

    /// 判别三（换源页）：设置 → 关于（深 1）→「意见反馈」（NavigationLink .feedback(.other)，深 2）。
    /// 若也崩，病在反馈目的页（或 .feedback 值本身），与帮助源页无关；若不崩，病在帮助源页。
    func testAboutFeedbackDepthTwo() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-odDiagNavPath", "-appLanguage", "zh-Hans"]
        app.launch()
        openSettings(app)
        tapSettingsRow("关于", app: app)
        XCTAssertTrue(app.navigationBars["关于"].waitForExistence(timeout: 10), "深 1：点「关于」后未见导航栏")
        tapRowDirect("意见反馈", app: app)
        for i in 0..<10 {
            Thread.sleep(forTimeInterval: 0.5)
            print("DIAG_ABOUT_FEEDBACK \(i) bars=\(app.navigationBars.allElementsBoundByIndex.map { $0.identifier }) state=\(app.state.rawValue)")
        }
        XCTAssertTrue(app.navigationBars["意见反馈"].waitForExistence(timeout: 5), "深 2：点「意见反馈」后未见导航栏")
        XCTAssertEqual(app.state, .runningForeground, "深 2 进页后应用不在前台")
        print("DIAG_ABOUT_FEEDBACK pushed 意见反馈")
    }

    /// 直点一行：等出现后直接点，可点性不足时只上滑一次再点。
    /// 不用 tapSettingsRow 的 y 界（帮助页首节行会被它永久拒掉）。
    private func tapRowDirect(_ name: String, app: XCUIApplication) {
        let row = app.buttons[name].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "未见「\(name)」行")
        if !row.isHittable {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(row.isHittable, "「\(name)」行出现但点不到")
        row.tap()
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
