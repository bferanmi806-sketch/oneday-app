import XCTest

/// §449 探针（改前/改后同法同判据，基线与落码后各跑一轮对账）：
/// ①第 5 条：中枢开页时底栏在场与否——判据＝底栏元素帧
/// （不存在／高为 0／顶边已出窗口底三者居一为「已隐藏」）；
/// §502 改钉（归因见 DESIGN §502）：呈现由 push＋藏栏改
/// fullScreenCover 覆盖层后，底层底栏的 AX 帧恒在场、帧
/// 判据失效——判据增列「不可命中」（被覆盖层遮挡）为等
/// 价隐藏信号，帧三式保留兼容旧形态。另附截图留痕；
/// ②第 4 条旁证：点头像→中枢锚格分段（工作/身份）＋模型
/// 入口全数可命中的耗时，首开与重开各量一次。
/// 本探针在基线（rel-05106）上预期：第 5 条判 FAIL（底栏
/// 在场、与真机截图一致），第 4 条给出改前耗时基线。
final class HubPresentationProbeTests: XCTestCase {
    private func waitUntilHittable(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isHittable == true"), object: element
        )
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }


    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    func testChatHubDismissesByCloseAndRightSwipe() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode"]
        app.launch()
        let source = app.buttons["topbar.identityCapsule"]
        XCTAssertTrue(source.waitForExistence(timeout: 15))
        for swipe in [false, true] {
            source.tap()
            let close = app.buttons["关闭"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 5))
            if swipe {
                let window = app.windows.firstMatch
                let edge = window.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.48))
                let end = window.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.55))
                edge.press(forDuration: 0.1, thenDragTo: end)
            } else {
                close.tap()
            }
            XCTAssertTrue(close.waitForNonExistence(timeout: 5))
            XCTAssertTrue(source.isHittable)
        }
    }

    func testConnectedPresetSurvivesRelaunch() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["OD_AVATAR_PROBE"] == "1")
        let app = XCUIApplication()
        func openEditor() {
            app.buttons["topbar.identityCapsule"].firstMatch.tap()
            app.buttons["编辑头像与名称"].firstMatch.tap()
            app.buttons["更换虚拟形象"].firstMatch.tap()
        }
        app.launch()
        openEditor()
        let initial = app.buttons["昼夜自动，已选"].firstMatch
        try XCTSkipUnless(initial.exists, "仅在能恢复原预设的设备上测试")
        app.buttons["星星"].firstMatch.tap()
        app.buttons["完成"].firstMatch.tap()
        app.buttons["关闭"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 4)
        app.terminate()
        app.launch()
        openEditor()
        XCTAssertTrue(app.buttons["星星，已选"].firstMatch.exists)
        if app.buttons["昼夜自动"].firstMatch.exists {
            app.buttons["昼夜自动"].firstMatch.tap()
        }
        XCTAssertTrue(initial.exists)
        app.buttons["完成"].firstMatch.tap()
        app.buttons["关闭"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 3)
    }

    /// 手动真机联调会创建临时旁聊，常规测试套件跳过。
    func testConnectedStreamingReply() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["OD_LIVE_PROBE"] == "1")
        let app = XCUIApplication()
        app.launchArguments = ["-odLiveReplyProbe"]
        app.launch()
        app.buttons["drawer.open"].firstMatch.tap()
        app.buttons["新建会话"].firstMatch.tap()
        let placeholder = app.staticTexts["发消息…"].firstMatch
        XCTAssertTrue(placeholder.waitForExistence(timeout: 10))
        let frame = placeholder.frame
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
        app.typeText("Write a short paragraph about spring. End with SPRING-END. No tools.")
        app.buttons["发送"].firstMatch.tap()
        let reply = app.descendants(matching: .any).matching(NSPredicate(
            format: "(label CONTAINS %@ OR value CONTAINS %@) AND NOT (label CONTAINS %@ OR value CONTAINS %@)",
            "SPRING-END", "SPRING-END", "No tools", "No tools")).firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 100))
    }

    func testEachTabDisplaysItsOwnContent() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        let tabs = app.tabBars.firstMatch.buttons
        XCTAssertTrue(tabs.element(boundBy: 4).waitForExistence(timeout: 15))
        for pass in 0..<2 {
            for (index, title) in ["动态", "点子", "目标", "资源库"].enumerated() {
                let tab = tabs.element(boundBy: index + 1)
                let start = ContinuousClock.now
                tab.tap()
                XCTAssertTrue(app.staticTexts[title].firstMatch.waitForExistence(timeout: 12), title)
                if pass == 0 {
                    let image = XCTAttachment(screenshot: app.screenshot())
                    image.name = title
                    image.lifetime = .keepAlways
                    add(image)
                }
                print("TAB_CONTENT_READY", title, start.duration(to: .now))
            }
        }
        tabs.element(boundBy: 0).tap()
        XCTAssertTrue(app.buttons["drawer.open"].firstMatch.waitForExistence(timeout: 8))
    }

    func testCancelDeleteSideChatFromConfirmation() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        app.buttons["drawer.open"].firstMatch.tap()
        let sideChat = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "drawer.row.side.local."
        )).firstMatch
        XCTAssertTrue(sideChat.waitForExistence(timeout: 8))
        sideChat.press(forDuration: 0.7)
        app.buttons["删除会话"].firstMatch.tap()
        let title = app.staticTexts["删除这个旁聊？"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["删除"].isHittable)
        XCTAssertEqual(title.frame.midX, app.frame.midX, accuracy: 2)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "Delete side chat confirmation"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.buttons["取消"].tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        XCTAssertTrue(waitUntilHittable(sideChat, timeout: 5))
    }

    func testRenameDialogSubmitsTextAndRestoresDrawer() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        app.buttons["drawer.open"].firstMatch.tap()
        let side = app.buttons.matching(NSPredicate(
            format: "identifier BEGINSWITH %@", "drawer.row.side.local."
        )).firstMatch
        XCTAssertTrue(side.waitForExistence(timeout: 8))
        let id = side.identifier
        let row = app.buttons[id]
        row.press(forDuration: 0.7)
        app.buttons["重命名"].firstMatch.tap()
        let field = app.textFields["会话标题"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let original = try XCTUnwrap(field.value as? String)
        field.tap()
        field.typeText("X")
        app.buttons["保存"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("X"))
        row.press(forDuration: 0.7)
        app.buttons["重命名"].firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.press(forDuration: 1)
        let selectAll = app.menuItems["全选"]
        if selectAll.exists { selectAll.tap(); field.typeText(original) }
        app.buttons["保存"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5))
    }

    func testOpenExistingSideThreadAndReturn() throws {
        let app = XCUIApplication()
        // 裸启动改 demo 启动（2026-12-05）：干净机裸
        // 启停在连接面、抽屉入口不可点（基线实证首
        // 点即败）；演示装配自带本地旁聊行
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        let menu = app.buttons["drawer.open"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        // 抽屉真开信号＝旁聊组头在场（与 DrawerIA 同
        // 口径），动画落定后再点行
        XCTAssertTrue(app.buttons["旁聊"].firstMatch.waitForExistence(timeout: 10))
        let side = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "drawer.row.side.local.")).firstMatch
        try XCTSkipUnless(side.exists && side.isHittable, "需要一个可见的本地旁聊")
        side.tap()
        let ready = NSPredicate(format: "isHittable == true")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: menu)], timeout: 12), .completed)
        menu.tap()
        XCTAssertTrue(app.buttons["旁聊"].firstMatch.waitForExistence(timeout: 10))
        let mainRow = app.buttons["主线聊天"].firstMatch
        XCTAssertTrue(mainRow.waitForExistence(timeout: 10))
        mainRow.tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: menu)], timeout: 12), .completed)
    }

    func testContentTabHubsReturnToTheirSource() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans"]
        app.launch()
        let tabs = app.tabBars.firstMatch.buttons
        XCTAssertEqual(tabs.count, 5)
        let chatCapsule = app.buttons["topbar.identityCapsule"].firstMatch
        XCTAssertTrue(chatCapsule.waitForExistence(timeout: 8))
        let chatMenu = app.buttons["drawer.open"].firstMatch
        XCTAssertTrue(chatMenu.waitForExistence(timeout: 8))
        let menuFrame = chatMenu.frame
        let chatShot = XCTAttachment(screenshot: app.screenshot())
        chatShot.name = "shared-header-chat"
        chatShot.lifetime = .keepAlways
        add(chatShot)
        for index in 1..<5 {
            let tab = tabs.element(boundBy: index)
            tab.tap()
            let source = app.buttons["topbar.identityCapsule"].firstMatch
            XCTAssertTrue(source.waitForExistence(timeout: 8))
            XCTAssertEqual(source.frame.midX, app.frame.midX, accuracy: 2)
            XCTAssertEqual(app.buttons["drawer.open"].firstMatch.frame.minY, menuFrame.minY, accuracy: 2)
            XCTAssertTrue(app.buttons["drawer.open"].firstMatch.isHittable)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "shared-header-\(index)"
            shot.lifetime = .keepAlways
            add(shot)
            source.tap()
            let close = app.buttons["hub.close"].firstMatch
            XCTAssertTrue(close.waitForExistence(timeout: 8))
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 5))
            XCTAssertTrue(tab.isSelected)
        }
    }

    func testSideSwipeReturnsFromActivityThenHub() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode"]
        app.launch()
        let identity = app.buttons["topbar.identityCapsule"].firstMatch
        XCTAssertTrue(identity.waitForExistence(timeout: 15))
        identity.tap()
        let row = app.buttons["hub.activity.row"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.tap()
        let close = app.buttons["hub.activity.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        let window = app.windows.firstMatch
        func rightSwipe(_ y: CGFloat) {
            window.coordinate(withNormalizedOffset: .init(dx: 0.025, dy: y))
                .press(forDuration: 0.1, thenDragTo: window.coordinate(withNormalizedOffset: .init(dx: 0.88, dy: y)))
        }
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 6))
        XCTAssertTrue(row.isHittable)
        row.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 6))
        let grab = window.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: (close.frame.midY - 22) / window.frame.height))
        grab.press(forDuration: 0.1, thenDragTo: window.coordinate(withNormalizedOffset: .init(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(close.waitForNonExistence(timeout: 6))
        XCTAssertTrue(row.isHittable)
        rightSwipe(0.5)
        let returned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: identity)
        XCTAssertEqual(XCTWaiter.wait(for: [returned], timeout: 6), .completed)
    }

    func testHubSegmentsKeepTheSameHeaderAndShowThemedAudit() {
        let app = XCUIApplication()
        for appearance in ["light", "dark"] {
            app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans",
                                   "-AppleLanguages", "(zh-Hans)", "-appearanceMode", appearance]
            app.launch()
            let hub = app.buttons["topbar.identityCapsule"].firstMatch
            XCTAssertTrue(hub.waitForExistence(timeout: 15))
            hub.tap()
            let work = app.buttons["hub.segment.work"]
            let identity = app.buttons["hub.segment.identity"]
            let audit = app.buttons["hub.segment.audit"]
            XCTAssertTrue(waitUntilHittable(identity, timeout: 8))
            let headerY = work.frame.midY
            identity.tap()
            XCTAssertTrue(app.buttons["hub.identityProfile"].waitForExistence(timeout: 8))
            XCTAssertEqual(work.frame.midY, headerY, accuracy: 1)
            audit.tap()
            XCTAssertTrue(app.staticTexts["需要审核"].waitForExistence(timeout: 8))
            XCTAssertTrue(app.staticTexts["批准记录"].exists)
            XCTAssertEqual(work.frame.midY, headerY, accuracy: 1)
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "hub-audit-\(appearance)"
            shot.lifetime = .keepAlways
            add(shot)
            app.terminate()
        }
    }

    func testIdentityOverviewOpensStructuredDocument() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode"]
        app.launch()
        app.buttons["topbar.identityCapsule"].firstMatch.tap()
        app.buttons["身份"].firstMatch.tap()
        let profile = app.buttons["hub.identityProfile"]
        XCTAssertTrue(profile.waitForExistence(timeout: 8))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "identity-overview"
        shot.lifetime = .keepAlways
        add(shot)
        profile.tap()
        XCTAssertTrue(app.navigationBars["IDENTITY.md"].waitForExistence(timeout: 5))
    }

    func testNewSideChatAndReturnToMain() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode"]
        app.launch()
        let menu = app.buttons["drawer.open"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.tap()
        // 抽屉真开信号＝旁聊组头在场（与 DrawerIA 同
        // 口径）；旧版开抽屉后直点行、动画未落定即
        // 点空（基线实证第二程 waiter 超时），改先
        // 等组头与目标行在场再点
        XCTAssertTrue(app.buttons["旁聊"].firstMatch.waitForExistence(timeout: 10))
        let create = app.buttons["新建会话"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: 10))
        create.tap()
        let ready = NSPredicate(format: "isHittable == true")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: menu)], timeout: 8), .completed)
        menu.tap()
        XCTAssertTrue(app.buttons["旁聊"].firstMatch.waitForExistence(timeout: 10))
        let mainRow = app.buttons["主线聊天"].firstMatch
        XCTAssertTrue(mainRow.waitForExistence(timeout: 10))
        mainRow.tap()
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: menu)], timeout: 8), .completed)
    }

    func testPendingAndDecidedApprovalDetailsOpen() {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode"]
        app.launch()
        app.buttons["topbar.identityCapsule"].firstMatch.tap()
        app.buttons["审核"].firstMatch.tap()
        for id in ["hub.approval.pending", "hub.approval.history"] {
            let row = app.buttons[id].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 10), app.debugDescription)
            if !row.isHittable { app.swipeUp() }
            row.tap()
            let bar = app.navigationBars["审核详情"]
            XCTAssertTrue(bar.waitForExistence(timeout: 5))
            bar.buttons.firstMatch.tap()
        }
    }

    @MainActor
    func testAttachmentSheetShowsLibraryAndActions() {
        let app = openAttachmentPanel(appearance: "light")
        XCTAssertTrue(app.staticTexts["照片"].exists)
        XCTAssertTrue(app.buttons["拍照"].firstMatch.exists)
        let file = app.buttons["添加文件"].firstMatch
        let video = app.buttons["添加视频"].firstMatch
        XCTAssertTrue(file.isHittable)
        XCTAssertTrue(video.isHittable)
        XCTAssertGreaterThanOrEqual(file.frame.height, 44)
        XCTAssertEqual(file.frame.midY, video.frame.midY, accuracy: 2)
        XCTAssertGreaterThan(video.frame.maxY, app.frame.maxY - 100)
        captureAttachmentPanel(name: "Attachment panel light")

        file.tap()
        let cancel = app.buttons.matching(
            NSPredicate(format: "label IN %@", ["取消", "Cancel"])
        ).firstMatch
        XCTAssertTrue(waitUntilHittable(cancel, timeout: 8), app.debugDescription)
        XCTAssertFalse(file.exists)
        cancel.tap()
        let attach = app.buttons["添加附件"].firstMatch
        XCTAssertTrue(waitUntilHittable(attach, timeout: 8))
        attach.tap()
        XCTAssertTrue(waitUntilHittable(file, timeout: 8))
    }

    @MainActor
    func testAttachmentPanelDarkMode() {
        let app = openAttachmentPanel(appearance: "dark")
        XCTAssertTrue(app.buttons["添加文件"].firstMatch.isHittable)
        captureAttachmentPanel(name: "Attachment panel dark")
    }

    @MainActor
    func testAttachmentPanelAccessibilitySizeInLandscape() {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = openAttachmentPanel(
            appearance: "light", contentSize: "UICTContentSizeCategoryAccessibilityXXXL",
            orientation: .landscapeRight
        )
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        let scroll = app.scrollViews["attachmentPanel.scroll"].firstMatch
        guard scroll.waitForExistence(timeout: 5) else {
            captureAttachmentPanel(name: "Attachment panel landscape failure")
            return XCTFail(app.debugDescription)
        }
        let file = app.buttons["添加文件"].firstMatch
        let video = app.buttons["添加视频"].firstMatch
        for _ in 0..<4 where !video.isHittable { scroll.swipeUp() }
        XCTAssertTrue(video.isHittable)
        XCTAssertTrue(file.isHittable)
        XCTAssertLessThan(file.frame.maxY, video.frame.minY)
        XCTAssertGreaterThanOrEqual(file.frame.height, 44)
        captureAttachmentPanel(name: "Attachment panel accessibility landscape")
    }

    @MainActor
    private func openAttachmentPanel(
        appearance: String, contentSize: String? = nil, orientation: UIDeviceOrientation = .portrait
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode", "-appLanguage", "zh-Hans",
                               "-AppleLanguages", "(zh-Hans)", "-appearanceMode", appearance]
        if let contentSize {
            app.launchArguments += ["-UIPreferredContentSizeCategoryName", contentSize]
        }
        app.launch()
        XCUIDevice.shared.orientation = orientation
        let oriented = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            orientation.isLandscape ? app.frame.width > app.frame.height : app.frame.height > app.frame.width
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [oriented], timeout: 8), .completed)
        let attach = app.buttons["添加附件"].firstMatch
        XCTAssertTrue(waitUntilHittable(attach, timeout: 8))
        attach.tap()
        let panelTitle = app.staticTexts["照片"].firstMatch
        XCTAssertTrue(panelTitle.waitForExistence(timeout: 6), app.debugDescription)
        return app
    }

    @MainActor
    private func captureAttachmentPanel(name: String) {
        let panel = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        panel.name = name
        panel.lifetime = .keepAlways
        add(panel)
    }

    func testHubTabBarAndOpenTiming() throws {
        var lines: [String] = []
        let app = XCUIApplication()
        app.launchArguments = ["-odDemoMode"]
        app.launch()
        defer { app.terminate() }

        let capsuleEl = app.buttons["topbar.identityCapsule"]
        guard capsuleEl.waitForExistence(timeout: 30)
        else {
            emit(lines + ["VERDICT=PROBE-NOT-UP"])
            XCTFail("演示装配顶簇未出现")
            return
        }
        let win = app.windows.firstMatch.frame

        // 聊天态底栏基线（在场为正常）；元素不存在
        // 时读帧会抛错（K 轮实证），一律先判存在
        let tabBar = app.tabBars.firstMatch
        _ = tabBar.waitForExistence(timeout: 10)
        lines.append(
            "CHAT_TABBAR exists=\(tabBar.exists) "
                + "frame=\(tabBar.exists ? fmt(tabBar.frame) : "n/a")")

        // 首开：点胶囊中心（独立头像钮退役后的唯一
        // 入口），量到「✕ 在屏＋锚格＋模型入口齐」
        let first = openHubAndMeasure(app, entryEl: capsuleEl)
        lines.append(
            "FIRST_OPEN_MS=\(first.ms) ready=\(first.ready)")
        lines.append(
            "FIRST_SHELL_MS=\(first.shellMs)")
        let hubTab = app.tabBars.firstMatch
        let hubTabExists = hubTab.exists
        lines.append(
            "HUB_TABBAR exists=\(hubTabExists) "
                + "frame=\(hubTabExists ? fmt(hubTab.frame) : "n/a") "
                + "winH=\(Int(win.height))")
        let shot = XCTAttachment(
            screenshot: app.screenshot())
        shot.name = "hub-open-state"
        shot.lifetime = .keepAlways
        add(shot)
        let tabHidden = !hubTabExists
            || (hubTabExists && hubTab.frame.height == 0)
            || (hubTabExists && hubTab.frame.minY >= win.height - 1)
            || (hubTabExists && !hubTab.isHittable)
        lines.append("TABBAR_HIDDEN=\(tabHidden)")

        // 关枢纽回聊天
        hubCloseButton(app)?.tap()
        let backDeadline = Date().addingTimeInterval(6)
        while !capsuleEl.isHittable, Date() < backDeadline {
            Thread.sleep(forTimeInterval: 0.25)
        }
        lines.append("BACK_TO_CHAT=\(capsuleEl.isHittable)")
        // §449 变体 K 回归门：pop 回聊天后底栏须回归
        let tabAfter = app.tabBars.firstMatch
        _ = tabAfter.waitForExistence(timeout: 10)
        lines.append(
            "CHAT_TABBAR_AFTER exists=\(tabAfter.exists)")

        // 重开：同法量耗时（同会话热态，第 4 条主判据）
        let second = openHubAndMeasure(app, entryEl: capsuleEl)
        lines.append(
            "REOPEN_MS=\(second.ms) ready=\(second.ready)")
        lines.append(
            "REOPEN_SHELL_MS=\(second.shellMs)")
        hubCloseButton(app)?.tap()

        lines.append("VERDICT="
            + (tabHidden ? "TABBAR-HIDDEN" : "TABBAR-VISIBLE"))
        emit(lines)
        XCTAssertTrue(
            tabHidden,
            "中枢开页底栏仍在场可命中（第 5 条）："
                + "frame=\(hubTabExists ? fmt(hubTab.frame) : "n/a")")
        XCTAssertTrue(
            tabAfter.exists,
            "pop 回聊天后底栏未回归（变体 K 回归门）")
    }

    /// 点胶囊→轮询至中枢内容齐（✕ 在屏＋工作/身份两锚格
    /// ＋选择模型入口全数存在且可命中），返回耗时毫秒
    private func openHubAndMeasure(
        _ app: XCUIApplication, entryEl: XCUIElement
    ) -> (ms: Int, ready: Bool, shellMs: Int) {
        let origin = app.windows.firstMatch.coordinate(
            withNormalizedOffset: CGVector(dx: 0, dy: 0))
        let frame = entryEl.frame
        let start = Date()
        origin.withOffset(CGVector(
            dx: frame.midX, dy: frame.midY)).tap()
        var shellMs = -1
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if shellMs < 0, hubCloseButton(app) != nil {
                shellMs = Int(
                    Date().timeIntervalSince(start) * 1000)
            }
            if shellMs >= 0,
               segmentReady(app, "工作"),
               segmentReady(app, "身份"),
               modelEntryReady(app) {
                return (
                    Int(Date().timeIntervalSince(start) * 1000),
                    true, shellMs)
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return (
            Int(Date().timeIntervalSince(start) * 1000),
            false, shellMs)
    }

    private func segmentReady(
        _ app: XCUIApplication, _ name: String
    ) -> Bool {
        let seg = app.buttons[name]
        return seg.exists && seg.isHittable
    }

    private func modelEntryReady(_ app: XCUIApplication) -> Bool {
        let entry = app.buttons.matching(
            NSPredicate(format: "label BEGINSWITH '选择模型'")
        ).firstMatch
        return entry.exists && entry.isHittable
    }

    /// 枢纽 ✕（与 TopBarSingleActionTapTests 同口径：在屏语义）
    private func hubCloseButton(
        _ app: XCUIApplication
    ) -> XCUIElement? {
        let win = app.windows.firstMatch.frame
        for label in ["关闭", "Close"] {
            let el = app.buttons[label]
            if el.exists, el.isHittable,
               isFullyOnScreen(el.frame, in: win) {
                return el
            }
        }
        return app.buttons.allElementsBoundByIndex.first {
            $0.exists && $0.isHittable
                && isFullyOnScreen($0.frame, in: win)
                && $0.frame.minX < 70 && $0.frame.minY < 140
                && $0.frame.width <= 44 && $0.frame.width > 0
        }
    }

    private func isFullyOnScreen(
        _ frame: CGRect, in win: CGRect
    ) -> Bool {
        frame.width > 0 && frame.height > 0
            && frame.minX >= win.minX - 1
            && frame.minY >= win.minY - 1
            && frame.maxX <= win.maxX + 1
            && frame.maxY <= win.maxY + 1
    }

    private func fmt(_ rect: CGRect) -> String {
        String(
            format: "(%.0f,%.0f %.0f×%.0f)",
            rect.minX, rect.minY, rect.width, rect.height)
    }

    private func emit(_ lines: [String]) {
        let text = lines.joined(separator: "\n")
        print("HUB-PROBE-BEGIN")
        print(text)
        print("HUB-PROBE-END")
        let attachment = XCTAttachment(string: text)
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
