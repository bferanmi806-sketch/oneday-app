import OneDayCore
import SwiftUI

#if os(macOS)
import AppKit
#endif
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Ivory Tide 令牌（DESIGN.md 原文落值）
// 来源：项目根目录 DESIGN.md（Ivory Tide，version alpha）。
// 本文件是该风格的唯一令牌入口：颜色/字阶/间距/潮汐态/动效
// 全部照原文，视图一律消费本文件，不许在视图里写死数值。
// 与旧 DESIGN-V4（DesignTokens.swift，纸墨＋玻璃）并存过渡，
// Ivory Tide 五面改完后旧令牌再议退役。

// MARK: - 颜色

private extension UIColor {
    /// Ivory Tide hex 直给（0xRRGGBB）。
    convenience init(ivoryRGB hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

/// 浅/暗双值动态平台色（iOS 走 traits，macOS 走 appearance）。
private func ivoryDynamicPlatformColor(light: UInt32, dark: UInt32) -> UIColor {
    #if os(macOS)
    return NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? UIColor(ivoryRGB: dark) : UIColor(ivoryRGB: light)
    }
    #else
    return UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(ivoryRGB: dark) : UIColor(ivoryRGB: light)
    }
    #endif
}

private func ivoryColor(light: UInt32, dark: UInt32) -> Color {
    #if os(macOS)
    return Color(nsColor: ivoryDynamicPlatformColor(light: light, dark: dark))
    #else
    return Color(uiColor: ivoryDynamicPlatformColor(light: light, dark: dark))
    #endif
}

/// 潮汐三态色（DESIGN.md §2）：浅/暗同一 hex，暗态 α0.7（令牌层承担，视图层不再叠加 opacity）。
private func ivoryTideColor(hex: UInt32) -> Color {
    #if os(macOS)
    return Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? UIColor(ivoryRGB: hex, alpha: 0.7) : UIColor(ivoryRGB: hex)
    })
    #else
    return Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(ivoryRGB: hex, alpha: 0.7) : UIColor(ivoryRGB: hex)
    })
    #endif
}

public enum IvoryTideColors {
    /// 象牙纸（浅 #FAF8F3 / 暗 #17161A）：唯一底色。
    public static let paper = ivoryColor(light: 0xFAF8F3, dark: 0x17161A)
    /// 墨色（浅 #1F1E1B / 暗 #F2EEE6）：标题、你的话、主钮。
    public static let ink = ivoryColor(light: 0x1F1E1B, dark: 0xF2EEE6)
    /// 回复灰（浅 #6B675F / 暗 #B4AEA3）：App 的话。
    public static let reply = ivoryColor(light: 0x6B675F, dark: 0xB4AEA3)
    /// 次级灰（浅 #8A867E / 暗 #8F8A81）：状态文案、meta、未选过滤词。
    public static let secondary = ivoryColor(light: 0x8A867E, dark: 0x8F8A81)
    /// 三级灰（浅 #B3AEA5 / 暗 #5F5B55）：计数、图表字、未选提示。
    public static let tertiary = ivoryColor(light: 0xB3AEA5, dark: 0x5F5B55)
    /// 线形字灰（浅 #76726A / 暗 #A29D94）：顶栏裸字形。
    public static let glyph = ivoryColor(light: 0x76726A, dark: 0xA29D94)
    /// 发丝线（浅 #E9E5DC / 暗 #2C2A27）：行分隔、图表基线。
    public static let hairline = ivoryColor(light: 0xE9E5DC, dark: 0x2C2A27)

    /// 胶囊壳（浅白 42% / 暗白 8%）＋ 1pt 白 70% 描边（见 IvoryCapsule）。
    public static let capsuleShell: Color = {
        #if os(macOS)
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? .white.withAlphaComponent(0.08)
                : .white.withAlphaComponent(0.42)
        })
        #else
        return Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? .white.withAlphaComponent(0.08)
                : .white.withAlphaComponent(0.42)
        })
        #endif
    }()
    /// 胶囊侧钮（浅 #FFFFFF / 暗 #2A2928）。
    public static let capsuleButton = ivoryColor(light: 0xFFFFFF, dark: 0x2A2928)

    // MARK: 强调与状态（六家方案推荐落地值 2026-12-06：DeepSeek 强调蓝）
    /// 强调蓝（浅 #4176E6 / 暗 #7AAAFF）：链接、强调、系统 tint 的默认落点。
    /// 注意：消息色 11 预设的 blue #4699FE 另有出处（先生亲令照抄原值），不在此。
    public static let accent = ivoryColor(light: 0x4176E6, dark: 0x7AAAFF)
    /// 成功绿（#22C55E，双档同值）。
    public static let success = ivoryColor(light: 0x22C55E, dark: 0x22C55E)
    /// 警告橙（#F59E0B，双档同值）。
    public static let warning = ivoryColor(light: 0xF59E0B, dark: 0xF59E0B)
    /// 危险红（#EF4444，双档同值）。
    public static let danger = ivoryColor(light: 0xEF4444, dark: 0xEF4444)
    /// 天象金（浅暖阳 #FFB800 / 暗亮金 #FFC93C）：DynamicPresenceOrb 装饰色。
    public static let gold = ivoryColor(light: 0xFFB800, dark: 0xFFC93C)

    // MARK: 潮汐三态（只用于潮汐本体与其数据回声，不染文字/字形/按钮）
    /// 聆听 crest 粉蓝 #BFD3EA。
    public static let tideListeningCrest = ivoryTideColor(hex: 0xBFD3EA)
    /// 聆听 deep #9DB9DC。
    public static let tideListeningDeep = ivoryTideColor(hex: 0x9DB9DC)
    /// 说话 crest 陶土 #E9A48E。
    public static let tideSpeakingCrest = ivoryTideColor(hex: 0xE9A48E)
    /// 说话 deep #DE8C73。
    public static let tideSpeakingDeep = ivoryTideColor(hex: 0xDE8C73)
    /// 静止 crest 沙色 #E6D7B8。
    public static let tideIdleCrest = ivoryTideColor(hex: 0xE6D7B8)
    /// 静止 deep #D9C59C。
    public static let tideIdleDeep = ivoryTideColor(hex: 0xD9C59C)

    // MARK: UIKit 直出（原生文本管线用，与上面 SwiftUI 色同值）
    public static let uiInk: UIColor = ivoryDynamicPlatformColor(light: 0x1F1E1B, dark: 0xF2EEE6)
    public static let uiReply: UIColor = ivoryDynamicPlatformColor(light: 0x6B675F, dark: 0xB4AEA3)
    public static let uiSecondary: UIColor = ivoryDynamicPlatformColor(light: 0x8A867E, dark: 0x8F8A81)
    public static let uiTertiary: UIColor = ivoryDynamicPlatformColor(light: 0xB3AEA5, dark: 0x5F5B55)
    public static let uiAccent: UIColor = ivoryDynamicPlatformColor(light: 0x4176E6, dark: 0x7AAAFF)
}

// MARK: - 潮汐态

/// 潮汐三态：聆听（粉蓝）／说话（陶土）／静止（沙色）。
public enum IvoryTideState: Equatable {
    case listening
    case speaking
    case idle

    /// 潮顶色（crest，透明渐变起点）。
    public var crest: Color {
        switch self {
        case .listening: return IvoryTideColors.tideListeningCrest
        case .speaking: return IvoryTideColors.tideSpeakingCrest
        case .idle: return IvoryTideColors.tideIdleCrest
        }
    }

    /// 潮底色（base，底部全饱和）。
    public var base: Color {
        switch self {
        case .listening: return IvoryTideColors.tideListeningCrest
        case .speaking: return IvoryTideColors.tideSpeakingCrest
        case .idle: return IvoryTideColors.tideIdleCrest
        }
    }

    /// 深色 swell（blurred elliptical swell）。
    public var deep: Color {
        switch self {
        case .listening: return IvoryTideColors.tideListeningDeep
        case .speaking: return IvoryTideColors.tideSpeakingDeep
        case .idle: return IvoryTideColors.tideIdleDeep
        }
    }
}

// MARK: - 字阶（DESIGN.md §3，New York 衬线为 voice，SF Pro 为 chrome）

public extension Font {
    /// 提示句：New York 25pt semibold，行高 1.2，tracking −0.3。
    static var ivoryPrompt: Font { .system(size: 25, weight: .semibold, design: .serif) }
    /// 页标题：New York 32pt semibold，行高 1.12，tracking −0.5。
    static var ivoryPageTitle: Font { .system(size: 32, weight: .semibold, design: .serif) }
    /// 摘要句：New York 27pt semibold，行高 1.3，tracking −0.3。
    static var ivorySummarySentence: Font { .system(size: 27, weight: .semibold, design: .serif) }
    /// 转录—你：New York 23pt semibold，行高 1.35，tracking −0.2。
    static var ivoryTranscriptYou: Font { .system(size: 23, weight: .semibold, design: .serif) }
    /// 转录—App：New York 22pt regular，行高 1.38，tracking −0.2。
    static var ivoryTranscriptReply: Font { .system(size: 22, weight: .regular, design: .serif) }
    /// 线程标题：New York 20pt medium，行高 1.25。
    static var ivoryThreadTitle: Font { .system(size: 20, weight: .medium, design: .serif) }
    /// 列表行：New York 19pt medium，行高 1.3。
    static var ivoryListLine: Font { .system(size: 19, weight: .medium, design: .serif) }
    /// 旁注：New York 17pt regular，行高 1.35。
    static var ivoryAside: Font { .system(size: 17, weight: .regular, design: .serif) }
    /// 标签／过滤词：SF Pro 15.5pt regular，行高 1.2。
    static var ivoryLabel: Font { .system(size: 15.5, weight: .regular, design: .default) }
    /// 状态文案：SF Pro 15pt regular，行高 1.2。
    static var ivoryStatusCaption: Font { .system(size: 15, weight: .regular, design: .default) }
    /// Meta：SF Pro 13.5pt regular，行高 1.3。
    static var ivoryMeta: Font { .system(size: 13.5, weight: .regular, design: .default) }
    /// 图表字：SF Pro 12.5pt regular，行高 1.2。
    static var ivoryChartLabel: Font { .system(size: 12.5, weight: .regular, design: .default) }
    /// 栏标题：SF Pro 15pt semibold，行高 1.2。
    static var ivoryBarTitle: Font { .system(size: 15, weight: .semibold, design: .default) }
}

// MARK: - 间距（DESIGN.md §5，单位 pt）

public enum IvoryTideSpacing {
    /// 页边距 26（无例外）。
    public static let pageMargin: CGFloat = 26
    /// 提示间距 22。
    public static let promptGap: CGFloat = 22
    /// 行内距 18。
    public static let rowPad: CGFloat = 18
    /// 文案→胶囊 18。
    public static let captionToCapsule: CGFloat = 18
    /// 胶囊底距 18（安全区之上）。
    public static let capsuleBottom: CGFloat = 18
    /// 胶囊钮直径 66。
    public static let capsuleButton: CGFloat = 66
    /// 胶囊钮间距 22。
    public static let capsuleGap: CGFloat = 22
    /// 胶囊内缩 5。
    public static let capsuleInset: CGFloat = 5
    /// 顶栏高 48。
    public static let topBarHeight: CGFloat = 48
    /// 顶栏字形 19pt，命中域 44pt。
    public static let topBarGlyphSize: CGFloat = 19
    public static let topBarHitArea: CGFloat = 44
}

// MARK: - 动效（DESIGN.md §6）

public enum IvoryTideMotion {
    /// 屏切：0.35s ease-in-out 交叉淡化。
    public static let screenChange = Animation.easeInOut(duration: 0.35)
    /// 潮汐换色：0.6s ease-in-out，永不硬切。
    public static let tideHue = Animation.easeInOut(duration: 0.6)
    /// 按钮按压：透明度 0.6，无缩放弹跳。
    public static let pressedOpacity: Double = 0.6
}

// MARK: - UIKit 衬线字（原生文本管线用，Dynamic Type 跟随）

#if canImport(UIKit)
public enum IvoryTideFonts {
    /// New York 衬线 UIFont（Dynamic Type 跟随，粗细按 weight）。
    public static func serif(
        size: CGFloat,
        weight: UIFont.Weight,
        textStyle: UIFont.TextStyle
    ) -> UIFont {
        let base = UIFontDescriptor.preferredFontDescriptor(withTextStyle: textStyle)
        var attributes = base.fontAttributes
        attributes[.traits] = [UIFontDescriptor.TraitKey.weight: weight.rawValue]
        let descriptor = UIFontDescriptor(fontAttributes: attributes)
        let serif = descriptor.withDesign(.serif) ?? descriptor
        let font = UIFont(descriptor: serif, size: size)
        return UIFontMetrics(forTextStyle: textStyle).scaledFont(for: font)
    }

    /// 转录—你：23pt semibold。
    public static func transcriptYou(
        category: UIContentSizeCategory, boldText: Bool
    ) -> UIFont {
        serif(size: 23, weight: .semibold, textStyle: .body)
    }

    /// 转录—App：22pt regular。
    public static func transcriptReply(
        category: UIContentSizeCategory, boldText: Bool
    ) -> UIFont {
        serif(size: 22, weight: .regular, textStyle: .body)
    }
}
#endif

/// 转录富文本重染（气泡全拆的文本侧）：把一段 NSAttributedString
/// 的字重/字号按统一口径重映射（2026-12-06：用户/助手同档 .body 17 regular，
/// 粗体 run → semibold；旧 23 semibold／22 regular 两档是截图里用户比助手大一圈的根因），
/// 前景色重映射为墨／回复灰；链接 run 的颜色
/// 不动（仍走 payload 的 linkColor），搜索高亮底色不动。
/// 非 UIKit 平台（macOS）原样返回。
public enum IvoryTideTranscript {
    public static func restyled(
        _ attributed: NSAttributedString, isUser: Bool
    ) -> NSAttributedString {
        #if canImport(UIKit)
        let result = NSMutableAttributedString(attributedString: attributed)
        let fullRange = NSRange(location: 0, length: result.length)
        guard fullRange.length > 0 else { return result }
        // 2026-12-06 字号统一：用户/助手同档 17（App 现行字阶 .body 单源）。
        // 旧 23 semibold／22 regular 两档是截图里用户比助手大一圈的根因；
        // 2026-12-06 先生亲裁要衬线：两档同为 17 regular New York 衬线，只换字体族、不改字号；
        // 两条渲染路径（原生快路径／SwiftUI 回落）此前各走各的
        // 字号（23/22 衬线 vs 17 无衬线），同条消息换路径就变大。
        let roleSize: CGFloat = 17
        let roleColor: UIColor = isUser ? IvoryTideColors.uiInk : IvoryTideColors.uiReply
        result.enumerateAttributes(in: fullRange, options: []) { attributes, range, _ in
            let oldFont = attributes[.font] as? UIFont
            let traits = oldFont?.fontDescriptor.symbolicTraits ?? []
            let weight: UIFont.Weight = traits.contains(.traitBold) ? .semibold : .regular
            var font = IvoryTideFonts.serif(size: roleSize, weight: weight, textStyle: .body)
            if traits.contains(.traitItalic),
               let italicDescriptor = font.fontDescriptor.withSymbolicTraits(
                   font.fontDescriptor.symbolicTraits.union(.traitItalic)
               ) {
                font = UIFont(descriptor: italicDescriptor, size: 0)
            }
            result.addAttribute(.font, value: font, range: range)
            if attributes[.link] == nil {
                result.addAttribute(.foregroundColor, value: roleColor, range: range)
            }
        }
        return result
        #else
        return attributed
        #endif
    }
}
