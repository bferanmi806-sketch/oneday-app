import XCTest

/// A6 回归：英文语言下抽屉齿轮点按后设置 sheet 应呈现。
///
/// 事由：冒烟门第四轮 run 43634025826，A6（testSmokeA6EnglishFirstFrame）红——
/// 英文语言档（`-appLanguage en`）下齿轮点按成功、无报错，但设置 sheet 20 秒＋15 秒
/// 轮询均未呈现，齿轮随后不可命中；同 helper 中文态同轮 3 例均 1 秒内打开。
/// 本组把 A6 的最小复现收成常驻回归：英文例＋中文对照例各一。
/// 修复前英文例应红、中文例应绿；修复后两例皆绿。
///
/// 判定只认关闭钮「关闭设置」在场（SettingsView 恒传 onClose、关闭钮硬编码此标签，
/// sheet 若呈现必在场；反之 sheet 未呈现）。
///
/// 探针说明：App 进程的 print 探针不进 xcodebuild 日志（第二轮中文例已呈现
/// sheet、四行探针仍为零，已证实通道不通，App 侧探针已删），定因改走测试侧
/// 状态快照——抽屉开后（基线）／点按后 3 秒／呈现后各取一次，测试进程 print
/// 出来（测试进程输出进日志），失败时另写进断言信息（断言信息必进日志）。
/// 快照判读（须中英两例同刻对照）：
/// - 齿轮仍在且可命中、抽屉仍开、sheet 0 ＝ 点按未生效或消费未跑（动作/onChange 段）
/// - 齿轮/频道行消失、sheet 0 ＝ 抽屉被收回或根重建吞掉请求（重建/收回段）
/// - sheet 1 但关闭钮缺席 ＝ 呈现了但内容未进无障碍树（内容段）
/// - 关闭钮曾出现后消失 ＝ 呈现后即被关（dismiss 段）
/// - 齿轮在树但不可命中、底栏不在树、sheet 0（第三轮英文快照实测）＝ 抽屉仍开、
///   但有物盖住齿轮且底栏离树——须看中文同刻是否同形，同形即常态、异形即病灶。
final class SettingsSheetLocaleTests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testSettingsGroupsAndNotificationControls() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        app.buttons["drawer.open"].firstMatch.tap()
        app.buttons["设置"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 10))
        let root = XCTAttachment(screenshot: app.screenshot())
        root.name = "settings-home"
        root.lifetime = .keepAlways
        add(root)

        let row = app.buttons["通知"].firstMatch
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(app.navigationBars["通知"].waitForExistence(timeout: 8))
        XCTAssertGreaterThanOrEqual(app.switches.count, 4)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 8))
        app.buttons["关闭设置"].tap()
    }

    func testModelPickerFromSettingsAtLargeTextSize() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityM"]
        app.launch()
        app.buttons["drawer.open"].firstMatch.tap()
        app.buttons["设置"].firstMatch.tap()
        let models = app.buttons.containing(.staticText, identifier: "模型").firstMatch
        for _ in 0..<4 where !models.isHittable { app.swipeUp() }
        models.tap()
        XCTAssertTrue(app.navigationBars["模型"].waitForExistence(timeout: 8))
        let picker = app.buttons.containing(.staticText, identifier: "默认模型").firstMatch
        for _ in 0..<4 where !picker.isHittable { app.swipeUp() }
        picker.tap()
        XCTAssertTrue(app.navigationBars["默认模型"].waitForExistence(timeout: 8))
    }

    func testSettingsUsageSearchAndDeveloperReturn() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        app.buttons["drawer.open"].firstMatch.tap()
        app.buttons["设置"].firstMatch.tap()
        app.buttons["查看用量"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["用量统计"].waitForExistence(timeout: 8))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        // 2026-12-04：搜索入口改系统 searchable 字段
        // （常驻标题下），不再先点工具栏放大镜
        let field = app.searchFields["搜索设置"].firstMatch.exists
            ? app.searchFields["搜索设置"].firstMatch
            : app.textFields["搜索设置"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        field.tap()
        field.typeText("权限")
        XCTAssertTrue(app.buttons.containing(.staticText, identifier: "设备权限").firstMatch.waitForExistence(timeout: 8))
        app.buttons["取消"].firstMatch.tap()
        let developer = app.buttons["开发者"].firstMatch
        for _ in 0..<8 where !developer.isHittable { app.swipeUp() }
        developer.tap()
        XCTAssertTrue(app.navigationBars["开发者"].waitForExistence(timeout: 8))
        // 开发者页分组改为默认展开的 Section（撤折叠），
        // 工具集直接可达
        tapSettingsRow("工具集", app: app)
        XCTAssertTrue(app.navigationBars["工具集"].waitForExistence(timeout: 8))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["开发者"].waitForExistence(timeout: 8))
    }

    func testSettingsOverviewAndUsageLink() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["drawer.open"].firstMatch.tap()
        app.buttons["设置"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 8))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "settings-overview"
        shot.lifetime = .keepAlways
        add(shot)
        app.buttons["查看用量"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["用量统计"].waitForExistence(timeout: 8))
        let metric = app.buttons["统计指标"].firstMatch
        XCTAssertTrue(metric.waitForExistence(timeout: 8))
        do {
            let detail = XCTAttachment(screenshot: app.screenshot())
            detail.name = "usage-detail"
            detail.lifetime = .keepAlways
            add(detail)
            metric.tap()
            app.buttons["usage.metric.cost"].firstMatch.tap()
            XCTAssertEqual(metric.value as? String, "估算费用")
            app.buttons["自定义"].firstMatch.tap()
            XCTAssertTrue(app.descendants(matching: .any)["usage.startDate"].firstMatch.waitForExistence(timeout: 5))
            XCTAssertTrue(app.descendants(matching: .any)["usage.endDate"].firstMatch.exists)
        }

    }

    func testTokenBudgetAndProfileEntry() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        XCTAssertTrue(app.buttons["drawer.open"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["topbar.voiceCall"].exists)
        app.buttons["drawer.open"].firstMatch.tap()
        app.buttons["设置"].firstMatch.tap()
        let edit = app.buttons.matching(NSPredicate(format: "label IN %@", ["设置预算", "调整预算"])).firstMatch
        edit.tap()
        let field = app.textFields["budget.amount"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 6), app.debugDescription)
        field.tap()
        let original = field.value as? String ?? ""
        if original.allSatisfy(\.isNumber), !original.isEmpty {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: original.count))
        }
        field.typeText("12345")
        app.navigationBars["Token 预算"].buttons["保存"].tap()
        XCTAssertTrue(app.navigationBars["Token 预算"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["调整预算"].firstMatch.waitForExistence(timeout: 6))
        app.buttons["查看用量"].tap()
        let adjust = app.buttons["调整预算"].firstMatch
        for _ in 0..<6 where !adjust.isHittable { app.swipeUp() }
        adjust.tap()
        app.textFields["budget.amount"].firstMatch.tap()
        XCTAssertEqual(app.textFields["budget.amount"].firstMatch.value as? String, "12345")
        let restore = original.allSatisfy(\.isNumber) && !original.isEmpty ? original : "0"
        app.textFields["budget.amount"].firstMatch.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + restore)
        app.navigationBars["Token 预算"].buttons["保存"].tap()
        XCTAssertTrue(app.navigationBars["Token 预算"].waitForNonExistence(timeout: 5))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 8))
        tapSettingsRow("档案", app: app)
        let identity = app.buttons.containing(.staticText, identifier: "形象与名称").firstMatch
        XCTAssertTrue(identity.waitForExistence(timeout: 8))
        identity.tap()
        XCTAssertTrue(app.navigationBars["形象与名称"].exists)
    }

    func testReminderSettingsAndSupportPages() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        app.buttons["drawer.open"].firstMatch.tap()
        app.buttons["设置"].firstMatch.tap()
        for name in ["主动提醒", "帮助", "关于"] {
            XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 8))
            tapSettingsRow(name, app: app)
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 8))
            switch name {
            case "主动提醒":
                app.buttons.containing(.staticText, identifier: "每日主动动态").firstMatch.tap()
                XCTAssertTrue(app.switches.firstMatch.waitForExistence(timeout: 8))
                app.navigationBars.buttons["BackButton"].firstMatch.tap()
            case "帮助":
                app.buttons["反馈与支持"].firstMatch.tap()
                XCTAssertTrue(app.buttons["提交反馈"].firstMatch.exists)
            default:
                XCTAssertTrue(app.staticTexts["基于 Hermes Agent 的原生应用"].firstMatch.exists)
            }
            app.navigationBars.buttons["BackButton"].firstMatch.tap()
        }
    }

    private func tapSettingsRow(_ name: String, app: XCUIApplication) {
        let list = app.collectionViews.firstMatch
        let row = list.buttons[name].firstMatch
        for _ in 0..<9 {
            if row.exists, row.isHittable {
                let y = row.frame.midY
                if y > app.frame.minY + 174 && y < app.frame.maxY - 72 {
                    row.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).tap()
                    return
                }
                if y <= app.frame.minY + 174 { list.swipeDown(); continue }
            }
            list.swipeUp()
        }
        row.tap()
    }


    func testDevicePermissionsAndServiceConnections() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        app.buttons["drawer.open"].firstMatch.tap()
        app.buttons["设置"].firstMatch.tap()
        tapSettingsRow("连接器", app: app)
        XCTAssertTrue(app.navigationBars["连接器"].waitForExistence(timeout: 6))
        app.buttons["已连接"].firstMatch.tap()
        XCTAssertFalse(app.buttons["日历"].exists)
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        tapSettingsRow("设备权限", app: app)
        XCTAssertTrue(app.navigationBars["设备与权限"].waitForExistence(timeout: 6))
    }

    func testDeployAndCronFromCompactDeveloperMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        app.buttons["drawer.open"].firstMatch.tap()
        app.buttons["设置"].firstMatch.tap()
        tapSettingsRow("开发者", app: app)
        XCTAssertFalse(app.buttons["部署包"].exists)
        app.buttons["运行"].firstMatch.tap()
        tapSettingsRow("部署包", app: app)
        let scope = app.buttons.containing(.staticText, identifier: "安装范围").firstMatch
        scope.tap()
        XCTAssertTrue(app.navigationBars["安装范围"].waitForExistence(timeout: 8))
        app.buttons["完成"].firstMatch.tap()
        app.buttons["查看安装清单"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["安装清单"].waitForExistence(timeout: 8))
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        app.navigationBars.buttons["BackButton"].firstMatch.tap()
        tapSettingsRow("定时任务", app: app)
        XCTAssertTrue(app.navigationBars["定时任务"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.staticTexts["统计"].exists)
    }

    func testMemoryAndAccountWorkflows() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        app.buttons["drawer.open"].firstMatch.tap()
        app.buttons["设置"].firstMatch.tap()
        for (name, action) in [("频道配对","消息中继"), ("记忆","长期记忆"), ("账号授权","密钥测试")] {
            tapSettingsRow(name, app: app)
            XCTAssertTrue(app.navigationBars[name].waitForExistence(timeout: 8))
            app.buttons[action].firstMatch.tap()
            if name == "记忆" {
                XCTAssertTrue(app.navigationBars[action].waitForExistence(timeout: 8))
                app.navigationBars.buttons["BackButton"].firstMatch.tap()
            } else if name == "账号授权" {
                XCTAssertTrue(app.secureTextFields.firstMatch.exists)
            } else {
                XCTAssertTrue(app.buttons["生成绑定码"].firstMatch.exists)
            }
            app.navigationBars.buttons["BackButton"].firstMatch.tap()
        }
    }

    func testHomeNotificationSheetOpens() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "通知")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["通知"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["关闭"].exists)
    }

    /// 英文例：复现 A6——英文档下点齿轮，设置 sheet 应升起。
    func testSettingsSheetPresentsInEnglishLocale() {
        let app = launchDemo(["-appLanguage", "en"])
        openSettingsViaDrawerGear(app)
    }

    /// 中文对照例：同一路径中文态应打开（A6 对照组同轮实证：约 1 秒即见关闭钮）。
    func testSettingsSheetPresentsInChineseLocale() {
        let app = launchDemo(["-AppleLanguages", "(zh-Hans)"])
        openSettingsViaDrawerGear(app)
    }

    // MARK: - helper（与冒烟门 openSettings 同形：先证抽屉真开再点齿轮）

    private func launchDemo(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode"] + extra
        app.launch()
        XCTAssertTrue(
            app.tabBars.buttons["聊天"].waitForExistence(timeout: 25),
            "底栏应在场（标题硬编码中文，不本地化）"
        )
        return app
    }

    /// 经抽屉底条齿轮进设置；关闭钮 20 秒内应在场，验后点关闭钮收尾。
    /// 失败时断言信息带点按后快照与失败时快照，定位丢失段。
    private func openSettingsViaDrawerGear(
        _ app: XCUIApplication, line: UInt = #line
    ) {
        let opener = app.buttons["drawer.open"]
        XCTAssertTrue(
            opener.waitForExistence(timeout: 25),
            "抽屉开启钮应在场", line: line
        )
        opener.tap()
        let sideHeader = app.buttons["旁聊"]
        XCTAssertTrue(
            sideHeader.waitForExistence(timeout: 15),
            "抽屉应打开（旁聊组头在场）", line: line
        )
        let gear = app.buttons["设置"]
        XCTAssertTrue(
            gear.waitForExistence(timeout: 10),
            "抽屉底条设置钮应在场", line: line
        )
        let gearDeadline = Date().addingTimeInterval(10)
        while !gear.isHittable && Date() < gearDeadline {
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(gear.isHittable, "抽屉齿轮应可命中", line: line)
        // 探针 v3（测试侧）：点按前取基线快照（抽屉开、齿轮可命中时的常态）。
        print("[A6STATE] baseline " + snapshot(app, gear: gear, sideHeader: sideHeader))
        gear.tap()

        // 探针 v2（测试侧）：点按后 3 秒取快照，兼捕关闭钮是否曾短暂出现。
        Thread.sleep(forTimeInterval: 3)
        let snapAfterTap = snapshot(app, gear: gear, sideHeader: sideHeader)
        print("[A6STATE] afterTap " + snapAfterTap)
        var closeSeenTransiently = false
        for _ in 0..<10 {
            if app.buttons["关闭设置"].exists {
                closeSeenTransiently = true
                break
            }
            Thread.sleep(forTimeInterval: 0.5)
        }

        let closeButton = app.buttons["关闭设置"]
        let opened = closeButton.waitForExistence(timeout: 20)
        if !opened {
            let snapAtFailure = snapshot(app, gear: gear, sideHeader: sideHeader)
            XCTFail(
                "设置页应打开（关闭钮在场）。点按后快照：\(snapAfterTap)；"
                    + "关闭钮曾现：\(closeSeenTransiently)；失败时快照：\(snapAtFailure)",
                line: line
            )
            return
        }
        // 探针 v3：呈现后取快照（中文对照例的同刻常态，与英文失败快照对照）。
        print("[A6STATE] presented " + snapshot(app, gear: gear, sideHeader: sideHeader))
        closeButton.tap()
    }

    /// 点按后状态快照：齿轮/旁聊组头是否还在树里、是否可命中、sheet 数、窗口数、
    /// 底栏是否还在（根是否仍为 ContentView）、按钮/文本总数（盖层呈现会改数）。
    private func snapshot(
        _ app: XCUIApplication,
        gear: XCUIElement,
        sideHeader: XCUIElement
    ) -> String {
        "gear.exists=\(gear.exists) gear.hittable=\(gear.isHittable)"
            + " sideHeader.exists=\(sideHeader.exists)"
            + " sheets=\(app.sheets.count) windows=\(app.windows.count)"
            + " tabChat.exists=\(app.tabBars.buttons["聊天"].exists)"
            + " buttons=\(app.buttons.count) texts=\(app.staticTexts.count)"
    }
}
