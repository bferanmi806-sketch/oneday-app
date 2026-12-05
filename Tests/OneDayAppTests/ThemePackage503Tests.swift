import XCTest

/// §503 主题包（2026-11-24）：AI 全宽底衬卡形态、
/// 主题整包接线、外观页重构与两页迁家的装配钉
/// （源代码装配断言，与 ReplyRenderingAlignment-
/// Tests/StreamingTokenScopeTests 同式）。数值与
/// 对比口径的实算钉在 Core ChatThemeTests（闸⑥
/// 改判/闸⑨/整包定值/新键持久化）
final class ThemePackage503Tests: XCTestCase {

    private func sourceText(_ relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(
            contentsOf: root.appendingPathComponent(relative),
            encoding: .utf8
        )
    }

    /// AI 气泡宽度规矩：§503 的全宽卡口径于
    /// 2026-12-04 气泡限宽统一（用户亲点）：取消
    /// 2026-12-02 的「宽类」二分——所有助手气
    /// 泡（落定与流式直播卡）同读
    /// bubbleMaxWidthFraction＋贴合，满宽支路
    /// （capsProseWidth／hasWideSegments 分类）
    /// 不许复活；卡面仍走 Palette.bubbleFill
    /// （主题 aiCard 读口）；§263 窄列几何（左
    /// 缘占屏比）在 ChatView 不许残留
    func testAssistantCardIsFullWidth503() throws {
        let chat = try sourceText("Sources/OneDayApp/ChatView.swift")
        XCTAssertTrue(chat.contains("AssistantProseLayout"))
        XCTAssertTrue(chat.contains("assistantBubbleMaxWidth"))
        XCTAssertFalse(
            chat.contains("capsProseWidth"),
            "2026-12-04 统一后限宽分类支路不许复活"
        )
        XCTAssertFalse(
            chat.contains("forAssistantText: livePublishedText"),
            "流式直播卡不再按快照分类判宽"
        )
        XCTAssertTrue(chat.contains("Palette.bubbleFill"))
        XCTAssertFalse(chat.contains("assistantTextWidthFraction"))
        XCTAssertFalse(chat.contains("assistantTextLeadingFraction"))
        XCTAssertFalse(chat.contains("columnCap"))
        // 限宽单源：比例与派生宽只许在 OneDayMetrics
        let metrics = try sourceText("Sources/OneDayDesign/Palette.swift")
        XCTAssertTrue(metrics.contains("bubbleMaxWidthFraction"))
        XCTAssertTrue(metrics.contains("assistantProseTextWidth"))
        // 原生散文 cell 同规矩：封顶约束＋让位右缘
        let native = try sourceText("Sources/OneDayApp/ChatNativeList.swift")
        XCTAssertTrue(native.contains("assistantWidthCapConstraint"))
        XCTAssertTrue(native.contains("bubbleMaxWidthFraction"))
    }

    /// 文宽单源：量测三面同读 OneDayMetrics.
    /// assistantTextWidth，不许再各自拼算
    func testTextWidthSingleSource503() throws {
        let metrics = try sourceText("Sources/OneDayDesign/Palette.swift")
        XCTAssertTrue(metrics.contains("static func assistantTextWidth"))
        let layout = try sourceText(
            "Sources/OneDayApp/LayoutProductService.swift")
        XCTAssertTrue(layout.contains(
            "OneDayMetrics.assistantProseTextWidth(screenWidth: screenWidth)"),
            "2026-12-04 统一后产物宽走封顶内文宽")
        let heights = try sourceText(
            "Sources/OneDayApp/ChatNativeRowHeight.swift")
        XCTAssertTrue(heights.contains(
            ".assistantTextWidth(screenWidth: screenWidth)"))
    }

    /// 预览单数据源：外观预览与聊天页共用 Chat-
    /// BackgroundSurface、双边气泡走 Palette 现读
    /// 且带真字；旧假预览（空形状 previewBubble＋
    /// 写死 pageBG 底）不许残留
    func testPreviewSharesLiveSources503() throws {
        let appearance = try sourceText(
            "Sources/OneDayApp/AppearanceView.swift")
        XCTAssertTrue(appearance.contains("ChatBackgroundSurface()"))
        XCTAssertTrue(appearance.contains("Palette.userBubbleFill"))
        XCTAssertTrue(appearance.contains("Palette.bubbleFill"))
        XCTAssertTrue(appearance.contains("Palette.userBubbleText"))
        XCTAssertFalse(appearance.contains("previewBubble"))
        XCTAssertFalse(appearance.contains("Palette.pageBG"))
        // 主题包节与主题色圆点排（色点＋名下沉）在
        // 位、强调色覆盖键在页内接线；背景节「默认」
        // 即跟随主题整包背景行（旧横滑图卡 theme-
        // Card／预设点列 accentPresets／「跟随主题」
        // 字面行随外观 v4/v5 改版退役，2026-12-05
        // 测试口径更新改钉现行形态）
        XCTAssertTrue(appearance.contains("AppearanceThemePackSection"))
        XCTAssertTrue(appearance.contains("AppearanceThemeDotRow"))
        XCTAssertTrue(appearance.contains(
            "AppearanceStorageKeys.chatAccentOverride"))
        XCTAssertTrue(appearance.contains("AppearanceChatBackgroundSection"))
        // 聊天页背景层同面（双面同源的另一半）
        let chat = try sourceText("Sources/OneDayApp/ChatView.swift")
        XCTAssertTrue(chat.contains("ChatBackgroundSurface()"))
    }

    /// 两页迁家：语言页承语言键与勾选行、互动页承
    /// 两反应键；外观页不再有两节残留
    func testLanguageAndReactionPagesMoved503() throws {
        let language = try sourceText(
            "Sources/OneDayApp/LanguageSettingsView.swift")
        XCTAssertTrue(language.contains("LanguageStorageKeys.appLanguage"))
        XCTAssertTrue(language.contains("AppLanguagePreference.allCases"))
        let reaction = try sourceText(
            "Sources/OneDayApp/ReactionSettingsView.swift")
        XCTAssertTrue(reaction.contains(
            "ChatReactionsFloatingBarFeature.defaultsKey"))
        XCTAssertTrue(reaction.contains(
            "ChatReactionsAISelfFeature.defaultsKey"))
        XCTAssertTrue(reaction.contains(
            "refreshSelfReactionsAvailability"))
        let appearance = try sourceText(
            "Sources/OneDayApp/AppearanceView.swift")
        XCTAssertFalse(appearance.contains("languageSection"))
        XCTAssertFalse(appearance.contains("replyPresentationSection"))
        XCTAssertFalse(appearance.contains(
            "ChatReactionsFloatingBarFeature"))
        XCTAssertFalse(appearance.contains(
            "ChatReactionsAISelfFeature"))
        // 路由与目录接线在位
        let settings = try sourceText(
            "Sources/OneDayApp/SettingsView.swift")
        XCTAssertTrue(settings.contains("LanguageSettingsView()"))
        XCTAssertTrue(settings.contains("ReactionSettingsView()"))
    }

    /// 文字大小接线：聊天页读 chatTextSize 键、映
    /// 射走 fixedDynamicTypeSize 单源、列表面施环
    /// 境覆盖；外观页有同键写口
    func testTextSizeWiring503() throws {
        let chat = try sourceText("Sources/OneDayApp/ChatView.swift")
        XCTAssertTrue(chat.contains("AppearanceStorageKeys.chatTextSize"))
        XCTAssertTrue(chat.contains("fixedDynamicTypeSize"))
        XCTAssertTrue(chat.contains(".dynamicTypeSize(dynamicTypeSize)"))
        let appearance = try sourceText(
            "Sources/OneDayApp/AppearanceView.swift")
        XCTAssertTrue(appearance.contains(
            "AppearanceStorageKeys.chatTextSize"))
        XCTAssertTrue(appearance.contains(
            "AppearanceStorageKeys.chatAccentOverride"))
    }
}
