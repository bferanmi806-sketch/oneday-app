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

    func testSwipeRowReveal() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        app.buttons["drawer.open"].firstMatch.tap()
        app.buttons["设置"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 10))
        usleep(800_000)
        tapSettingsRow("连接器", app: app)
        usleep(2_500_000)
        let barsBefore = app.navigationBars.allElementsBoundByIndex.map { $0.identifier }
        let cellsBefore = app.cells.count
        print("DIAG_BEFORE bars=\(barsBefore) cells=\(cellsBefore)")
        guard cellsBefore > 0 else { print("DIAG_NO_CELLS"); return }
        let cell = app.cells.element(boundBy: 0)
        let y = cell.frame.midY
        let from = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.maxX - 40, dy: y))
        let to = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.maxX - 250, dy: y))
        from.press(forDuration: 0.12, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.4)
        usleep(2_000_000)
        let barsAfter = app.navigationBars.allElementsBoundByIndex.map { $0.identifier }
        print("DIAG_AFTER bars=\(barsAfter) cells=\(app.cells.count)")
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

        // 分组目录后根列表变长、浅滚 4 次够不到
        // 「通知」行（2026-12-05 基线实证），改走
        // 共享的双向搜行
        tapSettingsRow("通知", app: app)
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
        // Q1 摘钮后口径（2026-12-05）：「查看用量」
        // 钮已删，改点顶栏用量面板整卡点透进用量详
        // 情页；详情页现行标题「用量」
        openUsageDetailFromSettingsRoot(app)
        XCTAssertTrue(app.navigationBars["用量"].waitForExistence(timeout: 8))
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
        // 搜索取消钮已退役（现行 searchable 无取消
        // 钮，实跑实证仅键盘键同名）：删查询词回根列
        // 表，后续上滑找行顺带收键盘
        field.tap()
        field.typeText(String(
            repeating: XCUIKeyboardKey.delete.rawValue, count: 2))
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
        // 裸启动改 demo 启动（2026-12-05）：干净机裸
        // 启停在连接面、抽屉入口永不出现
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        app.buttons["drawer.open"].firstMatch.tap()
        app.buttons["设置"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 8))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "settings-overview"
        shot.lifetime = .keepAlways
        add(shot)
        // Q1 摘钮后口径：点顶栏用量面板整卡点透进
        // 用量详情页（标题「用量」）
        openUsageDetailFromSettingsRoot(app)
        XCTAssertTrue(app.navigationBars["用量"].waitForExistence(timeout: 8))
        let costSegment = app.buttons["usage.metric.cost"].firstMatch
        // 指标切换段在报告栈内、用量数据加载成功才
        // 渲染（UsageDetailView reportStack 条件）；
        // demo 启动无服务器用量数据时整段不呈——
        // 上滑寻段，寻到才验切换（真数据构造性前置，
        // 缺席如实留痕、不假绿）
        for _ in 0..<4 where !costSegment.exists {
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.5)
        }
        do {
            let detail = XCTAttachment(screenshot: app.screenshot())
            detail.name = "usage-detail"
            detail.lifetime = .keepAlways
            add(detail)
            if costSegment.exists {
                costSegment.tap()
                XCTAssertTrue(costSegment.isSelected)
            } else {
                print("Overview：demo 无用量数据，指标段缺席，跳过切换断言")
            }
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
        // Q1 摘钮后口径（2026-12-05）：预算入口只在
        // 用量详情页——设置根点顶栏面板整卡点透进详
        // 情页，再点「设置/调整预算」行开编辑器（旧
        // 版在设置根直点编辑行、行已随摘钮迁走）
        openUsageDetailFromSettingsRoot(app)
        XCTAssertTrue(app.navigationBars["用量"].waitForExistence(timeout: 8))
        let edit = app.buttons.matching(NSPredicate(format: "label IN %@", ["设置预算", "调整预算"])).firstMatch
        for _ in 0..<6 where !edit.isHittable { app.swipeUp() }
        edit.tap()
        let field = app.textFields["budget.amount"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 6), app.debugDescription)
        field.tap()
        let original = field.value as? String ?? ""
        // 清空须稳：点按落点决定光标位、退格数按原值
        // 长会删不净（实跑实证拼成 1234512345）——
        // 点右缘把光标送到末尾、退格留余量、验空
        if original.allSatisfy(\.isNumber), !original.isEmpty {
            field.coordinate(
                withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)
            ).tap()
            field.typeText(String(
                repeating: XCUIKeyboardKey.delete.rawValue,
                count: original.count + 10))
        }
        field.typeText("12345")
        app.navigationBars["Token 预算"].buttons["保存"].tap()
        XCTAssertTrue(app.navigationBars["Token 预算"].waitForNonExistence(timeout: 5))
        // 保存后仍在用量详情页：入口行已变「调整预算」，
        // 重开编辑器验值已落（旧版经「查看用量」回根
        // 的路径随摘钮作废）
        XCTAssertTrue(app.buttons["调整预算"].firstMatch.waitForExistence(timeout: 6))
        let adjust = app.buttons["调整预算"].firstMatch
        for _ in 0..<6 where !adjust.isHittable { app.swipeUp() }
        adjust.tap()
        app.textFields["budget.amount"].firstMatch.tap()
        XCTAssertEqual(app.textFields["budget.amount"].firstMatch.value as? String, "12345")
        let restore = original.allSatisfy(\.isNumber) && !original.isEmpty ? original : "0"
        app.textFields["budget.amount"].firstMatch.coordinate(
            withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)
        ).tap()
        app.textFields["budget.amount"].firstMatch.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 15) + restore)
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

    /// 设置行定位（双向搜，2026-12-05 口径更新）：
    /// 自子页返回后列表停在原滚动位、目标行可能在
    /// 当前位置上方——旧版只向下翻、上方行永不达
    /// （记忆行基线实证）。先向下搜一轮（原口径），
    /// 无果再向上搜一轮，仍无果直点让断言如实失败
    private func tapSettingsRow(_ name: String, app: XCUIApplication) {
        let list = app.collectionViews.firstMatch
        let row = app.buttons[name].firstMatch
        func attempt() -> Bool {
            guard row.exists, row.isHittable else { return false }
            let y = row.frame.midY
            guard y > app.frame.minY + 174,
                  y < app.frame.maxY - 72 else { return false }
            row.coordinate(
                withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)
            ).tap()
            return true
        }
        // 滑动态势走 app 级（子页无 collectionView 时
        // list.swipeUp 会抛错，实跑实证）；每滑后落定
        // 再判，防滚动中帧漂移误判带外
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
        if attempt() { return }
        row.tap()
    }

    /// 设置根 → 用量详情页（Q1 摘钮后的唯一路径：
    /// 点顶栏用量面板整卡点透；面板钮的无障碍标签
    /// 由用量表文案组成、含「Token 用量」）
    private func openUsageDetailFromSettingsRoot(_ app: XCUIApplication) {
        let panel = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "Token 用量")
        ).firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 8))
        // sheet 升起动画未落定时首点可能被吞：等可命
        // 中再点、未进详情页补点一次
        for _ in 0..<2 {
            let deadline = Date().addingTimeInterval(5)
            while !panel.isHittable, Date() < deadline {
                Thread.sleep(forTimeInterval: 0.25)
            }
            panel.tap()
            if app.navigationBars["用量"]
                .waitForExistence(timeout: 5) {
                return
            }
        }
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
        // 分组目录口径（2026-12-05）：开发者页分组
        // 已改默认展开的 Section、紧凑菜单（「运行」）
        // 前提退役——部署包行直达，不再先点开菜单
        tapSettingsRow("部署包", app: app)
        let scope = app.buttons.containing(.staticText, identifier: "安装范围").firstMatch
        XCTAssertTrue(scope.waitForExistence(timeout: 8))
        scope.tap()
        XCTAssertTrue(app.navigationBars["安装范围"].waitForExistence(timeout: 8))
        app.buttons["完成"].firstMatch.tap()
        let manifest = app.buttons["查看安装清单"].firstMatch
        XCTAssertTrue(manifest.waitForExistence(timeout: 8))
        manifest.tap()
        XCTAssertTrue(app.navigationBars["安装清单"].waitForExistence(timeout: 8))
        // 逐层回退并等落定（转场期点按会被吞，实跑
        // 实证：单点 Back 后目标页 8 秒未呈）——每层
        // 点后等目标标题，未呈重试、最多三轮
        for title in ["部署包", "开发者"] {
            for _ in 0..<3
            where !app.navigationBars[title].exists {
                app.navigationBars.buttons["BackButton"]
                    .firstMatch.tap()
                _ = app.navigationBars[title]
                    .waitForExistence(timeout: 3)
            }
            XCTAssertTrue(
                app.navigationBars[title].exists,
                "回退到「\(title)」页失败")
        }
        // 定时任务行点按重试（转场落定前点按会被吞，
        // 实跑实证单点后 8 秒未呈页）
        for _ in 0..<3
        where !app.navigationBars["定时任务"].exists {
            tapSettingsRow("定时任务", app: app)
            _ = app.navigationBars["定时任务"]
                .waitForExistence(timeout: 4)
        }
        XCTAssertTrue(
            app.navigationBars["定时任务"].exists,
            "定时任务页未呈")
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
        // 底栏标题随语言本地化（英文档下「对话」格
        // 不以中文标签出现，实跑实证）：以底栏首格
        // 在场判主界面已达，不钉具体语言标题
        XCTAssertTrue(
            app.tabBars.firstMatch.buttons.element(boundBy: 0)
                .waitForExistence(timeout: 25),
            "底栏应在场"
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
            + " tabChat.exists=\(app.tabBars.buttons["对话"].exists)"
            + " buttons=\(app.buttons.count) texts=\(app.staticTexts.count)"
    }

    /// backlog 204 关闭条件：语言切换器含法语选项且可达可切换。
    /// 当年法语译文进包但切换器无入口被判未交付；本例走真路径
    /// 抽屉→设置→语言→应用语言菜单，断言 Français 在场，
    /// 点选后导航题即时变 Langue（即时生效）。
    func testLanguageSwitcherOffersFrenchAndApplies() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        app.buttons["drawer.open"].firstMatch.tap()
        app.buttons["设置"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 10))
        // 语言行经设置搜索直达（根列表行形态随分组变化，搜索恒定）
        let search = app.searchFields.firstMatch
        if search.waitForExistence(timeout: 5) {
            search.tap()
            search.typeText("语言")
            let hit = app.buttons.matching(
                NSPredicate(format: "label CONTAINS %@", "语言")
            ).firstMatch
            XCTAssertTrue(hit.waitForExistence(timeout: 8))
            hit.tap()
        } else {
            tapSettingsRow("语言", app: app)
        }
        XCTAssertTrue(app.navigationBars["语言"].waitForExistence(timeout: 8))
        let picker = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "应用语言")
        ).firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 8))
        picker.tap()
        let french = app.buttons["Français"].firstMatch
        XCTAssertTrue(french.waitForExistence(timeout: 8))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "language-switcher-french"
        shot.lifetime = .keepAlways
        add(shot)
        french.tap()
        // 即时生效：根重建后任一法语标志在场（导航题/设置题/选择器值）
        let langue = app.navigationBars["Langue"]
        let reglages = app.navigationBars["Réglages"]
        let pickerFr = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@", "Français")
        ).firstMatch
        let quickStart = app.staticTexts["Démarrage rapide"].firstMatch
        let deadline = Date().addingTimeInterval(10)
        var applied = false
        while Date() < deadline {
            if langue.exists || reglages.exists || pickerFr.exists || quickStart.exists {
                applied = true
                break
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        XCTAssertTrue(applied)
    }
}
