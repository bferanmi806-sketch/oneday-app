import XCTest

/// OB 合包结构钉测（台账 174–179；DESIGN §391）：六条
/// 的形态把守——入口在场、单源复用、失败常驻、向导无
/// 付费面、个性化默认不漂移。读源码口径与既有结构测
/// 同制（整行注释不算代码）。
final class OBBundleStructureTests: XCTestCase {

    private func repoRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func source(_ relative: String) throws -> String {
        try String(
            contentsOf: repoRoot()
                .appendingPathComponent(relative),
            encoding: .utf8
        )
    }

    private func codeLines(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { line in
                let t = line.trimmingCharacters(in: .whitespaces)
                return !t.hasPrefix("///") && !t.hasPrefix("//")
            }
            .joined(separator: "\n")
    }

    // MARK: - 174 关系图

    func testCronGraphEntryAndViewExist() throws {
        let cron = try codeLines(
            source("Sources/OneDayApp/CronViews.swift")
        )
        XCTAssertTrue(cron.contains("CronRelationGraphView()"))
        let graph = try codeLines(
            source("Sources/OneDayApp/CronRelationGraphView.swift")
        )
        // 图数据只许走 Core 单源组装
        XCTAssertTrue(graph.contains("CronRelationGraph.build"))
        // 点任务进既有详情
        XCTAssertTrue(graph.contains("CronJobDetailView"))
    }

    // MARK: - 175 关于页版本信息

    func testHelpOmitsReleaseNotesAndAboutKeepsVersionInfo() throws {
        let support = try codeLines(
            source("Sources/OneDayApp/SettingsSupportViews.swift")
        )
        let helpStart = try XCTUnwrap(support.range(of: "struct HelpView")?.lowerBound)
        let aboutStart = try XCTUnwrap(support.range(of: "struct AboutView")?.lowerBound)
        let help = String(support[helpStart..<aboutStart])
        let about = String(support[aboutStart...])
        XCTAssertFalse(help.contains("ReleaseNotes.entries"))
        XCTAssertFalse(help.contains("ReleaseEvidenceCardView"))
        XCTAssertFalse(about.contains("ReleaseEvidenceCardView"))
        XCTAssertTrue(about.contains("oneday-app/releases"))
        XCTAssertTrue(about.contains("OneDayVersionLabel.hero"))
    }

    // MARK: - 176 全局搜索

    func testGlobalSearchReusesSingleSources() throws {
        let search = try codeLines(
            source("Sources/OneDayApp/GlobalSearchView.swift")
        )
        // 会话＝服务端搜索端点
        XCTAssertTrue(search.contains("searchSessions"))
        // 设置＝Core 目录搜索（与设置页内搜索同源）
        XCTAssertTrue(search.contains("SettingsCatalog.search"))
        // 定时＝共享店＋既有详情
        XCTAssertTrue(search.contains("sharedCronStore"))
        XCTAssertTrue(search.contains("CronJobDetailView"))
        // 文件＝名单店＋文件页定位信箱
        XCTAssertTrue(search.contains("sharedLibraryListStore"))
        XCTAssertTrue(search.contains("fileRevealPath"))
        // 入口在全部对话页
        let all = try codeLines(
            source("Sources/OneDayApp/AllConversationsView.swift")
        )
        XCTAssertTrue(all.contains("GlobalSearchView("))
    }

    func testSettingsRouteMappingIsShared() throws {
        let router = try codeLines(
            source("Sources/OneDayApp/AppRouter.swift")
        )
        XCTAssertTrue(router.contains("static func from("))
        let settings = try codeLines(
            source("Sources/OneDayApp/SettingsView.swift")
        )
        XCTAssertTrue(
            settings.contains(
                "SettingsRoute.from(destination: destination)"
            )
        )
    }

    func testProductDisplayNameLocalizesForChineseAndEnglish() throws {
        let data = try Data(
            contentsOf: repoRoot().appendingPathComponent(
                "App/Resources/InfoPlist.xcstrings"
            )
        )
        let catalog = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        let strings = try XCTUnwrap(catalog["strings"] as? [String: Any])
        let displayName = try XCTUnwrap(
            strings["CFBundleDisplayName"] as? [String: Any]
        )
        let localizations = try XCTUnwrap(
            displayName["localizations"] as? [String: Any]
        )

        func value(for locale: String) throws -> String {
            let entry = try XCTUnwrap(
                localizations[locale] as? [String: Any]
            )
            let unit = try XCTUnwrap(
                entry["stringUnit"] as? [String: Any]
            )
            return try XCTUnwrap(unit["value"] as? String)
        }

        XCTAssertEqual(try value(for: "zh-Hans"), "有天")
        XCTAssertEqual(try value(for: "zh-Hant"), "有天")
        XCTAssertEqual(try value(for: "en"), "Hodie")
        XCTAssertEqual(try value(for: "fr"), "Hodie")
        XCTAssertTrue(
            try codeLines(source("Project.swift"))
                .contains("\"CFBundleDisplayName\": \"Hodie\"")
        )
    }

    // MARK: - 177 空态编排

    func testEmptyStateComponentAndMigrations() throws {
        let design = try source(
            "Sources/OneDayDesign/EmptyState.swift"
        )
        XCTAssertTrue(design.contains("struct ODEmptyState"))
        // 2026-11-25 合并改钉（归因亲验）：all-8-issues 波次把
        // 空态改判为全面原生统一——ODEmptyState 直接委托系统
        // ContentUnavailableView，自研分阶入场（含减动效分支）
        // 随之退役；减动效/字号适配由系统件原生承担
        XCTAssertTrue(
            design.contains("ContentUnavailableView")
        )
        for file in [
            "Sources/OneDayApp/FeedView.swift",
            "Sources/OneDayApp/IdeasView.swift",
            "Sources/OneDayApp/DeliverablesView.swift",
            "Sources/OneDayApp/CronViews.swift",
        ] {
            let text = try codeLines(source(file))
            XCTAssertTrue(
                text.contains(file.hasSuffix("CronViews.swift") ? "SettingsEmptyStateCard(" : "ODEmptyState("),
                "\(file) 主空态应走编排件"
            )
        }
    }

    // MARK: - 178 首启无付费面（OB-U6 定案把守）

    func testConnectWizardHasNoPaymentSurface() throws {
        let connect = try source(
            "Sources/OneDayApp/ConnectView.swift"
        )
        for token in [
            "StoreKit", "付费", "订阅", "购买",
            "purchase", "Purchase", "paywall",
        ] {
            XCTAssertFalse(
                connect.contains(token),
                "首连向导不得出现付费面符号：\(token)"
            )
        }
        // 欢迎面双出口在场（主路连接＋备路部署了解）
        XCTAssertTrue(connect.contains("connect.submit"))
        XCTAssertTrue(connect.contains("还没有部署或连接遇到问题？查看指南"))
    }

    // MARK: - 178/OB-I3 失败常驻

    func testFailureNoticesUsePersistentTier() throws {
        let chat = try codeLines(
            source("Sources/OneDayApp/ChatView.swift")
        )
        // 常驻档消费点不少于失败改判点数（删除×2/编辑/
        // 重生成/反应×2/照片汇总/文件被拒/文件汇总/
        // 无效路径/朗读 = 11）
        let occurrences = chat.components(
            separatedBy: "tier: .persistent"
        ).count - 1
        XCTAssertGreaterThanOrEqual(occurrences, 11)
        // showNotice 对常驻档不起计时
        XCTAssertTrue(
            chat.contains(
                "if let seconds = item.tier.autoDismissSeconds"
            )
        )
        // 图片查看器失败分型在场
        let viewer = try codeLines(
            source("Sources/OneDayApp/ImageViewerView.swift")
        )
        XCTAssertTrue(viewer.contains("isFailure: true"))
        XCTAssertTrue(
            viewer.contains("guard !notice.isFailure")
        )
    }

    // MARK: - 179 个性化

    func testPersonalizationWiring() throws {
        let appearance = try codeLines(
            source("Sources/OneDayApp/AppearanceView.swift")
        )
        // §503 改判：personalizationSection 拆为背景/
        // 圆角两节（原二合一节退役），键引用不变
        // 2026-11-25 合并改钉（归因亲验）：all-8-issues 波次
        // 外观页改版明示移除「气泡圆角」微调项（Appearance-
        // View 文件头注），bubbleCornerSection 与 chatBubble-
        // Style 键引用随之退役；Core 读口（Palette 侧断言）
        // 不动、仍由下方把守
        // 2026-12-05 测试口径更新改钉：外观 v4/v5 改
        // 版后纹理节独立成 AppearancePatternSection
        // 结构件（旧 personalizationSection 拆节的
        // patternSection 属性形态退役）
        XCTAssertTrue(appearance.contains("AppearancePatternSection"))
        XCTAssertFalse(appearance.contains("bubbleCornerSection"))
        XCTAssertTrue(
            appearance.contains(
                "AppearanceStorageKeys.chatBackground"
            )
        )
        let palette = try codeLines(
            source("Sources/OneDayDesign/Palette.swift")
        )
        // 圆角与聊天背景都走 Core 读口现读
        XCTAssertTrue(
            palette.contains("AppearancePreferences.bubbleStyle()")
        )
        XCTAssertTrue(
            palette.contains(
                "AppearancePreferences.backgroundStyle()"
            )
        )
        XCTAssertTrue(palette.contains("static var chatBackground"))
        // §503：聊天页背景层改走单源呈现面 ChatBack-
        // groundSurface（其内读 Palette.chatBack-
        // ground 个性化口＋图案叠绘），外观预览同面
        XCTAssertTrue(palette.contains("struct ChatBackgroundSurface"))
        XCTAssertTrue(palette.contains("Palette.chatBackground"))
        let chat = try codeLines(
            source("Sources/OneDayApp/ChatView.swift")
        )
        XCTAssertTrue(chat.contains("ChatBackgroundSurface()"))
    }
}
