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

/// 可调色目标（色彩页签四项＋背景一项）：存储键、
/// 预设与默认色口径的单一出处，节视图与取色弹窗共用
enum AppearanceColorKind: String, Identifiable {
    case aiBubble, userBubble, accent, textColor, background
    var id: String { rawValue }

    var title: String {
        switch self {
        case .aiBubble: return "AI 气泡"
        case .userBubble: return "我的气泡"
        case .accent: return "强调色"
        case .textColor: return "字体颜色"
        case .background: return "背景颜色"
        }
    }

    var storageKey: String {
        switch self {
        case .aiBubble: return AppearanceStorageKeys.chatAIBubbleOverride
        case .userBubble: return AppearanceStorageKeys.chatUserBubbleOverride
        case .accent: return AppearanceStorageKeys.chatAccentOverride
        case .textColor: return AppearanceStorageKeys.chatTextColorOverride
        case .background: return AppearanceStorageKeys.chatBackgroundColorOverride
        }
    }

    func defaultHex(theme: ChatTheme, isDark: Bool) -> UInt32 {
        switch self {
        case .aiBubble: return isDark ? theme.aiCardDark : theme.aiCardLight
        case .userBubble: return isDark ? theme.bubbleDark : theme.bubbleLight
        case .accent: return isDark ? theme.accentDark : theme.accentLight
        case .textColor: return isDark ? 0xF2F2F7 : 0x141416
        case .background: return isDark ? theme.backgroundDark : theme.backgroundLight
        }
    }
}

/// 取色弹窗的呈现状态（节视图点「更多」时上抛给页面持有）
struct AppearanceColorTarget: Identifiable {
    let kind: AppearanceColorKind
    let initialHex: UInt32
    var id: String { kind.rawValue }
}

struct AppearanceSwatch: Identifiable {
    let hex: UInt32
    let name: String
    var id: UInt32 { hex }
}

enum AppearanceSwatchCatalog {
    static let aiBubble: [AppearanceSwatch] = [
        .init(hex: 0xF4F6FA, name: "蓝白灰"),
        .init(hex: 0xEDF4FF, name: "晴空浅蓝"),
        .init(hex: 0xF5F2EB, name: "暖米纸"),
        .init(hex: 0xEEF6F1, name: "薄荷白"),
        .init(hex: 0xF3F0FA, name: "云雾淡紫"),
    ]

    static let userBubble: [AppearanceSwatch] = [
        .init(hex: 0x0052D9, name: "腾讯蓝"),
        .init(hex: 0x1677FF, name: "明澈蓝"),
        .init(hex: 0x18181B, name: "极简曜黑"),
        .init(hex: 0x07C160, name: "微信绿"),
        .init(hex: 0xE8F1FF, name: "浅蓝纸"),
    ]

    static let background: [AppearanceSwatch] = [
        .init(hex: 0xFFFFFF, name: "纯净白"),
        .init(hex: 0xF5F7FA, name: "腾讯浅灰"),
        .init(hex: 0xF0F5FC, name: "静谧雾蓝"),
        .init(hex: 0xFAF8F4, name: "暖纸米"),
        .init(hex: 0xF2F7F4, name: "清风薄荷"),
    ]

    static let accent: [AppearanceSwatch] = [
        .init(hex: 0x0052D9, name: "腾讯蓝"),
        .init(hex: 0x1677FF, name: "明澈蓝"),
        .init(hex: 0x18181B, name: "石墨"),
        .init(hex: 0x07C160, name: "松绿"),
        .init(hex: 0xD97706, name: "琥珀"),
        .init(hex: 0x9F4A65, name: "玫瑰"),
    ]

    static let textColor: [AppearanceSwatch] = [
        .init(hex: 0x141416, name: "深墨"),
        .init(hex: 0x2C3E50, name: "墨蓝"),
        .init(hex: 0x3B2F2F, name: "暖咖"),
        .init(hex: 0x1B4332, name: "森墨"),
        .init(hex: 0x312E81, name: "靛青"),
        .init(hex: 0x6B2148, name: "梅红"),
    ]

    static func presets(for kind: AppearanceColorKind) -> [AppearanceSwatch] {
        switch kind {
        case .aiBubble: return aiBubble
        case .userBubble: return userBubble
        case .accent: return accent
        case .textColor: return textColor
        case .background: return background
        }
    }
}

/// 色值小工具（文件内共用，含取色弹窗的 UIKit 桥）
enum AppearanceHex {
    static func valid(_ raw: Int) -> UInt32? {
        guard raw >= 0, raw <= 0xFFFFFF else { return nil }
        return UInt32(raw)
    }

    static func color(_ hex: UInt32) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0
        )
    }

    static func isLight(_ hex: UInt32) -> Bool {
        Palette.wcagContrastInkHex(forBackgroundHex: hex) == 0x141416
    }

    static func fromUIColor(_ ui: UIColor) -> UInt32? {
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

/// 横向流式排布（OpenBot 色点行 flex-wrap 的原生等价）：
/// 子视图按固有尺寸逐行排满、行距与列距同值
struct AppearanceFlowLayout: Layout {
    var spacing: CGFloat = 12

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Void
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth == .infinity ? x : maxWidth, height: y + rowHeight)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout Void
    ) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: x, y: y),
                proposal: ProposedViewSize(size)
            )
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

/// 图卡按压反馈（OpenBot SettingsPictureChoice 同值：
/// 按下缩 0.97，settings-picture-choice.tsx 的 Pressable
/// style；其变换为即时贴合，时长取本仓 press 档
/// easeOut 0.15 近似）
struct AppearanceCardPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(
                MotionTokens.resolved(MotionTokens.press, reduceMotion: reduceMotion),
                value: configuration.isPressed
            )
    }
}

/// 色点按压反馈（OpenBot 色点行同值：未选中项按下
/// opacity 0.6、已选中不变，appearance-settings-screen
/// .tsx 色点 Pressable style；即时贴合以 press 档近似）
struct AppearanceSwatchPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let dimsWhenPressed: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed && dimsWhenPressed ? 0.6 : 1)
            .animation(
                MotionTokens.resolved(MotionTokens.press, reduceMotion: reduceMotion),
                value: configuration.isPressed
            )
    }
}

/// 外观页（2026-12-05 第二轮，整页对齐 OpenBot 外观页
/// appearance-settings-screen.tsx 的结构、排版与交互）：
/// - 顶部常驻实时预览卡＋分段页签（主题／色彩／背景），
///   结构与 OpenBot 的 Preview＋UsageSegments 同位；
/// - 状态隔离：页面本体不持有任何外观存储键，改色只
///   触发对应节视图与预览卡各自重绘，不整页重建；
///   预览卡不再挂 .id 强制拆建（旧 previewRenderKey
///   口径退役）——它自持全部外观键订阅，值变即原地
///   重绘，正是 OpenBot 预览直连状态的形态。
struct AppearanceView: View {
    private enum AppearanceTab: String, CaseIterable, Identifiable {
        case theme = "主题"
        case colors = "色彩"
        case backdrop = "背景"
        var id: String { rawValue }
    }

    @State private var selectedTab: AppearanceTab = .theme
    @State private var activeColorTarget: AppearanceColorTarget?

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: OneDayMetrics.spacingSM) {
                AppearancePreviewCard()
                Picker("外观分组", selection: $selectedTab) {
                    ForEach(AppearanceTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .odSensoryFeedback(.selection, trigger: selectedTab)
            }
            .padding(.horizontal, OneDayMetrics.pageGutter)
            .padding(.top, OneDayMetrics.spacingS)
            .padding(.bottom, OneDayMetrics.spacingSM)
            .background(Palette.settingsBG)
            Divider()
            List {
                switch selectedTab {
                case .theme:
                    AppearanceModeSection()
                    AppearanceThemePackSection()
                    AppearanceTextSizeSection()
                    AppearanceAppIconRowSection()
                case .colors:
                    ForEach(
                        [AppearanceColorKind.aiBubble, .userBubble, .textColor, .accent]
                    ) { kind in
                        AppearanceColorSection(kind: kind) { target in
                            activeColorTarget = target
                        }
                    }
                    AppearanceColorSection(kind: .background) { target in
                        activeColorTarget = target
                    }
                case .backdrop:
                    AppearancePatternSection()
                }

                AppearanceResetSection()
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
            .scrollContentBackground(.hidden)
            .background(Palette.settingsBG)
        }
        .background(Palette.settingsBG)
        .navigationTitle("外观")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $activeColorTarget) { target in
            NativeColorPickerSheet(
                title: "\(target.kind.title)颜色",
                initialHex: target.initialHex,
                onPick: { hex in
                    // 写穿同一存储键：各节与预览的
                    // @AppStorage 订阅同键自动同步
                    UserDefaults.standard.set(
                        Int(hex), forKey: target.kind.storageKey
                    )
                }
            )
            .ignoresSafeArea()
        }
    }
}

/// 实时预览卡（自持全部外观键订阅，改色原地重绘；
/// 内容与旧预览逐项同：头像＋名、用户泡、AI 卡，
/// 全部文字走 Palette 单源、跟随字色覆盖）
private struct AppearancePreviewCard: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.dynamicTypeSize) private var systemTypeSize

    @AppStorage(AppearanceStorageKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue
    @AppStorage(AppearanceStorageKeys.chatTheme)
    private var chatThemeID = ChatThemes.defaultID
    @AppStorage(AppearanceStorageKeys.chatAccentOverride)
    private var accentOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatTextSize)
    private var chatTextSizeRaw = ChatTextSizeTier.system.rawValue
    // 以下键仅作订阅：值变触发本卡重绘，呈现色由
    // Palette 读同一 UserDefaults 出口，不在此重复算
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
    @AppStorage(AppearanceStorageKeys.chatBackground)
    private var chatBackgroundRaw = ChatBackgroundStyle.standard.rawValue

    private var mode: AppearanceMode {
        AppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    private var previewScheme: ColorScheme {
        switch mode {
        case .light: return .light
        case .dark: return .dark
        case .system: return systemScheme
        }
    }

    private var previewIsDark: Bool { previewScheme == .dark }

    private var theme: ChatTheme {
        ChatThemes.theme(forID: chatThemeID)
    }

    private var textSizeTier: ChatTextSizeTier {
        ChatTextSizeTier(rawValue: chatTextSizeRaw) ?? .system
    }

    var body: some View {
        let accentHex = AppearanceHex.valid(accentOverrideRaw)
            ?? (previewIsDark ? theme.accentDark : theme.accentLight)
        let accent = AppearanceHex.color(accentHex)
        let aiCardTextColor = Palette.aiBubbleText
        VStack(spacing: OneDayMetrics.spacingSM) {
            HStack(spacing: OneDayMetrics.spacingS) {
                // 静帧：预览只看一眼，头像不起 Live 动画
                AgentPresenceAvatar(diameter: 28, motion: .idle)
                    .environment(\.avatarStaticFrame, true)
                Text(appState.agentDisplayName)
                    .font(.subheadline.weight(.semibold))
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
}


// MARK: - 外观模式图卡（OpenBot ThemeSection 同位）

/// 模式图卡节：浅色／深色／跟随系统三张图卡（OpenBot
/// SettingsPictureChoice 几何：等宽卡、宽高比 1.3、
/// 卡下标签＋22pt 单选圈）。「跟随系统」卡带演示
/// 动画——点按时深色场景 280ms 淡入、停 420ms、淡
/// 出，浅色场景 700ms 起同周期（settings-pictures
/// .tsx ThemePicture 的 withSequence/withDelay 原值；
/// 其 IN_OUT＝easeInOut(quad)，以 SwiftUI easeInOut
/// 近似，差异记于交卷对位表）。Reduce Motion 时不演。
private struct AppearanceModeSection: View {
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage(AppearanceStorageKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue
    @AppStorage(AppearanceStorageKeys.chatTheme)
    private var chatThemeID = ChatThemes.defaultID

    /// 系统卡演示的深/浅覆盖层不透明度（演示专用状态，
    /// 不落盘、不影响真实模式值）
    @State private var demoDarkOpacity: Double = 0
    @State private var demoLightOpacity: Double = 0

    private var mode: AppearanceMode {
        AppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    private var theme: ChatTheme {
        ChatThemes.theme(forID: chatThemeID)
    }

    private var modeFootnote: String {
        switch mode {
        case .light: return "固定浅色"
        case .dark: return "固定深色"
        case .system:
            return systemScheme == .dark ? "跟随系统 · 深色" : "跟随系统 · 浅色"
        }
    }

    var body: some View {
        Section {
            HStack(alignment: .top, spacing: OneDayMetrics.spacingSM) {
                ForEach([AppearanceMode.light, .dark, .system]) { item in
                    modeCard(item)
                }
            }
            .listRowInsets(EdgeInsets(
                top: OneDayMetrics.spacingM, leading: OneDayMetrics.spacingM,
                bottom: OneDayMetrics.spacingSM, trailing: OneDayMetrics.spacingM
            ))
            .listRowBackground(Palette.surface)
        } header: {
            SettingsSectionHeader("外观模式")
        } footer: {
            Text(modeFootnote)
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .onChange(of: appearanceModeRaw) { _, raw in
            AppearanceWindowStyle.apply(raw)
        }
    }

    private func modeCard(_ item: AppearanceMode) -> some View {
        let selected = mode == item
        return Button {
            // OpenBot 图卡点按恒发 selection 震
            // （settings-picture-choice.tsx:43），值
            // 真变才写盘；系统卡每点必演演示
            Haptics.selection()
            if item == .system { playSystemDemo() }
            if !selected { appearanceModeRaw = item.rawValue }
        } label: {
            VStack(spacing: OneDayMetrics.spacingS) {
                ZStack {
                    scene(dark: item == .dark)
                    if item == .system {
                        // 左浅右深分屏（ThemePicture 的
                        // system 构图）＋演示覆盖层
                        HStack(spacing: 0) {
                            scene(dark: false)
                            scene(dark: true)
                        }
                        scene(dark: true).opacity(demoDarkOpacity)
                        scene(dark: false).opacity(demoLightOpacity)
                    }
                }
                .aspectRatio(1.3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: 1)
                }
                Text(item.displayName)
                    .font(.subheadline)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                // 选中标记：OpenBot 图卡的单选圈（选中
                // ＝主题色实心＋对勾，未选＝次级色空心环）
                ZStack {
                    if selected {
                        Circle().fill(Palette.primary)
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                    } else {
                        Circle()
                            .strokeBorder(Palette.inkSecondary, lineWidth: 1.5)
                    }
                }
                .frame(width: 22, height: 22)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(AppearanceCardPressStyle())
        .accessibilityLabel(item.displayName + (selected ? "，已选" : ""))
    }

    /// 迷你场景（settings-pictures.tsx ThemeScene 的
    /// 条纹构图：底部三条圆条，一强两弱）
    private func scene(dark: Bool) -> some View {
        ZStack {
            AppearanceHex.color(theme.chatBackground(dark: dark))
            VStack(alignment: .leading, spacing: 5) {
                Spacer()
                RoundedRectangle(cornerRadius: 3)
                    .fill(AppearanceHex.color(theme.aiCardFill(dark: dark)))
                    .frame(width: 62, height: 6)
                HStack {
                    Spacer()
                    RoundedRectangle(cornerRadius: 3)
                        .fill(AppearanceHex.color(theme.bubbleFill(dark: dark)))
                        .frame(width: 46, height: 6)
                }
                RoundedRectangle(cornerRadius: 3)
                    .fill(AppearanceHex.color(theme.aiCardFill(dark: dark)))
                    .frame(width: 52, height: 6)
            }
            .padding(OneDayMetrics.spacingS)
        }
    }

    /// 系统卡演示（ThemePicture 原参数：280ms
    /// easeInOut 一周期、深色先行、浅色延迟 700ms）
    private func playSystemDemo() {
        guard !reduceMotion else { return }
        demoDarkOpacity = 0
        demoLightOpacity = 0
        withAnimation(.easeInOut(duration: 0.28)) {
            demoDarkOpacity = 1
        }
        withAnimation(.easeInOut(duration: 0.28).delay(0.70)) {
            demoDarkOpacity = 0
        }
        withAnimation(.easeInOut(duration: 0.28).delay(0.70)) {
            demoLightOpacity = 1
        }
        withAnimation(.easeInOut(duration: 0.28).delay(1.40)) {
            demoLightOpacity = 0
        }
    }
}

// MARK: - 主题包图卡（OneDay 既有能力，横滑图卡行）

/// 主题包节：点选整包主题并清掉全部单项覆盖（与旧
/// 口径同）。图卡沿用既有视觉（缩略构图＋已选角标），
/// 按压反馈与模式图卡同走 AppearanceCardPressStyle。
private struct AppearanceThemePackSection: View {
    @Environment(\.colorScheme) private var systemScheme

    @AppStorage(AppearanceStorageKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue
    @AppStorage(AppearanceStorageKeys.chatTheme)
    private var chatThemeID = ChatThemes.defaultID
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
    @AppStorage(AppearanceStorageKeys.chatBackground)
    private var chatBackgroundRaw = ChatBackgroundStyle.standard.rawValue

    private var previewIsDark: Bool {
        switch AppearanceMode(rawValue: appearanceModeRaw) ?? .system {
        case .light: return false
        case .dark: return true
        case .system: return systemScheme == .dark
        }
    }

    private var hasAnyCustomOverride: Bool {
        accentOverrideRaw >= 0
            || aiBubbleOverrideRaw >= 0
            || userBubbleOverrideRaw >= 0
            || bgColorOverrideRaw >= 0
            || textColorOverrideRaw >= 0
            || bgPatternRaw != "none"
    }

    var body: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: OneDayMetrics.spacingSM) {
                    ForEach(ChatThemes.all) { item in
                        themeCard(item)
                    }
                }
                .padding(.vertical, OneDayMetrics.spacingXS)
                .padding(.trailing, OneDayMetrics.pageGutter)
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 0))
        } header: {
            SettingsSectionHeader("主题")
        }
        .listRowBackground(Palette.surface)
    }

    private func themeCard(_ item: ChatTheme) -> some View {
        let selected = item.id == chatThemeID && !hasAnyCustomOverride
        let dark = previewIsDark
        return Button {
            Haptics.selection()
            chatThemeID = item.id
            resetAllCustomizations()
        } label: {
            VStack(spacing: OneDayMetrics.spacingXS) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(AppearanceHex.color(item.chatBackground(dark: dark)))
                    VStack(spacing: 3) {
                        HStack {
                            Spacer()
                            Capsule()
                                .fill(AppearanceHex.color(item.bubbleFill(dark: dark)))
                                .frame(width: 26, height: 9)
                        }
                        HStack {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(AppearanceHex.color(item.aiCardFill(dark: dark)))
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
        .buttonStyle(AppearanceCardPressStyle())
        .accessibilityLabel(item.displayName + (selected ? "，已选" : ""))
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
}

// MARK: - 字体大小（OpenBot TextSizeSection 同位）

/// 字号节：标签＋当前档名一行、下方步进滑杆（OpenBot
/// TextSizeSection 的「label＋percent＋PauseSlider」
/// 构图；其滑杆每跨一档发 selection 震，
/// appearance-settings-screen.tsx:455 一带同口径）
private struct AppearanceTextSizeSection: View {
    @AppStorage(AppearanceStorageKeys.chatTextSize)
    private var chatTextSizeRaw = ChatTextSizeTier.system.rawValue

    @State private var lastIndex = 0

    private var tier: ChatTextSizeTier {
        ChatTextSizeTier(rawValue: chatTextSizeRaw) ?? .system
    }

    private var indexBinding: Binding<Double> {
        Binding(
            get: {
                Double(ChatTextSizeTier.allCases.firstIndex(of: tier) ?? 0)
            },
            set: { newValue in
                let index = min(
                    ChatTextSizeTier.allCases.count - 1,
                    max(0, Int(newValue.rounded()))
                )
                guard index != lastIndex else { return }
                lastIndex = index
                Haptics.selection()
                chatTextSizeRaw = ChatTextSizeTier.allCases[index].rawValue
            }
        )
    }

    var body: some View {
        Section {
            VStack(spacing: OneDayMetrics.spacingSM) {
                HStack {
                    Text("字体大小")
                        .font(.body)
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text(tier.displayName)
                        .font(.body)
                        .foregroundStyle(Palette.inkSecondary)
                }
                Slider(
                    value: indexBinding,
                    in: 0...Double(ChatTextSizeTier.allCases.count - 1),
                    step: 1
                )
                .accessibilityLabel("字体大小")
                .accessibilityValue(tier.displayName)
            }
            .listRowInsets(EdgeInsets(
                top: OneDayMetrics.spacingSM, leading: OneDayMetrics.spacingM,
                bottom: OneDayMetrics.spacingSM, trailing: OneDayMetrics.spacingM
            ))
        }
        .listRowBackground(Palette.surface)
        .onAppear {
            lastIndex = ChatTextSizeTier.allCases.firstIndex(of: tier) ?? 0
        }
    }
}

// MARK: - App 图标行（OpenBot AppIconSection 同位）

/// 图标行：左当前图标缩略图＋「App 图标」＋右当前
/// 图标名＋箭头，点进独立选择页（app-icon-row.tsx
/// 的藏法：一行入口、选择页另开）。行按压发
/// impact(soft)（settings-content.tsx:218 的
/// SettingsRow 口径，以手势同发近似导航行按压点）
private struct AppearanceAppIconRowSection: View {
    @State private var currentIconName: String? = UIApplication.shared.alternateIconName

    var body: some View {
        Section {
            NavigationLink {
                AppIconPickerView()
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    Image(AppIconOption.option(forIconName: currentIconName).thumbAsset)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text("App 图标")
                        .font(.body)
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text(AppIconOption.option(forIconName: currentIconName).displayName)
                        .font(.body)
                        .foregroundStyle(Palette.inkSecondary)
                }
                .frame(minHeight: OneDayMetrics.minTapTarget)
                .contentShape(Rectangle())
            }
            .simultaneousGesture(
                TapGesture().onEnded { Haptics.impact(.soft) }
            )
            .onAppear {
                // 进页回读系统真值（与 OpenBot 行的
                // loadAppIcon 同口径，不自存第二份状态）
                currentIconName = UIApplication.shared.alternateIconName
            }
        }
        .listRowBackground(Palette.surface)
    }
}


// MARK: - 可调色节（OpenBot MessageColor／ChatBackground 同位）

/// 通用可调色节：卡内流式色点行（32pt 圆点、间距
/// 12、内边距 16/12——appearance-settings-screen.tsx
/// 色点行的 flex-row flex-wrap gap-3 px-4 py-3 原值）：
/// 默认（跟随主题）＋预设＋自定义色（若有）＋「更多」
/// 原生取色。当前选择名落在节脚注（OpenBot 节带
/// footer 的口径），色点本体不带文字标签、名字走
/// 无障碍标签。点选发 selection 震、值即时生效、
/// 不套动画（OpenBot 色值变更无过渡，同口径）。
private struct AppearanceColorSection: View {
    @Environment(\.colorScheme) private var systemScheme

    @AppStorage private var overrideRaw: Int
    @AppStorage(AppearanceStorageKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue
    @AppStorage(AppearanceStorageKeys.chatTheme)
    private var chatThemeID = ChatThemes.defaultID

    private let kind: AppearanceColorKind
    private let onCustomColor: (AppearanceColorTarget) -> Void

    init(
        kind: AppearanceColorKind,
        onCustomColor: @escaping (AppearanceColorTarget) -> Void
    ) {
        self.kind = kind
        self.onCustomColor = onCustomColor
        _overrideRaw = AppStorage(wrappedValue: -1, kind.storageKey)
    }

    private var isDark: Bool {
        switch AppearanceMode(rawValue: appearanceModeRaw) ?? .system {
        case .light: return false
        case .dark: return true
        case .system: return systemScheme == .dark
        }
    }

    private var theme: ChatTheme {
        ChatThemes.theme(forID: chatThemeID)
    }

    private var defaultHex: UInt32 {
        kind.defaultHex(theme: theme, isDark: isDark)
    }

    private var presets: [AppearanceSwatch] {
        AppearanceSwatchCatalog.presets(for: kind)
    }

    private var currentCustom: UInt32? {
        AppearanceHex.valid(overrideRaw)
    }

    private var isCustomPickerColor: Bool {
        guard let currentCustom else { return false }
        return !presets.contains(where: { $0.hex == currentCustom })
    }

    private var currentSelectionName: String {
        guard let currentCustom else { return "跟随主题" }
        if let preset = presets.first(where: { $0.hex == currentCustom }) {
            return preset.name
        }
        return "自定义"
    }

    var body: some View {
        Section {
            AppearanceFlowLayout(spacing: OneDayMetrics.spacingSM) {
                swatchButton(
                    hex: defaultHex,
                    label: "默认",
                    selected: currentCustom == nil
                ) {
                    overrideRaw = -1
                }

                ForEach(presets) { swatch in
                    swatchButton(
                        hex: swatch.hex,
                        label: swatch.name,
                        selected: currentCustom == swatch.hex
                    ) {
                        overrideRaw = Int(swatch.hex)
                    }
                }

                if isCustomPickerColor, let customHex = currentCustom {
                    swatchButton(
                        hex: customHex,
                        label: "自定义",
                        selected: true
                    ) {}
                }

                moreButton
            }
            .listRowInsets(EdgeInsets(
                top: OneDayMetrics.spacingSM, leading: OneDayMetrics.spacingM,
                bottom: OneDayMetrics.spacingSM, trailing: OneDayMetrics.spacingM
            ))
        } header: {
            SettingsSectionHeader(kind.title)
        } footer: {
            Text("当前：\(currentSelectionName)")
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
            action()
        } label: {
            Circle()
                .fill(AppearanceHex.color(hex))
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
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(
                                AppearanceHex.isLight(hex) ? Color.black : Color.white
                            )
                    }
                }
        }
        .buttonStyle(AppearanceSwatchPressStyle(dimsWhenPressed: !selected))
        .accessibilityLabel(label + (selected ? "，已选" : ""))
    }

    /// 「更多」：彩虹圆点开原生 UIColorPicker（大厂
    /// 标准独立弹窗，规避 List 内嵌 ColorPicker 吞
    /// 点击与高频拖动卡顿，沿用旧口径）
    private var moreButton: some View {
        Button {
            Haptics.selection()
            onCustomColor(AppearanceColorTarget(
                kind: kind,
                initialHex: currentCustom ?? defaultHex
            ))
        } label: {
            ZStack {
                Circle()
                    .fill(
                        AngularGradient(
                            colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .red],
                            center: .center
                        )
                    )
                    .frame(width: 32, height: 32)
                Circle()
                    .fill(Palette.surface)
                    .frame(width: 20, height: 20)
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Palette.ink)
            }
            .overlay {
                if isCustomPickerColor {
                    Circle()
                        .stroke(Palette.primary, lineWidth: 2.4)
                        .frame(width: 32, height: 32)
                }
            }
        }
        .buttonStyle(AppearanceSwatchPressStyle(dimsWhenPressed: !isCustomPickerColor))
        .accessibilityLabel("\(kind.title)更多颜色")
    }
}

// MARK: - 背景纹理（OpenBot ChatBackdropSection 的行式选择同位）

/// 纹理节：每纹理一行（左 28pt 样张＋名＋已选对勾），
/// 行式选择与 OpenBot backdrop 的 choice 行同族；
/// 点选发 selection 震并把背景样式拨回标准（旧口径：
/// 纹理与整包背景样式互斥，选纹理即退样式）
private struct AppearancePatternSection: View {
    @Environment(\.colorScheme) private var systemScheme

    @AppStorage(AppearanceStorageKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue
    @AppStorage(AppearanceStorageKeys.chatTheme)
    private var chatThemeID = ChatThemes.defaultID
    @AppStorage(AppearanceStorageKeys.chatBackgroundColorOverride)
    private var bgColorOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatBackgroundPattern)
    private var bgPatternRaw = "none"
    @AppStorage(AppearanceStorageKeys.chatBackground)
    private var chatBackgroundRaw = ChatBackgroundStyle.standard.rawValue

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

    private var isDark: Bool {
        switch AppearanceMode(rawValue: appearanceModeRaw) ?? .system {
        case .light: return false
        case .dark: return true
        case .system: return systemScheme == .dark
        }
    }

    private var swatchHex: UInt32 {
        AppearanceHex.valid(bgColorOverrideRaw)
            ?? (isDark
                ? ChatThemes.theme(forID: chatThemeID).backgroundDark
                : ChatThemes.theme(forID: chatThemeID).backgroundLight)
    }

    var body: some View {
        Section {
            ForEach(PatternOption.allCases) { option in
                patternRow(option)
            }
        } header: {
            SettingsSectionHeader("背景纹理")
        }
        .listRowBackground(Palette.surface)
    }

    private func patternRow(_ option: PatternOption) -> some View {
        let selected = bgPatternRaw == option.rawValue
        return Button {
            Haptics.selection()
            bgPatternRaw = option.rawValue
            chatBackgroundRaw = ChatBackgroundStyle.standard.rawValue
        } label: {
            HStack(spacing: OneDayMetrics.spacingSM) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(AppearanceHex.color(swatchHex))
                    if let symbol = option.symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 13, weight: .regular))
                            .foregroundStyle(
                                AppearanceHex.isLight(swatchHex)
                                    ? Color.black.opacity(0.45)
                                    : Color.white.opacity(0.60)
                            )
                    }
                }
                .frame(width: 28, height: 28)
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: 1)
                }
                Text(option.title)
                    .font(.body)
                    .foregroundStyle(Palette.ink)
                Spacer()
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Palette.primary)
                }
            }
            .frame(minHeight: OneDayMetrics.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(AppearanceSwatchPressStyle(dimsWhenPressed: !selected))
        .accessibilityLabel(option.title + (selected ? "，已选" : ""))
    }
}

// MARK: - 恢复默认（有任一单项覆盖时才出现，沿用旧口径）

private struct AppearanceResetSection: View {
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
    @AppStorage(AppearanceStorageKeys.chatBackground)
    private var chatBackgroundRaw = ChatBackgroundStyle.standard.rawValue

    private var hasAnyCustomOverride: Bool {
        accentOverrideRaw >= 0
            || aiBubbleOverrideRaw >= 0
            || userBubbleOverrideRaw >= 0
            || bgColorOverrideRaw >= 0
            || textColorOverrideRaw >= 0
            || bgPatternRaw != "none"
    }

    var body: some View {
        if hasAnyCustomOverride {
            Section {
                Button(role: .destructive) {
                    Haptics.selection()
                    accentOverrideRaw = -1
                    aiBubbleOverrideRaw = -1
                    userBubbleOverrideRaw = -1
                    bgColorOverrideRaw = -1
                    textColorOverrideRaw = -1
                    bgPatternRaw = "none"
                    chatBackgroundRaw = ChatBackgroundStyle.standard.rawValue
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
}

// MARK: - 原生取色弹窗

/// 大厂标准原生取色弹窗：直接承载 UIKit
/// `UIColorPickerViewController`，规避 List 内透明
/// ColorPicker 吞点击，并对连续拖动做 80ms 节流
/// 避免主线程掉帧（沿用旧实现，仅换色值桥出处）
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
            guard let hex = AppearanceHex.fromUIColor(color) else { return }
            let now = CACurrentMediaTime()
            if continuously {
                guard now - lastEmitTime >= 0.08, hex != lastHex else { return }
            }
            lastEmitTime = now
            lastHex = hex
            onPick(hex)
        }

        func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
            if let hex = AppearanceHex.fromUIColor(viewController.selectedColor), hex != lastHex {
                lastHex = hex
                onPick(hex)
            }
        }
    }
}
