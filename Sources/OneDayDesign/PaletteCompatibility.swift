import OneDayCore
import SwiftUI

/// Compatibility names for older in-app previews and archived visual tests.
/// New interface code should use `DesignTokens` directly.
public enum Palette {
    public static var currentChatTheme: ChatTheme {
        AppearancePreferences.chatTheme()
    }
    public static var bubbleFill: Color { DesignTokens.aiMessageBackground }
    public static var aiBubbleText: Color { DesignTokens.aiMessageText }
    public static var aiBubbleSecondaryText: Color { DesignTokens.secondaryText }
    public static var userBubbleFill: Color { DesignTokens.userBubbleFill }
    public static var userBubbleText: Color { DesignTokens.userBubbleText }
    public static var chatBackground: Color { DesignTokens.chatBackground }
    public static var primary: Color { DesignTokens.accent }
    public static var danger: Color { DesignTokens.danger }
    public static var success: Color { DesignTokens.success }
    public static var warning: Color { DesignTokens.warning }
    public static var primaryTint: Color { DesignTokens.accent.opacity(0.12) }
    public static var ink: Color { DesignTokens.primaryText }
    public static var pageBG: Color { DesignTokens.pageBackground }
    public static var inkSecondary: Color { DesignTokens.secondaryText }
    public static var settingsBG: Color { DesignTokens.groupedBackground }
    public static var inkSecondaryOnFill: Color { DesignTokens.secondaryText }
    public static var surface: Color { DesignTokens.cardSurface }
    public static var separator: Color { DesignTokens.separator }
    public static var hairline: Color { DesignTokens.separator }
    public static var selectionFill: Color { Color(uiColor: .systemFill) }
    public static var drawerSelectionFill: Color {
        DesignTokens.dynamicColor(light: 0xEEEFF1, dark: 0x2C2C2E)
    }
    public static var drawerHairline: Color {
        DesignTokens.dynamicColor(light: 0xE3E3E3, dark: 0x38383A)
    }
    public static var drawerSectionInk: Color {
        DesignTokens.dynamicColor(light: 0x9D9DA2, dark: 0x8E8E93)
    }
    public static var floatFill: Color { DesignTokens.dynamicColor(light: 0xF2F2F7, dark: 0x2C2C2E) }
    public static var fieldFill: Color { DesignTokens.dynamicColor(light: 0xF2F2F7, dark: 0x2C2C2E) }
    public static var fillSecondary: Color { Color(uiColor: .secondarySystemFill) }
    public static var inkMuted: Color { DesignTokens.tertiaryText }
    public static var inkQuaternary: Color { Color(uiColor: .quaternaryLabel) }
    public static var bodyInk: Color { DesignTokens.primaryText }
    public static var chatSurface: Color { DesignTokens.aiMessageBackground }
    public static var onPrimary: Color { Color(uiColor: .systemBackground) }
    public static var primaryPale: Color { DesignTokens.accent.opacity(0.12) }

    public static func wcagContrastRatio(
        _ foreground: UInt32, _ background: UInt32
    ) -> Double {
        WCAGContrast.ratio(
            hexForeground: foreground, hexBackground: background
        )
    }

    public static func wcagRelativeLuminance(of hex: UInt32) -> Double {
        WCAGContrast.relativeLuminance(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    public static func wcagContrastInkHex(
        forBackgroundHex hex: UInt32
    ) -> UInt32 {
        WCAGContrast.automaticText(on: hex)
    }

    public static func wcagSecondaryInkHex(
        forBackgroundHex hex: UInt32
    ) -> UInt32 {
        let ink = wcagContrastInkHex(forBackgroundHex: hex)
        let ratio = WCAGContrast.ratio(
            hexForeground: ink, hexBackground: hex
        )
        if ratio <= 7 { return ink }
        return ink == 0 ? 0x595959 : 0xA6A6A6
    }

    public static func adaptedSurfaceHex(
        _ hex: UInt32, forDark: Bool, isCanvas: Bool
    ) -> UInt32 {
        let luminance = wcagRelativeLuminance(of: hex)
        if forDark {
            return luminance < 0.015 ? 0x1C1C1E : hex
        }
        if isCanvas, luminance > 0.92 { return 0xFAFAFA }
        return hex
    }
}
