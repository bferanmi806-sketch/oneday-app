import SwiftUI
import OneDayCore

/// 3 款天体动态头像（太阳 · 月亮 · 星星）：
/// - 白天模式（浅色外观）：完全透明底 + 暖阳金黄动态矢量图形（无黑底、无深色圆壳，清爽通透）；
/// - 夜间模式（深色外观）：同一套 3 款天体形状自动切为深空夜光态（静夜星海球壳 + 柔光天体）；
/// - 完整支持 6 种任务状态动效（idle / connecting / working / creating / waiting / milestone）与 Reduce Motion。
enum PresenceOrbPalette: String, CaseIterable, Sendable, Hashable {
    /// 昼夜自动（默认）：浅色模式显示太阳、深色模式自动切换月亮
    case auto
    /// 太阳（曜阳）：8 道圆润日芒公转 + 日核暖光呼吸
    case sun
    /// 月亮（静月）：弯月潮汐微摇 + 双伴星交替闪烁
    case moon
    /// 星星（启明）：四角星芒呼吸/自转 + 对角辅星脉冲
    case star

    static func resolve(presetID: String?) -> PresenceOrbPalette {
        switch presetID {
        case nil, "yiriban", "yiriban-auto":
            return .auto
        case "yiriban-sun":
            return .sun
        case "yiriban-moon", "yiriban-sleep", "yiriban-work":
            return .moon
        case "yiriban-star", "yiriban-focus", "yiriban-travel":
            return .star
        default:
            return .auto
        }
    }

    var title: String {
        switch self {
        case .auto: return "昼夜自动"
        case .sun: return "太阳"
        case .moon: return "月亮"
        case .star: return "星星"
        }
    }

    var motionCaption: String {
        switch self {
        case .auto: return "浅色太阳 · 深色月亮"
        case .sun: return "日芒公转 · 浅深适配"
        case .moon: return "潮汐微摇 · 浅深适配"
        case .star: return "星芒呼吸 · 浅深适配"
        }
    }

    /// 夜间模式深空星海球壳渐变（仅在深色模式下呈现）
    var nightBackgroundGradient: [Color] {
        switch self {
        case .auto, .moon:
            return [
                Color(red: 0.031, green: 0.149, blue: 0.424),
                Color(red: 0.016, green: 0.098, blue: 0.298),
                Color(red: 0.008, green: 0.055, blue: 0.180),
            ]
        case .sun:
            return [
                Color(red: 0.067, green: 0.255, blue: 0.620),
                Color(red: 0.024, green: 0.145, blue: 0.420),
                Color(red: 0.012, green: 0.082, blue: 0.235),
            ]
        case .star:
            return [
                Color(red: 0.024, green: 0.180, blue: 0.529),
                Color(red: 0.016, green: 0.114, blue: 0.353),
                Color(red: 0.010, green: 0.067, blue: 0.216),
            ]
        }
    }

    /// 环境光晕基色（白天暖金、夜间深蓝光晕由视图按 colorScheme 分流）
    var primaryGlow: Color {
        switch self {
        case .auto, .sun: return Color(red: 1.000, green: 0.722, blue: 0.000) // #FFB800 暖阳金
        case .moon: return Color(red: 0.961, green: 0.686, blue: 0.098) // #F5AF19 暖月金
        case .star: return Color(red: 1.000, green: 0.757, blue: 0.145) // #FFC125 星芒金
        }
    }

    var nightGlow: Color {
        switch self {
        case .auto, .moon: return Color(red: 0.149, green: 0.435, blue: 0.910)
        case .sun: return Color(red: 0.000, green: 0.322, blue: 0.851) // #0052D9 腾讯蓝
        case .star: return Color(red: 0.094, green: 0.451, blue: 0.961)
        }
    }

    var rimHighlight: Color {
        switch self {
        case .auto, .moon: return Color(red: 0.725, green: 0.859, blue: 1.000)
        case .sun: return Color(red: 1.000, green: 0.847, blue: 0.380)
        case .star: return Color(red: 0.690, green: 0.863, blue: 1.000)
        }
    }
}

/// 大厂级昼夜自适应天体动态头像组件（太阳 · 月亮 · 星星）：
/// - 白天模式（`colorScheme == .light`）：背景完全透明，3 款天体均以明亮暖金黄动态图形呈现；
/// - 夜间模式（`colorScheme == .dark`）：自动切换为深空夜光球壳 + 夜光天体，形状与动效完全一致。
struct DynamicPresenceOrbView: View {
    let diameter: CGFloat
    var motion: BotAvatarMotionState = .idle
    var palette: PresenceOrbPalette = .auto

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(AppearanceStorageKeys.chatTheme)
    private var chatThemeID = ChatThemes.defaultID
    @AppStorage(AppearanceStorageKeys.chatAccentOverride)
    private var accentOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue

    @State private var breathePhase = false
    @State private var orbitPhase = false
    @State private var twinklePhase = false
    @State private var ripplePhase = false

    private var chatTheme: ChatTheme {
        ChatThemes.theme(forID: chatThemeID)
    }

    /// 用户选了浅色或深色时立刻按选择走，不等窗口 trait 追上。
    private var isNight: Bool {
        switch AppearanceMode(rawValue: appearanceModeRaw) ?? .system {
        case .dark: return true
        case .light: return false
        case .system: return colorScheme == .dark
        }
    }

    /// 昼夜自动模式下：浅色呈现太阳，深色自动切换为月亮。
    private var effectivePalette: PresenceOrbPalette {
        if palette == .auto {
            return isNight ? .moon : .sun
        }
        return palette
    }

    private func tone(day: Bool, white: Double) -> Color {
        let hex: UInt32
        if accentOverrideRaw >= 0, accentOverrideRaw <= 0xFFFFFF {
            hex = UInt32(accentOverrideRaw)
        } else {
            hex = day ? chatTheme.accentLight : chatTheme.accentDark
        }
        let r = Double((hex >> 16) & 0xFF) / 255
        let g = Double((hex >> 8) & 0xFF) / 255
        let b = Double(hex & 0xFF) / 255
        let t = min(1, max(0, white))
        return Color(
            red: r + (1 - r) * t,
            green: g + (1 - g) * t,
            blue: b + (1 - b) * t
        )
    }

    private func coreColors(day: Bool) -> [Color] {
        if day {
            return [
                tone(day: true, white: 0.62),
                tone(day: true, white: 0.18),
                tone(day: true, white: 0),
            ]
        }
        return [
            tone(day: false, white: 0.78),
            tone(day: false, white: 0.38),
            tone(day: false, white: 0.08),
        ]
    }

    private func rayColors(day: Bool) -> [Color] {
        if day {
            return [tone(day: true, white: 0.46), tone(day: true, white: 0.04)]
        }
        return [tone(day: false, white: 0.70), tone(day: false, white: 0.20)]
    }

    private func glowColor(day: Bool) -> Color {
        tone(day: day, white: day ? 0.12 : 0.42)
    }

    private var nightShellColors: [Color] {
        let accent = chatTheme.accentDark
        let bg = chatTheme.backgroundDark
        func blend(_ towardBackground: Double) -> Color {
            let ar = Double((accent >> 16) & 0xFF)
            let ag = Double((accent >> 8) & 0xFF)
            let ab = Double(accent & 0xFF)
            let br = Double((bg >> 16) & 0xFF)
            let bgG = Double((bg >> 8) & 0xFF)
            let bb = Double(bg & 0xFF)
            let t = towardBackground
            return Color(
                red: (ar * (1 - t) + br * t) / 255,
                green: (ag * (1 - t) + bgG * t) / 255,
                blue: (ab * (1 - t) + bb * t) / 255
            )
        }
        return [blend(0.28), blend(0.58), blend(0.86)]
    }

    private var activeTint: Color {
        switch motion {
        case .waiting:
            return Color(red: 0.961, green: 0.620, blue: 0.043) // #F59E0B 琥珀提醒
        case .milestone:
            return Color(red: 0.063, green: 0.725, blue: 0.506) // #10B981 达成绿
        default:
            return glowColor(day: !isNight)
        }
    }

    private var activeRim: Color {
        switch motion {
        case .waiting:
            return Color(red: 0.984, green: 0.749, blue: 0.141)
        case .milestone:
            return Color(red: 0.204, green: 0.827, blue: 0.600)
        default:
            return tone(day: !isNight, white: 0.35)
        }
    }

    private var breathDuration: Double {
        switch motion {
        case .idle: return 3.4
        case .connecting: return 1.7
        case .working: return 1.25
        case .creating: return 1.1
        case .waiting: return 1.65
        case .milestone: return 0.9
        }
    }

    private var orbitDuration: Double {
        switch motion {
        case .idle: return 22.0
        case .connecting: return 3.2
        case .working: return 2.4
        case .creating: return 2.8
        case .waiting: return 6.0
        case .milestone: return 1.8
        }
    }

    var body: some View {
        ZStack {
            if isNight {
                nightModeOrb
            } else {
                dayModeTransparentHero
            }
        }
        .frame(width: diameter, height: diameter)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: isNight)
        .onAppear { startAnimations() }
        .onChange(of: motion) { _, _ in restartAnimations() }
        .onChange(of: palette) { _, _ in restartAnimations() }
        .onChange(of: reduceMotion) { _, _ in restartAnimations() }
        .onChange(of: colorScheme) { _, _ in restartAnimations() }
        .onChange(of: appearanceModeRaw) { _, _ in restartAnimations() }
        .accessibilityLabel(accessibilityStateLabel)
    }

    // MARK: - 白天模式：通透柔白底盘 + 主题色动态天体（滑过深色气泡也绝不发灰变黑）

    private var dayModeTransparentHero: some View {
        ZStack {
            // 极轻柔光晕
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            activeTint.opacity(0.22),
                            activeTint.opacity(0.06),
                            .clear,
                        ],
                        center: .center,
                        startRadius: diameter * 0.24,
                        endRadius: diameter * 0.58
                    )
                )
                .frame(width: diameter * 1.16, height: diameter * 1.16)
                .scaleEffect(!reduceMotion && breathePhase ? 1.05 : 0.96)
                .animation(
                    reduceMotion
                        ? nil
                        : .easeInOut(duration: breathDuration).repeatForever(autoreverses: true),
                    value: breathePhase
                )
                .accessibilityHidden(true)

            // 浅色柔白珍珠底盘：保证顶栏气泡滑过头像背后时头像始终明亮通透、不发黑
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.96),
                            Color(red: 0.955, green: 0.968, blue: 0.992).opacity(0.94),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: diameter, height: diameter)
                .overlay {
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.9),
                                    activeRim.opacity(0.22),
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: max(0.8, diameter * 0.018)
                        )
                }
                .shadow(color: Color.black.opacity(0.08), radius: max(2, diameter * 0.07), y: max(1, diameter * 0.03))

            // 连接态 / 创作态 / 等待态外扩细涟漪环
            if motion == .connecting || motion == .creating || motion == .waiting {
                Circle()
                    .strokeBorder(
                        activeRim.opacity(reduceMotion ? 0.55 : (ripplePhase ? 0.0 : 0.65)),
                        lineWidth: max(1.0, diameter * 0.028)
                    )
                    .frame(width: diameter * 0.96, height: diameter * 0.96)
                    .scaleEffect(reduceMotion ? 1.06 : (ripplePhase ? 1.24 : 0.96))
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeOut(duration: motion == .waiting ? 1.8 : 1.4)
                                .repeatForever(autoreverses: false),
                        value: ripplePhase
                    )
                    .accessibilityHidden(true)
            }

            // 柔白底盘上的动态天体主角
            celestialHero(scale: 1.08, goldenDayStyle: true)
                .scaleEffect(motion == .milestone && !reduceMotion && breathePhase ? 1.12 : 1.0)
                .animation(
                    reduceMotion
                        ? nil
                        : .easeInOut(duration: breathDuration).repeatForever(autoreverses: true),
                    value: breathePhase
                )

            // 活跃工作态外圈暖金流光弧
            if motion == .working || motion == .connecting || motion == .creating {
                Circle()
                    .trim(from: 0.06, to: motion == .working ? 0.34 : 0.24)
                    .stroke(
                        AngularGradient(
                            colors: [activeRim.opacity(0), activeRim.opacity(0.92)],
                            center: .center
                        ),
                        style: StrokeStyle(
                            lineWidth: max(1.4, diameter * 0.036),
                            lineCap: .round
                        )
                    )
                    .frame(width: diameter * 0.98, height: diameter * 0.98)
                    .rotationEffect(.degrees(!reduceMotion && orbitPhase ? 360 : 0))
                    .animation(
                        reduceMotion
                            ? nil
                            : .linear(duration: motion == .working ? 1.15 : 1.5)
                                .repeatForever(autoreverses: false),
                        value: orbitPhase
                    )
            }
        }
    }

    // MARK: - 夜间模式：深空夜光球壳 + 同一套 3 款天体主角

    private var nightModeOrb: some View {
        ZStack {
            // 1. 夜间柔和环境光晕
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            activeTint.opacity(0.36),
                            activeTint.opacity(0.10),
                            .clear,
                        ],
                        center: .center,
                        startRadius: diameter * 0.28,
                        endRadius: diameter * 0.64
                    )
                )
                .frame(width: diameter * 1.26, height: diameter * 1.26)
                .scaleEffect(!reduceMotion && breathePhase ? 1.07 : 0.95)
                .animation(
                    reduceMotion
                        ? nil
                        : .easeInOut(duration: breathDuration).repeatForever(autoreverses: true),
                    value: breathePhase
                )
                .accessibilityHidden(true)

            // 2. 连接态 / 创作态 / 等待态外扩涟漪环
            if motion == .connecting || motion == .creating || motion == .waiting {
                Circle()
                    .strokeBorder(
                        activeRim.opacity(reduceMotion ? 0.55 : (ripplePhase ? 0.0 : 0.62)),
                        lineWidth: max(1.0, diameter * 0.026)
                    )
                    .frame(width: diameter, height: diameter)
                    .scaleEffect(reduceMotion ? 1.08 : (ripplePhase ? 1.28 : 0.96))
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeOut(duration: motion == .waiting ? 1.8 : 1.4)
                                .repeatForever(autoreverses: false),
                        value: ripplePhase
                    )
                    .accessibilityHidden(true)
            }

            // 3. 深空夜光玻璃球壳 + 天体动态主角
            ZStack {
                LinearGradient(
                    colors: nightShellColors,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                AngularGradient(
                    colors: [
                        activeRim.opacity(0.0),
                        activeRim.opacity(motion == .idle ? 0.14 : 0.30),
                        Color.white.opacity(0.14),
                        .clear,
                    ],
                    center: .center
                )
                .blendMode(.plusLighter)
                .rotationEffect(.degrees(!reduceMotion && orbitPhase ? 360 : 0))
                .animation(
                    reduceMotion
                        ? nil
                        : .linear(duration: orbitDuration * 0.85).repeatForever(autoreverses: false),
                    value: orbitPhase
                )

                celestialHero(scale: 1.0, goldenDayStyle: false)
                    .scaleEffect(motion == .milestone && !reduceMotion && breathePhase ? 1.12 : 1.0)
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeInOut(duration: breathDuration).repeatForever(autoreverses: true),
                        value: breathePhase
                    )

                if motion == .waiting || motion == .milestone {
                    RadialGradient(
                        colors: [
                            activeRim.opacity(0.28),
                            activeTint.opacity(0.32),
                            .clear,
                        ],
                        center: UnitPoint(x: 0.35, y: 0.25),
                        startRadius: 0,
                        endRadius: diameter * 0.62
                    )
                    .blendMode(.screen)
                }

                // 顶部镜面高光
                RadialGradient(
                    colors: [
                        Color.white.opacity(0.36),
                        Color.white.opacity(0.08),
                        Color.clear,
                    ],
                    center: UnitPoint(x: 0.28, y: 0.20),
                    startRadius: 0,
                    endRadius: diameter * 0.44
                )

                // 底部暗角纵深
                RadialGradient(
                    colors: [
                        Color.clear,
                        Color.black.opacity(0.28),
                    ],
                    center: UnitPoint(x: 0.65, y: 0.80),
                    startRadius: diameter * 0.18,
                    endRadius: diameter * 0.56
                )
            }
            .frame(width: diameter, height: diameter)
            .clipShape(Circle())
            .overlay {
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.45),
                                activeRim.opacity(0.32),
                                Color.white.opacity(0.10),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: max(0.8, diameter * 0.022)
                    )
            }
            .overlay {
                if motion == .working || motion == .connecting || motion == .creating {
                    Circle()
                        .trim(from: 0.06, to: motion == .working ? 0.34 : 0.24)
                        .stroke(
                            AngularGradient(
                                colors: [activeRim.opacity(0), Color.white.opacity(0.94)],
                                center: .center
                            ),
                            style: StrokeStyle(
                                lineWidth: max(1.2, diameter * 0.032),
                                lineCap: .round
                            )
                        )
                        .padding(-max(1.5, diameter * 0.035))
                        .rotationEffect(.degrees(!reduceMotion && orbitPhase ? 360 : 0))
                        .animation(
                            reduceMotion
                                ? nil
                                : .linear(duration: motion == .working ? 1.15 : 1.5)
                                    .repeatForever(autoreverses: false),
                            value: orbitPhase
                        )
                }
            }
            .shadow(
                color: activeTint.opacity(0.36),
                radius: max(3, diameter * 0.09),
                y: max(1.5, diameter * 0.04)
            )
        }
    }

    // MARK: - 3 款天体主角（白天透明底暖金黄 vs 夜间深空夜光，形状与动效完全一致）

    @ViewBuilder
    private func celestialHero(scale: CGFloat, goldenDayStyle: Bool) -> some View {
        let d = diameter * scale
        switch effectivePalette {
        case .auto, .sun:
            sunHero(d: d, goldenDayStyle: goldenDayStyle)
        case .moon:
            moonHero(d: d, goldenDayStyle: goldenDayStyle)
        case .star:
            starHero(d: d, goldenDayStyle: goldenDayStyle)
        }
    }

    /// 太阳（曜阳）：暖金日核呼吸 + 8 道圆润短日芒匀速公转
    private func sunHero(d: CGFloat, goldenDayStyle: Bool) -> some View {
        ZStack {
            if !goldenDayStyle {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                glowColor(day: false).opacity(0.58),
                                glowColor(day: false).opacity(0.18),
                                .clear,
                            ],
                            center: .center,
                            startRadius: d * 0.12,
                            endRadius: d * 0.44
                        )
                    )
                    .scaleEffect(!reduceMotion && breathePhase ? 1.12 : 0.94)
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeInOut(duration: breathDuration).repeatForever(autoreverses: true),
                        value: breathePhase
                    )
            }

            // 8 道圆润日芒公转
            ZStack {
                ForEach(0..<8, id: \.self) { index in
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: rayColors(day: goldenDayStyle),
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(
                            width: max(1.8, d * 0.062),
                            height: max(3.6, d * 0.132)
                        )
                        .offset(y: -d * 0.295)
                        .rotationEffect(.degrees(Double(index) * 45))
                }
            }
            .scaleEffect(!reduceMotion && breathePhase ? 1.05 : 0.96)
            .rotationEffect(.degrees(!reduceMotion && orbitPhase ? 360 : 0))
            .animation(
                reduceMotion
                    ? nil
                    : .linear(duration: orbitDuration).repeatForever(autoreverses: false),
                value: orbitPhase
            )
            .animation(
                reduceMotion
                    ? nil
                    : .easeInOut(duration: breathDuration).repeatForever(autoreverses: true),
                value: breathePhase
            )

            // 日核主体
            Circle()
                .fill(
                    RadialGradient(
                        colors: coreColors(day: goldenDayStyle),
                        center: UnitPoint(x: 0.36, y: 0.32),
                        startRadius: 0,
                        endRadius: d * 0.24
                    )
                )
                .frame(width: d * 0.38, height: d * 0.38)
                .shadow(
                    color: glowColor(day: goldenDayStyle).opacity(goldenDayStyle ? 0.36 : 0.65),
                    radius: d * 0.07
                )
                .scaleEffect(!reduceMotion && breathePhase ? 1.06 : 0.96)
                .animation(
                    reduceMotion
                        ? nil
                        : .easeInOut(duration: breathDuration).repeatForever(autoreverses: true),
                    value: breathePhase
                )
        }
    }

    /// 月亮（静月）：白天暖金弯月 + 金星闪烁；夜间银蓝弯月 + 冰蓝伴星闪烁
    private func moonHero(d: CGFloat, goldenDayStyle: Bool) -> some View {
        ZStack {
            if !goldenDayStyle {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                glowColor(day: false).opacity(0.40),
                                glowColor(day: false).opacity(0.10),
                                .clear,
                            ],
                            center: .center,
                            startRadius: d * 0.08,
                            endRadius: d * 0.42
                        )
                    )
                    .scaleEffect(!reduceMotion && breathePhase ? 1.10 : 0.95)
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeInOut(duration: breathDuration).repeatForever(autoreverses: true),
                        value: breathePhase
                    )
            }

            CrescentMoonShape()
                .fill(
                    LinearGradient(
                        colors: coreColors(day: goldenDayStyle),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: d * 0.50, height: d * 0.50)
                .shadow(
                    color: glowColor(day: goldenDayStyle).opacity(goldenDayStyle ? 0.32 : 0.55),
                    radius: d * 0.07
                )
                .rotationEffect(.degrees(!reduceMotion ? (breathePhase ? 7 : -7) : -4))
                .offset(x: -d * 0.03, y: d * 0.01)
                .animation(
                    reduceMotion
                        ? nil
                        : .easeInOut(duration: breathDuration).repeatForever(autoreverses: true),
                    value: breathePhase
                )

            // 伴星 1
            FourPointStarShape()
                .fill(
                    glowColor(day: goldenDayStyle)
                        .opacity(!reduceMotion && twinklePhase ? 0.96 : 0.42)
                )
                .frame(width: d * 0.16, height: d * 0.16)
                .scaleEffect(!reduceMotion && twinklePhase ? 1.15 : 0.78)
                .offset(x: d * 0.21, y: -d * 0.16)
                .animation(
                    reduceMotion
                        ? nil
                        : .easeInOut(duration: breathDuration * 0.65).repeatForever(autoreverses: true),
                    value: twinklePhase
                )

            // 伴星 2
            FourPointStarShape()
                .fill(
                    tone(day: goldenDayStyle, white: goldenDayStyle ? 0.08 : 0.55)
                        .opacity(!reduceMotion && twinklePhase ? 0.42 : 0.94)
                )
                .frame(width: d * 0.11, height: d * 0.11)
                .scaleEffect(!reduceMotion && twinklePhase ? 0.76 : 1.16)
                .offset(x: d * 0.24, y: d * 0.06)
                .animation(
                    reduceMotion
                        ? nil
                        : .easeInOut(duration: breathDuration * 0.65).repeatForever(autoreverses: true),
                    value: twinklePhase
                )
        }
    }

    /// 星星（启明）：白天暖金四角星芒 + 对角辅星；夜间冰白星芒 + 伴星
    private func starHero(d: CGFloat, goldenDayStyle: Bool) -> some View {
        let spinActive = (motion == .working || motion == .creating || motion == .milestone)
        return ZStack {
            if !goldenDayStyle {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                glowColor(day: false).opacity(0.45),
                                glowColor(day: false).opacity(0.18),
                                .clear,
                            ],
                            center: .center,
                            startRadius: d * 0.04,
                            endRadius: d * 0.42
                        )
                    )
                    .scaleEffect(!reduceMotion && breathePhase ? 1.14 : 0.92)
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeInOut(duration: breathDuration).repeatForever(autoreverses: true),
                        value: breathePhase
                    )
            }

            // 主星（四角星芒）
            FourPointStarShape()
                .fill(
                    LinearGradient(
                        colors: coreColors(day: goldenDayStyle),
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: d * 0.52, height: d * 0.52)
                .shadow(
                    color: glowColor(day: goldenDayStyle).opacity(goldenDayStyle ? 0.35 : 0.65),
                    radius: d * 0.07
                )
                .scaleEffect(!reduceMotion && breathePhase ? 1.09 : 0.94)
                .rotationEffect(
                    .degrees(
                        reduceMotion
                            ? 0
                            : (spinActive ? (orbitPhase ? 360 : 0) : (breathePhase ? 5 : -5))
                    )
                )
                .animation(
                    reduceMotion
                        ? nil
                        : (spinActive
                            ? .linear(duration: orbitDuration).repeatForever(autoreverses: false)
                            : .easeInOut(duration: breathDuration).repeatForever(autoreverses: true)),
                    value: spinActive ? orbitPhase : breathePhase
                )
                .animation(
                    reduceMotion
                        ? nil
                        : .easeInOut(duration: breathDuration).repeatForever(autoreverses: true),
                    value: breathePhase
                )

            // 右上辅星
            FourPointStarShape()
                .fill(
                    glowColor(day: goldenDayStyle)
                        .opacity(!reduceMotion && twinklePhase ? 0.96 : 0.40)
                )
                .frame(width: d * 0.18, height: d * 0.18)
                .scaleEffect(!reduceMotion && twinklePhase ? 1.16 : 0.74)
                .offset(x: d * 0.22, y: -d * 0.21)
                .animation(
                    reduceMotion
                        ? nil
                        : .easeInOut(duration: breathDuration * 0.62).repeatForever(autoreverses: true),
                    value: twinklePhase
                )

            // 左下微星
            FourPointStarShape()
                .fill(
                    tone(day: goldenDayStyle, white: goldenDayStyle ? 0.08 : 0.55)
                        .opacity(!reduceMotion && twinklePhase ? 0.38 : 0.92)
                )
                .frame(width: d * 0.12, height: d * 0.12)
                .scaleEffect(!reduceMotion && twinklePhase ? 0.72 : 1.18)
                .offset(x: -d * 0.22, y: d * 0.20)
                .animation(
                    reduceMotion
                        ? nil
                        : .easeInOut(duration: breathDuration * 0.62).repeatForever(autoreverses: true),
                    value: twinklePhase
                )
        }
    }

    private var accessibilityStateLabel: String {
        switch motion {
        case .idle: return L10n.string("智能体待命")
        case .connecting: return L10n.string("正在连接")
        case .working: return L10n.string("正在处理任务")
        case .creating: return L10n.string("正在生成内容")
        case .waiting: return L10n.string("等待确认")
        case .milestone: return L10n.string("任务已完成")
        }
    }

    private func startAnimations() {
        guard !reduceMotion else {
            breathePhase = false
            orbitPhase = false
            twinklePhase = false
            ripplePhase = false
            return
        }
        if !breathePhase { breathePhase = true }
        if !orbitPhase { orbitPhase = true }
        if !twinklePhase { twinklePhase = true }
        if !ripplePhase { ripplePhase = true }
    }

    private func restartAnimations() {
        breathePhase = false
        orbitPhase = false
        twinklePhase = false
        ripplePhase = false
        guard !reduceMotion else { return }
        DispatchQueue.main.async {
            breathePhase = true
            orbitPhase = true
            twinklePhase = true
            ripplePhase = true
        }
    }
}

// MARK: - 矢量天体几何（四角星芒 + 饱满新月）

private struct FourPointStarShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let cx = rect.midX
        let cy = rect.midY
        let pinch: CGFloat = 0.22

        var path = Path()
        path.move(to: CGPoint(x: cx, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: cy),
            control: CGPoint(x: cx + w * pinch * 0.45, y: cy - h * pinch * 0.45)
        )
        path.addQuadCurve(
            to: CGPoint(x: cx, y: rect.maxY),
            control: CGPoint(x: cx + w * pinch * 0.45, y: cy + h * pinch * 0.45)
        )
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: cy),
            control: CGPoint(x: cx - w * pinch * 0.45, y: cy + h * pinch * 0.45)
        )
        path.addQuadCurve(
            to: CGPoint(x: cx, y: rect.minY),
            control: CGPoint(x: cx - w * pinch * 0.45, y: cy - h * pinch * 0.45)
        )
        path.closeSubpath()
        return path
    }
}

private struct CrescentMoonShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r = min(rect.width, rect.height) * 0.5
        let center = CGPoint(x: rect.midX, y: rect.midY)

        var path = Path()
        path.addArc(
            center: center,
            radius: r,
            startAngle: .degrees(32),
            endAngle: .degrees(322),
            clockwise: false
        )
        let cutCenter = CGPoint(x: center.x + r * 0.40, y: center.y - r * 0.14)
        let cutRadius = r * 0.80
        let startPt = CGPoint(
            x: center.x + cos(322 * .pi / 180) * r,
            y: center.y + sin(322 * .pi / 180) * r
        )
        let endPt = CGPoint(
            x: center.x + cos(32 * .pi / 180) * r,
            y: center.y + sin(32 * .pi / 180) * r
        )
        let a1 = atan2(startPt.y - cutCenter.y, startPt.x - cutCenter.x)
        let a2 = atan2(endPt.y - cutCenter.y, endPt.x - cutCenter.x)
        path.addArc(
            center: cutCenter,
            radius: cutRadius,
            startAngle: .radians(Double(a1)),
            endAngle: .radians(Double(a2)),
            clockwise: true
        )
        path.closeSubpath()
        return path
    }
}
