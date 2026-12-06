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
        case .system: return L10n.string("跟随系统")
        case .light: return L10n.string("浅色")
        case .dark: return L10n.string("深色")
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

/// 可调色目标（颜色页签双目标四组＋背景一组）：
/// 存储键、预设与默认色口径的单一出处，组视图与
/// 取色弹窗共用。2026-12-05 双目标口径：用户与
/// 助手的气泡色、字体色各自独立成键——aiTextColor
/// 为本轮新键，textColor 自此只管用户字体色
enum AppearanceColorKind: String, Identifiable {
    case aiBubble, userBubble, accent, textColor, aiTextColor, background
    var id: String { rawValue }

    var title: String {
        switch self {
        case .aiBubble: return L10n.string("助手气泡")
        case .userBubble: return L10n.string("用户气泡")
        case .accent: return L10n.string("强调色")
        case .textColor: return L10n.string("用户字体")
        case .aiTextColor: return L10n.string("助手字体")
        case .background: return L10n.string("背景颜色")
        }
    }

    var storageKey: String {
        switch self {
        case .aiBubble: return AppearanceStorageKeys.chatAIBubbleOverride
        case .userBubble: return AppearanceStorageKeys.chatUserBubbleOverride
        case .accent: return AppearanceStorageKeys.chatAccentOverride
        case .textColor: return AppearanceStorageKeys.chatTextColorOverride
        case .aiTextColor: return AppearanceStorageKeys.chatAITextColorOverride
        case .background: return AppearanceStorageKeys.chatBackgroundColorOverride
        }
    }

    func defaultHex(theme: ChatTheme, isDark: Bool) -> UInt32 {
        switch self {
        case .aiBubble: return isDark ? theme.aiCardDark : theme.aiCardLight
        case .userBubble: return isDark ? theme.bubbleDark : theme.bubbleLight
        case .accent: return isDark ? theme.accentDark : theme.accentLight
        case .textColor, .aiTextColor: return isDark ? 0xF2F2F7 : 0x141416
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
        .init(hex: 0xF4F6FA, name: L10n.string("蓝白灰")),
        .init(hex: 0xEDF4FF, name: L10n.string("晴空浅蓝")),
        .init(hex: 0xF5F2EB, name: L10n.string("暖米纸")),
        .init(hex: 0xEEF6F1, name: L10n.string("薄荷白")),
        .init(hex: 0xF3F0FA, name: L10n.string("云雾淡紫")),
    ]

    static let userBubble: [AppearanceSwatch] = [
        .init(hex: 0x0052D9, name: L10n.string("腾讯蓝")),
        .init(hex: 0x1677FF, name: L10n.string("明澈蓝")),
        .init(hex: 0x18181B, name: L10n.string("极简曜黑")),
        .init(hex: 0x07C160, name: L10n.string("微信绿")),
        .init(hex: 0xE8F1FF, name: L10n.string("浅蓝纸")),
    ]

    static let background: [AppearanceSwatch] = [
        .init(hex: 0xFFFFFF, name: L10n.string("纯净白")),
        .init(hex: 0xF5F7FA, name: L10n.string("腾讯浅灰")),
        .init(hex: 0xF0F5FC, name: L10n.string("静谧雾蓝")),
        .init(hex: 0xFAF8F4, name: L10n.string("暖纸米")),
        .init(hex: 0xF2F7F4, name: L10n.string("清风薄荷")),
    ]

    static let accent: [AppearanceSwatch] = [
        .init(hex: 0x0052D9, name: L10n.string("腾讯蓝")),
        .init(hex: 0x1677FF, name: L10n.string("明澈蓝")),
        .init(hex: 0x18181B, name: L10n.string("石墨")),
        .init(hex: 0x07C160, name: L10n.string("松绿")),
        .init(hex: 0xD97706, name: L10n.string("琥珀")),
        .init(hex: 0x9F4A65, name: L10n.string("玫瑰")),
    ]

    static let textColor: [AppearanceSwatch] = [
        .init(hex: 0x141416, name: L10n.string("深墨")),
        .init(hex: 0x2C3E50, name: L10n.string("墨蓝")),
        .init(hex: 0x3B2F2F, name: L10n.string("暖咖")),
        .init(hex: 0x1B4332, name: L10n.string("森墨")),
        .init(hex: 0x312E81, name: L10n.string("靛青")),
        .init(hex: 0x6B2148, name: L10n.string("梅红")),
    ]

    static func presets(for kind: AppearanceColorKind) -> [AppearanceSwatch] {
        switch kind {
        case .aiBubble: return aiBubble
        case .userBubble: return userBubble
        case .accent: return accent
        case .textColor, .aiTextColor: return textColor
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

/// 外观页（2026-12-05 第四轮：主题／颜色／预览照
/// 参照源码 appearance-settings-screen 的组织逐项
/// 对位——排版、分类、控件形态、交互；颜色签按
/// 先生双目标口径重构（用户／助手两侧的气泡色与
/// 字体色各自可设），内容只用咱们真实存在的行型
/// 与能力）：
/// - 预览卡＋分段页签居滚动流之首（随内容滚动、
///   不钉顶，第五轮）＋三页签（主题／颜色／背景）；
/// - 状态隔离：页面本体不持有任何外观存储键，改色只
///   触发对应组视图与预览卡各自重绘，不整页重建；
///   预览卡不挂 .id 强制拆建（旧 previewRenderKey
///   口径退役）——它自持全部外观键订阅并在 body 内
///   显式消费，值变即原地重绘。
/// 2026-12-06 结构重排（用户反馈「布局排版不合理」，
/// 照 iOS 显示与亮度／Telegram 外观／微信外观的
/// 大厂通行做法）：
/// - 撤「主题｜颜色｜背景」分段页签——页签把同一
///   页的设置藏进三个平行视图，用户找不到、预览
///   也只对应一部分；改单页滚动，预览卡置顶，
///   下面按「先全局、后聊天、再细节」排节；
/// - 节序：外观模式（含深色样式）→ 主题色 → 文字
///   大小 → 聊天气泡 → 聊天背景 → 背景纹理 → App
///   图标 → 恢复默认；
/// - 低频的助手气泡／字体颜色三组点阵收进二级页
///   「高级颜色」（Telegram「自定义」、iOS 二级页
///   同法），主页只留高频项，不再一卡九行。
struct AppearanceView: View {
    @State private var activeColorTarget: AppearanceColorTarget?

    var body: some View {
        // 预览进滚动流（2026-12-05 第五轮，照参照
        // appearance-settings-screen 的单滚动容器
        // 结构：预览卡＋分段与各段同属一个 List，
        // 上下滚动时预览跟着内容走、滚出画面，不
        // 再钉顶——旧「固定头＋独立 List」退役）
        List {
            Section {
                AppearancePreviewCard()
                    .listRowInsets(EdgeInsets(
                        top: 8, leading: 16, bottom: 8, trailing: 16
                    ))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            // 全局
            AppearanceModeSection()
            AppearanceThemePackSection()
            AppearanceTextSizeSection()

            // 聊天
            AppearanceMessageColorSection(variant: .basic) { target in
                activeColorTarget = target
            }
            AppearanceChatBackgroundSection { target in
                activeColorTarget = target
            }
            AppearancePatternSection()

            // 其他
            AppearanceAppIconRowSection()
            AppearanceResetSection()
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        // 滚动边缘柔化（参照 sheet 栈 scrollEdge-
        // Effects 的 soft 口径：顶随设置页既有先例、
        // 底补 soft——「呼吸」呈现层构成之一，机制
        // 对照见交卷）
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .background(Palette.settingsBG)
        .overlay {
            AppearanceThemeSweepOverlay()
        }
        .navigationTitle("外观")
        .navigationBarTitleDisplayMode(.inline)
        .blurScaleSheet(item: $activeColorTarget) { target in
            NativeColorPickerSheet(
                title: L10n.format("%@颜色", target.kind.title),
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
/// 消费，改色原地重绘）。内容口径（2026-12-05 第
/// 四轮，照参照源码 appearance-preview.tsx 逐项对
/// 位）：高 230、圆角 3xl（24）、描边、底面＝当前
/// 聊天背景（ChatBackgroundSurface 单源：背景色＋
/// 纹理＋强度）、内容底部对齐、内边距 16、行距 8；
/// 五件自上而下——例行行（repeat 图标 13pt＋弱色
/// 小字）→ 用户气泡（max 宽 80%、圆角 16、内边距
/// 12×8、body-sm）→ 思考行（brain 图标＋「思考了
/// 4 秒」落定静态形，不搬聊天页过程单元头）→ AI
/// 文本块（max 宽 85%、圆角 16、素面）→ 记忆行
/// （bookmark 图标＋「已保存 1 条记忆」）。例行与
/// 记忆是咱们系统里真实存在的事件类型（定时任务
/// 运行、保存记忆），样例文案用咱们口径。参照的
/// 行显隐由聊天显示偏好决定——咱们无此组偏好键
/// （参照聊天签已被先生排除），本卡五件常驻，此
/// 差异已记交卷。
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
    // 双目标新键与气泡填充样式、深色背景样式：同为
    // 订阅——三者都进 Palette 的呈现计算，改值须
    // 触发本卡重绘（刷新链一环，不在此重复算色）
    @AppStorage(AppearanceStorageKeys.chatAITextColorOverride)
    private var aiTextColorOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatBubbleFillStyle)
    private var bubbleFillStyleRaw = ChatBubbleFillStyle.solid.rawValue
    @AppStorage(AppearanceStorageKeys.chatDarkBackgroundStyle)
    private var darkBackgroundStyleRaw = ChatDarkBackgroundStyle.standard.rawValue
    // 消息颜色模式（第五轮新键）：同为订阅——用
    // 户泡填充按模式分流，改模式须触发本卡重绘
    @AppStorage(AppearanceStorageKeys.chatMessageColorMode)
    private var messageColorModeRaw = ""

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
        // 刷新链（2026-12-05 第三轮修复、第四轮保
        // 留）：颜色覆盖键与主题键必须在 body 内被
        // 真实读到，SwiftUI 才建依赖、改值才重绘本
        // 卡。范式同 ChatBackgroundSurface 的
        // `let _ =`；展示色仍走 Palette 静态单源，
        // 此处只建依赖、不重复算色。
        let _ = aiBubbleOverrideRaw
        let _ = userBubbleOverrideRaw
        let _ = bgColorOverrideRaw
        let _ = textColorOverrideRaw
        let _ = aiTextColorOverrideRaw
        let _ = bubbleFillStyleRaw
        let _ = darkBackgroundStyleRaw
        let _ = messageColorModeRaw
        let _ = accentOverrideRaw
        let _ = chatThemeID
        GeometryReader { geo in
            let contentWidth = geo.size.width - 32
            ZStack {
                ChatBackgroundSurface()
                VStack(alignment: .leading, spacing: 8) {
                    previewDetailRow(icon: "repeat", text: L10n.string("3 次例行任务运行"))
                    // 用户气泡（max 宽 80%、圆角 16、
                    // 内边距 12×8、body-sm）
                    HStack {
                        Spacer(minLength: 0)
                        Text(L10n.string("帮我看下明早去车站的高铁票"))
                            .font(.subheadline)
                            .foregroundStyle(Palette.userBubbleText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background {
                                RoundedRectangle(
                                    cornerRadius: 16, style: .continuous
                                )
                                .fill(Palette.userBubbleFill)
                            }
                            .frame(maxWidth: contentWidth * 0.8)
                            .accessibilityHidden(true)
                    }
                    previewDetailRow(icon: "brain", text: L10n.string("思考了 4 秒"))

                    // AI 文本块（max 宽 85%、圆角 16、
                    // 素面；字色走 Palette.aiBubbleText
                    // ——双目标后只吃助手字体键）
                    Text(L10n.string("订好了，9:05 发车，提前 40 分钟到站就行。"))
                        .font(.subheadline)
                        .foregroundStyle(Palette.aiBubbleText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background {
                            RoundedRectangle(
                                cornerRadius: 16, style: .continuous
                            )
                            .fill(Palette.bubbleFill)
                        }
                        .frame(maxWidth: contentWidth * 0.85, alignment: .leading)
                        .accessibilityHidden(true)
                    previewDetailRow(icon: "bookmark", text: L10n.string("已保存 1 条记忆"))
                }
                .padding(16)
                .frame(
                    maxWidth: .infinity, maxHeight: .infinity,
                    alignment: .bottomLeading
                )
            }
        }
        .frame(height: 200)
        .environment(\.colorScheme, previewScheme)
        .environment(
            \.dynamicTypeSize,
            textSizeTier.fixedDynamicTypeSize ?? systemTypeSize
        )
        .clipShape(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 0.75)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("外观预览")
    }

    /// 细节行（参照 DetailRow 原形态：13pt 图标＋
    /// body-xs 弱色小字，图标与文字间距 6）
    private func previewDetailRow(icon: String, text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(Palette.inkMuted)
            Text(text)
                .font(.caption)
                .foregroundStyle(Palette.inkSecondary)
        }
        .accessibilityHidden(true)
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

// MARK: - 外观模式（参照 SettingsPictureChoice 同形态）

/// 单选圆圈（参照 settings-picture-choice 原几何：
/// 22pt；选中＝强调色实心＋对勾，未选＝1.5pt 次级
/// 色空心环；强调色走咱们 Palette.primary，不搬
/// 参照色值）
private struct AppearanceRadioCircle: View {
    let selected: Bool

    var body: some View {
        ZStack {
            if selected {
                Circle().fill(Palette.primary)
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .black))
                    .foregroundStyle(.white)
            } else {
                Circle()
                    .strokeBorder(Palette.inkSecondary, lineWidth: 1.5)
            }
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}

/// 主题模式图（参照 ThemePicture／ThemeScene 的形：
/// 场景底＋底部三条横条——左 58%／右 44% 强条／左
/// 50%，条高 6、条距 5、左右内距 8、底距 12；系统
/// 档左浅右深各半）。只抄形不抄色：场景底与条色全
/// 走咱们 Palette 语义色，按各自 colorScheme 环境
/// 解析（浅景＝咱们浅档面，深景＝咱们深档面）
private struct AppearanceThemePicture: View {
    let mode: AppearanceMode

    var body: some View {
        switch mode {
        case .light:
            scene(dark: false)
        case .dark:
            scene(dark: true)
        case .system:
            ZStack {
                scene(dark: false)
                scene(dark: true)
                    .mask {
                        HStack(spacing: 0) {
                            Color.clear
                            Rectangle()
                        }
                    }
            }
        }
    }

    private func scene(dark: Bool) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                Palette.surface
                VStack(alignment: .leading, spacing: 5) {
                    bar(width: geo.size.width * 0.58, strong: false)
                    HStack {
                        Spacer(minLength: 0)
                        bar(width: geo.size.width * 0.44, strong: true)
                    }
                    bar(width: geo.size.width * 0.50, strong: false)
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
        }
        .environment(\.colorScheme, dark ? .dark : .light)
    }

    private func bar(width: CGFloat, strong: Bool) -> some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(strong ? Palette.inkSecondary.opacity(0.55) : Palette.hairline)
            .frame(width: width, height: 6)
    }
}

/// 模式节（2026-12-05 第四轮正形）：图片选择件三
/// 卡（浅色／深色／系统抽象条块图＋名称＋单选圈），
/// 几何照 settings-picture-choice 原值——横排
/// flex-1、卡距 12、行内距 16/上 16/下 12、图卡宽
/// 高比 1.3、圆角 14、描边、按下图卡缩 0.97（卡体
/// 按钮的按压样式作用于整列，差异仅在名与圈同缩
/// 3%，肉眼不可辨）；图卡本身无选中描边，选中只
/// 看单选圈。第三轮的分段 pill 退役。脚注照参照
/// 原文案「"系统"会跟随设备外观。」
private struct AppearanceModeSection: View {
    @AppStorage(AppearanceStorageKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue

    private var mode: AppearanceMode {
        AppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    private func shortLabel(_ item: AppearanceMode) -> String {
        switch item {
        case .light: return L10n.string("浅色")
        case .dark: return L10n.string("深色")
        case .system: return L10n.string("系统")
        }
    }

    var body: some View {
        Section {
            // 大厂口径（2026-12-06）：模式是两三个互斥枚举，
            // 用系统分段控件一眼选完——旧的三张示意图卡占掉
            // 半屏、每个卡内再套单选圈，自造控件且与系统设置
            // 页的交互预期不一致。
            Picker(L10n.string("外观模式"), selection: $appearanceModeRaw) {
                ForEach([AppearanceMode.light, .dark, .system]) { item in
                    Text(shortLabel(item)).tag(item.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .listRowInsets(EdgeInsets(
                top: 10, leading: 16, bottom: 10, trailing: 16
            ))
            // 深色样式是模式的从属项，同卡下一行（iOS 惯例）
            AppearanceDarkThemeStyleRow()
        } header: {
            SettingsSectionHeader(L10n.string("外观模式"))
        } footer: {
            Text("“系统”会跟随设备外观。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
        .onChange(of: appearanceModeRaw) { _, raw in
            AppearanceWindowStyle.apply(raw)
            Haptics.selection()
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
    @AppStorage(AppearanceStorageKeys.chatAITextColorOverride)
    private var aiTextColorOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatBackgroundPattern)
    private var bgPatternRaw = "none"
    @AppStorage(AppearanceStorageKeys.chatBackground)
    private var chatBackgroundRaw = ChatBackgroundStyle.standard.rawValue
    @AppStorage(AppearanceStorageKeys.chatMessageColorMode)
    private var messageColorModeRaw = ""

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
            || aiTextColorOverrideRaw >= 0
            || bgPatternRaw != "none"
            || messageColorModeRaw != ""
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
        .accessibilityLabel(item.displayName + (selected ? L10n.string("，已选") : ""))
    }

    private func resetAllCustomizations() {
        accentOverrideRaw = -1
        aiBubbleOverrideRaw = -1
        userBubbleOverrideRaw = -1
        bgColorOverrideRaw = -1
        textColorOverrideRaw = -1
        aiTextColorOverrideRaw = -1
        messageColorModeRaw = ""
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
            SettingsSectionHeader(L10n.string("主题色"))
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
private struct AppearanceDarkThemeStyleRow: View {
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
            Picker(selection: darkStyleBinding) {
                ForEach(ChatDarkBackgroundStyle.allCases, id: \.rawValue) { style in
                    Text(style.displayName).tag(style)
                }
            } label: {
                Text("深色背景")
                    .font(.body)
                    .foregroundStyle(Palette.ink)
            }
            .pickerStyle(.menu)
            .tint(Palette.inkSecondary)
            .frame(minHeight: OneDayMetrics.minTapTarget)
        }
    }
}

// MARK: - 文字大小（参照 TextSizeSection 同位）

/// 字号节：首行「文字大小」＋右侧百分比数字、下方
/// 步进滑杆（参照 TextSizeSection 的「label＋percent
/// ＋PauseSlider」构图逐项对位；滑杆每跨一档发
/// selection 震，同参照口径）。百分比＝当前档实际
/// 渲染字号相对标准档（.large＝100%）的比例，按
/// DynamicTypeSize 的 body 点数比折算（小 15pt＝
/// 88%、标准 17pt＝100%、大 19pt＝112%、特大
/// 21pt＝124%）；跟随系统档显示系统当前字号的同
/// 口径百分比。档位集与默认不动（默认之争未裁，
/// 不在本轮）。段不套独立卡、右侧不写档名字样
private struct AppearanceTextSizeSection: View {
    @Environment(\.dynamicTypeSize) private var systemTypeSize

    @AppStorage(AppearanceStorageKeys.chatTextSize)
    private var chatTextSizeRaw = ChatTextSizeTier.system.rawValue

    @State private var lastIndex = 0

    private var tier: ChatTextSizeTier {
        ChatTextSizeTier(rawValue: chatTextSizeRaw) ?? .system
    }

    private var percent: Int {
        Self.percent(for: tier.fixedDynamicTypeSize ?? systemTypeSize)
    }

    static func percent(for size: DynamicTypeSize) -> Int {
        switch size {
        case .xSmall: return 82
        case .small: return 88
        case .medium: return 94
        case .large: return 100
        case .xLarge: return 112
        case .xxLarge: return 124
        case .xxxLarge: return 135
        case .accessibility1: return 165
        case .accessibility2: return 194
        case .accessibility3: return 235
        case .accessibility4: return 276
        case .accessibility5: return 312
        @unknown default: return 100
        }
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
            // iOS「显示与亮度 › 文字大小」同形：两端小 A／
            // 大 A 夹滑杆，当前百分比放节头右侧
            Slider(
                value: indexBinding,
                in: 0...Double(ChatTextSizeTier.allCases.count - 1),
                step: 1
            ) {
                Text("文字大小")
            } minimumValueLabel: {
                Text(verbatim: "A")
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
            } maximumValueLabel: {
                Text(verbatim: "A")
                    .font(.title3)
                    .foregroundStyle(Palette.inkSecondary)
            }
            .accessibilityLabel("文字大小")
            .accessibilityValue("\(tier.displayName)，\(percent)%")
            .listRowInsets(EdgeInsets(
                top: OneDayMetrics.spacingSM, leading: OneDayMetrics.spacingM,
                bottom: OneDayMetrics.spacingSM, trailing: OneDayMetrics.spacingM
            ))
        } header: {
            HStack {
                SettingsSectionHeader(L10n.string("文字大小"))
                Spacer()
                Text("\(percent)%")
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .monospacedDigit()
            }
        } footer: {
            Text("只影响聊天消息，不改系统字号。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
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
/// SettingsRow 口径；触感与呈页同在 Button action（急修口径）
private struct AppearanceAppIconRowSection: View {
    @State private var currentIconName: String? = UIApplication.shared.alternateIconName
    @State private var showPicker = false

    var body: some View {
        Section {
            Button {
                Haptics.impact(.soft)
                showPicker = true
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
                    DisclosureChevron(font: .footnote.weight(.semibold))
                }
                .frame(minHeight: OneDayMetrics.minTapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.settingsRow)
            .navigationDestination(isPresented: $showPicker) {
                AppIconPickerView()
            }
            .onAppear {
                // 进页回读系统真值（与 OpenBot 行的
                // loadAppIcon 同口径，不自存第二份状态）
                currentIconName = UIApplication.shared.alternateIconName
            }
        } header: {
            SettingsSectionHeader(L10n.string("其他"))
        }
        .listRowBackground(Palette.surface)
    }
}


// MARK: - 色点组件（颜色页签各段共用）

/// 预设色点（参照色点行原几何：32pt 圆点、选中对
/// 勾 14pt bold 用底色可读墨、未选按下 opacity
/// 0.6；不设选中描边环——浅色点仅留 1pt 发丝描边
/// 兜可见性，与参照背景段点阵的带描边口径同）
private struct AppearanceColorDot: View {
    let hex: UInt32
    let label: String
    let selected: Bool
    /// 对勾字号（消息颜色卡内点阵照参照原值 18；
    /// 其余消费点保持旧默认 14）
    var checkPointSize: CGFloat = 14
    /// 发丝描边（参照消息点阵无边、背景段点阵带
    /// 边；浅色点靠它兜可见性，旧消费点默认带）
    var showsRing: Bool = true
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            Circle()
                .fill(AppearanceHex.color(hex))
                .frame(width: 32, height: 32)
                .overlay {
                    if showsRing {
                        Circle().strokeBorder(Palette.hairline, lineWidth: 1)
                    }
                }
                .overlay {
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: checkPointSize, weight: .bold))
                            .foregroundStyle(AppearanceHex.color(
                                Palette.wcagContrastInkHex(forBackgroundHex: hex)
                            ))
                    }
                }
        }
        .buttonStyle(AppearanceSwatchPressStyle(dimsWhenPressed: !selected))
        .accessibilityLabel(label + (selected ? L10n.string("，已选") : ""))
    }
}

/// 「自动」色点（字体颜色组首位）：左墨右面双拼圆
/// （咱们语义色），选中态以强调色对勾标示；语义＝
/// 未设字体键、由 Palette 按气泡底色自动适配可读
/// 色（readableOn 同口径）
private struct AppearanceAutoDot: View {
    let label: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            ZStack {
                HStack(spacing: 0) {
                    Rectangle().fill(Palette.ink)
                    Rectangle().fill(Palette.surface)
                }
                .clipShape(Circle())
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Palette.primary)
                }
            }
            .frame(width: 32, height: 32)
            .overlay {
                Circle().strokeBorder(Palette.hairline, lineWidth: 1)
            }
        }
        .buttonStyle(AppearanceSwatchPressStyle(dimsWhenPressed: !selected))
        .accessibilityLabel(label + (selected ? L10n.string("，已选") : ""))
    }
}

/// 取色行（参照 MessageColorPicker 的行形态＋咱们
/// 既有彩虹环入口的合形：「颜色」标签＋右端彩虹
/// 环（环心＝当前色），点开原生取色 sheet；写入键
/// 由调用方经 onCustomColor 上抛页面统一处理）
private struct AppearanceColorPickerRow: View {
    let targetTitle: String
    let currentHex: UInt32
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack {
                Text("颜色")
                    .font(.body)
                    .foregroundStyle(Palette.ink)
                Spacer()
                ZStack {
                    Circle()
                        .fill(AngularGradient(
                            colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .red],
                            center: .center
                        ))
                        .frame(width: 32, height: 32)
                    Circle()
                        .fill(AppearanceHex.color(currentHex))
                        .frame(width: 22, height: 22)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(AppearanceSwatchPressStyle(dimsWhenPressed: true))
        .accessibilityLabel("\(targetTitle)，自定义颜色")
    }
}

// MARK: - 消息颜色（参照 MessageColorSection 单卡形态）

/// 消息颜色预设点阵（2026-12-05 第五轮，先生亲
/// 令照参照预设表原值落码：packages/brand 的
/// CHAT_COLOR_PRESETS——值、个数（11）、顺序逐
/// 一对应；默认自定义色＝其中 blue #4699FE，与
/// 参照 model/message-color.ts 的 DEFAULT_
/// CUSTOM_MESSAGE_COLOR 同值同口径）
private enum MessageColorPresetCatalog {
    static let defaultCustomHex: UInt32 = 0x4699FE

    static let presets: [(id: String, name: String, hex: UInt32)] = [
        ("red", L10n.string("红"), 0xF75D59),
        ("orange", L10n.string("橙"), 0xEB7007),
        ("yellow", L10n.string("黄"), 0xE5A50A),
        ("green", L10n.string("绿"), 0x07B655),
        ("cyan", L10n.string("青"), 0x0EAFA2),
        ("sky", L10n.string("天蓝"), 0x06A8D3),
        ("blue", L10n.string("蓝"), 0x4699FE),
        ("indigo", L10n.string("靛蓝"), 0x8688FF),
        ("violet", L10n.string("紫"), 0xB474F4),
        ("magenta", L10n.string("品红"), 0xDC63C6),
        ("pink", L10n.string("粉"), 0xF05B93),
    ]
}

/// 消息颜色瓷砖图（参照 settings-pictures 的
/// MessageColorPicture 逐项对位：右上主条——顶
/// 22%、右 10pt、宽 56%、高 18、圆角 9（右下
/// 3）；左下副条——底 34%、左 10pt、宽 52%、
/// 高 16、圆角 9（左下 3）、发丝面；左下小
/// 方——底 14%、左 10pt、边 14、圆角 5、次级
/// 墨 55%）。主条填充按档：无颜色＝次级墨 55%
/// 素面；助手颜色＝当前主题气泡色；自定义颜色
/// ＝当前自定义色（跟随选中预设／取色实时变，
/// 参照同行为）。参照 agent 档的黄→蓝→绿轮播
/// 演示是多助手场景，咱们单主题取主题气泡色定
/// 版，差异记交卷。场景底走咱们 Palette.surface
/// （与主题模式图卡同面）
private struct AppearanceMessageColorPicture: View {
    let mode: MessageColorMode
    let agentHex: UInt32
    let customHex: UInt32

    private var mainFill: Color {
        switch mode {
        case .none: return Palette.inkSecondary.opacity(0.55)
        case .agent: return AppearanceHex.color(agentHex)
        case .custom: return AppearanceHex.color(customHex)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            ZStack(alignment: .topLeading) {
                Palette.surface
                UnevenRoundedRectangle(
                    topLeadingRadius: 9, bottomLeadingRadius: 9,
                    bottomTrailingRadius: 3, topTrailingRadius: 9,
                    style: .continuous
                )
                .fill(mainFill)
                .frame(width: w * 0.56, height: 18)
                .offset(x: w - 10 - w * 0.56, y: h * 0.22)
                UnevenRoundedRectangle(
                    topLeadingRadius: 9, bottomLeadingRadius: 3,
                    bottomTrailingRadius: 9, topTrailingRadius: 9,
                    style: .continuous
                )
                .fill(Palette.hairline)
                .frame(width: w * 0.52, height: 16)
                .offset(x: 10, y: h * 0.66 - 16)
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Palette.inkSecondary.opacity(0.55))
                    .frame(width: 14, height: 14)
                    .offset(x: 10, y: h * 0.86 - 14)
            }
        }
        .accessibilityHidden(true)
    }
}

/// 颜色页签消息颜色段（2026-12-05 第五轮，照参
/// 照 appearance-settings-screen 的 Message-
/// ColorSection 单卡形态整段重做——v4 的「用户
/// 颜色／助手颜色」双大块平铺整段撤除）：整段
/// 收进一张分组卡，卡内自上而下＝
/// 1. 三档瓷砖行（无颜色／助手颜色／自定义颜
///    色：瓷砖＋标签＋22pt 单选圈，几何同主题
///    模式图卡行）；
/// 2. 自定义档才出的预设点阵（参照预设表 11
///    色原值，32pt、距 12、对勾 18、无描边）；
/// 3. 自定义档才出的「颜色」取色行；
/// 4. 非无颜色档才出的气泡样式行（纯色／淡色，
///    参照显隐条件 mode != none 原口径）；
/// 5. 咱们多出的三组（先生口径「咱们就是多了
///    一个字体颜色而已」＋04:13 双目标令）：助
///    手气泡、用户字体、助手字体——每组同形态
///    ＝小字组名＋点阵（字体组首位「自动」点）
///    ＋「颜色」取色行，全部收进同一张卡的行
///    列，不再平铺大块。
/// 段脚注用参照 messageColorFooter 官方中文原
/// 文。存储：模式＝新键 chatMessageColorMode
/// （未设按覆盖在否派生，存量零变化）；自定义
/// 色沿用 chatUserBubbleOverride；助手气泡＝
/// chatAIBubbleOverride、用户字体＝chatText-
/// ColorOverride、助手字体＝chatAITextColor-
/// Override，键名与语义一律沿 v4 不动。字体色
/// 「自动」＝未设键、Palette 按气泡底色适配可
/// 读色（readableOn 同口径）
private struct AppearanceMessageColorSection: View {
    /// 2026-12-06 拆两档：basic＝主页（模式瓷砖＋
    /// 自定义色＋气泡样式＋「高级颜色」入口）；
    /// advanced＝二级页（助手气泡／用户字体／助手
    /// 字体三组点阵），同一份状态与写键逻辑
    enum Variant { case basic, advanced }

    @Environment(\.colorScheme) private var systemScheme

    @AppStorage(AppearanceStorageKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue
    @AppStorage(AppearanceStorageKeys.chatTheme)
    private var chatThemeID = ChatThemes.defaultID
    @AppStorage(AppearanceStorageKeys.chatMessageColorMode)
    private var messageColorModeRaw = ""
    @AppStorage(AppearanceStorageKeys.chatUserBubbleOverride)
    private var userBubbleOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatAIBubbleOverride)
    private var aiBubbleOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatTextColorOverride)
    private var textColorOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatAITextColorOverride)
    private var aiTextColorOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatBubbleFillStyle)
    private var bubbleFillStyleRaw = ChatBubbleFillStyle.solid.rawValue

    private let variant: Variant
    private let onCustomColor: (AppearanceColorTarget) -> Void

    init(
        variant: Variant,
        onCustomColor: @escaping (AppearanceColorTarget) -> Void
    ) {
        self.variant = variant
        self.onCustomColor = onCustomColor
    }

    private var isDark: Bool {
        switch AppearanceMode(rawValue: appearanceModeRaw) ?? .system {
        case .light: return false
        case .dark: return true
        case .system: return systemScheme == .dark
        }
    }

    private var advancedOverrideCount: Int {
        [aiBubbleOverrideRaw, textColorOverrideRaw, aiTextColorOverrideRaw]
            .filter { $0 >= 0 }.count
    }

    private var theme: ChatTheme {
        ChatThemes.theme(forID: chatThemeID)
    }

    /// 当前模式：已设键读键，未设按用户气泡覆
    /// 盖在否派生（与 AppearancePreferences 的
    /// messageColorMode 同口径，呈现单源在彼）
    private var mode: MessageColorMode {
        if let stored = MessageColorMode(rawValue: messageColorModeRaw) {
            return stored
        }
        return userBubbleOverrideRaw >= 0 ? .custom : .agent
    }

    /// 当前自定义色：覆盖在位取覆盖，否则参照
    /// 默认自定义色（预设表 blue）
    private var customHex: UInt32 {
        AppearanceHex.valid(userBubbleOverrideRaw)
            ?? MessageColorPresetCatalog.defaultCustomHex
    }

    private func overrideRaw(for kind: AppearanceColorKind) -> Int {
        switch kind {
        case .userBubble: return userBubbleOverrideRaw
        case .aiBubble: return aiBubbleOverrideRaw
        case .textColor: return textColorOverrideRaw
        case .aiTextColor: return aiTextColorOverrideRaw
        case .accent, .background: return -1
        }
    }

    private func setOverride(_ kind: AppearanceColorKind, _ value: Int) {
        switch kind {
        case .userBubble: userBubbleOverrideRaw = value
        case .aiBubble: aiBubbleOverrideRaw = value
        case .textColor: textColorOverrideRaw = value
        case .aiTextColor: aiTextColorOverrideRaw = value
        case .accent, .background: break
        }
    }

    private func effectiveHex(_ kind: AppearanceColorKind) -> UInt32 {
        AppearanceHex.valid(overrideRaw(for: kind))
            ?? kind.defaultHex(theme: theme, isDark: isDark)
    }

    /// 某键当前值是取色器自选色（不在预设内）时，
    /// 点阵里补一颗已选点（组点阵沿 v4 口径）
    private func customPickerHex(for kind: AppearanceColorKind) -> UInt32? {
        guard let current = AppearanceHex.valid(overrideRaw(for: kind)) else {
            return nil
        }
        let presets = AppearanceSwatchCatalog.presets(for: kind)
        return presets.contains(where: { $0.hex == current }) ? nil : current
    }

    /// 气泡样式绑定：真变才发 selection 震（参照
    /// 源码 style 行 onChange 的判变口径）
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

    var body: some View {
        switch variant {
        case .basic: basicBody
        case .advanced: advancedBody
        }
    }

    @ViewBuilder
    private var basicBody: some View {
        Section {
            tilesRow
            if mode == .custom {
                presetGridRow
                pickerRow(kind: .userBubble)
            }
            if mode != .none {
                bubbleStyleRow
            }
            advancedEntryRow
        } header: {
            SettingsSectionHeader(L10n.string("消息颜色"))
        } footer: {
            Text("选择助手颜色时，你的消息使用该助手的颜色；选择自定义颜色时，所有对话都用你选的颜色。文字颜色会自动调整，保持清晰可读。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
    }

    @ViewBuilder
    private var advancedBody: some View {
        Section {
            groupGridRow(label: nil, kind: .aiBubble, leadIsAuto: false)
            pickerRow(kind: .aiBubble)
        } header: {
            SettingsSectionHeader(L10n.string("助手气泡颜色"))
        }
        .listRowBackground(Palette.surface)
        Section {
            groupGridRow(label: nil, kind: .textColor, leadIsAuto: true)
            pickerRow(kind: .textColor)
        } header: {
            SettingsSectionHeader(L10n.string("我的文字颜色"))
        }
        .listRowBackground(Palette.surface)
        Section {
            groupGridRow(label: nil, kind: .aiTextColor, leadIsAuto: true)
            pickerRow(kind: .aiTextColor)
        } header: {
            SettingsSectionHeader(L10n.string("助手文字颜色"))
        } footer: {
            Text("「自动」会按气泡底色选出清晰可读的文字颜色。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
    }

    /// 「高级颜色」入口行：右侧显示已自定义的项数
    private var advancedEntryRow: some View {
        NavigationLink {
            AppearanceAdvancedColorsView()
        } label: {
            HStack {
                Text("高级颜色")
                    .font(.body)
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text(advancedOverrideCount > 0
                     ? L10n.format("已自定义 %d 项", advancedOverrideCount)
                     : L10n.string("默认"))
                    .font(.body)
                    .foregroundStyle(Palette.inkSecondary)
            }
            .frame(minHeight: OneDayMetrics.minTapTarget)
        }
    }

    // MARK: 瓷砖行

    private var tilesRow: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(MessageColorMode.allCases) { item in
                modeTile(item)
            }
        }
        .listRowInsets(EdgeInsets(
            top: 16, leading: 16, bottom: 12, trailing: 16
        ))
    }

    private func modeTile(_ item: MessageColorMode) -> some View {
        let selected = mode == item
        return Button {
            Haptics.selection()
            if !selected { messageColorModeRaw = item.rawValue }
        } label: {
            VStack(spacing: 8) {
                AppearanceMessageColorPicture(
                    mode: item,
                    agentHex: isDark ? theme.bubbleDark : theme.bubbleLight,
                    customHex: customHex
                )
                .aspectRatio(1.3, contentMode: .fit)
                .clipShape(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: 1)
                }
                Text(item.displayName)
                    .font(.subheadline)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                AppearanceRadioCircle(selected: selected)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(AppearanceCardPressStyle())
        .accessibilityLabel(item.displayName + (selected ? L10n.string("，已选") : ""))
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    // MARK: 预设点阵与取色行

    /// 预设点阵（参照原值：flex-wrap、距 12、行
    /// 内距 16/12；点 32pt、对勾 18、无描边）
    private var presetGridRow: some View {
        AppearanceFlowLayout(spacing: 12) {
            ForEach(MessageColorPresetCatalog.presets, id: \.id) { preset in
                AppearanceColorDot(
                    hex: preset.hex,
                    label: L10n.format("自定义颜色 %@", preset.name),
                    selected: customHex == preset.hex,
                    checkPointSize: 18, showsRing: false
                ) {
                    userBubbleOverrideRaw = Int(preset.hex)
                }
            }
        }
        .listRowInsets(EdgeInsets(
            top: 12, leading: 16, bottom: 12, trailing: 16
        ))
    }

    /// 「颜色」取色行：用户气泡行只在自定义档出
    /// （当前值＝customHex）；其余组行当前值＝各
    /// 自有效色。点开取色 sheet 由页面统一处理
    /// （写穿 kind 的存储键，订阅自动同步）
    private func pickerRow(kind: AppearanceColorKind) -> some View {
        let hex = kind == .userBubble ? customHex : effectiveHex(kind)
        return AppearanceColorPickerRow(
            targetTitle: kind.title,
            currentHex: hex
        ) {
            onCustomColor(AppearanceColorTarget(
                kind: kind, initialHex: hex
            ))
        }
    }

    // MARK: 气泡样式行

    private var bubbleStyleRow: some View {
        HStack {
            Text("气泡样式")
                .font(.body)
                .foregroundStyle(Palette.ink)
            Spacer()
            Picker(L10n.string("气泡样式"), selection: bubbleFillStyleBinding) {
                ForEach(ChatBubbleFillStyle.allCases, id: \.rawValue) { style in
                    Text(style.displayName).tag(style)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
        }
    }

    // MARK: 组点阵（助手气泡／字体颜色×2）

    /// 组点阵行：小字组名＋点阵（首位「默认」点
    /// 或字体组「自动」点＋咱们现行预设目录＋自
    /// 选色补点），形态与预设点阵行同（32pt、距
    /// 12、对勾 18、无描边）
    private func groupGridRow(
        label: String?, kind: AppearanceColorKind, leadIsAuto: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let label {
                Text(label)
                    .font(.caption)
                    .foregroundStyle(Palette.inkSecondary)
            }
            AppearanceFlowLayout(spacing: 12) {
                if leadIsAuto {
                    AppearanceAutoDot(
                        label: L10n.format("%@ 自动", kind.title),
                        selected: overrideRaw(for: kind) < 0
                    ) {
                        setOverride(kind, -1)
                    }
                } else {
                    AppearanceColorDot(
                        hex: kind.defaultHex(theme: theme, isDark: isDark),
                        label: L10n.format("%@ 默认", kind.title),
                        selected: overrideRaw(for: kind) < 0,
                        checkPointSize: 18, showsRing: false
                    ) {
                        setOverride(kind, -1)
                    }
                }
                ForEach(AppearanceSwatchCatalog.presets(for: kind)) { swatch in
                    AppearanceColorDot(
                        hex: swatch.hex,
                        label: "\(kind.title) \(swatch.name)",
                        selected: AppearanceHex.valid(overrideRaw(for: kind)) == swatch.hex,
                        checkPointSize: 18, showsRing: false
                    ) {
                        setOverride(kind, Int(swatch.hex))
                    }
                }
                if let customHex = customPickerHex(for: kind) {
                    AppearanceColorDot(
                        hex: customHex,
                        label: L10n.format("%@ 自定义", kind.title),
                        selected: true,
                        checkPointSize: 18, showsRing: false
                    ) {}
                }
            }
        }
        .listRowInsets(EdgeInsets(
            top: 12, leading: 16, bottom: 12, trailing: 16
        ))
    }
}

// MARK: - 聊天背景（颜色页签内，参照 ChatBackgroundSection 同位）

/// 聊天背景段（2026-12-05 第四轮：自背景页签搬入
/// 颜色页签，照参照 ChatBackgroundSection 的构成
/// ——点阵＋取色行＋段脚注）：浅色点阵（32pt、距
/// 12、带描边，首位「默认」点）＋「颜色」取色行。
/// 色值用咱们现行背景预设目录，不搬参照 pastel；
/// 写入键沿用 chatBackgroundColorOverride。背景页
/// 签自此只留纹理（图案）与强度
private struct AppearanceChatBackgroundSection: View {
    @Environment(\.colorScheme) private var systemScheme

    @AppStorage(AppearanceStorageKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue
    @AppStorage(AppearanceStorageKeys.chatTheme)
    private var chatThemeID = ChatThemes.defaultID
    @AppStorage(AppearanceStorageKeys.chatBackgroundColorOverride)
    private var bgColorOverrideRaw = -1

    private let onCustomColor: (AppearanceColorTarget) -> Void

    init(onCustomColor: @escaping (AppearanceColorTarget) -> Void) {
        self.onCustomColor = onCustomColor
    }

    private var isDark: Bool {
        switch AppearanceMode(rawValue: appearanceModeRaw) ?? .system {
        case .light: return false
        case .dark: return true
        case .system: return systemScheme == .dark
        }
    }

    private var defaultHex: UInt32 {
        let theme = ChatThemes.theme(forID: chatThemeID)
        return isDark ? theme.backgroundDark : theme.backgroundLight
    }

    private var effectiveHex: UInt32 {
        AppearanceHex.valid(bgColorOverrideRaw) ?? defaultHex
    }

    private var customPickerHex: UInt32? {
        guard let current = AppearanceHex.valid(bgColorOverrideRaw) else {
            return nil
        }
        let presets = AppearanceSwatchCatalog.presets(for: .background)
        return presets.contains(where: { $0.hex == current }) ? nil : current
    }

    var body: some View {
        Section {
            AppearanceFlowLayout(spacing: 12) {
                AppearanceColorDot(
                    hex: defaultHex,
                    label: L10n.string("背景颜色 默认"),
                    selected: bgColorOverrideRaw < 0
                ) {
                    bgColorOverrideRaw = -1
                }
                ForEach(AppearanceSwatchCatalog.presets(for: .background)) { swatch in
                    AppearanceColorDot(
                        hex: swatch.hex,
                        label: L10n.format("背景颜色 %@", swatch.name),
                        selected: AppearanceHex.valid(bgColorOverrideRaw) == swatch.hex
                    ) {
                        bgColorOverrideRaw = Int(swatch.hex)
                    }
                }
                if let customPickerHex {
                    AppearanceColorDot(
                        hex: customPickerHex,
                        label: L10n.string("背景颜色 自定义"),
                        selected: true
                    ) {}
                }
            }
            .listRowInsets(EdgeInsets(
                top: 12, leading: 16, bottom: 12, trailing: 16
            ))
            AppearanceColorPickerRow(
                targetTitle: L10n.string("背景颜色"),
                currentHex: effectiveHex
            ) {
                onCustomColor(AppearanceColorTarget(
                    kind: .background, initialHex: effectiveHex
                ))
            }
        } header: {
            SettingsSectionHeader(L10n.string("聊天背景"))
        } footer: {
            Text("每个主题保留各自的颜色。让文字难以阅读的颜色会变深或变浅。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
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
private struct AppearanceBackgroundStrengthRow: View {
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
        if hasPattern {
            VStack(alignment: .leading, spacing: OneDayMetrics.spacingS) {
                Text("纹理强度")
                    .font(.body)
                    .foregroundStyle(Palette.ink)
                Slider(
                    value: strengthBinding,
                    in: ChatBackgroundStrength.min...ChatBackgroundStrength.max,
                    step: ChatBackgroundStrength.step
                ) {
                    Text("纹理强度")
                } minimumValueLabel: {
                    Text("柔和")
                } maximumValueLabel: {
                    Text("鲜明")
                }
                .font(.caption)
                .foregroundStyle(Palette.inkSecondary)
            }
            .listRowInsets(EdgeInsets(
                top: OneDayMetrics.spacingSM, leading: OneDayMetrics.spacingM,
                bottom: OneDayMetrics.spacingSM, trailing: OneDayMetrics.spacingM
            ))
        }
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
            case .none: return L10n.string("纯净无纹")
            case .dots: return L10n.string("细点阵")
            case .grid: return L10n.string("轻网格")
            case .diagonal: return L10n.string("柔斜纹")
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
            // 强度并入纹理节（2026-12-06）：强度只对
            // 纹理生效，无纹理时整行不出，不留禁用灰行
            AppearanceBackgroundStrengthRow()
        } header: {
            SettingsSectionHeader(L10n.string("背景纹理"))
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
        .accessibilityLabel(option.title + (selected ? L10n.string("，已选") : ""))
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
    @AppStorage(AppearanceStorageKeys.chatAITextColorOverride)
    private var aiTextColorOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatBackgroundPattern)
    private var bgPatternRaw = "none"
    @AppStorage(AppearanceStorageKeys.chatBackground)
    private var chatBackgroundRaw = ChatBackgroundStyle.standard.rawValue
    @AppStorage(AppearanceStorageKeys.chatMessageColorMode)
    private var messageColorModeRaw = ""

    private var hasAnyCustomOverride: Bool {
        accentOverrideRaw >= 0
            || aiBubbleOverrideRaw >= 0
            || userBubbleOverrideRaw >= 0
            || bgColorOverrideRaw >= 0
            || textColorOverrideRaw >= 0
            || aiTextColorOverrideRaw >= 0
            || bgPatternRaw != "none"
            || messageColorModeRaw != ""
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
                    aiTextColorOverrideRaw = -1
                    messageColorModeRaw = ""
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

// MARK: - 高级颜色（二级页）

/// 高级颜色页（2026-12-06）：低频的助手气泡／我的
/// 文字／助手文字三组色，从外观主页下沉至此。顶
/// 部同样挂预览卡，改色即见效果
private struct AppearanceAdvancedColorsView: View {
    @State private var activeColorTarget: AppearanceColorTarget?

    var body: some View {
        List {
            Section {
                AppearancePreviewCard()
                    .listRowInsets(EdgeInsets(
                        top: 8, leading: 16, bottom: 8, trailing: 16
                    ))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            AppearanceMessageColorSection(variant: .advanced) { target in
                activeColorTarget = target
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .navigationTitle("高级颜色")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $activeColorTarget) { target in
            NativeColorPickerSheet(
                title: L10n.format("%@颜色", target.kind.title),
                initialHex: target.initialHex,
                onPick: { hex in
                    UserDefaults.standard.set(
                        Int(hex), forKey: target.kind.storageKey
                    )
                }
            )
            .ignoresSafeArea()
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
