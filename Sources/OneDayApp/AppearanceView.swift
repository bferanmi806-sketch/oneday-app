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
    @AppStorage(AppearanceStorageKeys.chatTextColorOverride)
    private var textColorOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatBackgroundPattern)
    private var bgPatternRaw = "none"

    /// 页签组织（2026-12-05 第 2 问，对齐 OpenBot 外观页）：
    /// 主题（模式/主题图卡/字号/App 图标）／色彩（气泡/
    /// 强调/字色）／背景（底色/纹理）；顶部预览恒常驻
    private enum AppearanceTab: String, CaseIterable, Identifiable {
        case theme = "主题"
        case colors = "色彩"
        case backdrop = "背景"
        var id: String { rawValue }
    }
    @State private var selectedTab: AppearanceTab = .theme
    /// 当前备用图标名（nil＝默认主图标）：进页与切换
    /// 后回读系统真值，不自存第二份状态
    @State private var currentIconName: String? = UIApplication.shared.alternateIconName

    private enum ColorTargetKind: String, Identifiable {
        case aiBubble, userBubble, accent, textColor, background
        var id: String { rawValue }
    }

    private struct ColorPickerSheetState: Identifiable {
        let kind: ColorTargetKind
        let title: String
        let initialHex: UInt32
        var id: String { kind.rawValue }
    }

    @State private var activeColorPicker: ColorPickerSheetState?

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
        .init(hex: 0x18181B, name: "石墨"),
        .init(hex: 0x07C160, name: "松绿"),
        .init(hex: 0xD97706, name: "琥珀"),
        .init(hex: 0x9F4A65, name: "玫瑰"),
    ]

    private static let textColorPresets: [ColorSwatch] = [
        .init(hex: 0x141416, name: "深墨"),
        .init(hex: 0x2C3E50, name: "墨蓝"),
        .init(hex: 0x3B2F2F, name: "暖咖"),
        .init(hex: 0x1B4332, name: "森墨"),
        .init(hex: 0x312E81, name: "靛青"),
        .init(hex: 0x6B2148, name: "梅红"),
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
            || textColorOverrideRaw >= 0
            || bgPatternRaw != "none"
    }

    private var previewRenderKey: String {
        "\(chatThemeID)|\(accentOverrideRaw)|\(aiBubbleOverrideRaw)|\(userBubbleOverrideRaw)|\(bgColorOverrideRaw)|\(textColorOverrideRaw)|\(bgPatternRaw)|\(chatBackgroundRaw)|\(chatTextSizeRaw)|\(appearanceModeRaw)|\(previewIsDark)"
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
                case .theme:
                    modeSection
                    themeSection
                    textSizeSection
                    appIconSection
                case .colors:
                    colorPaletteSection(
                        kind: .aiBubble,
                        title: "AI 气泡",
                        footer: nil,
                        defaultHex: previewIsDark ? theme.aiCardDark : theme.aiCardLight,
                        presets: Self.aiBubblePresets,
                        overrideRaw: $aiBubbleOverrideRaw
                    )
                    colorPaletteSection(
                        kind: .userBubble,
                        title: "我的气泡",
                        footer: nil,
                        defaultHex: previewIsDark ? theme.bubbleDark : theme.bubbleLight,
                        presets: Self.userBubblePresets,
                        overrideRaw: $userBubbleOverrideRaw
                    )
                    colorPaletteSection(
                        kind: .accent,
                        title: "强调色",
                        footer: nil,
                        defaultHex: previewIsDark ? theme.accentDark : theme.accentLight,
                        presets: Self.accentPresets,
                        overrideRaw: $accentOverrideRaw
                    )
                    colorPaletteSection(
                        kind: .textColor,
                        title: "字体颜色",
                        footer: nil,
                        defaultHex: previewIsDark ? 0xF2F2F7 : 0x141416,
                        presets: Self.textColorPresets,
                        overrideRaw: $textColorOverrideRaw
                    )
                case .backdrop:
                    colorPaletteSection(
                        kind: .background,
                        title: "背景颜色",
                        footer: nil,
                        defaultHex: previewIsDark ? theme.backgroundDark : theme.backgroundLight,
                        presets: Self.backgroundPresets,
                        overrideRaw: $bgColorOverrideRaw
                    )
                    patternSection
                }

                if hasAnyCustomOverride {
                    Section {
                        Button(role: .destructive) {
                            Haptics.selection()
                            withAnimation(MotionTokens.resolved(MotionTokens.swap, reduceMotion: reduceMotion)) {
                                resetAllCustomizations()
                            }
                        } label: {
                            HStack {
                                Spacer()
                                Text("恢复默认")
                                    .font(.body.weight(.medium))
                                Spacer()
                            }
                            .frame(minHeight: OneDayMetrics.minTapTarget)
                        }
                    }
                    .listRowBackground(Palette.surface)
                }
            }
            .pageSelectionMotion(selectedTab)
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
        .sheet(item: $activeColorPicker) { target in
            NativeColorPickerSheet(
                title: "\(target.title)颜色",
                initialHex: target.initialHex,
                onPick: { hex in
                    applyCustomColor(hex, for: target.kind)
                }
            )
            .ignoresSafeArea()
        }
    }

    // MARK: - 实时预览（单数据源，即时呈现 6 项定制结果）

    private var previewCard: some View {
        let accentHex = validHex(accentOverrideRaw) ?? (previewIsDark ? theme.accentDark : theme.accentLight)
        let accent = hexColor(accentHex)
        let aiCardTextColor = Palette.aiBubbleText
        return VStack(spacing: OneDayMetrics.spacingSM) {
            HStack(spacing: OneDayMetrics.spacingS) {
                // 静帧（2026-12-02 打开卡顿治理）：预览只看
                // 一眼，头像不起 Live 动画——构图/配色/昼夜
                // 与 Live 休止帧一致（见 avatarStaticFrame）
                AgentPresenceAvatar(diameter: 28, motion: .idle)
                    .environment(\.avatarStaticFrame, true)
                Text(appState.agentDisplayName)
                    .font(.subheadline.weight(.semibold))
                    // 与 AI 正文同走 Palette.aiBubbleText 单源：
                    // 旧写法写死 Palette.ink 不吃字色覆盖，预览
                    // 顶行永远不变（2026-12-05 第 3 问）
                    .foregroundStyle(aiCardTextColor)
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
        .odSensoryFeedback(.selection, trigger: appearanceModeRaw)
    }

    private var themeSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                // 懒建（2026-12-02）：首帧只建可视区主题卡，
                // 屏外卡滑入才建；间距/内边距与急切版逐值同
                LazyHStack(spacing: OneDayMetrics.spacingSM) {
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
        .odSensoryFeedback(.selection, trigger: chatThemeID)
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
        kind: ColorTargetKind,
        title: String,
        footer: String?,
        defaultHex: UInt32,
        presets: [ColorSwatch],
        overrideRaw: Binding<Int>
    ) -> some View {
        let currentCustom = validHex(overrideRaw.wrappedValue)
        let isCustomPickerColor = currentCustom != nil
            && !presets.contains(where: { $0.hex == currentCustom })

        return Section {
            ScrollView(.horizontal, showsIndicators: false) {
                // 懒建（2026-12-02）：同 themeSection 口径，
                // 首帧只建可视区色点，版式逐值不变
                LazyHStack(spacing: 12) {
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

                    // 3. 「更多」大厂标准：独立按钮弹出原生 UIColorPickerViewController，
                    // 规避 List + 横向 ScrollView 内透明 ColorPicker 吞点击与高频拖动卡顿
                    Button {
                        Haptics.selection()
                        activeColorPicker = ColorPickerSheetState(
                            kind: kind,
                            title: title,
                            initialHex: currentCustom ?? defaultHex
                        )
                    } label: {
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
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title)更多颜色")
                }
                .padding(.vertical, 6)
                .padding(.trailing, 20)
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 20, bottom: 6, trailing: 0))
        } header: {
            SettingsSectionHeader(title)
        } footer: {
            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
            }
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

    // MARK: - App 图标切换（2026-12-05 第 2 问）

    private struct AppIconOption: Identifiable {
        /// nil＝主图标（默认）；非 nil 须与 appiconset
        /// 名、Project.swift 的 ASSETCATALOG_COMPILER_
        /// ALTERNATE_APPICON_NAMES 清单逐字同名
        let iconName: String?
        let displayName: String
        let thumbAsset: String
        var id: String { iconName ?? "__default" }
    }

    private static let appIconOptions: [AppIconOption] = [
        .init(iconName: nil, displayName: "默认", thumbAsset: "IconThumb-Default"),
        .init(iconName: "AppIcon-MorningBlue", displayName: "晨蓝", thumbAsset: "IconThumb-MorningBlue"),
        .init(iconName: "AppIcon-SunriseOrange", displayName: "旭橙", thumbAsset: "IconThumb-SunriseOrange"),
        .init(iconName: "AppIcon-NightGold", displayName: "夜金", thumbAsset: "IconThumb-NightGold"),
        .init(iconName: "AppIcon-InkBlack", displayName: "墨黑", thumbAsset: "IconThumb-InkBlack"),
        .init(iconName: "AppIcon-PaperCream", displayName: "纸米", thumbAsset: "IconThumb-PaperCream"),
        .init(iconName: "AppIcon-ForestGreen", displayName: "森绿", thumbAsset: "IconThumb-ForestGreen"),
        .init(iconName: "AppIcon-DuskPurple", displayName: "暮紫", thumbAsset: "IconThumb-DuskPurple"),
        .init(iconName: "AppIcon-SakuraPink", displayName: "樱粉", thumbAsset: "IconThumb-SakuraPink"),
    ]

    /// 图标网格一节（OpenBot 外观页 AppIconSection 同位）：
    /// 缩略图＋中文名＋当前选中描边，点选即真切换
    private var appIconSection: some View {
        Section {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4),
                spacing: 10
            ) {
                ForEach(Self.appIconOptions) { option in
                    appIconButton(option)
                }
            }
            .padding(.vertical, OneDayMetrics.spacingXS)
        } header: {
            SettingsSectionHeader("App 图标")
        }
        .listRowBackground(Palette.surface)
        .onAppear {
            currentIconName = UIApplication.shared.alternateIconName
        }
    }

    private func appIconButton(_ option: AppIconOption) -> some View {
        let selected = currentIconName == option.iconName
        return Button {
            guard UIApplication.shared.supportsAlternateIcons,
                  !selected
            else { return }
            Haptics.selection()
            UIApplication.shared.setAlternateIconName(option.iconName) { error in
                guard error == nil else { return }
                Task { @MainActor in
                    currentIconName = option.iconName
                }
            }
        } label: {
            VStack(spacing: 6) {
                Image(option.thumbAsset)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 52, height: 52)
                    .clipShape(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                selected ? Palette.primary : Palette.hairline,
                                lineWidth: selected ? 2.2 : 1
                            )
                    }
                Text(option.displayName)
                    .font(.caption2)
                    .foregroundStyle(selected ? Palette.primary : Palette.ink)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            option.displayName + (selected ? "，当前图标" : "")
        )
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
            SettingsSectionHeader("背景纹理")
        }
        .listRowBackground(Palette.surface)
        .odSensoryFeedback(.selection, trigger: bgPatternRaw)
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
            SettingsSectionHeader("字体大小")
        }
        .listRowBackground(Palette.surface)
        .odSensoryFeedback(.selection, trigger: chatTextSizeRaw)
    }

    // MARK: - 工具

    private func applyCustomColor(_ hex: UInt32, for kind: ColorTargetKind) {
        let value = Int(hex)
        switch kind {
        case .aiBubble:
            if aiBubbleOverrideRaw != value { aiBubbleOverrideRaw = value }
        case .userBubble:
            if userBubbleOverrideRaw != value { userBubbleOverrideRaw = value }
        case .accent:
            if accentOverrideRaw != value { accentOverrideRaw = value }
        case .textColor:
            if textColorOverrideRaw != value { textColorOverrideRaw = value }
        case .background:
            if bgColorOverrideRaw != value { bgColorOverrideRaw = value }
        }
    }

    private func resetAllCustomizations() {
        accentOverrideRaw = -1
        aiBubbleOverrideRaw = -1
        userBubbleOverrideRaw = -1
        bgColorOverrideRaw = -1
        textColorOverrideRaw = -1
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

    static func hexFromUIColor(_ ui: UIColor) -> UInt32? {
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

/// 大厂标准原生取色弹窗：直接承载 UIKit `UIColorPickerViewController`，
/// 规避 List + 横向 ScrollView 内透明 ColorPicker 吞点击，并对连续拖动做 80ms 节流避免主线程掉帧。
private struct NativeColorPickerSheet: UIViewControllerRepresentable {
    let title: String
    let initialHex: UInt32
    let onPick: (UInt32) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    func makeUIViewController(context: Context) -> UIColorPickerViewController {
        let picker = UIColorPickerViewController()
        picker.title = title
        picker.supportsAlpha = false
        picker.selectedColor = UIColor(
            red: CGFloat((initialHex >> 16) & 0xFF) / 255.0,
            green: CGFloat((initialHex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(initialHex & 0xFF) / 255.0,
            alpha: 1.0
        )
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIColorPickerViewController, context: Context) {
        context.coordinator.onPick = onPick
    }

    final class Coordinator: NSObject, UIColorPickerViewControllerDelegate {
        var onPick: (UInt32) -> Void
        private var lastEmitTime: CFTimeInterval = 0
        private var lastHex: UInt32?

        init(onPick: @escaping (UInt32) -> Void) {
            self.onPick = onPick
        }

        func colorPickerViewController(_ viewController: UIColorPickerViewController, didSelect color: UIColor, continuously: Bool) {
            guard let hex = AppearanceView.hexFromUIColor(color) else { return }
            let now = CACurrentMediaTime()
            if continuously {
                guard now - lastEmitTime >= 0.08, hex != lastHex else { return }
            }
            lastEmitTime = now
            lastHex = hex
            onPick(hex)
        }

        func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
            if let hex = AppearanceView.hexFromUIColor(viewController.selectedColor), hex != lastHex {
                lastHex = hex
                onPick(hex)
            }
        }
    }
}
