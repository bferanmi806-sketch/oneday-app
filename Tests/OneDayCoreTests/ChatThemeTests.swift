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

    /// 注册表：6 款（日轮默认＋既有五套）、id 唯一非空、
    /// 默认款居首、名非空
    func testRegistryShape() {
        XCTAssertEqual(ChatThemes.all.count, 6)
        XCTAssertEqual(ChatThemes.all.first?.id, ChatThemes.defaultID)
        XCTAssertEqual(ChatThemes.defaultID, "yiriban")
        XCTAssertEqual(
            Set(ChatThemes.all.map(\.id)).count, ChatThemes.all.count
        )
        for theme in ChatThemes.all {
            XCTAssertFalse(theme.displayName.isEmpty, theme.id)
        }
        XCTAssertEqual(ChatThemes.defaultTheme.id, "yiriban")
        XCTAssertEqual(
            Set(ChatThemes.all.map(\.id)),
            Set([
                "yiriban", "sangou", "greige", "iceBlue", "sage", "obsidian",
            ])
        )
    }

    /// 查表回落：nil/空/未注册 id 一律回默认款
    func testLookupFallback() {
        XCTAssertEqual(ChatThemes.theme(forID: nil).id, "yiriban")
        XCTAssertEqual(ChatThemes.theme(forID: "").id, "yiriban")
        XCTAssertEqual(ChatThemes.theme(forID: "garbage").id, "yiriban")
        XCTAssertEqual(
            ChatThemes.theme(forID: "sangou").displayName, "极简纸墨"
        )
        XCTAssertEqual(ChatThemes.theme(forID: "obsidian").id, "obsidian")
    }

    /// 默认「一日伴日轮」整包定值钉（防色值漂移）
    func testDefaultThemeMatchesYiribanPack() {
        let theme = ChatThemes.defaultTheme
        XCTAssertEqual(theme.id, "yiriban")
        XCTAssertEqual(theme.bubbleLight, 0xF0E6DA)
        XCTAssertEqual(theme.bubbleDark, 0x62584E)
        XCTAssertEqual(theme.bubbleTextLight, 0x1F1812)
        XCTAssertEqual(theme.bubbleTextDark, 0xFFF8F2)
        XCTAssertEqual(theme.accentLight, 0xA84A1A)
        XCTAssertEqual(theme.accentDark, 0xE08A55)
        XCTAssertEqual(theme.tintLight, 0xF9F0E8)
        XCTAssertEqual(theme.tintDark, 0x2A1C14)
        XCTAssertEqual(theme.aiCardLight, 0xF3EBE2)
        XCTAssertEqual(theme.aiCardDark, 0x2A241E)
        XCTAssertEqual(theme.backgroundLight, 0xFAF7F2)
        XCTAssertEqual(theme.backgroundDark, 0x161310)
    }

    /// 既有五套色值不变（新增默认不得改写旧行）
    func testLegacyThemesUnchanged() {
        let sangou = ChatThemes.theme(forID: "sangou")
        XCTAssertEqual(sangou.accentLight, 0x1D4ED8)
        XCTAssertEqual(sangou.aiCardLight, 0xF7F7F8)
        XCTAssertEqual(sangou.backgroundLight, 0xFFFFFF)

        let greige = ChatThemes.theme(forID: "greige")
        XCTAssertEqual(greige.accentLight, 0xB85D3B)
        XCTAssertEqual(greige.bubbleLight, 0xEFECE4)

        let ice = ChatThemes.theme(forID: "iceBlue")
        XCTAssertEqual(ice.accentLight, 0x2563EB)

        let sage = ChatThemes.theme(forID: "sage")
        XCTAssertEqual(sage.accentLight, 0x2F6F4E)

        let obsidian = ChatThemes.theme(forID: "obsidian")
        XCTAssertEqual(obsidian.accentLight, 0x18181B)
        XCTAssertEqual(obsidian.bubbleLight, 0x18181B)
        XCTAssertEqual(obsidian.bubbleDark, 0x3A3A3F)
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

    /// 持久化：未设＝默认日轮；写入 round-trip；脏值回落
    func testPersistenceDefaultsAndRoundTrip() {
        XCTAssertEqual(
            AppearancePreferences.chatTheme(in: defaults).id, "yiriban"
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
            AppearancePreferences.chatTheme(in: defaults).id, "yiriban"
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

    /// 在册六款 bubbleLight 防漂移钉
    func testThemeBubbleLightPinned() {
        let expected: [String: UInt32] = [
            "yiriban": 0xF0E6DA,
            "sangou": 0xF0F1F4,
            "greige": 0xEFECE4,
            "iceBlue": 0xE6EEF8,
            "sage": 0xE6EFE8,
            "obsidian": 0x18181B,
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
