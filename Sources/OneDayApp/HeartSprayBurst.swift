import OneDayDesign
import SwiftUI

// MARK: - 红心粒子喷射点赞反馈（Heart Particle Spray Burst）
//
// 参考实现：stringers.io「Heart Particle Spray Burst」
// （heart-particle-spray-burst.swift，真机 60fps 实录）。
// 取其点赞瞬间的四层：心形弹出（pop）、环形涟漪（ring）、
// 背后柔光（glow）、26 颗粒子扇形向上喷射（18 心＋8 点）。
// 参考里的自动循环、胶囊计数器滚字、取消点赞的回缩不接
// （项目点赞钮已有自家计数与取消逻辑）。
//
// 参数纪律：粒子数、阻力、扇形角、速度/寿命/尺寸区间、
// 摆动、重力、上浮、生长/收缩曲线、pop/ring/glow 公式与
// 心形贝塞尔逐值照抄参考；尺寸单位 u 由参考的「240pt 画
// 布」换成「点赞钮字形 10.2u ≈ 实际心形半宽」，配色走项
// 目 Palette。系统「减少动态效果」开启时整层不画。

enum HeartSprayMotion {
    /// 粒子寿命上限（参考 burst 存活 2.6s）
    static let burstLife: Double = 2.6
    /// 涟漪 0.55s、柔光 1.2s
    static let ringLife: Double = 0.55
    static let glowLife: Double = 1.2
    static let count = 26
    static let dotFrom = 18
    static let drag = 3.3
    /// 参考心形半宽 10.2u
    static let referenceHeartHalf: CGFloat = 10.2
}

/// 参考 SeededRNG（xorshift），确定性：同一次点赞每帧粒子一致
struct HeartSpraySeededRNG {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 | 1 }
    mutating func next() -> Double {
        s ^= s << 13; s ^= s >> 7; s ^= s << 17
        return Double(s % 1_000_000) / 1_000_000.0
    }
    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
}

enum HeartSprayMath {
    @inline(__always) static func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }
    @inline(__always) static func easeOut(_ x: Double) -> Double {
        let c = clamp01(x); return 1 - pow(1 - c, 3)
    }
    @inline(__always) static func smooth(_ x: Double) -> Double {
        let c = clamp01(x); return c * c * (3 - 2 * c)
    }

    /// 参考 heartPath：单位心形（半宽 1）平移/旋转/缩放
    static func heartPath(center: CGPoint, half r: CGFloat, rotation: CGFloat = 0) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0.92))
        p.addCurve(to: CGPoint(x: -1, y: -0.22), control1: CGPoint(x: -0.32, y: 0.62), control2: CGPoint(x: -1, y: 0.22))
        p.addCurve(to: CGPoint(x: -0.5, y: -0.8), control1: CGPoint(x: -1, y: -0.56), control2: CGPoint(x: -0.8, y: -0.8))
        p.addCurve(to: CGPoint(x: 0, y: -0.5), control1: CGPoint(x: -0.27, y: -0.8), control2: CGPoint(x: -0.08, y: -0.68))
        p.addCurve(to: CGPoint(x: 0.5, y: -0.8), control1: CGPoint(x: 0.08, y: -0.68), control2: CGPoint(x: 0.27, y: -0.8))
        p.addCurve(to: CGPoint(x: 1, y: -0.22), control1: CGPoint(x: 0.8, y: -0.8), control2: CGPoint(x: 1, y: -0.56))
        p.addCurve(to: CGPoint(x: 0, y: 0.92), control1: CGPoint(x: 1, y: 0.22), control2: CGPoint(x: 0.32, y: 0.62))
        p.closeSubpath()
        let tf = CGAffineTransform(translationX: center.x, y: center.y)
            .rotated(by: rotation)
            .scaledBy(x: r, y: r)
        return p.applying(tf)
    }

    /// 参考心形 pop：1 + 0.42·e^(−6.5t)·sin(17t)
    static func pop(_ dt: Double) -> Double {
        1 + 0.42 * exp(-dt * 6.5) * sin(dt * 17)
    }
}

/// 粒子喷射层：叠在点赞心形上（心形中心＝本层中心），由
/// `bursts`（每次点赞的起爆时刻）驱动；无存活喷射时停帧
struct HeartSprayBurstLayer: View {
    /// 起爆时刻（timeIntervalSinceReferenceDate）
    let bursts: [Double]
    /// 实际心形字形半宽（pt），据此换算参考单位 u
    let heartHalfWidth: CGFloat

    private var coral: Color { DesignTokens.cardSurface }
    private var red: Color { DesignTokens.accent }
    private var deep: Color { DesignTokens.accent }

    var body: some View {
        TimelineView(.animation(paused: !hasLiveBurst(at: Date()))) { tl in
            Canvas(rendersAsynchronously: false) { ctx, size in
                draw(&ctx, size: size, now: tl.date.timeIntervalSinceReferenceDate)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func hasLiveBurst(at date: Date) -> Bool {
        let now = date.timeIntervalSinceReferenceDate
        return bursts.contains { now - $0 < HeartSprayMotion.burstLife }
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, now: Double) {
        let u = heartHalfWidth / HeartSprayMotion.referenceHeartHalf
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        guard let latest = bursts.last else { return }
        let dt = now - latest

        // 柔光（参考 soft glow：e^(−3.4t)·0.5，半径 58→118u）
        if dt >= 0, dt < HeartSprayMotion.glowLife {
            let g = exp(-dt * 3.4) * 0.5
            let R = (58 + 60 * HeartSprayMath.easeOut(dt / 0.6)) * u
            let rect = CGRect(x: c.x - R, y: c.y - R, width: 2 * R, height: 2 * R)
            ctx.fill(Path(ellipseIn: rect), with: .radialGradient(
                Gradient(colors: [red.opacity(g), red.opacity(g * 0.25), red.opacity(0)]),
                center: c, startRadius: 0, endRadius: R
            ))
        }

        // 粒子（参考在心形之下、胶囊之上；起点上移 4u）
        for start in bursts where now - start >= 0 && now - start < HeartSprayMotion.burstLife {
            drawBurst(
                &ctx, origin: CGPoint(x: c.x, y: c.y - 4 * u), u: u,
                age: now - start,
                seed: UInt64(max(0, start * 1000).truncatingRemainder(dividingBy: 1e12)) &+ 77
            )
        }

        // 环形涟漪（参考 ring ripple：半径 9→26u、线宽 2.9→0.3u）
        if dt >= 0, dt < HeartSprayMotion.ringLife {
            let p = HeartSprayMath.easeOut(dt / HeartSprayMotion.ringLife)
            let rr = (9 + 17 * p) * u
            ctx.stroke(
                Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                with: .color(coral.opacity(0.7 * (1 - p))),
                lineWidth: (2.6 * (1 - p) + 0.3) * u
            )
        }
    }

    /// 参考 drawBurst，逐值照抄
    private func drawBurst(
        _ ctx: inout GraphicsContext, origin: CGPoint, u: CGFloat,
        age: Double, seed: UInt64
    ) {
        var rng = HeartSpraySeededRNG(seed)
        let drag = HeartSprayMotion.drag
        for i in 0..<HeartSprayMotion.count {
            let isDot = i >= HeartSprayMotion.dotFrom
            // 扇形向上喷射
            let ang = rng.range(-0.95, 0.95) + rng.range(-0.2, 0.2)
            let speed = isDot ? rng.range(150, 365) : rng.range(135, 335)
            let delay = rng.range(0, 0.09)
            let life = isDot ? rng.range(0.9, 1.7) : rng.range(1.25, 2.15)
            let base = isDot ? rng.range(0.9, 1.6) : rng.range(3.2, 7.6)
            let rot0 = rng.range(-0.45, 0.45)
            let wobF = rng.range(2.0, 4.5)
            let wobP = rng.range(0, 6.28)
            let swayA = rng.range(2, 7)
            let tint = rng.next()
            let grav = rng.range(10, 34)

            let a = age - delay
            if a <= 0 || a >= life { continue }
            let e = 1 - exp(-drag * a)
            let vx = sin(ang) * speed, vy = -cos(ang) * speed
            var x = vx / drag * e
            var y = vy / drag * e + grav * (a / drag - e / (drag * drag)) * drag
            x += sin(a * wobF + wobP) * swayA * HeartSprayMath.smooth(a / 0.8)
            y -= 6 * a // 轻微上浮
            let p = a / life
            // 尺寸：快速弹出，随后缓慢收缩成小点
            let grow = HeartSprayMath.easeOut(a / 0.10)
            let shrink = isDot ? (1 - 0.6 * p) : max(0.12, pow(1 - p, 1.15))
            let r = base * grow * shrink * u
            let alpha = min(1, (1 - p) * 3.2) * (isDot ? 0.85 : 1)
            let pos = CGPoint(x: origin.x + x * u, y: origin.y + y * u)
            let col = tint < 0.34 ? coral : (tint < 0.8 ? red : deep)

            if isDot || r < 1.1 * u {
                let rr = max(r, 0.55 * u)
                ctx.fill(
                    Path(ellipseIn: CGRect(x: pos.x - rr, y: pos.y - rr, width: rr * 2, height: rr * 2)),
                    with: .color(col.opacity(alpha))
                )
            } else {
                let rot = rot0 + sin(a * wobF * 0.8 + wobP) * 0.22
                let hp = HeartSprayMath.heartPath(center: pos, half: r, rotation: rot)
                ctx.fill(hp, with: .color(col.opacity(alpha)))
                if r > 3 * u {
                    let hl = CGRect(x: pos.x - r * 0.6, y: pos.y - r * 0.55, width: r * 0.4, height: r * 0.4)
                    ctx.fill(Path(ellipseIn: hl), with: .color(DesignTokens.highlightWhite.opacity(0.2 * alpha)))
                }
            }
        }
    }
}

/// 心形弹出（参考 pop：1 + 0.42·e^(−6.5t)·sin(17t)，时间函数驱动）
struct HeartSprayPop: ViewModifier {
    let burstAt: Double?

    func body(content: Content) -> some View {
        TimelineView(.animation(paused: !isLive(Date()))) { tl in
            content.scaleEffect(scale(at: tl.date))
        }
    }

    private func isLive(_ date: Date) -> Bool {
        guard let burstAt else { return false }
        return date.timeIntervalSinceReferenceDate - burstAt < 1.2
    }

    private func scale(at date: Date) -> CGFloat {
        guard let burstAt else { return 1 }
        let dt = date.timeIntervalSinceReferenceDate - burstAt
        guard dt >= 0, dt < 1.2 else { return 1 }
        // 参考填色生长：0.35 + 0.65·easeOut(t/0.14)，乘 pop
        let grow = 0.35 + 0.65 * HeartSprayMath.easeOut(dt / 0.14)
        return CGFloat(grow * HeartSprayMath.pop(dt))
    }
}
