import OneDayCore
import OneDayDesign
import SwiftUI
import UIKit

/// 外观模式三档：跟随系统／浅色／深色。
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

extension ChatTextSizeTier {
    var fixedDynamicTypeSize: DynamicTypeSize? {
        switch self {
        case .system: return nil
        case .small: return .small
        case .standard: return .large
        case .large: return .xLarge
        case .xlarge: return .xxLarge
        }
    }
}

/// 外观页（大厂级全自由调色版）：
/// - 顶部常驻单数据源实时聊天预览，任意改色/改纹理/改字号 60fps 即时生效；
/// - 完整支持 6 大直观定制项：AI 气泡颜色、用户气泡颜色、背景颜色、背景形状（纹理）、强调色、字体大小；
/// - 每项色彩均提供「跟随主题 + 精选大厂预设色 + 原生 ColorPicker 更多任意选色」，并自动保障文字可读对比度。
struct AppearanceView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.dynamicTypeSize) private var systemTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage(AppearanceStorageKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue
    @AppStorage(AppearanceStorageKeys.chatTheme)
    private var chatThemeID = ChatThemes.defaultID
    @AppStorage(AppearanceStorageKeys.chatBackground)
    private var chatBackgroundRaw = ChatBackgroundStyle.standard.rawValue
    @AppStorage(AppearanceStorageKeys.chatTextSize)
    private var chatTextSizeRaw = ChatTextSizeTier.system.rawValue
    @AppStorage(AppearanceStorageKeys.chatAccentOverride)
    private var accentOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatAIBubbleOverride)
    private var aiBubbleOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatUserBubbleOverride)
    private var userBubbleOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatBackgroundColorOverride)
    private var bgColorOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatBackgroundPattern)
    private var bgPatternRaw = "none"

    private enum AppearanceTab: String, CaseIterable, Identifiable {
        case colors = "气泡与色彩"
        case surface = "背景与字体"
        var id: String { rawValue }
    }
    @State private var selectedTab: AppearanceTab = .colors

    private enum PatternOption: String, CaseIterable, Identifiable {
        case none, dots, grid, diagonal
        var id: String { rawValue }
        var title: String {
            switch self {
            case .none: return "纯净无纹"
            case .dots: return "细点阵"
            case .grid: return "轻网格"
            case .diagonal: return "柔斜纹"
            }
        }
        var symbol: String? {
            switch self {
            case .none: return nil
            case .dots: return "circle.grid.3x3"
            case .grid: return "grid"
            case .diagonal: return "line.diagonal"
            }
        }
    }

    private struct ColorSwatch: Identifiable {
        let hex: UInt32
        let name: String
        var id: UInt32 { hex }
    }

    private static let aiBubblePresets: [ColorSwatch] = [
        .init(hex: 0xF4F6FA, name: "蓝白灰"),
        .init(hex: 0xEDF4FF, name: "晴空浅蓝"),
        .init(hex: 0xF5F2EB, name: "暖米纸"),
        .init(hex: 0xEEF6F1, name: "薄荷白"),
        .init(hex: 0xF3F0FA, name: "云雾淡紫"),
    ]

    private static let userBubblePresets: [ColorSwatch] = [
        .init(hex: 0x0052D9, name: "腾讯蓝"),
        .init(hex: 0x1677FF, name: "明澈蓝"),
        .init(hex: 0x18181B, name: "极简曜黑"),
        .init(hex: 0x07C160, name: "微信绿"),
        .init(hex: 0xE8F1FF, name: "浅蓝纸"),
    ]

    private static let backgroundPresets: [ColorSwatch] = [
        .init(hex: 0xFFFFFF, name: "纯净白"),
        .init(hex: 0xF5F7FA, name: "腾讯浅灰"),
        .init(hex: 0xF0F5FC, name: "静谧雾蓝"),
        .init(hex: 0xFAF8F4, name: "暖纸米"),
        .init(hex: 0xF2F7F4, name: "清风薄荷"),
    ]

    private static let accentPresets: [ColorSwatch] = [
        .init(hex: 0x0052D9, name: "腾讯蓝"),
        .init(hex: 0x1677FF, name: "明澈蓝"),
        .init(hex: 0x18181B, name: "极简石墨"),
        .init(hex: 0x07C160, name: "松翠绿"),
        .init(hex: 0xD97706, name: "琥珀金"),
        .init(hex: 0x9F4A65, name: "玫瑰棕"),
    ]

    private var textSizeTier: ChatTextSizeTier {
        ChatTextSizeTier(rawValue: chatTextSizeRaw) ?? .system
    }

    private var textSizeBinding: Binding<ChatTextSizeTier> {
        Binding(
            get: { textSizeTier },
            set: { chatTextSizeRaw = $0.rawValue }
        )
    }

    private var mode: AppearanceMode {
        AppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    private var modeFootnote: String {
        switch mode {
        case .light: return "固定浅色"
        case .dark: return "固定深色"
        case .system:
            return systemScheme == .dark ? "跟随系统 · 深色" : "跟随系统 · 浅色"
        }
    }

    private var theme: ChatTheme {
        ChatThemes.theme(forID: chatThemeID)
    }

    private var previewScheme: ColorScheme {
        switch mode {
        case .light: return .light
        case .dark: return .dark
        case .system: return systemScheme
        }
    }

    private var previewIsDark: Bool { previewScheme == .dark }

    private var hasAnyCustomOverride: Bool {
        accentOverrideRaw >= 0
            || aiBubbleOverrideRaw >= 0
            || userBubbleOverrideRaw >= 0
            || bgColorOverrideRaw >= 0
            || bgPatternRaw != "none"
    }

    private var previewRenderKey: String {
        "\(chatThemeID)|\(accentOverrideRaw)|\(aiBubbleOverrideRaw)|\(userBubbleOverrideRaw)|\(bgColorOverrideRaw)|\(bgPatternRaw)|\(chatBackgroundRaw)|\(chatTextSizeRaw)|\(appearanceModeRaw)|\(previewIsDark)"
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: OneDayMetrics.spacingSM) {
                previewCard
                    .id(previewRenderKey)
                Picker("外观分组", selection: $selectedTab) {
                    ForEach(AppearanceTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(.horizontal, OneDayMetrics.pageGutter)
            .padding(.top, OneDayMetrics.spacingS)
            .padding(.bottom, OneDayMetrics.spacingSM)
            .background(Palette.settingsBG)
            Divider()
            List {
                switch selectedTab {
                case .colors:
                    modeSection
                    themeSection
                    colorPaletteSection(
                        title: "AI 气泡颜色",
                        footer: "回复的底色。",
                        defaultHex: previewIsDark ? theme.aiCardDark : theme.aiCardLight,
                        presets: Self.aiBubblePresets,
                        overrideRaw: $aiBubbleOverrideRaw
                    )
                    colorPaletteSection(
                        title: "用户气泡颜色",
                        footer: "自己消息的底色。字色会跟着变。",
                        defaultHex: previewIsDark ? theme.bubbleDark : theme.bubbleLight,
                        presets: Self.userBubblePresets,
                        overrideRaw: $userBubbleOverrideRaw
                    )
                    colorPaletteSection(
                        title: "全局强调色",
                        footer: "按钮、链接和光标。",
                        defaultHex: previewIsDark ? theme.accentDark : theme.accentLight,
                        presets: Self.accentPresets,
                        overrideRaw: $accentOverrideRaw
                    )
                case .surface:
                    colorPaletteSection(
                        title: "聊天背景颜色",
                        footer: "页面底色。",
                        defaultHex: previewIsDark ? theme.backgroundDark : theme.backgroundLight,
                        presets: Self.backgroundPresets,
                        overrideRaw: $bgColorOverrideRaw
                    )
                    patternSection
                    textSizeSection
                }

                if hasAnyCustomOverride {
                    Section {
                        Button(role: .destructive) {
                            Haptics.selection()
                            resetAllCustomizations()
                        } label: {
                            HStack {
                                Spacer()
                                Text("恢复当前主题默认配色")
                                    .font(.callout.weight(.medium))
                                Spacer()
                            }
                            .frame(minHeight: OneDayMetrics.minTapTarget)
                        }
                    }
                    .listRowBackground(Palette.surface)
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
            .scrollContentBackground(.hidden)
            .background(Palette.settingsBG)
        }
        .background(Palette.settingsBG)
        .navigationTitle("外观")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: appearanceModeRaw) { _, raw in
            AppearanceWindowStyle.apply(raw)
        }
    }

    // MARK: - 实时预览（单数据源，即时呈现 6 项定制结果）

    private var previewCard: some View {
        let accentHex = validHex(accentOverrideRaw) ?? (previewIsDark ? theme.accentDark : theme.accentLight)
        let accent = hexColor(accentHex)
        let aiCardTextColor = Palette.aiBubbleText
        return VStack(spacing: OneDayMetrics.spacingSM) {
            HStack(spacing: OneDayMetrics.spacingS) {
                AgentPresenceAvatar(diameter: 28, motion: .idle)
                Text(appState.agentDisplayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
            }
            .accessibilityHidden(true)

            HStack {
                Spacer(minLength: OneDayMetrics.bubbleSideInset)
                Text(L10n.string("帮我看下明早去车站的高铁票"))
                    .font(.body)
                    .foregroundStyle(Palette.userBubbleText)
                    .padding(.horizontal, OneDayMetrics.bubblePaddingH)
                    .padding(.vertical, OneDayMetrics.bubblePaddingV)
                    .background {
                        RoundedRectangle(
                            cornerRadius: OneDayMetrics.bubbleCorner,
                            style: .continuous
                        )
                        .fill(Palette.userBubbleFill)
                    }
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: OneDayMetrics.spacingS) {
                HStack(alignment: .top, spacing: OneDayMetrics.spacingS) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(accent)
                        .frame(width: 3, height: 18)
                        .accessibilityHidden(true)
                    Text(L10n.string("明早去车站的高铁票"))
                        .font(.subheadline)
                        .foregroundStyle(aiCardTextColor.opacity(0.68))
                        .accessibilityHidden(true)
                }
                Text(L10n.string("订好了，9:05 发车，提前 40 分钟到站就行。"))
                    .font(.body)
                    .foregroundStyle(aiCardTextColor)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, OneDayMetrics.bubblePaddingH)
            .padding(.vertical, OneDayMetrics.bubblePaddingV)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(
                    cornerRadius: OneDayMetrics.assistantBubbleCorner,
                    style: .continuous
                )
                .fill(Palette.bubbleFill)
            }
        }
        .padding(OneDayMetrics.spacingM)
        .frame(maxWidth: .infinity)
        .background {
            ChatBackgroundSurface()
        }
        .environment(\.colorScheme, previewScheme)
        .environment(
            \.dynamicTypeSize,
            textSizeTier.fixedDynamicTypeSize ?? systemTypeSize
        )
        .clipShape(
            RoundedRectangle(
                cornerRadius: OneDayMetrics.radiusPreview,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: OneDayMetrics.radiusPreview,
                style: .continuous
            )
            .strokeBorder(Palette.hairline, lineWidth: 0.75)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("外观预览")
    }

    // MARK: - 外观模式与快捷整包主题

    private var modeSection: some View {
        Section {
            Picker("外观模式", selection: $appearanceModeRaw) {
                ForEach(AppearanceMode.allCases) { item in
                    Text(item.displayName).tag(item.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
        } header: {
            SettingsSectionHeader("外观模式")
        } footer: {
            Text(modeFootnote)
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .sensoryFeedback(.selection, trigger: appearanceModeRaw)
    }

    private var themeSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    ForEach(ChatThemes.all) { item in
                        themeCard(item)
                    }
                }
                .padding(.vertical, OneDayMetrics.spacingXS)
                .padding(.trailing, OneDayMetrics.pageGutter)
            }
            .listRowInsets(
                EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 0)
            )
        } header: {
            SettingsSectionHeader("主题")
        }
        .listRowBackground(Palette.surface)
        .sensoryFeedback(.selection, trigger: chatThemeID)
    }

    private func themeCard(_ item: ChatTheme) -> some View {
        let selected = item.id == theme.id && !hasAnyCustomOverride
        let dark = previewIsDark
        return Button {
            Haptics.selection()
            withAnimation(
                MotionTokens.resolved(MotionTokens.swap, reduceMotion: reduceMotion)
            ) {
                chatThemeID = item.id
                resetAllCustomizations()
            }
        } label: {
            VStack(spacing: OneDayMetrics.spacingXS) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(hexColor(item.chatBackground(dark: dark)))
                    VStack(spacing: 3) {
                        HStack {
                            Spacer()
                            Capsule()
                                .fill(hexColor(item.bubbleFill(dark: dark)))
                                .frame(width: 26, height: 9)
                        }
                        HStack {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(hexColor(item.aiCardFill(dark: dark)))
                                .frame(width: 40, height: 9)
                            Spacer()
                        }
                    }
                    .padding(5)
                }
                .frame(width: 58, height: 42)
                .overlay {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Palette.primary)
                            .background(Palette.surface, in: Circle())
                            .offset(x: 4, y: -4)
                            .frame(
                                maxWidth: .infinity,
                                maxHeight: .infinity,
                                alignment: .topTrailing
                            )
                    }
                }
                Text(item.displayName)
                    .font(.caption)
                    .foregroundStyle(selected ? Palette.primary : Palette.ink)
            }
            .padding(OneDayMetrics.spacingS)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        selected ? Palette.primary : Palette.hairline,
                        lineWidth: selected ? 2 : 1
                    )
            }
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.displayName + (selected ? "，已选" : ""))
    }

    // MARK: - 通用可自定义色盘行（跟随主题 + 精选色点 + 原生「更多」ColorPicker）

    private func colorPaletteSection(
        title: String,
        footer: String,
        defaultHex: UInt32,
        presets: [ColorSwatch],
        overrideRaw: Binding<Int>
    ) -> some View {
        let currentCustom = validHex(overrideRaw.wrappedValue)
        let isCustomPickerColor = currentCustom != nil
            && !presets.contains(where: { $0.hex == currentCustom })
        let pickerColorBinding = Binding<Color>(
            get: {
                hexColor(currentCustom ?? defaultHex)
            },
            set: { newColor in
                if let hex = Self.hexFromColor(newColor) {
                    overrideRaw.wrappedValue = Int(hex)
                }
            }
        )

        return Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    // 1. 跟随主题默认
                    swatchButton(
                        hex: defaultHex,
                        label: "默认",
                        selected: currentCustom == nil
                    ) {
                        overrideRaw.wrappedValue = -1
                    }

                    // 2. 精选预设色点
                    ForEach(presets) { swatch in
                        swatchButton(
                            hex: swatch.hex,
                            label: swatch.name,
                            selected: currentCustom == swatch.hex
                        ) {
                            overrideRaw.wrappedValue = Int(swatch.hex)
                        }
                    }

                    // 3. 「更多」原生系统全色盘 ColorPicker（任意自定义颜色）
                    VStack(spacing: 4) {
                        ZStack {
                            Circle()
                                .fill(
                                    AngularGradient(
                                        colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .red],
                                        center: .center
                                    )
                                )
                                .frame(width: 32, height: 32)
                            if isCustomPickerColor, let customHex = currentCustom {
                                Circle()
                                    .fill(hexColor(customHex))
                                    .frame(width: 24, height: 24)
                                    .overlay {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(Self.isLightHex(customHex) ? .black : .white)
                                    }
                            } else {
                                Circle()
                                    .fill(Palette.surface)
                                    .frame(width: 20, height: 20)
                                Image(systemName: "plus")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(Palette.ink)
                            }
                            ColorPicker(
                                "\(title)更多颜色",
                                selection: pickerColorBinding,
                                supportsOpacity: false
                            )
                            .labelsHidden()
                            .opacity(0.02)
                            .frame(width: 40, height: 40)
                        }
                        .frame(width: 38, height: 38)
                        .overlay {
                            if isCustomPickerColor {
                                Circle()
                                    .stroke(Palette.primary, lineWidth: 2.2)
                                    .frame(width: 36, height: 36)
                            }
                        }

                        Text("更多")
                            .font(.caption2)
                            .foregroundStyle(isCustomPickerColor ? Palette.primary : Palette.inkSecondary)
                    }
                }
                .padding(.vertical, 6)
                .padding(.trailing, 20)
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 0))
        } header: {
            SettingsSectionHeader(title)
        } footer: {
            Text(footer)
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
    }

    private func swatchButton(
        hex: UInt32,
        label: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.selection()
            withAnimation(
                MotionTokens.resolved(MotionTokens.swap, reduceMotion: reduceMotion)
            ) {
                action()
            }
        } label: {
            VStack(spacing: 4) {
                Circle()
                    .fill(hexColor(hex))
                    .frame(width: 32, height: 32)
                    .overlay {
                        Circle().stroke(
                            selected ? Palette.primary : Palette.hairline,
                            lineWidth: selected ? 2.4 : 1
                        )
                    }
                    .overlay {
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Self.isLightHex(hex) ? Color.black : Color.white)
                        }
                    }
                    .frame(width: 38, height: 38)
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(selected ? Palette.primary : Palette.inkSecondary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label + (selected ? "，已选" : ""))
    }

    // MARK: - 背景形状（纹理）

    private var patternSection: some View {
        Section {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4),
                spacing: 10
            ) {
                ForEach(PatternOption.allCases) { option in
                    let selected = bgPatternRaw == option.rawValue
                    let bgHex = validHex(bgColorOverrideRaw)
                        ?? (previewIsDark ? theme.backgroundDark : theme.backgroundLight)
                    Button {
                        Haptics.selection()
                        bgPatternRaw = option.rawValue
                        chatBackgroundRaw = ChatBackgroundStyle.standard.rawValue
                    } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(hexColor(bgHex))
                                    .frame(height: 44)
                                if let symbol = option.symbol {
                                    Image(systemName: symbol)
                                        .font(.system(size: 17, weight: .regular))
                                        .foregroundStyle(
                                            Self.isLightHex(bgHex)
                                                ? Color.black.opacity(0.45)
                                                : Color.white.opacity(0.60)
                                        )
                                } else {
                                    Text("纯色")
                                        .font(.caption2)
                                        .foregroundStyle(
                                            Self.isLightHex(bgHex)
                                                ? Color.black.opacity(0.45)
                                                : Color.white.opacity(0.55)
                                        )
                                }
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(
                                        selected ? Palette.primary : Palette.hairline,
                                        lineWidth: selected ? 2.2 : 1
                                    )
                            }
                            Text(option.title)
                                .font(.caption2)
                                .foregroundStyle(selected ? Palette.primary : Palette.ink)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, OneDayMetrics.spacingXS)
        } header: {
            SettingsSectionHeader("背景形状与纹理")
        } footer: {
            Text("可与上方任意背景颜色自由叠加，打造专属聊天画布。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
        .sensoryFeedback(.selection, trigger: bgPatternRaw)
    }

    // MARK: - 字体大小

    private var textSizeSection: some View {
        Section {
            Picker("字体大小", selection: textSizeBinding) {
                ForEach(ChatTextSizeTier.allCases, id: \.self) { tier in
                    Text(tier.displayName).tag(tier)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            SettingsSectionHeader("聊天字体大小")
        } footer: {
            Text("仅调整聊天消息字体大小；选择「跟随系统」与 iOS 系统字号同步。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
        .sensoryFeedback(.selection, trigger: chatTextSizeRaw)
    }

    // MARK: - 工具

    private func resetAllCustomizations() {
        accentOverrideRaw = -1
        aiBubbleOverrideRaw = -1
        userBubbleOverrideRaw = -1
        bgColorOverrideRaw = -1
        bgPatternRaw = "none"
        chatBackgroundRaw = ChatBackgroundStyle.standard.rawValue
    }

    private func validHex(_ raw: Int) -> UInt32? {
        guard raw >= 0, raw <= 0xFFFFFF else { return nil }
        return UInt32(raw)
    }

    private func hexColor(_ hex: UInt32) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0
        )
    }

    private static func isLightHex(_ hex: UInt32) -> Bool {
        Palette.wcagContrastInkHex(forBackgroundHex: hex) == 0x141416
    }

    private static func hexFromColor(_ color: Color) -> UInt32? {
        let ui = UIColor(color)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard ui.getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        let ri = UInt32(max(0, min(255, Int(round(r * 255)))))
        let gi = UInt32(max(0, min(255, Int(round(g * 255)))))
        let bi = UInt32(max(0, min(255, Int(round(b * 255)))))
        return (ri << 16) | (gi << 8) | bi
    }
}
