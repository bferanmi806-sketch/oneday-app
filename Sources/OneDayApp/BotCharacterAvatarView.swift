import OneDayCore
import SwiftUI

/// 头像运动态（对标 Muse Jolly 六态精简版）：
/// 待机 / 连接 / 干活（手脚键帧）/ 创作 / 等待 / 达成。
/// Reduce Motion 时落静帧。
enum BotAvatarMotionState: Equatable, Sendable, Hashable {
    case idle
    case connecting
    case working
    case creating
    case waiting
    case milestone
}

/// OpenBot / 大厂级灵动角色头像：
/// 毛毡渐变底 + 软高光 + 可辨识轮廓 + 双眸眨眼 +
/// 颊红微表情；供编辑器预览、顶栏 live 呈现与
/// `AgentProfileStore` 离屏烘图共用。
struct BotCharacterAvatarView: View {
    let presetID: String
    let diameter: CGFloat
    var motion: BotAvatarMotionState = .idle

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var blinkPhase = false
    @State private var bobPhase = false
    @State private var gazePhase = false

    var body: some View {
        let spec = BotCharacterSpec.resolve(presetID)
        TimelineView(
            .animation(
                minimumInterval: reduceMotion ? 3600 : 1.0 / 60.0,
                paused: reduceMotion
            )
        ) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            characterBody(spec: spec, time: t)
        }
        .frame(width: diameter, height: diameter)
        .transaction { $0.animation = nil }
        .onAppear { startLoopsIfNeeded() }
        .onChange(of: motion) { _, _ in startLoopsIfNeeded() }
        .onChange(of: reduceMotion) { _, _ in startLoopsIfNeeded() }
    }

    @ViewBuilder
    private func characterBody(
        spec: BotCharacterSpec, time: TimeInterval
    ) -> some View {
        let eyeScaleY = blinkEyeScale(at: time)
        let bob = bobOffset(at: time)
        let gaze = gazeOffset(at: time)
        let pulse = waitingPulse(at: time)

        ZStack {
            // 外圈柔光（OpenBot 环境光）
            Circle()
                .fill(spec.glowColor.opacity(0.22 * pulse))
                .frame(width: diameter * 1.08, height: diameter * 1.08)
                .blur(radius: diameter * 0.06)

            Group {
                if spec.figureStyle == .chibiBody {
                    // 一日伴等：头 + 身子 + 短肢（大厂 IP 读成「整只角色」）
                    yiribanChibiFigure(
                        spec: spec, eyeScaleY: eyeScaleY, gaze: gaze
                    )
                } else {
                    classicBlobFigure(
                        spec: spec, eyeScaleY: eyeScaleY, gaze: gaze
                    )
                }
            }
            .frame(width: diameter, height: diameter)
            .clipShape(Circle())
            .overlay {
                Circle()
                    .strokeBorder(.white.opacity(0.35), lineWidth: max(1, diameter * 0.018))
            }
            .shadow(color: spec.glowColor.opacity(0.28), radius: diameter * 0.08, y: diameter * 0.04)
            .scaleEffect(pulse)
            .offset(y: bob)
        }
        .frame(width: diameter, height: diameter)
    }

    /// 旧款：整圆即身体（脸铺满圆）
    @ViewBuilder
    private func classicBlobFigure(
        spec: BotCharacterSpec, eyeScaleY: CGFloat, gaze: CGFloat
    ) -> some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [spec.topColor, spec.bottomColor],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Circle()
                .fill(
                    RadialGradient(
                        colors: [.white.opacity(0.38), .clear],
                        center: UnitPoint(x: 0.30, y: 0.22),
                        startRadius: 0,
                        endRadius: diameter * 0.58
                    )
                )
            Circle()
                .fill(
                    RadialGradient(
                        colors: [.clear, .black.opacity(0.10)],
                        center: UnitPoint(x: 0.5, y: 0.78),
                        startRadius: diameter * 0.12,
                        endRadius: diameter * 0.55
                    )
                )
            silhouetteAccent(spec)
            faceFeatures(spec, eyeScaleY: eyeScaleY, gaze: gaze)
                .offset(y: diameter * 0.03)
            chestBadge(spec)
        }
    }

    /// 一日伴：头身比约 1:1 的 Q 版整只角色（仍落在圆形头像裁切内）
    @ViewBuilder
    private func yiribanChibiFigure(
        spec: BotCharacterSpec, eyeScaleY: CGFloat, gaze: CGFloat
    ) -> some View {
        let felt = LinearGradient(
            colors: [spec.topColor, spec.bottomColor],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        let headSize = diameter * 0.52
        let torsoW = diameter * 0.46
        let torsoH = diameter * 0.40

        ZStack {
            // 浅底，让身子轮廓可读（避免「只有一张圆脸」）
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            spec.glowColor.opacity(0.18),
                            spec.bottomColor.opacity(0.35),
                        ],
                        center: .center,
                        startRadius: diameter * 0.1,
                        endRadius: diameter * 0.52
                    )
                )

            // 短腿
            HStack(spacing: diameter * 0.10) {
                Capsule().fill(felt)
                    .frame(width: diameter * 0.11, height: diameter * 0.12)
                Capsule().fill(felt)
                    .frame(width: diameter * 0.11, height: diameter * 0.12)
            }
            .offset(y: diameter * 0.38)

            // 身子
            RoundedRectangle(cornerRadius: torsoW * 0.42, style: .continuous)
                .fill(felt)
                .frame(width: torsoW, height: torsoH)
                .overlay {
                    RoundedRectangle(cornerRadius: torsoW * 0.42, style: .continuous)
                        .fill(
                            RadialGradient(
                                colors: [.white.opacity(0.28), .clear],
                                center: UnitPoint(x: 0.35, y: 0.25),
                                startRadius: 0,
                                endRadius: torsoW * 0.7
                            )
                        )
                }
                .overlay {
                    // 胸口日轮
                    Circle()
                        .fill(spec.accentColor)
                        .frame(width: diameter * 0.11, height: diameter * 0.11)
                        .overlay {
                            Circle()
                                .strokeBorder(.white.opacity(0.65), lineWidth: max(1, diameter * 0.015))
                        }
                        .overlay {
                            Circle()
                                .strokeBorder(spec.accentColor.opacity(0.4), lineWidth: max(0.8, diameter * 0.01))
                                .frame(width: diameter * 0.16, height: diameter * 0.16)
                        }
                        .offset(y: torsoH * 0.06)
                }
                .offset(y: diameter * 0.14)

            // 短臂
            HStack(spacing: diameter * 0.42) {
                Capsule().fill(felt)
                    .frame(width: diameter * 0.10, height: diameter * 0.16)
                    .rotationEffect(.degrees(18))
                Capsule().fill(felt)
                    .frame(width: diameter * 0.10, height: diameter * 0.16)
                    .rotationEffect(.degrees(-18))
            }
            .offset(y: diameter * 0.12)

            // 头
            ZStack {
                Circle().fill(felt)
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [.white.opacity(0.42), .clear],
                            center: UnitPoint(x: 0.32, y: 0.28),
                            startRadius: 0,
                            endRadius: headSize * 0.55
                        )
                    )
                // 大厂 IP：眼睛占脸约 1/3，勿再缩小脸部
                faceFeatures(spec, eyeScaleY: eyeScaleY, gaze: gaze)
                    .scaleEffect(1.08)
                    .offset(y: headSize * 0.02)
            }
            .frame(width: headSize, height: headSize)
            .offset(y: -diameter * 0.18)
            .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
        }
        .accessibilityLabel("一日伴")
    }

    // MARK: - Motion

    private func blinkEyeScale(at time: TimeInterval) -> CGFloat {
        guard !reduceMotion, motion != .waiting else { return 1 }
        // 约每 3.2s 眨一次，闭眼 120ms
        let cycle = time.truncatingRemainder(dividingBy: 3.2)
        if cycle > 3.05 && cycle < 3.17 { return 0.12 }
        return 1
    }

    private func bobOffset(at time: TimeInterval) -> CGFloat {
        guard !reduceMotion else { return 0 }
        switch motion {
        case .working, .creating, .connecting:
            return CGFloat(sin(time * 5.2)) * diameter * 0.032
        case .idle:
            // 平时也在轻晃（大厂 idle 呼吸）
            return CGFloat(sin(time * 2.1)) * diameter * 0.022
        case .waiting:
            return abs(CGFloat(sin(time * 3.0))) * diameter * 0.028
        case .milestone:
            return abs(CGFloat(sin(time * 4.5))) * diameter * 0.04
        }
    }

    private func gazeOffset(at time: TimeInterval) -> CGFloat {
        guard !reduceMotion else { return 0 }
        if motion == .working {
            return CGFloat(sin(time * 2.4)) * diameter * 0.012
        }
        // idle 偶发扫视
        let cycle = time.truncatingRemainder(dividingBy: 5.5)
        if cycle > 2.0 && cycle < 2.6 {
            return diameter * 0.014
        }
        if cycle > 2.6 && cycle < 3.1 {
            return -diameter * 0.01
        }
        return 0
    }

    private func waitingPulse(at time: TimeInterval) -> CGFloat {
        guard !reduceMotion, motion == .waiting else { return 1 }
        return 1 + CGFloat(sin(time * 3.0)) * 0.03
    }

    private func startLoopsIfNeeded() {
        // TimelineView 驱动；此处只负责在状态切换时
        // 重置 SwiftUI 内部相位标记，避免首帧跳变。
        blinkPhase = false
        bobPhase = motion == .working
        gazePhase = false
    }

    // MARK: - Silhouette

    @ViewBuilder
    private func silhouetteAccent(_ spec: BotCharacterSpec) -> some View {
        switch spec.shape {
        case .blob, .pebble:
            EmptyView()
        case .cat:
            HStack(spacing: diameter * 0.26) {
                softEar(color: spec.accentColor)
                    .rotationEffect(.degrees(-18))
                softEar(color: spec.accentColor)
                    .rotationEffect(.degrees(18))
            }
            .offset(y: -diameter * 0.30)
        case .bear:
            HStack(spacing: diameter * 0.32) {
                Circle()
                    .fill(spec.accentColor)
                    .frame(width: diameter * 0.23, height: diameter * 0.23)
                    .overlay {
                        Circle()
                            .fill(.white.opacity(0.22))
                            .frame(width: diameter * 0.10, height: diameter * 0.10)
                            .offset(x: -diameter * 0.02, y: -diameter * 0.02)
                    }
                Circle()
                    .fill(spec.accentColor)
                    .frame(width: diameter * 0.23, height: diameter * 0.23)
                    .overlay {
                        Circle()
                            .fill(.white.opacity(0.22))
                            .frame(width: diameter * 0.10, height: diameter * 0.10)
                            .offset(x: -diameter * 0.02, y: -diameter * 0.02)
                    }
            }
            .offset(y: -diameter * 0.28)
        case .bot:
            VStack(spacing: 0) {
                Circle()
                    .fill(.white.opacity(0.95))
                    .frame(width: diameter * 0.12, height: diameter * 0.12)
                    .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
                RoundedRectangle(cornerRadius: diameter * 0.02, style: .continuous)
                    .fill(.white.opacity(0.78))
                    .frame(width: diameter * 0.045, height: diameter * 0.11)
            }
            .offset(y: -diameter * 0.32)
        case .sprout:
            HStack(spacing: diameter * 0.01) {
                Capsule()
                    .fill(.white.opacity(0.92))
                    .frame(width: diameter * 0.17, height: diameter * 0.095)
                    .rotationEffect(.degrees(-30))
                Capsule()
                    .fill(.white.opacity(0.92))
                    .frame(width: diameter * 0.17, height: diameter * 0.095)
                    .rotationEffect(.degrees(30))
            }
            .offset(y: -diameter * 0.30)
        case .star:
            Image(systemName: "sparkle")
                .font(.system(size: diameter * 0.17, weight: .bold))
                .foregroundStyle(.white.opacity(0.9))
                .offset(x: diameter * 0.25, y: -diameter * 0.25)
        case .ghost:
            // 头顶小光点
            Circle()
                .fill(.white.opacity(0.85))
                .frame(width: diameter * 0.08, height: diameter * 0.08)
                .offset(y: -diameter * 0.34)
        case .cloud:
            HStack(spacing: -diameter * 0.06) {
                Circle().fill(.white.opacity(0.55)).frame(width: diameter * 0.18)
                Circle().fill(.white.opacity(0.7)).frame(width: diameter * 0.24)
                Circle().fill(.white.opacity(0.55)).frame(width: diameter * 0.18)
            }
            .offset(y: -diameter * 0.30)
        }
    }

    private func softEar(color: Color) -> some View {
        RoundedRectangle(cornerRadius: diameter * 0.06, style: .continuous)
            .fill(color)
            .frame(width: diameter * 0.20, height: diameter * 0.22)
            .overlay {
                RoundedRectangle(cornerRadius: diameter * 0.04, style: .continuous)
                    .fill(.white.opacity(0.25))
                    .padding(diameter * 0.035)
            }
    }

    /// 一日伴胸口日轮（品牌标记）
    @ViewBuilder
    private func chestBadge(_ spec: BotCharacterSpec) -> some View {
        switch spec.chestBadge {
        case .none:
            EmptyView()
        case .sunDisk:
            ZStack {
                Circle()
                    .fill(spec.accentColor)
                    .frame(width: diameter * 0.14, height: diameter * 0.14)
                Circle()
                    .strokeBorder(
                        Color.white.opacity(0.55),
                        lineWidth: max(1.0, diameter * 0.018)
                    )
                    .frame(width: diameter * 0.14, height: diameter * 0.14)
                Circle()
                    .strokeBorder(
                        spec.accentColor.opacity(0.35),
                        lineWidth: max(0.8, diameter * 0.012)
                    )
                    .frame(width: diameter * 0.20, height: diameter * 0.20)
            }
            .offset(y: diameter * 0.28)
            .accessibilityHidden(true)
        }
    }

    // MARK: - Face

    @ViewBuilder
    private func faceFeatures(
        _ spec: BotCharacterSpec,
        eyeScaleY: CGFloat,
        gaze: CGFloat
    ) -> some View {
        VStack(spacing: diameter * 0.055) {
            HStack(spacing: diameter * 0.12) {
                eyeView(spec, scaleY: eyeScaleY)
                eyeView(spec, scaleY: eyeScaleY)
            }
            .offset(x: gaze)

            // 颊红
            HStack(spacing: diameter * 0.34) {
                Circle()
                    .fill(spec.cheekColor.opacity(0.55))
                    .frame(width: diameter * 0.10, height: diameter * 0.07)
                    .blur(radius: diameter * 0.01)
                Circle()
                    .fill(spec.cheekColor.opacity(0.55))
                    .frame(width: diameter * 0.10, height: diameter * 0.07)
                    .blur(radius: diameter * 0.01)
            }
            .offset(y: -diameter * 0.01)

            mouthView(spec)
        }
    }

    @ViewBuilder
    private func eyeView(
        _ spec: BotCharacterSpec, scaleY: CGFloat
    ) -> some View {
        // 对标 Sanrio / 豆包：圆大眼 + 高光，忌豆粒眼
        ZStack(alignment: .topTrailing) {
            Ellipse()
                .fill(Color(red: 0.08, green: 0.09, blue: 0.14))
                .frame(width: diameter * 0.168, height: diameter * 0.195)
                .scaleEffect(x: 1, y: scaleY, anchor: .center)
            if scaleY > 0.4 {
                Circle()
                    .fill(.white.opacity(0.96))
                    .frame(width: diameter * 0.055, height: diameter * 0.055)
                    .offset(x: -diameter * 0.028, y: diameter * 0.028)
                    .scaleEffect(x: 1, y: scaleY, anchor: .center)
                Circle()
                    .fill(.white.opacity(0.55))
                    .frame(width: diameter * 0.022, height: diameter * 0.022)
                    .offset(x: diameter * 0.012, y: diameter * 0.095)
                    .scaleEffect(x: 1, y: scaleY, anchor: .center)
            }
        }
    }

    @ViewBuilder
    private func mouthView(_ spec: BotCharacterSpec) -> some View {
        switch spec.expression {
        case .smile:
            SmileArc()
                .stroke(
                    .white.opacity(0.95),
                    style: StrokeStyle(
                        lineWidth: max(1.6, diameter * 0.045),
                        lineCap: .round
                    )
                )
                .frame(width: diameter * 0.19, height: diameter * 0.085)
        case .wink:
            Capsule()
                .fill(.white.opacity(0.95))
                .frame(width: diameter * 0.15, height: diameter * 0.045)
        case .grin:
            Capsule()
                .fill(.white.opacity(0.95))
                .frame(width: diameter * 0.22, height: diameter * 0.07)
                .overlay(alignment: .top) {
                    Capsule()
                        .fill(spec.bottomColor.opacity(0.35))
                        .frame(width: diameter * 0.14, height: diameter * 0.025)
                        .offset(y: diameter * 0.018)
                }
        case .curious:
            Circle()
                .stroke(.white.opacity(0.95), lineWidth: max(1.5, diameter * 0.04))
                .frame(width: diameter * 0.09, height: diameter * 0.09)
        }
    }
}

// MARK: - Spec

struct BotCharacterSpec {
    enum ShapeKind {
        case blob, pebble, cat, bear, bot, sprout, star, ghost, cloud
    }

    enum ExpressionKind {
        case smile, wink, grin, curious
    }

    enum ChestBadge {
        case none
        case sunDisk
    }

    /// 圆脸铺满 vs 头身完整 Q 版（品牌 IP）
    enum FigureStyle {
        case filledBlob
        case chibiBody
    }

    let shape: ShapeKind
    let expression: ExpressionKind
    let topColor: Color
    let bottomColor: Color
    let accentColor: Color
    let glowColor: Color
    let cheekColor: Color
    let chestBadge: ChestBadge
    let figureStyle: FigureStyle

    static func resolve(_ presetID: String) -> BotCharacterSpec {
        switch presetID {
        case "yiriban":
            // 一日伴：暖米白头身 + 胸口日轮 #C45C26
            return make(
                .pebble, .smile,
                top: (0.969, 0.945, 0.910), bottom: (0.910, 0.875, 0.824),
                glow: (0.96, 0.90, 0.82), cheek: (0.95, 0.72, 0.62),
                accent: (0.769, 0.361, 0.149),
                chestBadge: .sunDisk,
                figureStyle: .chibiBody
            )
        case "blob-blue":
            return make(
                .blob, .smile,
                top: (0.34, 0.65, 1.0), bottom: (0.18, 0.42, 0.92),
                glow: (0.25, 0.55, 1.0), cheek: (1.0, 0.55, 0.62)
            )
        case "cat-violet":
            return make(
                .cat, .smile,
                top: (0.65, 0.44, 0.99), bottom: (0.45, 0.24, 0.85),
                glow: (0.56, 0.34, 0.95), cheek: (1.0, 0.58, 0.72)
            )
        case "bear-amber":
            return make(
                .bear, .grin,
                top: (0.99, 0.72, 0.25), bottom: (0.90, 0.48, 0.12),
                glow: (0.96, 0.60, 0.18), cheek: (1.0, 0.45, 0.35)
            )
        case "bot-cyan":
            return make(
                .bot, .wink,
                top: (0.16, 0.80, 0.88), bottom: (0.05, 0.56, 0.72),
                glow: (0.10, 0.72, 0.84), cheek: (0.55, 0.85, 1.0)
            )
        case "sprout-green":
            return make(
                .sprout, .smile,
                top: (0.22, 0.84, 0.55), bottom: (0.07, 0.62, 0.38),
                glow: (0.14, 0.75, 0.46), cheek: (1.0, 0.62, 0.48)
            )
        case "star-pink":
            return make(
                .star, .curious,
                top: (0.98, 0.45, 0.68), bottom: (0.84, 0.22, 0.50),
                glow: (0.94, 0.34, 0.60), cheek: (1.0, 0.70, 0.78)
            )
        case "blob-coral":
            return make(
                .blob, .wink,
                top: (1.0, 0.49, 0.35), bottom: (0.88, 0.28, 0.18),
                glow: (0.96, 0.38, 0.26), cheek: (1.0, 0.72, 0.55)
            )
        case "bot-slate":
            return make(
                .bot, .smile,
                top: (0.38, 0.45, 0.56), bottom: (0.18, 0.23, 0.32),
                glow: (0.30, 0.37, 0.48), cheek: (0.85, 0.55, 0.55)
            )
        case "ghost-lavender":
            return make(
                .ghost, .curious,
                top: (0.78, 0.72, 0.98), bottom: (0.55, 0.48, 0.88),
                glow: (0.65, 0.58, 0.95), cheek: (1.0, 0.65, 0.78)
            )
        case "cloud-mint":
            return make(
                .cloud, .smile,
                top: (0.55, 0.92, 0.85), bottom: (0.28, 0.72, 0.70),
                glow: (0.40, 0.82, 0.78), cheek: (1.0, 0.70, 0.60)
            )
        case "pebble-peach":
            return make(
                .pebble, .grin,
                top: (1.0, 0.78, 0.62), bottom: (0.95, 0.52, 0.42),
                glow: (0.98, 0.62, 0.48), cheek: (1.0, 0.45, 0.40)
            )
        case "blob-honey":
            return make(
                .blob, .smile,
                top: (1.0, 0.86, 0.42), bottom: (0.95, 0.62, 0.18),
                glow: (0.98, 0.72, 0.22), cheek: (1.0, 0.55, 0.40)
            )
        default:
            return make(
                .blob, .smile,
                top: (0.34, 0.65, 1.0), bottom: (0.18, 0.42, 0.92),
                glow: (0.25, 0.55, 1.0), cheek: (1.0, 0.55, 0.62)
            )
        }
    }

    private static func make(
        _ shape: ShapeKind,
        _ expression: ExpressionKind,
        top: (CGFloat, CGFloat, CGFloat),
        bottom: (CGFloat, CGFloat, CGFloat),
        glow: (CGFloat, CGFloat, CGFloat),
        cheek: (CGFloat, CGFloat, CGFloat),
        accent: (CGFloat, CGFloat, CGFloat)? = nil,
        chestBadge: ChestBadge = .none,
        figureStyle: FigureStyle = .filledBlob
    ) -> BotCharacterSpec {
        BotCharacterSpec(
            shape: shape,
            expression: expression,
            topColor: Color(red: top.0, green: top.1, blue: top.2),
            bottomColor: Color(red: bottom.0, green: bottom.1, blue: bottom.2),
            accentColor: accent.map {
                Color(red: $0.0, green: $0.1, blue: $0.2)
            } ?? Color.white.opacity(0.34),
            glowColor: Color(red: glow.0, green: glow.1, blue: glow.2),
            cheekColor: Color(red: cheek.0, green: cheek.1, blue: cheek.2),
            chestBadge: chestBadge,
            figureStyle: figureStyle
        )
    }
}

/// 顶栏 / 编辑器 / 设置 / 身份页共用 live 头像（豆包口径）：
/// **衣橱全身底板 + 连续微动**；任务态只改节奏，不换图、
/// 不裁半身——全 App 同一张装扮。
struct AgentLiveAvatarView: View {
    let presetID: String?
    let fallback: Image
    let diameter: CGFloat
    var motion: BotAvatarMotionState = .idle

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let preset = presetID.map { AgentAvatarPreset.resolve(id: $0) }
        if let preset, preset.isYiribanOutfit {
            livePlateAvatar(preset: preset)
        } else if let preset, preset.isCharacter {
            BotCharacterAvatarView(
                presetID: preset.id,
                diameter: diameter,
                motion: legacyMotion(motion)
            )
        } else {
            continuousPlate(fitFullBody: false) {
                fallback
                    .resizable()
                    .scaledToFill()
            }
        }
    }

    /// 一日伴：始终衣橱全身图；动效只动 transform
    private func livePlateAvatar(preset: AgentAvatarPreset) -> some View {
        let plate = preset.assetName ?? "YiribanPoseIdle"
        return continuousPlate(fitFullBody: true) {
            Image(plate)
                .resizable()
                .scaledToFit()
        }
        .id(plate)
    }

    /// 固定底板 + 每帧只改 scale/offset/rotation
    /// - fitFullBody：全身装进圆（忌半身特写）
    private func continuousPlate<Content: View>(
        fitFullBody: Bool,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        TimelineView(
            .animation(
                minimumInterval: reduceMotion ? 3600 : 1.0 / 60.0,
                paused: reduceMotion
            )
        ) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            content()
                .padding(fitFullBody ? diameter * 0.06 : 0)
                .scaleEffect(breath(at: t))
                .offset(x: driftX(at: t), y: hop(at: t))
                .rotationEffect(.degrees(swayDegrees(at: t)))
                .frame(width: diameter, height: diameter)
                .clipped()
                .clipShape(Circle())
        }
        .frame(width: diameter, height: diameter)
        .transaction { $0.animation = nil }
    }

    // MARK: - 连续微动（相位错开，看起来才「活」）

    private func breath(at time: TimeInterval) -> CGFloat {
        guard !reduceMotion else { return 1 }
        let amp: CGFloat
        let speed: Double
        switch motion {
        case .idle:
            amp = 0.022; speed = 2.05
        case .waiting:
            amp = 0.026; speed = 2.35
        case .connecting, .working, .creating:
            amp = 0.028; speed = 3.1
        case .milestone:
            amp = 0.036; speed = 3.6
        }
        return 1 + CGFloat(sin(time * speed)) * amp
    }

    private func hop(at time: TimeInterval) -> CGFloat {
        guard !reduceMotion else { return 0 }
        let amp: CGFloat
        let speed: Double
        let phase: Double
        switch motion {
        case .idle:
            amp = diameter * 0.018; speed = 1.85; phase = 0.7
        case .waiting:
            amp = diameter * 0.024; speed = 2.4; phase = 0.4
        case .connecting, .working, .creating:
            amp = diameter * 0.022; speed = 3.4; phase = 1.1
        case .milestone:
            amp = diameter * 0.032; speed = 4.0; phase = 0.2
        }
        // 与呼吸错相，避免「整坨缩放」假感
        return CGFloat(sin(time * speed + phase)) * amp
    }

    private func driftX(at time: TimeInterval) -> CGFloat {
        guard !reduceMotion else { return 0 }
        let amp: CGFloat
        let speed: Double
        switch motion {
        case .idle:
            amp = diameter * 0.008; speed = 1.15
        case .waiting:
            amp = diameter * 0.01; speed = 1.4
        case .connecting, .working, .creating:
            amp = diameter * 0.012; speed = 2.2
        case .milestone:
            amp = diameter * 0.016; speed = 2.8
        }
        return CGFloat(sin(time * speed + 1.9)) * amp
    }

    private func swayDegrees(at time: TimeInterval) -> Double {
        guard !reduceMotion else { return 0 }
        let amp: Double
        let speed: Double
        switch motion {
        case .idle:
            amp = 1.4; speed = 1.25
        case .waiting:
            amp = 1.8; speed = 1.55
        case .connecting, .working, .creating:
            amp = 2.2; speed = 2.4
        case .milestone:
            amp = 3.0; speed = 3.0
        }
        return sin(time * speed + 0.35) * amp
    }

    private func legacyMotion(_ motion: BotAvatarMotionState) -> BotAvatarMotionState {
        switch motion {
        case .working, .creating, .connecting: return .working
        case .waiting: return .waiting
        case .idle, .milestone: return .idle
        }
    }
}

/// 全 App 身份头像单入口：跟档案换装、始终 Live 微动。
/// 设置 / 形象页 / 列表行勿再直连 `agentAvatarImage` 静图。
struct AgentPresenceAvatar: View {
    @Environment(AppState.self) private var appState
    let diameter: CGFloat
    /// nil＝跟胶囊活动短语；设置页闲时可显式传 `.idle`
    var motion: BotAvatarMotionState? = nil

    var body: some View {
        AgentLiveAvatarView(
            presetID: appState.agentCharacterPresetID,
            fallback: appState.agentAvatarImage,
            diameter: diameter,
            motion: motion
                ?? BotAvatarMotion.state(
                    forActivityPhrase: appState.capsuleActivityPhrase
                )
        )
        // 换装 revision 变即整棵重建——设置/身份/顶栏同步换
        .id(
            "\(appState.agentProfileStore.revision)-"
                + (appState.agentCharacterPresetID ?? "custom")
        )
    }
}

enum BotAvatarMotion {
    /// 由胶囊活动短语裁定运动态（对齐 Muse 状态词汇）
    static func state(forActivityPhrase phrase: String?) -> BotAvatarMotionState {
        guard let phrase, !phrase.isEmpty else { return .idle }
        if phrase.contains("完成")
            || phrase.contains("搞定")
            || phrase.contains("成功") {
            return .milestone
        }
        if phrase.contains("等待")
            || phrase.contains("确认")
            || phrase.contains("选择")
            || phrase.contains("审批") {
            return .waiting
        }
        if phrase.contains("连接")
            || phrase.contains("登录")
            || phrase.contains("同步") {
            return .connecting
        }
        if phrase.contains("写")
            || phrase.contains("生成")
            || phrase.contains("创作")
            || phrase.contains("交付") {
            return .creating
        }
        if phrase.contains("失败") {
            return .idle
        }
        return .working
    }
}

private struct SmileArc: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.midX, y: rect.maxY)
        )
        return path
    }
}
