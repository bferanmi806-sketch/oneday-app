import OneDayCore
import OneDayDesign
import SwiftUI

// MARK: - 发送键纸飞机起飞反馈（Send Paper Plane Flight）
//
// 参考实现：stringers.io「E12 · Send Micro Flight」
// （send-paper-plane-micro-flight.swift，真机 60fps 实录）。
// 只取发送键本体的「蓄力 → 起飞 → 对勾 → 回位」一段；参考里
// 的自动演示循环、聊天卡、弹弓长按不接（本键长按已归
// 「插话／排队／打断」菜单）。
//
// 参数纪律：弹簧／时序／缓动／飞行路径逐值照抄参考，改动只在
// 配色（走项目 Palette）与尺寸（圆盘随 ComposerLayout.buttonHeight
// 30pt，参考为 36pt——几何按 30/36 等比缩放，见 SendFlightGeometry）。
// 不用 symbolEffect，不入符号动效登记册。

/// 参考实现的「已发送」配色：翠绿 #34D399。
/// 对勾与已发送圆盘都用它——项目主题色里没有这一档，
/// 且这段是本动效的语义色（成功），不随主题漂移。
enum SendFlightPalette {
    static let sent = Color(.sRGB, red: 0x34 / 255, green: 0xD3 / 255, blue: 0x99 / 255, opacity: 1)
}

/// 起飞相位（参考 SendStage）
enum SendFlightStage: Equatable {
    case ready, flying, sent
}

/// 参考实现的全部动效参数，一处集中、逐值对照
enum SendFlightMotion {
    /// 蓄力：easeOut 0.17s
    static let charge = Animation.easeOut(duration: 0.17)
    static let chargeHold: Double = 0.17
    /// 起飞瞬间蓄力回弹：spring 0.3 / 0.55
    static let chargeRelease = Animation.spring(response: 0.3, dampingFraction: 0.55)
    /// 飞行：timingCurve(0.32, 0.04, 0.24, 1) 0.72s
    static let flight = Animation.timingCurve(0.32, 0.04, 0.24, 1, duration: 0.72)
    /// 起飞 → 「已发送」对勾：间隔 0.07 + 0.25s，spring 0.34 / 0.56
    static let sentDelay: Double = 0.07 + 0.25
    static let sent = Animation.spring(response: 0.34, dampingFraction: 0.56)
    /// 对勾停留：参考 performSend 余段 0.36 + finishCycle 1.31 中
    /// 回位前的展示时间；发送键只需看清对勾，取参考 0.36+0.34
    /// （Delivered 描线时长）为停留
    static let sentHold: Double = 0.36 + 0.34
    /// 回位：spring 0.4 / 0.64（飞行进度无动画清零）
    static let dock = Animation.spring(response: 0.4, dampingFraction: 0.64)
    /// 圆盘相位换色：easeOut 0.24s
    static let plate = Animation.easeOut(duration: 0.24)
}

/// 飞行几何（参考 FlightPath，相对按钮中心的二次贝塞尔）。
/// 参考圆盘 36pt，本键 30pt：路径与位移按 30/36 等比缩放，
/// 飞出距离视觉占比与参考一致
enum SendFlightGeometry {
    static let referencePlate: CGFloat = 36
    static var scale: CGFloat {
        ComposerLayout.buttonHeight / referencePlate
    }
    static var control: CGPoint {
        CGPoint(x: 40 * scale, y: -46 * scale)
    }
    static var end: CGPoint {
        CGPoint(x: 52 * scale, y: -158 * scale)
    }

    static func point(_ t: CGFloat) -> CGPoint {
        let a = 2 * (1 - t) * t
        let b = t * t
        return CGPoint(
            x: a * control.x + b * end.x,
            y: a * control.y + b * end.y
        )
    }

    static func heading(_ t: CGFloat) -> CGFloat {
        let dx = 2 * (1 - t) * control.x + 2 * t * (end.x - control.x)
        let dy = 2 * (1 - t) * control.y + 2 * t * (end.y - control.y)
        return atan2(dy, dx)
    }
}

/// 发送键动效状态与编排（参考 performSend + dock 的发送键子集）。
/// 引用型、@Observable：编排 Task 跨视图刷新存活
@MainActor
@Observable
final class SendFlightDirector {
    private(set) var stage: SendFlightStage = .ready
    private(set) var charge: CGFloat = 0
    private(set) var flight: CGFloat = 0
    /// 触感触发计数（sensoryFeedback 的 trigger）
    private(set) var launches = 0

    /// 整段编排在跑（含蓄力段）：发送键在此期间保持圆盘、
    /// 不切麦克风／停止，且不再接受点按
    private(set) var inFlight = false

    @ObservationIgnored private var task: Task<Void, Never>?

    /// 起飞：蓄力 → 起飞 → 对勾 → 回位。
    ///
    /// 与参考的唯一时序差异：真正发送（`onSend`）在点按当帧
    /// 同步执行，不等 0.17s 蓄力——发送不被动画拖慢、也杜绝蓄
    /// 力窗口内的重复点按与草稿竞态；动画本身逐值不变。
    /// reduceMotion 时只发送、不播动画
    func launch(reduceMotion: Bool, onSend: () -> Void) {
        guard !inFlight else { return }
        onSend()
        guard !reduceMotion else { return }
        inFlight = true
        launches += 1
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                withAnimation(SendFlightMotion.charge) { self.charge = 1 }
                try await Self.nap(SendFlightMotion.chargeHold)

                withTransaction(Transaction(animation: nil)) {
                    self.stage = .flying
                }
                withAnimation(SendFlightMotion.chargeRelease) { self.charge = 0 }
                withAnimation(SendFlightMotion.flight) { self.flight = 1 }

                try await Self.nap(SendFlightMotion.sentDelay)
                withAnimation(SendFlightMotion.sent) { self.stage = .sent }

                try await Self.nap(SendFlightMotion.sentHold)
                self.dock()
            } catch {
                self.dock()
            }
        }
    }

    /// 回位（参考 dock）：飞行进度无动画清零、相位弹簧回 ready
    func dock() {
        withTransaction(Transaction(animation: nil)) { flight = 0 }
        withAnimation(SendFlightMotion.dock) {
            stage = .ready
            charge = 0
        }
        inFlight = false
        task = nil
    }

    func cancel() {
        task?.cancel()
    }

    private static func nap(_ seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}

/// 发送键字形层（参考 SendButton 的 plate 之外各层）：圆盘本体
/// 由调用方保留项目原样式，本视图只叠飞机／尾迹／涟漪／对勾
struct SendPaperPlaneGlyph: View {
    let stage: SendFlightStage
    let charge: CGFloat
    let flight: CGFloat
    /// 字形尺寸（随项目 FrameworkIcon 令牌）
    let glyphSize: CGFloat

    private var isReady: Bool { stage == .ready }
    private var isSent: Bool { stage == .sent }
    private var s: CGFloat { SendFlightGeometry.scale }

    var body: some View {
        ZStack {
            SendLaunchRipple(progress: flight)
            SendFlightTrail(progress: flight)
            restingPlane
            flyingPlane
            checkMark
        }
        .frame(
            width: ComposerLayout.buttonHeight,
            height: ComposerLayout.buttonHeight
        )
    }

    private var restingPlane: some View {
        Image(systemName: "paperplane.fill")
            .font(.system(size: glyphSize, weight: .semibold))
            .foregroundStyle(DesignTokens.onAccent)
            .rotationEffect(.degrees(isReady ? Double(-4 * charge) : -18))
            .scaleEffect(isReady ? 1 - 0.1 * charge : 0.4)
            .offset(
                x: isReady ? (-1 - 3.4 * charge) * s : -11 * s,
                y: isReady ? (1 + 3.4 * charge) * s : 11 * s
            )
            .opacity(isReady ? 1 : 0)
    }

    private var flyingPlane: some View {
        Image(systemName: "paperplane.fill")
            .font(.system(size: glyphSize, weight: .semibold))
            .foregroundStyle(DesignTokens.onAccent)
            .shadow(color: DesignTokens.accent.opacity(0.9), radius: 6, x: 0, y: 0)
            .offset(x: -1 * s, y: 1 * s)
            .modifier(SendPlaneFlight(progress: flight))
            .allowsHitTesting(false)
    }

    private var checkMark: some View {
        Image(systemName: "checkmark")
            .font(.system(size: glyphSize, weight: .heavy))
            .foregroundStyle(SendFlightPalette.sent)
            .scaleEffect(isSent ? 1 : 0.2)
            .rotationEffect(.degrees(isSent ? 0 : -30))
            .opacity(isSent ? 1 : 0)
    }
}

// MARK: - 飞行 Animatable（参考 PlaneFlight / FlightTrail / LaunchRipple，逐值照抄）

struct SendPlaneFlight: ViewModifier, Animatable {
    nonisolated var progress: CGFloat
    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let p = min(max(progress, 0), 1)
        let point = SendFlightGeometry.point(p)
        let turn = SendFlightGeometry.heading(p) + .pi / 4
        let lift = 1 + 0.2 * sin(p * .pi) - 0.38 * p
        let fade: CGFloat = p <= 0.001 ? 0 : (p < 0.6 ? 1 : max(0, 1 - (p - 0.6) / 0.4))
        return content
            .rotationEffect(.radians(Double(turn)))
            .scaleEffect(lift)
            .offset(x: point.x, y: point.y)
            .opacity(Double(fade))
    }
}

private struct SendTrailShape: Shape {
    func path(in rect: CGRect) -> Path {
        let origin = CGPoint(x: rect.midX, y: rect.midY)
        let control = SendFlightGeometry.control
        let end = SendFlightGeometry.end
        var path = Path()
        path.move(to: origin)
        path.addQuadCurve(
            to: CGPoint(x: origin.x + end.x, y: origin.y + end.y),
            control: CGPoint(x: origin.x + control.x, y: origin.y + control.y)
        )
        return path
    }
}

struct SendFlightTrail: View, Animatable {
    nonisolated var progress: CGFloat
    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let p = min(max(progress, 0), 1)
        let head = max(0, p - 0.07)
        let tail = max(0, p - 0.46)
        let alpha: CGFloat = p <= 0.001 ? 0 : min(1, (1 - p) * 2.4)
        return SendTrailShape()
            .trim(from: tail, to: head)
            .stroke(
                DesignTokens.accent.opacity(0.75),
                style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1.5, 5])
            )
            .opacity(Double(alpha))
            .allowsHitTesting(false)
    }
}

struct SendLaunchRipple: View, Animatable {
    nonisolated var progress: CGFloat
    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let p = min(max(progress, 0), 1)
        let alpha: CGFloat = p <= 0.001 ? 0 : (1 - p) * 0.55
        return Circle()
            .stroke(DesignTokens.accent, lineWidth: 1.2)
            .scaleEffect(1 + 0.85 * p)
            .opacity(Double(alpha))
            .allowsHitTesting(false)
    }
}
