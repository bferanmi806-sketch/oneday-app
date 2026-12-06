import OneDayCore
import XCTest

/// 聊天主题与外观偏好：注册表完整性、气泡字/强调对比闸
/// （WCAGContrast 同式实算）、默认行、持久化默认/回落/
/// round-trip。表源以 ChatTheme.swift 为准。
final class ChatThemeTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suiteName = "oneday.tests.chattheme"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    /// 注册表：8 款、id 唯一非空、默认款居首、名非空
    func testRegistryShape() {
        XCTAssertEqual(ChatThemes.all.count, 8)
        XCTAssertEqual(ChatThemes.all.first?.id, ChatThemes.defaultID)
        XCTAssertEqual(ChatThemes.defaultID, "tencentBlue")
        XCTAssertEqual(
            Set(ChatThemes.all.map(\.id)).count, ChatThemes.all.count
        )
        for theme in ChatThemes.all {
            XCTAssertFalse(theme.displayName.isEmpty, theme.id)
        }
        XCTAssertEqual(ChatThemes.defaultTheme.id, "tencentBlue")
        XCTAssertEqual(
            Set(ChatThemes.all.map(\.id)),
            Set([
                "tencentBlue", "yiriban", "sangou", "greige", "iceBlue", "sage", "obsidian", "rose",
            ])
        )
    }

    /// 蔷薇整包定值钉（2026-12-06 主题简化：截图 8 色补齐粉色）
    func testRoseThemePack() {
        let theme = ChatThemes.theme(forID: "rose")
        XCTAssertEqual(theme.displayName, "蔷薇")
        XCTAssertEqual(theme.bubbleLight, 0xC2255C)
        XCTAssertEqual(theme.bubbleDark, 0xF783AC)
        XCTAssertEqual(theme.accentLight, 0xC2255C)
        XCTAssertEqual(theme.accentDark, 0xF783AC)
    }

    /// 查表回落：nil/空/未注册 id 一律回默认款
    func testLookupFallback() {
        XCTAssertEqual(ChatThemes.theme(forID: nil).id, "tencentBlue")
        XCTAssertEqual(ChatThemes.theme(forID: "").id, "tencentBlue")
        XCTAssertEqual(ChatThemes.theme(forID: "garbage").id, "tencentBlue")
        XCTAssertEqual(
            ChatThemes.theme(forID: "sangou").displayName, "墨色"
        )
        XCTAssertEqual(ChatThemes.theme(forID: "obsidian").id, "obsidian")
    }

    /// 默认「系统蓝」整包定值钉（防色值漂移）
    func testDefaultThemeMatchesTencentBluePack() {
        let theme = ChatThemes.defaultTheme
        XCTAssertEqual(theme.id, "tencentBlue")
        XCTAssertEqual(theme.displayName, "系统蓝")
        XCTAssertEqual(theme.bubbleLight, 0x0052D9)
        XCTAssertEqual(theme.bubbleDark, 0x0052D9)
        XCTAssertEqual(theme.bubbleTextLight, 0xFFFFFF)
        XCTAssertEqual(theme.bubbleTextDark, 0xFFFFFF)
        XCTAssertEqual(theme.accentLight, 0x0052D9)
        XCTAssertEqual(theme.accentDark, 0x6BA6FF)
        XCTAssertEqual(theme.tintLight, 0xE8F2FF)
        XCTAssertEqual(theme.tintDark, 0x102240)
        XCTAssertEqual(theme.aiCardLight, 0xF2F2F7)
        XCTAssertEqual(theme.aiCardDark, 0x212121)
        XCTAssertEqual(theme.backgroundLight, 0xFFFFFF)
        XCTAssertEqual(theme.backgroundDark, 0x000000)
    }

    /// 六套非默认主题的识别色钉住，防止整包被改回浅米色泡
    func testLegacyThemesUnchanged() {
        let sangou = ChatThemes.theme(forID: "sangou")
        XCTAssertEqual(sangou.displayName, "墨色")
        XCTAssertEqual(sangou.accentLight, 0x171717)
        XCTAssertEqual(sangou.bubbleLight, 0x171717)
        XCTAssertEqual(sangou.backgroundLight, 0xFFFFFF)

        let greige = ChatThemes.theme(forID: "greige")
        XCTAssertEqual(greige.displayName, "纸本")
        XCTAssertEqual(greige.accentLight, 0x0057B0)
        XCTAssertEqual(greige.bubbleLight, 0x37352F)

        let ice = ChatThemes.theme(forID: "iceBlue")
        XCTAssertEqual(ice.displayName, "晴空")
        XCTAssertEqual(ice.accentLight, 0x0B57D0)
        XCTAssertEqual(ice.bubbleLight, 0x0B57D0)

        let sage = ChatThemes.theme(forID: "sage")
        XCTAssertEqual(sage.displayName, "森绿")
        XCTAssertEqual(sage.accentLight, 0x0F6B3C)

        let obsidian = ChatThemes.theme(forID: "obsidian")
        XCTAssertEqual(obsidian.displayName, "极光")
        XCTAssertEqual(obsidian.accentLight, 0x4338CA)
        XCTAssertEqual(obsidian.bubbleLight, 0x4338CA)
        XCTAssertEqual(obsidian.bubbleDark, 0xC7D2FE)
    }

    /// 全款：气泡字对气泡 ≥4.5（可读底线，旧款也须守）
    func testBubbleTextContrastGate() {
        for theme in ChatThemes.all {
            let light = WCAGContrast.ratio(
                hexForeground: theme.bubbleTextLight,
                hexBackground: theme.bubbleLight
            )
            let dark = WCAGContrast.ratio(
                hexForeground: theme.bubbleTextDark,
                hexBackground: theme.bubbleDark
            )
            XCTAssertGreaterThanOrEqual(
                light, 4.5, "\(theme.id) 浅档气泡字对比 \(light)"
            )
            XCTAssertGreaterThanOrEqual(
                dark, 4.5, "\(theme.id) 暗档气泡字对比 \(dark)"
            )
        }
    }

    /// 默认日轮：强调 / 卡面 / 背景对比闸（旧五套色值
    /// 不动，其历史压线不在本钉范围）
    func testYiribanContrastGates() {
        let theme = ChatThemes.theme(forID: "yiriban")
        let lightAccentChecks: [(UInt32, String)] = [
            (0xFCFCFC, "页底"),
            (0xFFFFFF, "卡面"),
            (theme.tintLight, "弱面"),
            (theme.aiCardLight, "AI卡"),
        ]
        for (bg, label) in lightAccentChecks {
            let ratio = WCAGContrast.ratio(
                hexForeground: theme.accentLight, hexBackground: bg
            )
            XCTAssertGreaterThanOrEqual(
                ratio, 4.5, "yiriban 浅档强调对\(label) \(ratio)"
            )
        }
        let darkAccentChecks: [(UInt32, String)] = [
            (0x000000, "纯黑"),
            (0x1C1C1E, "surface暗"),
            (0x2C2C2E, "泡面暗"),
            (theme.tintDark, "弱面暗"),
        ]
        for (bg, label) in darkAccentChecks {
            let ratio = WCAGContrast.ratio(
                hexForeground: theme.accentDark, hexBackground: bg
            )
            XCTAssertGreaterThanOrEqual(
                ratio, 4.5, "yiriban 暗档强调对\(label) \(ratio)"
            )
        }
        for dark in [false, true] {
            let card = theme.aiCardFill(dark: dark)
            let ink: UInt32 = dark ? 0xFFFFFF : 0x11191C
            let textRatio = WCAGContrast.ratio(
                hexForeground: ink, hexBackground: card
            )
            XCTAssertGreaterThanOrEqual(
                textRatio, 4.5, "yiriban 卡字 dark=\(dark) \(textRatio)"
            )
            let bg = theme.chatBackground(dark: dark)
            let cardRatio = WCAGContrast.ratio(
                hexForeground: card, hexBackground: bg
            )
            XCTAssertGreaterThanOrEqual(
                cardRatio, 1.10, "yiriban 卡/背景 dark=\(dark) \(cardRatio)"
            )
            XCTAssertLessThanOrEqual(
                cardRatio, 1.60, "yiriban 卡/背景 dark=\(dark) \(cardRatio)"
            )
        }
        let bubDarkPage = WCAGContrast.ratio(
            hexForeground: theme.bubbleDark, hexBackground: 0x000000
        )
        XCTAssertGreaterThanOrEqual(
            bubDarkPage, 2.9, "yiriban 暗泡对黑 \(bubDarkPage)"
        )
    }

    func testAvatarTierMapping() {
        XCTAssertEqual(
            AvatarSizeTier.allCases, [.small, .medium, .large]
        )
        XCTAssertEqual(AvatarSizeTier.small.capsulePointSize, 24)
        XCTAssertEqual(AvatarSizeTier.medium.capsulePointSize, 28)
        XCTAssertEqual(AvatarSizeTier.large.capsulePointSize, 34)
        XCTAssertEqual(AvatarSizeTier.small.emptyStatePointSize, 48)
        XCTAssertEqual(AvatarSizeTier.medium.emptyStatePointSize, 56)
        XCTAssertEqual(AvatarSizeTier.large.emptyStatePointSize, 68)
        for tier in AvatarSizeTier.allCases {
            XCTAssertEqual(
                tier.emptyStatePointSize, tier.capsulePointSize * 2
            )
            XCTAssertEqual(AvatarSizeTier(rawValue: tier.rawValue), tier)
            XCTAssertFalse(tier.displayName.isEmpty)
        }
    }

    /// 持久化：未设＝默认腾讯蓝；写入 round-trip；脏值回落
    func testPersistenceDefaultsAndRoundTrip() {
        XCTAssertEqual(
            AppearancePreferences.chatTheme(in: defaults).id, "tencentBlue"
        )
        XCTAssertEqual(
            AppearancePreferences.avatarTier(in: defaults), .medium
        )
        AppearancePreferences.setChatTheme(id: "greige", in: defaults)
        XCTAssertEqual(
            AppearancePreferences.chatTheme(in: defaults).id, "greige"
        )
        XCTAssertEqual(
            defaults.string(forKey: AppearanceStorageKeys.chatTheme),
            "greige"
        )
        AppearancePreferences.setAvatarTier(.large, in: defaults)
        XCTAssertEqual(
            AppearancePreferences.avatarTier(in: defaults), .large
        )
        XCTAssertEqual(
            defaults.string(forKey: AppearanceStorageKeys.avatarSize),
            "large"
        )
        defaults.set("junk", forKey: AppearanceStorageKeys.chatTheme)
        defaults.set("junk", forKey: AppearanceStorageKeys.avatarSize)
        XCTAssertEqual(
            AppearancePreferences.chatTheme(in: defaults).id, "tencentBlue"
        )
        XCTAssertEqual(
            AppearancePreferences.avatarTier(in: defaults), .medium
        )
    }

    func testStorageKeysPinned() {
        XCTAssertEqual(AppearanceStorageKeys.appearanceMode, "appearanceMode")
        XCTAssertEqual(AppearanceStorageKeys.chatTheme, "chatTheme")
        XCTAssertEqual(AppearanceStorageKeys.avatarSize, "avatarSize")
    }
}

extension ChatThemeTests {
    /// 整包解析出口成对钉
    func testThemePackageResolution() {
        for theme in ChatThemes.all {
            XCTAssertEqual(
                theme.aiCardFill(dark: false), theme.aiCardLight, theme.id
            )
            XCTAssertEqual(
                theme.aiCardFill(dark: true), theme.aiCardDark, theme.id
            )
            XCTAssertEqual(
                theme.chatBackground(dark: false),
                theme.backgroundLight, theme.id
            )
            XCTAssertEqual(
                theme.chatBackground(dark: true),
                theme.backgroundDark, theme.id
            )
            XCTAssertEqual(
                theme.bubbleFill(dark: false), theme.bubbleLight, theme.id
            )
            XCTAssertEqual(
                theme.bubbleText(dark: false), theme.bubbleTextLight, theme.id
            )
            XCTAssertEqual(
                theme.bubbleFill(dark: true), theme.bubbleDark, theme.id
            )
            XCTAssertEqual(
                theme.bubbleText(dark: true), theme.bubbleTextDark, theme.id
            )
        }
    }

    func testTextSizeAccentAndBackground503() {
        XCTAssertEqual(
            AppearancePreferences.textSizeTier(in: defaults), .system
        )
        AppearancePreferences.setTextSizeTier(.large, in: defaults)
        XCTAssertEqual(
            AppearancePreferences.textSizeTier(in: defaults), .large
        )
        defaults.set("junk", forKey: AppearanceStorageKeys.chatTextSize)
        XCTAssertEqual(
            AppearancePreferences.textSizeTier(in: defaults), .system
        )

        XCTAssertNil(AppearancePreferences.accentOverride(in: defaults))
        AppearancePreferences.setAccentOverride(0x0088FF, in: defaults)
        XCTAssertEqual(
            AppearancePreferences.accentOverride(in: defaults), 0x0088FF
        )
        AppearancePreferences.setAccentOverride(nil, in: defaults)
        XCTAssertNil(AppearancePreferences.accentOverride(in: defaults))
        defaults.set(-1, forKey: AppearanceStorageKeys.chatAccentOverride)
        XCTAssertNil(AppearancePreferences.accentOverride(in: defaults))

        AppearancePreferences.setBackgroundStyle(.wechatGray, in: defaults)
        XCTAssertEqual(
            AppearancePreferences.backgroundStyle(in: defaults), .wechatGray
        )
        AppearancePreferences.setBackgroundStyle(.theme, in: defaults)
        XCTAssertEqual(
            AppearancePreferences.backgroundStyle(in: defaults), .theme
        )
        XCTAssertEqual(ChatBackgroundStyle.dots.patternKind, .dots)
        XCTAssertEqual(ChatBackgroundStyle.allCases.count, 12)
        XCTAssertEqual(ChatTextSizeTier.allCases.count, 5)
    }

    /// 在册七款 bubbleLight 防漂移钉
    func testThemeBubbleLightPinned() {
        let expected: [String: UInt32] = [
            "tencentBlue": 0x0052D9,
            "yiriban": 0x9A3412,
            "sangou": 0x171717,
            "greige": 0x37352F,
            "iceBlue": 0x0B57D0,
            "sage": 0x0F6B3C,
            "obsidian": 0x4338CA,
        ]
        XCTAssertEqual(Set(ChatThemes.all.map(\.id)), Set(expected.keys))
        for theme in ChatThemes.all {
            XCTAssertEqual(
                theme.bubbleLight, expected[theme.id],
                "\(theme.id) bubbleLight 漂移"
            )
        }
    }
}
