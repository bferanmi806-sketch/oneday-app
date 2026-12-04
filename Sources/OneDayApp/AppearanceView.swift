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
/// 预设与默认色口径的单一出处，组视图与取色弹窗共用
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

    /// 两色线性混合（t＝向 b 的比例）。「助手颜色」
    /// 派生弱面用：公式只依赖种子色本身、与明暗模式
    /// 无关，保证派生集写入后跨模式仍可识别为同一套
    static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            let av = Double((a >> shift) & 0xFF)
            let bv = Double((b >> shift) & 0xFF)
            return UInt32((av + (bv - av) * t).rounded())
        }
        return (channel(16) << 16) | (channel(8) << 8) | channel(0)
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

/// 外观页（2026-12-05 第三轮：主题／色彩／预览照
/// Muse 外观页的组织抄——排版、分类、控件形态、
/// 交互；内容只用咱们真实存在的行型与能力，不抄
/// 咱们没有的东西，先生 2026-12-05 补正口径）：
/// - 顶部常驻实时预览卡＋分段页签（主题／色彩／背景）；
/// - 状态隔离：页面本体不持有任何外观存储键，改色只
///   触发对应组视图与预览卡各自重绘，不整页重建；
///   预览卡不挂 .id 强制拆建（旧 previewRenderKey
///   口径退役）——它自持全部外观键订阅并在 body 内
///   显式消费，值变即原地重绘。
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
                    AppearanceDarkThemeStyleSection()
                    AppearanceTextSizeSection()
                    AppearanceAppIconRowSection()
                case .colors:
                    AppearanceMessageColorSection { target in
                        activeColorTarget = target
                    }
                case .backdrop:
                    AppearancePatternSection()
                    AppearanceBackgroundStrengthSection()
                }

                AppearanceResetSection()
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
            .scrollContentBackground(.hidden)
            .background(Palette.settingsBG)
        }
        .background(Palette.settingsBG)
        .overlay {
            AppearanceThemeSweepOverlay()
        }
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

/// 实时预览卡（自持全部外观键订阅并在 body 内显式
/// 消费，改色原地重绘）。内容口径（先生 2026-12-05
/// 补正）：排版节奏照 Muse 预览卡，行型只用咱们
/// 聊天里真实存在的——用户气泡、过程单元头行、AI
/// 回复卡，渲染走 Palette 真值；人家的「例行任务
/// 运行」「已保存记忆」行咱们聊天里没有，不编造；
/// 说话人标示按 2026-12-05 定版（不用头像），本卡
/// 不设头像＋名字行。
private struct AppearancePreviewCard: View {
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

    private var textSizeTier: ChatTextSizeTier {
        ChatTextSizeTier(rawValue: chatTextSizeRaw) ?? .system
    }

    var body: some View {
        // 刷新链修复（2026-12-05 第三轮）：颜色覆盖键
        // 与主题键必须在 body 内被真实读到，SwiftUI
        // 才建依赖、改值才重绘本卡——旧版只声明订阅、
        // body 从未读过，改色纹丝不动（根因见诊断）。
        // 范式同 ChatBackgroundSurface 的 `let _ =`
        // （Palette.swift:1630）；展示色仍走 Palette
        // 静态单源，此处只建依赖、不重复算色。
        let _ = aiBubbleOverrideRaw
        let _ = userBubbleOverrideRaw
        let _ = bgColorOverrideRaw
        let _ = textColorOverrideRaw
        let _ = accentOverrideRaw
        let _ = chatThemeID
        VStack(alignment: .leading, spacing: OneDayMetrics.spacingSM) {
            // 用户气泡（真实行型，与聊天页同口径）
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

            // 过程单元头行（真实行型：与聊天页落定头
            // 同组件同文案口径——ActivityDots 静点＋
            // ReasoningPresentation 落定摘要＋chevron；
            // 人家预览的思考行在此位，内容用咱们真行型）
            HStack(spacing: OneDayMetrics.spacingS) {
                ActivityDots(running: false)
                    .accessibilityHidden(true)
                Text(ReasoningPresentation.header(
                    isStreaming: false, seconds: 4, elapsed: nil
                ))
                .font(.subheadline)
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
            }
            .padding(.leading, OneDayMetrics.bubblePaddingH)
            .accessibilityHidden(true)

            // AI 回复卡（真实行型：全宽卡＋纯文本，
            // 字色走 Palette.aiBubbleText、跟随字色
            // 覆盖——Q3 显色路径原样保留）
            Text(L10n.string("订好了，9:05 发车，提前 40 分钟到站就行。"))
                .font(.body)
                .foregroundStyle(Palette.aiBubbleText)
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
                .accessibilityHidden(true)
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


// MARK: - 主题切换扫过（参照源码 theme-sweep 移植）

/// 主题扫过层（2026-12-05 触感轮）：模式变更时一
/// 道光谱色带 1200ms 扫过全页。参数与色谱公式照
/// 参照源码 theme-sweep.tsx 原值移植——总时长
/// SWEEP_MS 1200、进度线性而前沿走 easeInOut（源
/// 码 radius 的 easeInOut 驱动同式 0.5−0.5cosπt）、
/// alpha 包络 0.8×smoothstep(0→0.12)×(1−smooth-
/// step(0.85→1))、色带前伸 AHEAD 0.14／后拖 BEHIND
/// 0.32（屏高比、高斯衰减）、色谱 spectrum 余弦调
/// 色板逐点求值、色相按 progress×0.75＋沿带距×0.9
/// 漂移、washColor 三谱加权（0.5/0.25/0.25、偏移
/// ∓0.18）。去深色向下扫、回浅色向上扫（源码 down
/// 标志同向）。源码的旧屏快照着色器揭示（Skia
/// ImageShader＋色差像差＋波纹扭曲）无系统对应
/// API，本层只移植色带本体盖在已切换的新页上，
/// 差异记交卷触感对位。Reduce Motion 时不演。
private struct AppearanceThemeSweepOverlay: View {
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage(AppearanceStorageKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue

    @State private var sweepStart: Date?
    @State private var sweepToDark = true
    @State private var sweepToken = 0

    var body: some View {
        ZStack {
            if let sweepStart {
                TimelineView(.animation) { context in
                    let progress = min(
                        1,
                        max(
                            0,
                            context.date.timeIntervalSince(sweepStart) / 1.2
                        )
                    )
                    sweepBand(progress: progress)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: appearanceModeRaw) { _, raw in
            startSweep(for: raw)
        }
    }

    private func startSweep(for raw: String) {
        guard !reduceMotion else { return }
        let mode = AppearanceMode(rawValue: raw) ?? .system
        sweepToDark = switch mode {
        case .dark: true
        case .light: false
        case .system: systemScheme == .dark
        }
        sweepToken += 1
        let token = sweepToken
        sweepStart = Date()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1250))
            if sweepToken == token { sweepStart = nil }
        }
    }

    /// easeInOut（源码原式）＋smoothstep（源码原式）
    private func easeInOut(_ t: Double) -> Double {
        0.5 - 0.5 * cos(Double.pi * t)
    }

    private func smoothstep(_ from: Double, _ to: Double, _ value: Double) -> Double {
        let t = min(1, max(0, (value - from) / (to - from)))
        return t * t * (3 - 2 * t)
    }

    /// 源码 spectrum 余弦调色板
    private func spectrum(_ t: Double) -> (r: Double, g: Double, b: Double) {
        (
            r: 0.74 + 0.5 * cos(2 * Double.pi * (t + 0.92)),
            g: 0.72 + 0.52 * cos(2 * Double.pi * (t + 0.25)),
            b: 0.76 + 0.48 * cos(2 * Double.pi * (t + 0.58))
        )
    }

    /// 源码 washColor：三谱加权
    private func washColor(_ t: Double) -> (r: Double, g: Double, b: Double) {
        let a = spectrum(t)
        let b = spectrum(t - 0.18)
        let c = spectrum(t + 0.18)
        return (
            r: a.r * 0.5 + b.r * 0.25 + c.r * 0.25,
            g: a.g * 0.5 + b.g * 0.25 + c.g * 0.25,
            b: a.b * 0.5 + b.b * 0.25 + c.b * 0.25
        )
    }

    private func sweepBand(progress: Double) -> some View {
        let envelope = 0.8
            * smoothstep(0, 0.12, progress)
            * (1 - smoothstep(0.85, 1, progress))
        // 前沿轨迹：向下扫自 −AHEAD 行至 1+BEHIND，
        // 向上扫镜像（easeInOut 驱动，与源码同式）
        let travel = 1.0 + 0.14 + 0.32
        let eased = easeInOut(progress)
        let front = sweepToDark
            ? -0.14 + eased * travel
            : 1.14 - eased * travel
        let steps = 28
        let stops: [Gradient.Stop] = (0...steps).map { i in
            let u = Double(i) / Double(steps)
            // d＝距前沿的带向距（正＝已扫过的拖尾侧）
            let d = sweepToDark ? u - front : front - u
            let reach = d > 0 ? 0.32 : 0.14
            let wash = exp(-(d * d) / (reach * reach)) * envelope
            let hue = progress * 0.75 + d * 0.9
            let c = washColor(hue)
            return Gradient.Stop(
                color: Color(
                    red: min(1, max(0, c.r)),
                    green: min(1, max(0, c.g)),
                    blue: min(1, max(0, c.b)),
                    opacity: wash
                ),
                location: u
            )
        }
        return Rectangle()
            .fill(LinearGradient(
                stops: stops, startPoint: .top, endPoint: .bottom
            ))
            .ignoresSafeArea()
    }
}

// MARK: - 外观模式（Muse 主题页签同形态：分段控件）

/// 模式节：浅色／深色／跟随系统三段分段控件（Muse
/// 外观页主题页签的模式控件原形态；第二轮的图卡＋
/// 系统卡演示动画退役）。脚注保留当前生效说明（跟随
/// 系统时标明现行明暗，是咱们的真实状态信息）。
private struct AppearanceModeSection: View {
    @Environment(\.colorScheme) private var systemScheme

    @AppStorage(AppearanceStorageKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue

    private var mode: AppearanceMode {
        AppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    private var modeBinding: Binding<AppearanceMode> {
        Binding(
            get: { mode },
            set: { appearanceModeRaw = $0.rawValue }
        )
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
            Picker("外观模式", selection: modeBinding) {
                ForEach([AppearanceMode.light, .dark, .system]) { item in
                    Text(item.displayName).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .listRowInsets(EdgeInsets(
                top: OneDayMetrics.spacingSM, leading: OneDayMetrics.spacingM,
                bottom: OneDayMetrics.spacingSM, trailing: OneDayMetrics.spacingM
            ))
        } footer: {
            Text(modeFootnote)
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
        .onChange(of: appearanceModeRaw) { _, raw in
            AppearanceWindowStyle.apply(raw)
        }
    }
}

// MARK: - 主题色圆点排（Muse 主题页签同形态）

/// 主题色圆点排：每套整包主题一个色点（取主题强调
/// 色）＋名下沉小字，选中点内对勾（Muse 主题页签
/// 的主题色排原形态；第二轮的横滑图卡退役）。点选
/// 行为与旧口径完全同：整包生效并清掉全部单项覆盖。
private struct AppearanceThemeDotRow: View {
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

    private var isDark: Bool {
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
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: OneDayMetrics.spacingSM) {
                ForEach(ChatThemes.all) { item in
                    themeDot(item)
                }
            }
            .padding(.vertical, OneDayMetrics.spacingXS)
        }
    }

    private func themeDot(_ item: ChatTheme) -> some View {
        let selected = item.id == chatThemeID && !hasAnyCustomOverride
        let hex = isDark ? item.accentDark : item.accentLight
        return Button {
            Haptics.selection()
            chatThemeID = item.id
            resetAllCustomizations()
        } label: {
            VStack(spacing: OneDayMetrics.spacingXS) {
                ZStack {
                    Circle()
                        .fill(AppearanceHex.color(hex))
                        .frame(width: 44, height: 44)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(
                                AppearanceHex.isLight(hex) ? Color.black : Color.white
                            )
                    }
                }
                .overlay {
                    Circle()
                        .stroke(
                            selected ? Palette.primary : Palette.hairline,
                            lineWidth: selected ? 2.4 : 1
                        )
                        .frame(width: 44, height: 44)
                }
                Text(item.displayName)
                    .font(.caption)
                    .foregroundStyle(selected ? Palette.primary : Palette.ink)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(AppearanceSwatchPressStyle(dimsWhenPressed: !selected))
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

/// 主题包节：主题色圆点排（点选整包主题并清掉全部
/// 单项覆盖，与旧口径同）
private struct AppearanceThemePackSection: View {
    var body: some View {
        Section {
            AppearanceThemeDotRow()
                .listRowInsets(EdgeInsets(
                    top: 8, leading: 20, bottom: 8, trailing: 20
                ))
        } header: {
            SettingsSectionHeader("主题色")
        }
        .listRowBackground(Palette.surface)
    }
}

/// 深色主题样式节（2026-12-05「没有就加」口径落地）：
/// 样式维度落到咱们真实渲染——标准＝各背景档深档
/// 原值／纯黑＝深档背景归 #000000（Palette.chat-
/// Background 单源解析，聊天页与预览同生效）。仅深
/// 色模式在位时出现。人家样式集的具体构成未见截
/// 图，本节样式集据咱们真实渲染维度自建，交卷已
/// 标注待核实。
private struct AppearanceDarkThemeStyleSection: View {
    @Environment(\.colorScheme) private var systemScheme

    @AppStorage(AppearanceStorageKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue
    @AppStorage(AppearanceStorageKeys.chatDarkBackgroundStyle)
    private var darkStyleRaw = ChatDarkBackgroundStyle.standard.rawValue

    private var isDark: Bool {
        switch AppearanceMode(rawValue: appearanceModeRaw) ?? .system {
        case .light: return false
        case .dark: return true
        case .system: return systemScheme == .dark
        }
    }

    private var darkStyleBinding: Binding<ChatDarkBackgroundStyle> {
        Binding(
            get: {
                ChatDarkBackgroundStyle(rawValue: darkStyleRaw) ?? .standard
            },
            set: { darkStyleRaw = $0.rawValue }
        )
    }

    var body: some View {
        if isDark {
            Section {
                Picker("深色主题样式", selection: darkStyleBinding) {
                    ForEach(ChatDarkBackgroundStyle.allCases, id: \.rawValue) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .listRowInsets(EdgeInsets(
                    top: OneDayMetrics.spacingSM, leading: OneDayMetrics.spacingM,
                    bottom: OneDayMetrics.spacingSM, trailing: OneDayMetrics.spacingM
                ))
            } header: {
                SettingsSectionHeader("深色主题样式")
            }
            .listRowBackground(Palette.surface)
        }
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


// MARK: - 消息颜色（Muse 颜色页签同构：单组）

/// 颜色页签整组（2026-12-05 第三轮，照 Muse 外观
/// 页颜色页签的组织抄）：单个「消息颜色」组——三张
/// 微型对话预览砖（无颜色／助手颜色／自定义颜色）
/// ＋砖下单选圆圈＋下方色点网格（流式排布）；第二
/// 轮的五节拆分与全部「当前：」脚注退役。写入键与
/// 旧五节完全同（AppearanceColorKind.storageKey 一
/// 套＋ChatTheme 读口），只换组织与呈现；模式由五
/// 键真实状态派生，三砖、单选圈、色点选中态恒一致。
/// 砖内画的是咱们真实的消息渲染（真气泡＋真回复
/// 块、真填充色与对比字色），不是示意画。
/// 「助手颜色」＝以当前强调色为种子派生整套消息色
/// （用户泡＝种子、AI 卡＝种子向白混合的弱面、字色
/// ＝弱面的 WCAG 对比墨——与 Palette 覆盖显色的对
/// 比口径同源），是咱们既有机制里与「助手定色」对
/// 应的真实形态，不新造配色体系。
private struct AppearanceMessageColorSection: View {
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
    @AppStorage(AppearanceStorageKeys.chatTextColorOverride)
    private var textColorOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatBackgroundColorOverride)
    private var bgColorOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatBubbleFillStyle)
    private var bubbleFillStyleRaw = ChatBubbleFillStyle.solid.rawValue

    private let onCustomColor: (AppearanceColorTarget) -> Void

    init(onCustomColor: @escaping (AppearanceColorTarget) -> Void) {
        self.onCustomColor = onCustomColor
    }

    private enum MessageColorMode {
        case none, assistant, custom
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

    /// 当前强调色（覆盖优先、否则主题强调）
    private var accentHex: UInt32 {
        AppearanceHex.valid(accentOverrideRaw)
            ?? (isDark ? theme.accentDark : theme.accentLight)
    }

    /// 助手颜色派生集（只依赖种子、跨明暗稳定）
    private var assistantAIHex: UInt32 {
        AppearanceHex.mix(accentHex, 0xFFFFFF, 0.88)
    }

    private var assistantTextHex: UInt32 {
        Palette.wcagContrastInkHex(forBackgroundHex: assistantAIHex)
    }

    private var mode: MessageColorMode {
        if accentOverrideRaw < 0, aiBubbleOverrideRaw < 0,
           userBubbleOverrideRaw < 0, textColorOverrideRaw < 0,
           bgColorOverrideRaw < 0 {
            return .none
        }
        if AppearanceHex.valid(userBubbleOverrideRaw) == accentHex,
           AppearanceHex.valid(aiBubbleOverrideRaw) == assistantAIHex,
           AppearanceHex.valid(textColorOverrideRaw) == assistantTextHex {
            return .assistant
        }
        return .custom
    }

    /// 气泡样式绑定：真变才发 selection 震（参照源码
    /// style 行 onChange 的判变口径）
    private var bubbleFillStyleBinding: Binding<ChatBubbleFillStyle> {
        Binding(
            get: {
                ChatBubbleFillStyle(rawValue: bubbleFillStyleRaw) ?? .solid
            },
            set: { newValue in
                guard newValue.rawValue != bubbleFillStyleRaw else { return }
                Haptics.selection()
                bubbleFillStyleRaw = newValue.rawValue
            }
        )
    }

    private func defaultHex(_ kind: AppearanceColorKind) -> UInt32 {
        kind.defaultHex(theme: theme, isDark: isDark)
    }

    private func effectiveHex(_ kind: AppearanceColorKind) -> UInt32 {
        AppearanceHex.valid(overrideRaw(for: kind)) ?? defaultHex(kind)
    }

    private func overrideRaw(for kind: AppearanceColorKind) -> Int {
        switch kind {
        case .aiBubble: return aiBubbleOverrideRaw
        case .userBubble: return userBubbleOverrideRaw
        case .accent: return accentOverrideRaw
        case .textColor: return textColorOverrideRaw
        case .background: return bgColorOverrideRaw
        }
    }

    private func setOverride(_ kind: AppearanceColorKind, _ value: Int) {
        switch kind {
        case .aiBubble: aiBubbleOverrideRaw = value
        case .userBubble: userBubbleOverrideRaw = value
        case .accent: accentOverrideRaw = value
        case .textColor: textColorOverrideRaw = value
        case .background: bgColorOverrideRaw = value
        }
    }

    var body: some View {
        Section {
            VStack(spacing: OneDayMetrics.spacingM) {
                HStack(alignment: .top, spacing: OneDayMetrics.spacingSM) {
                    brickColumn(
                        .none, title: "无颜色",
                        userHex: defaultHex(.userBubble),
                        aiHex: defaultHex(.aiBubble)
                    )
                    brickColumn(
                        .assistant, title: "助手颜色",
                        userHex: accentHex,
                        aiHex: assistantAIHex
                    )
                    brickColumn(
                        .custom, title: "自定义颜色",
                        userHex: effectiveHex(.userBubble),
                        aiHex: effectiveHex(.aiBubble)
                    )
                }
                // 色点网格仅自定义模式出现（参照源码
                // MessageColorSection 原组织：mode ==
                // custom 才展开预设点阵＋取色器）
                if mode == .custom {
                    Divider()
                    AppearanceFlowLayout(spacing: OneDayMetrics.spacingSM) {
                        ForEach(gridKinds) { kind in
                            ForEach(AppearanceSwatchCatalog.presets(for: kind)) { swatch in
                                gridDot(
                                    hex: swatch.hex,
                                    label: "\(kind.title) \(swatch.name)",
                                    selected: AppearanceHex.valid(overrideRaw(for: kind)) == swatch.hex
                                ) {
                                    setOverride(kind, Int(swatch.hex))
                                }
                            }
                            if let customHex = customPickerHex(for: kind) {
                                gridDot(
                                    hex: customHex,
                                    label: "\(kind.title) 自定义",
                                    selected: true
                                ) {}
                            }
                        }
                        rainbowButton
                    }
                }
                // 气泡样式行仅无颜色以外出现（参照源码
                // 原组织：mode != none 才挂 style 行）
                if mode != .none {
                    Divider()
                    HStack {
                        Text("气泡样式")
                            .font(.body)
                            .foregroundStyle(Palette.ink)
                        Spacer()
                        Picker("气泡样式", selection: bubbleFillStyleBinding) {
                            ForEach(ChatBubbleFillStyle.allCases, id: \.rawValue) { style in
                                Text(style.displayName).tag(style)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                    }
                }
            }
            .listRowInsets(EdgeInsets(
                top: OneDayMetrics.spacingM, leading: OneDayMetrics.spacingM,
                bottom: OneDayMetrics.spacingM, trailing: OneDayMetrics.spacingM
            ))
        } header: {
            SettingsSectionHeader("消息颜色")
        }
        .listRowBackground(Palette.surface)
    }

    /// 网格分组序（强调打头——消息颜色的主色，其余
    /// 沿旧节序）；键与预设目录都沿旧口径，只换排布
    private var gridKinds: [AppearanceColorKind] {
        [.accent, .userBubble, .aiBubble, .textColor, .background]
    }

    /// 某键当前值是取色器自选色（不在预设内）时，
    /// 网格里补一颗已选点（与旧节同口径）
    private func customPickerHex(for kind: AppearanceColorKind) -> UInt32? {
        guard let current = AppearanceHex.valid(overrideRaw(for: kind)) else {
            return nil
        }
        let presets = AppearanceSwatchCatalog.presets(for: kind)
        return presets.contains(where: { $0.hex == current }) ? nil : current
    }

    // MARK: 预览砖

    private func brickColumn(
        _ brickMode: MessageColorMode, title: String,
        userHex: UInt32, aiHex: UInt32
    ) -> some View {
        let selected = mode == brickMode
        return Button {
            Haptics.selection()
            applyMode(brickMode)
        } label: {
            VStack(spacing: OneDayMetrics.spacingS) {
                brickPreview(userHex: userHex, aiHex: aiHex, selected: selected)
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                radioCircle(selected: selected)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(AppearanceCardPressStyle())
        .accessibilityLabel(title + (selected ? "，已选" : ""))
    }

    /// 微型对话砖：咱们真实消息渲染的缩微——右上真
    /// 气泡（真填充＋对比字色）、左下真回复块（同上）
    private func brickPreview(
        userHex: UInt32, aiHex: UInt32, selected: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Spacer()
                Text("你好")
                    .font(.caption2)
                    .foregroundStyle(AppearanceHex.color(
                        Palette.wcagContrastInkHex(forBackgroundHex: userHex)
                    ))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(AppearanceHex.color(userHex))
                    }
            }
            Text("好的")
                .font(.caption2)
                .foregroundStyle(AppearanceHex.color(
                    Palette.wcagContrastInkHex(forBackgroundHex: aiHex)
                ))
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(AppearanceHex.color(aiHex))
                }
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .background(
            Palette.surface,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(
                    selected ? Palette.primary : Palette.hairline,
                    lineWidth: selected ? 2 : 1
                )
        }
        .accessibilityHidden(true)
    }

    /// 单选圆圈（与模式图卡时代同一形态：选中＝主题
    /// 色实心＋对勾，未选＝次级色空心环，22pt）
    private func radioCircle(selected: Bool) -> some View {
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
        .accessibilityHidden(true)
    }

    private func applyMode(_ target: MessageColorMode) {
        switch target {
        case .none:
            accentOverrideRaw = -1
            aiBubbleOverrideRaw = -1
            userBubbleOverrideRaw = -1
            textColorOverrideRaw = -1
            bgColorOverrideRaw = -1
        case .assistant:
            userBubbleOverrideRaw = Int(accentHex)
            aiBubbleOverrideRaw = Int(assistantAIHex)
            textColorOverrideRaw = Int(assistantTextHex)
        case .custom:
            // 自定义经网格与取色达成，砖本身不写键；
            // 尚非自定义时点砖直接开取色（入口挂砖，
            // 与 Muse 自定义砖带取色的交互同位）
            if mode != .custom {
                onCustomColor(AppearanceColorTarget(
                    kind: .userBubble,
                    initialHex: effectiveHex(.userBubble)
                ))
            }
        }
    }

    // MARK: 色点网格

    private func gridDot(
        hex: UInt32,
        label: String,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            // 色点几何照参照源码原值：32pt 圆点、
            // 选中对勾 18pt 级（SF 以 14pt bold 近似）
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
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(
                                AppearanceHex.isLight(hex) ? Color.black : Color.white
                            )
                    }
                }
        }
        .buttonStyle(AppearanceSwatchPressStyle(dimsWhenPressed: !selected))
        .accessibilityLabel(label + (selected ? "，已选" : ""))
    }

    /// 彩虹点：自定义取色入口（网格末位）。打开形态
    /// 维持现有原生取色 sheet 不变（形态参照不足、
    /// 不自创改法，待核实）；目标键取「我的气泡」
    /// ——单入口口径随本轮抄形落地，其余键的取色入
    /// 口去留待核实，交卷已标注。
    private var rainbowButton: some View {
        Button {
            Haptics.selection()
            onCustomColor(AppearanceColorTarget(
                kind: .userBubble,
                initialHex: effectiveHex(.userBubble)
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
        }
        .buttonStyle(AppearanceSwatchPressStyle(dimsWhenPressed: true))
        .accessibilityLabel("自定义颜色，更多颜色")
    }
}

// MARK: - 背景强度（参照源码 chat-backdrop 强度滑杆同形）

/// 背景强度节：连续滑杆（参照源码 CHAT_BACKDROP-
/// STRENGTH 原口径：0.1–1.0、步进 0.05、默认 0.55，
/// 两端「柔和／鲜明」标）——咱们的强度维度落在背
/// 景纹理层不透明度上（ChatBackgroundSurface 单源
/// 消费），拖动经 @AppStorage 即时作用于预览卡与
/// 聊天背景（与源码 preview-on-drag 同效）；无纹理
/// 在位时禁用（与源码 choice == none 禁用同口径）。
private struct AppearanceBackgroundStrengthSection: View {
    @AppStorage(AppearanceStorageKeys.chatBackgroundPattern)
    private var bgPatternRaw = "none"
    @AppStorage(AppearanceStorageKeys.chatBackground)
    private var chatBackgroundRaw = ChatBackgroundStyle.standard.rawValue
    @AppStorage(AppearanceStorageKeys.chatBackgroundStrength)
    private var strength = ChatBackgroundStrength.default

    private var hasPattern: Bool {
        if bgPatternRaw != "none" { return true }
        let style = ChatBackgroundStyle(rawValue: chatBackgroundRaw) ?? .standard
        return style.patternKind != nil
    }

    private var strengthBinding: Binding<Double> {
        Binding(
            get: { ChatBackgroundStrength.clamped(strength) },
            set: { strength = ChatBackgroundStrength.clamped($0) }
        )
    }

    var body: some View {
        Section {
            VStack(spacing: OneDayMetrics.spacingS) {
                Slider(
                    value: strengthBinding,
                    in: ChatBackgroundStrength.min...ChatBackgroundStrength.max,
                    step: ChatBackgroundStrength.step
                )
                .disabled(!hasPattern)
                HStack {
                    Text("柔和")
                    Spacer()
                    Text("鲜明")
                }
                .font(.caption)
                .foregroundStyle(Palette.inkSecondary)
            }
            .listRowInsets(EdgeInsets(
                top: OneDayMetrics.spacingSM, leading: OneDayMetrics.spacingM,
                bottom: OneDayMetrics.spacingSM, trailing: OneDayMetrics.spacingM
            ))
        } header: {
            SettingsSectionHeader("背景强度")
        }
        .listRowBackground(Palette.surface)
        .opacity(hasPattern ? 1 : 0.55)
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
