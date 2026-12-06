import SwiftUI
import MetalKit
import OneDayCore
import OneDayDesign

// MARK: - 登录成功微粒聚环揭晓
//
// 移植自 stringers.io 参考实现 Particle Ring Wellbeing Score Reveal
// （真机 60fps 实录）：https://stringers.io/motion/code/swiftui/particle-ring-score-reveal.swift
// 效果实录：https://stringers.io/motion/videos/swiftui/particle-ring-score-reveal.mp4?v=3
// 实录逐帧已核：微粒罐沉降 → 升起聚环 → 绿雾球 ＋ 数字 98→78，循环 5.33s。
//
// 完整保留的参数（与参考实现逐值一致）：
//   时间轴 riseStart 0.55；merge 1.45–2.05；green 2.05–2.70；
//   数字窗 2.60–3.45、98→78、缓动 1-(1-np)^3.2；reset 4.70；循环 5.3333s；
//   自旋 1.55*pow(d,1.8)；环半径 0.245W、环厚 0.068W；微粒 38 颗、五色盘
//   （红×3/黄×3/橙×2/蓝×1/绿×1 权重）、沉降 1500 次迭代；
//   上升 0.78s easeIO、回落 0.34s；模糊 m*0.8+g²*26、缩放 1+g*0.42；
//   绿雾球 Metal fbm 着色器原文、orbScale lerp(0.70,1.0,sstep(2.1,3.0))；
//   罐体 0.56W×0.80W、圆角 0.47W。
//
// 相对参考实现的改动（均有原因）：
//   1. 循环 → 单次：时间冻结在 3.6s（数字窗结束＋0.15s），停留 0.7s 后回调完成。
//   2. 全局启动时钟 → 每次揭晓的时钟（onAppear 复位）：参考的 Metal 球读全局
//      时钟，登录发生在启动后任意时刻时相位会错乱，故改为按次计时。
//   3. 数字 98→78（肠道健康分）→ 绿色对勾：登录成功没有分数指标，不编新
//      指标；对勾沿用同一数字窗 2.60–3.45 与同一缓动/模糊/缩放参数。
//   4. 演示外框（返回键、"Part 2"、标题、副文案）不移植；拖拽/点按涟漪
//      交互去掉，点按改为跳过（可跳过、不卡登录）。
//   5. 深色模式：舞台底色由参考浅灰改为深底（罐体仍为白色，微粒/雾球不变）。
//   6. 类型名前缀 LoginReveal*，避免与工程内通用名冲突；其余实现逐行同参考。

// MARK: - Shared clock / timeline

@inline(__always) func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }
@inline(__always) func sstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = clamp01((x - a) / (b - a)); return t * t * (3 - 2 * t)
}
@inline(__always) func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
@inline(__always) func easeIO(_ x: Double) -> Double {
    x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
}

enum LoginRevealTL {
    // 参考循环时长 5.3333s（留档）；本实现单次播放，见 freezeT
    static let kLoop: Double = 5.3333
    static let riseStart = 0.55
    static let mergeA = 1.45, mergeB = 2.05
    static let greenA = 2.05, greenB = 2.70
    static let numA = 2.60, numB = 3.45
    static let resetA = 4.70
    /// 单次播放冻结帧：数字落定窗结束（3.45）后留 0.15s 收尾
    static let freezeT = 3.6
    /// 冻结帧停留时长，之后回调完成
    static let holdDuration = 0.7
    static var completeAt: Double { freezeT + holdDuration }

    // 单次播放时钟：首次读取时启动，onAppear 时复位（重复登录可重播）
    nonisolated(unsafe) private static var t0 = CACurrentMediaTime()
    nonisolated(unsafe) private static var started = false
    static func reset() { t0 = CACurrentMediaTime(); started = true }
    static func now() -> Double {
        if !started { started = true; t0 = CACurrentMediaTime() }
        return CACurrentMediaTime() - t0
    }
    /// 单次播放时间：到达冻结帧后保持末帧，不进入 reset 回落
    static func playT(_ elapsed: Double) -> Double { min(elapsed, freezeT) }

    static func spin(_ t: Double) -> Double {
        let d = max(0, t - riseStart)
        return 1.55 * pow(d, 1.8)
    }
    static func merge(_ t: Double) -> Double { t >= resetA ? 0 : sstep(mergeA, mergeB, t) }
    static func green(_ t: Double) -> Double { t >= resetA ? 0 : sstep(greenA, greenB, t) }
    static func orbAlpha(_ t: Double) -> Double {
        sstep(2.2, 2.85, t) * (1 - sstep(resetA, resetA + 0.36, t))
    }
    static func orbScale(_ t: Double) -> Double {
        lerp(0.70, 1.0, sstep(2.1, 3.0, t)) + 0.14 * sstep(resetA, resetA + 0.4, t)
    }
    static func jarAlpha(_ t: Double) -> Double {
        t > 2.5 ? sstep(resetA, resetA + 0.3, t) : 1 - sstep(0.72, 1.2, t)
    }
    /// seconds since the reset phase started (continuous through the loop wrap)
    static func resetTau(_ t: Double) -> Double { t >= resetA ? t - resetA : t + (kLoop - resetA) }
}

// MARK: - Interaction state (plain shared object, read every frame)

final class LoginRevealInter {
    nonisolated(unsafe) static let shared = LoginRevealInter()
    var pos = CGPoint.zero
    var active = false
    var downT = -100.0
    var upT = -100.0
    var tapT = -100.0
    var tapPos = CGPoint.zero
    var rot = CGSize.zero
    var rotBase = CGSize.zero

    func strength(_ now: Double) -> Double {
        if active { return clamp01((now - downT) / 0.14) }
        return exp(-(now - upT) * 5.0) * clamp01((upT - downT) / 0.14)
    }
    func pulse(_ now: Double) -> Double {
        let d = now - tapT
        return d < 0 ? 0 : exp(-d * 3.2)
    }
}

// MARK: - Particles

struct RNG {
    var s: UInt64
    mutating func next() -> Double {
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return Double((s >> 33) & 0xFFFFFF) / Double(0x1000000)
    }
}

struct LoginRevealChip {
    var pile: CGPoint = .zero      // in units of screen width, relative to jar centre
    var pileRot = 0.0
    var isCircle = false
    var len = 0.0                  // units of W
    var thick = 0.0
    var rgb: (Double, Double, Double) = (1, 0, 0)
    var rho0 = 0.0, phi0 = 0.0
    var ringAngle = 0.0
    var ringJit = 0.0
    var riseDelay = 0.0
    var dropDelay = 0.0
    var seed = 0.0
}

final class LoginRevealChipField {
    nonisolated(unsafe) static let shared = LoginRevealChipField()
    var chips: [LoginRevealChip] = []
    let ringR = 0.245
    let ringThick = 0.068

    init() {
        var rng = RNG(s: 0xC0FFEE1234)
        let palette: [(Double, Double, Double)] = [
            (0.89, 0.27, 0.21), (0.89, 0.27, 0.21), (0.89, 0.27, 0.21),   // red
            (0.95, 0.73, 0.18), (0.95, 0.73, 0.18), (0.95, 0.73, 0.18),   // yellow
            (0.94, 0.53, 0.17), (0.94, 0.53, 0.17),                       // orange
            (0.25, 0.56, 0.86),                                           // blue
            (0.29, 0.68, 0.44)                                            // green
        ]
        let n = 38
        var p = [CGPoint](), prev = [CGPoint](), rad = [Double]()
        for i in 0..<n {
            var c = LoginRevealChip()
            c.isCircle = rng.next() < 0.36
            if c.isCircle {
                c.thick = 0.034 + rng.next() * 0.012; c.len = c.thick
                rad.append(c.thick * 0.56)
            } else {
                c.thick = 0.034 + rng.next() * 0.008
                c.len = 0.062 + rng.next() * 0.03
                rad.append(0.031)
            }
            c.rgb = palette[Int(rng.next() * Double(palette.count)) % palette.count]
            c.pileRot = (rng.next() - 0.5) * Double.pi * 1.6
            c.ringJit = (rng.next() - 0.5) * 0.05
            c.seed = rng.next()
            chips.append(c)
            let col = i % 5, row = i / 5
            let pt = CGPoint(x: (Double(col) - 2) * 0.07 + (rng.next() - 0.5) * 0.02,
                             y: 0.18 - Double(row) * 0.068)
            p.append(pt); prev.append(pt)
        }
        // tiny position-based settle inside the rounded jar
        let hx = 0.262, hy = 0.382, R = 0.25
        for _ in 0..<1500 {
            for i in 0..<n {
                let vx = (p[i].x - prev[i].x) * 0.95, vy = (p[i].y - prev[i].y) * 0.95
                prev[i] = p[i]
                p[i].x += vx; p[i].y += vy + 0.0005
            }
            for _ in 0..<3 {
                for i in 0..<n {
                    for j in (i + 1)..<max(i + 1, n) {
                        let dx = p[j].x - p[i].x, dy = p[j].y - p[i].y
                        let d = max(1e-6, (dx * dx + dy * dy).squareRoot())
                        let m = rad[i] + rad[j]
                        if d < m {
                            let k = (m - d) * 0.5 / d
                            p[i].x -= dx * k; p[i].y -= dy * k
                            p[j].x += dx * k; p[j].y += dy * k
                        }
                    }
                    let qx = abs(p[i].x) - (hx - R), qy = abs(p[i].y) - (hy - R)
                    let mx = max(qx, 0), my = max(qy, 0)
                    let l = (mx * mx + my * my).squareRoot()
                    let pen = l - R + rad[i]
                    if pen > 0, l > 1e-6 {
                        p[i].x -= (mx / l) * pen * (p[i].x < 0 ? -1 : 1)
                        p[i].y -= (my / l) * pen * (p[i].y < 0 ? -1 : 1)
                    }
                }
            }
        }
        for i in 0..<n {
            chips[i].pile = p[i]
            chips[i].rho0 = (p[i].x * p[i].x + p[i].y * p[i].y).squareRoot()
            chips[i].phi0 = atan2(p[i].y, p[i].x)
        }
        // unfurl: order by angle around the centre, then spread over the full circle
        let order = (0..<n).sorted { chips[$0].phi0 < chips[$1].phi0 }
        for (rank, i) in order.enumerated() {
            let u = (Double(rank) + 0.5) / Double(n)
            chips[i].ringAngle = Double.pi / 2 + (u - 0.5) * 2 * Double.pi
        }
        // top of pile leaves first; bottom of pile lands first
        let byY = (0..<n).sorted { chips[$0].pile.y < chips[$1].pile.y }
        for (rank, i) in byY.enumerated() {
            let u = Double(rank) / Double(n - 1)
            chips[i].riseDelay = u * 0.22 + chips[i].seed * 0.06
            chips[i].dropDelay = (1 - u) * 0.20 + chips[i].seed * 0.07
        }
        // shuffle draw order so colours overlap irregularly in the ring
        var idx = Array(0..<n)
        for i in stride(from: n - 1, to: 0, by: -1) {
            let j = Int(rng.next() * Double(i + 1)) % (i + 1)
            idx.swapAt(i, j)
        }
        chips = idx.map { chips[$0] }
    }

    func draw(_ ctx: inout GraphicsContext, center c: CGPoint, W: Double, t: Double, now: Double) {
        let inter = LoginRevealInter.shared
        let m = LoginRevealTL.merge(t), g = LoginRevealTL.green(t), spin = LoginRevealTL.spin(t)
        let tau = LoginRevealTL.resetTau(t)
        let inRing = t >= LoginRevealTL.riseStart && t < LoginRevealTL.resetA
        let n = Double(chips.count)
        let touchK = inter.strength(now)
        let pulse = inter.pulse(now), pd = now - inter.tapT
        let gcol = (0.40, 0.78, 0.58)

        for ch in chips {
            var x = 0.0, y = 0.0, rot = ch.pileRot, alpha = 1.0
            var rho = ch.rho0, phi = ch.phi0, s = 0.0
            if inRing {
                s = easeIO(clamp01((t - LoginRevealTL.riseStart - ch.riseDelay) / 0.78))
                let phi1 = ch.ringAngle + spin
                let rho1 = ringR + ch.ringJit * (1 - m)
                phi = lerp(ch.phi0, phi1, s)
                rho = lerp(ch.rho0, rho1, s) - sin(s * Double.pi) * 0.05 * (0.4 + ch.seed)
                x = cos(phi) * rho * W; y = sin(phi) * rho * W
                rot = lerp(ch.pileRot, phi + Double.pi / 2, s)
            } else {
                let p = (tau - ch.dropDelay) / 0.34
                if p <= 0 { continue }
                x = ch.pile.x * W; y = ch.pile.y * W
                if p < 1 {
                    y -= (1 - p * p) * 0.48 * W
                    rot += (1 - p) * (ch.seed - 0.5) * 3.0
                } else {
                    let q = tau - ch.dropDelay - 0.34
                    y -= 0.016 * W * exp(-q * 11) * abs(sin(q * 17))
                }
                alpha = clamp01(p * 5)
            }
            // interaction: finger repels, tap sends a ripple
            var px = c.x + x, py = c.y + y
            if touchK > 0.001 {
                let dx = px - inter.pos.x, dy = py - inter.pos.y
                let d = max(1, (dx * dx + dy * dy).squareRoot())
                let f = exp(-pow(d / (0.22 * W), 2)) * 0.11 * W * touchK
                px += dx / d * f; py += dy / d * f
            }
            if pulse > 0.01 {
                let dx = px - inter.tapPos.x, dy = py - inter.tapPos.y
                let d = max(1, (dx * dx + dy * dy).squareRoot())
                let f = sin(pd * 16 - d / W * 9) * pulse * 0.035 * W * exp(-d / (0.6 * W))
                px += dx / d * f; py += dy / d * f
            }
            let col = Color(red: lerp(ch.rgb.0, gcol.0, g), green: lerp(ch.rgb.1, gcol.1, g),
                            blue: lerp(ch.rgb.2, gcol.2, g)).opacity(alpha)

            if m > 0.0001 {
                let ox = px - (c.x + x), oy = py - (c.y + y)
                let half0 = max(0.002, (ch.len - ch.thick) * 0.5 / max(0.05, rho))
                let half = lerp(half0, Double.pi / n * 2.6, m)
                let lw = lerp(ch.thick, ringThick * (0.92 + 0.16 * ch.seed), m) * W
                var path = Path()
                path.addArc(center: CGPoint(x: c.x + ox, y: c.y + oy), radius: rho * W,
                            startAngle: .radians(phi - half), endAngle: .radians(phi + half), clockwise: false)
                ctx.stroke(path, with: .color(col), style: StrokeStyle(lineWidth: lw, lineCap: .round))
            } else {
                let L = ch.len * W, T = ch.thick * W
                let cr = ch.isCircle ? T / 2 : T * lerp(0.26, 0.5, sstep(0.55, 1, s))
                var cc = ctx
                cc.translateBy(x: px, y: py)
                cc.rotate(by: .radians(rot))
                let rect = CGRect(x: -L / 2, y: -T / 2, width: L, height: T)
                cc.fill(Path(roundedRect: rect, cornerRadius: cr, style: .continuous), with: .color(col))
            }
        }
    }
}

// MARK: - Metal orb

let loginRevealOrbShaderSrc = """
#include <metal_stdlib>
using namespace metal;

struct VOut { float4 pos [[position]]; float2 uv; };

vertex VOut vmain(uint vid [[vertex_id]]) {
    float2 p = float2(float((vid << 1) & 2), float(vid & 2));
    VOut o; o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0); o.uv = p * 2.0 - 1.0; return o;
}

struct U { float4 a; float4 b; };   // a: time, pulse, alpha, scale   b: rot.xy, pulseAge, 0

static float hash3(float3 p) {
    p = fract(p * 0.3183099 + 0.1); p *= 17.0;
    return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}
static float vnoise(float3 x) {
    float3 i = floor(x); float3 f = fract(x); f = f * f * (3.0 - 2.0 * f);
    return mix(mix(mix(hash3(i), hash3(i + float3(1,0,0)), f.x),
                   mix(hash3(i + float3(0,1,0)), hash3(i + float3(1,1,0)), f.x), f.y),
               mix(mix(hash3(i + float3(0,0,1)), hash3(i + float3(1,0,1)), f.x),
                   mix(hash3(i + float3(0,1,1)), hash3(i + float3(1,1,1)), f.x), f.y), f.z);
}
static float fbm(float3 p, int oct) {
    float a = 0.5, s = 0.0, n = 0.0;
    for (int i = 0; i < oct; i++) { s += a * vnoise(p); n += a; p = p * 2.03 + float3(11.3, 4.7, 7.1); a *= 0.5; }
    return s / n;
}
static float2 wisp(float3 p, float t) {
    float3 q = p * float3(1.25, 3.0, 1.25);
    float3 w = float3(fbm(q * 0.8 + float3(0.0, t * 0.10, 0.0), 2),
                      fbm(q * 0.8 + float3(13.1, 0.0, t * 0.08), 2),
                      fbm(q * 0.8 + float3(-7.7, 5.2, -t * 0.06), 2));
    q += (w - 0.5) * 1.9;
    float n1 = fbm(q * 1.35 + float3(t * 0.04, 0.0, 0.0), 4);
    float f1 = pow(1.0 - fabs(2.0 * n1 - 1.0), 9.0);
    float n2 = fbm(q * 2.5 + 9.0, 3);
    float f2 = pow(1.0 - fabs(2.0 * n2 - 1.0), 14.0);
    float cloud = smoothstep(0.38, 0.72, w.x);
    return float2(max(f1, f2 * 0.65) * (0.35 + 0.65 * smoothstep(0.3, 0.65, w.y)), cloud);
}
static float3 rotYX(float3 p, float ay, float ax) {
    float c = cos(ay), s = sin(ay);
    p = float3(c * p.x + s * p.z, p.y, -s * p.x + c * p.z);
    c = cos(ax); s = sin(ax);
    return float3(p.x, c * p.y - s * p.z, s * p.y + c * p.z);
}

fragment float4 fmain(VOut in [[stage_in]], constant U &u [[buffer(0)]]) {
    float t = u.a.x, pulse = u.a.y, alphaK = u.a.z, scale = u.a.w;
    float2 uv = in.uv * 1.3 / scale;
    uv.y = -uv.y;
    float r0 = length(uv);
    uv *= 1.0 + pulse * 0.07 * sin(r0 * 9.0 - u.b.z * 15.0);
    float ang = atan2(uv.y, uv.x);
    float edge = 1.0 + 0.022 * sin(ang * 3.0 + t * 0.9) + 0.014 * sin(ang * 5.0 - t * 1.4)
               + 0.010 * sin(ang * 9.0 + t * 2.1);
    float2 sp = uv / edge;
    float rr = length(sp);
    if (rr > 1.2) return float4(0.0);
    float z = sqrt(max(1.0 - rr * rr, 0.0));
    float ay = t * 0.62 + u.b.x, ax = 0.32 + u.b.y;
    float3 pf = rotYX(float3(sp, z), ay, ax);
    float3 pb = rotYX(float3(sp, -z), ay, ax);
    float2 a = wisp(pf, t);
    float2 b = wisp(pb + 5.0, t);
    float limb = pow(1.0 - z, 1.15);
    float fil = a.x * (0.50 + 0.80 * limb) + b.x * 0.40 * (0.35 + 0.65 * limb);
    float cloud = (a.y * 0.55 + b.y * 0.35) * (0.10 + 0.55 * limb);
    float rimN = 0.25 + 0.75 * fbm(float3(cos(ang) * 1.6, sin(ang) * 1.6, t * 0.25) + 3.0, 2);
    float rim = exp(-pow((rr - 0.945) / 0.06, 2.0)) * rimN;
    float inside = smoothstep(1.08, 0.90, rr);
    float alpha = inside * (0.07 + cloud * 0.40 + fil * 0.66 + rim * 0.40);
    alpha = clamp(alpha, 0.0, 0.92) * alphaK;
    float3 mint = float3(0.60, 0.86, 0.71);
    float3 deep = float3(0.20, 0.60, 0.40);
    float3 col = mix(mint, deep, clamp(fil * 1.1 + rim * 0.25, 0.0, 1.0));
    return float4(col * alpha, alpha);
}
"""

final class LoginRevealOrbRenderer: NSObject, MTKViewDelegate {
    var pipeline: MTLRenderPipelineState?
    var queue: MTLCommandQueue?

    init(device: MTLDevice, format: MTLPixelFormat) {
        super.init()
        queue = device.makeCommandQueue()
        do {
            let lib = try device.makeLibrary(source: loginRevealOrbShaderSrc, options: nil)
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: "vmain")
            d.fragmentFunction = lib.makeFunction(name: "fmain")
            let att = d.colorAttachments[0]!
            att.pixelFormat = format
            att.isBlendingEnabled = true
            att.sourceRGBBlendFactor = .one
            att.sourceAlphaBlendFactor = .one
            att.destinationRGBBlendFactor = .oneMinusSourceAlpha
            att.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipeline = try device.makeRenderPipelineState(descriptor: d)
        } catch {
            print("ORB shader error: \(error)")
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let pipeline, let queue,
              let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let cmd = queue.makeCommandBuffer() else { return }
        let now = LoginRevealTL.now(), t = LoginRevealTL.playT(now)
        let inter = LoginRevealInter.shared
        let alpha = LoginRevealTL.orbAlpha(t)
        var u: [Float] = [
            Float(t), Float(inter.pulse(now)), Float(alpha), Float(LoginRevealTL.orbScale(t) * (1 + 0.05 * inter.pulse(now))),
            Float(inter.rot.width), Float(inter.rot.height), Float(now - inter.tapT), 0
        ]
        if let enc = cmd.makeRenderCommandEncoder(descriptor: pass) {
            if alpha > 0.001 {
                enc.setRenderPipelineState(pipeline)
                enc.setFragmentBytes(&u, length: MemoryLayout<Float>.stride * 8, index: 0)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            enc.endEncoding()
        }
        cmd.present(drawable)
        cmd.commit()
    }
}

struct LoginRevealOrbView: UIViewRepresentable {
    func makeCoordinator() -> Holder { Holder() }
    final class Holder { var renderer: LoginRevealOrbRenderer? }

    func makeUIView(context: Context) -> MTKView {
        let v = MTKView()
        v.isOpaque = false
        v.backgroundColor = .clear
        v.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        v.colorPixelFormat = .bgra8Unorm
        v.preferredFramesPerSecond = 60
        v.isUserInteractionEnabled = false
        v.contentScaleFactor = 2
        if let dev = MTLCreateSystemDefaultDevice() {
            v.device = dev
            let r = LoginRevealOrbRenderer(device: dev, format: v.colorPixelFormat)
            context.coordinator.renderer = r
            v.delegate = r
        }
        return v
    }
    func updateUIView(_ uiView: MTKView, context: Context) {}
}


struct LoginRevealJarShape: View {
    let w: Double, h: Double
    var front = false
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: w * 0.47, style: .continuous)
        if front {
            ZStack {
                shape.fill(LinearGradient(stops: [
                    .init(color: DesignTokens.highlightWhite.opacity(0.55), location: 0),
                    .init(color: DesignTokens.highlightWhite.opacity(0.0), location: 0.55),
                    .init(color: DesignTokens.highlightWhite.opacity(0.0), location: 0.86),
                    .init(color: DesignTokens.highlightWhite.opacity(0.75), location: 1)], startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(LinearGradient(colors: [DesignTokens.highlightWhite, DesignTokens.highlightWhite.opacity(0.5)],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 2.5)
                    .blur(radius: 1.2)
            }
            .frame(width: w, height: h)
        } else {
            ZStack {
                shape.fill(DesignTokens.highlightWhite)
                    .shadow(color: DesignTokens.shadowBase.opacity(0.10), radius: 22, x: 0, y: 14)
                    .shadow(color: DesignTokens.shadowBase.opacity(0.05), radius: 3, x: 0, y: 1)
                shape.fill(LinearGradient(stops: [
                    .init(color: Color(white: 0.985), location: 0),
                    .init(color: Color(white: 0.965), location: 0.5),
                    .init(color: Color(white: 0.925), location: 1)], startPoint: .top, endPoint: .bottom))
                shape.fill(RadialGradient(colors: [DesignTokens.highlightWhite.opacity(0.9), DesignTokens.highlightWhite.opacity(0)],
                                          center: UnitPoint(x: 0.5, y: 0.2), startRadius: 0, endRadius: w * 0.55))
            }
            .frame(width: w, height: h)
        }
    }
}


// MARK: - 接入层：登录成功页揭晓

/// 登录成功页顶部的微粒聚环揭晓。单次播放，播完回调 `onRevealComplete`；
/// 点按任意处或「跳过」立即完成。减弱动效开启时显示末帧静态，不自动完成。
struct LoginParticleRingView: View {
    var onRevealComplete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var fired = false

    var body: some View {
        GeometryReader { geo in
            let W = Double(geo.size.width), H = Double(geo.size.height)
            let c = CGPoint(x: W / 2, y: H * 0.43)
            if reduceMotion {
                frame(W: W, H: H, c: c, t: LoginRevealTL.freezeT)
            } else {
                TimelineView(.animation) { _ in
                    let t = LoginRevealTL.playT(LoginRevealTL.now())
                    frame(W: W, H: H, c: c, t: t)
                }
            }
        }
        .background(stageBackground)
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .overlay(alignment: .topTrailing) {
            if !reduceMotion {
                Button(L10n.string("跳过")) { finish() }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(DesignTokens.secondaryText)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())
                    .padding(12)
            }
        }
        .onAppear { LoginRevealTL.reset() }
        .task {
            // H4：减弱动效开启时不跑 4.3s 微粒动画——末帧已在 body
            // 的 reduceMotion 分支静态显示，此处直接回调完成，
            // 不许 guard return 卡住登录流程。
            guard !reduceMotion else { finish(); return }
            do {
                try await Task.sleep(for: .seconds(LoginRevealTL.completeAt))
            } catch {
                return
            }
            finish()
        }
    }

    private var stageBackground: Color {
        colorScheme == .dark
            ? Color(white: 0.13)
            : Color(red: 0.957, green: 0.957, blue: 0.96)
    }

    private func finish() {
        guard !fired else { return }
        fired = true
        onRevealComplete()
    }

    @ViewBuilder
    private func frame(W: Double, H: Double, c: CGPoint, t: Double) -> some View {
        let jarA = LoginRevealTL.jarAlpha(t)
        let jw = W * 0.56, jh = W * 0.80
        let m = LoginRevealTL.merge(t), g = LoginRevealTL.green(t)
        let chipsA = t < LoginRevealTL.resetA ? 1 - sstep(2.28, 2.72, t) : 1.0
        let orbSide = W * 0.74 * 1.3

        ZStack {
            // jar back
            LoginRevealJarShape(w: jw, h: jh)
                .scaleEffect(lerp(0.94, 1, jarA))
                .opacity(jarA)
                .position(c)

            // chips / ring
            Canvas(rendersAsynchronously: false) { ctx, _ in
                if chipsA > 0.001 {
                    LoginRevealChipField.shared.draw(&ctx, center: c, W: W, t: t, now: LoginRevealTL.now())
                }
            }
            .blur(radius: m * 0.8 + g * g * 26)
            .scaleEffect(1 + g * 0.42, anchor: UnitPoint(x: 0.5, y: c.y / H))
            .opacity(chipsA)
            .allowsHitTesting(false)

            // jar front gloss
            LoginRevealJarShape(w: jw, h: jh, front: true)
                .scaleEffect(lerp(0.94, 1, jarA))
                .opacity(jarA)
                .position(c)
                .allowsHitTesting(false)

            // green wisp orb
            LoginRevealOrbView()
                .frame(width: orbSide, height: orbSide)
                .position(c)
                .allowsHitTesting(false)

            checkmark(W: W, t: t)
                .position(c)
        }
        .frame(width: W, height: H)
        .accessibilityHidden(true)
    }

    /// 对勾揭晓：沿用参考数字窗 2.60–3.45 与同一缓动/模糊/缩放参数，
    /// 只把「98→78 分数」换成登录成功的对勾，不编新指标。
    @ViewBuilder
    private func checkmark(W: Double, t: Double) -> some View {
        let np = clamp01((t - LoginRevealTL.numA) / (LoginRevealTL.numB - LoginRevealTL.numA))
        let sharp = sstep(0.25, 1.0, np)
        Image(systemName: "checkmark")
            .font(.system(size: W * 0.15, weight: .bold))
            .foregroundStyle(LinearGradient(
                colors: [Color(red: 0.25, green: 0.62, blue: 0.43),
                         Color(red: 0.10, green: 0.36, blue: 0.24)],
                startPoint: .top, endPoint: .bottom))
            .blur(radius: (1 - sharp) * 11)
            .scaleEffect(lerp(0.86, 1.0, sstep(0, 1, np)))
            .opacity(sstep(0.0, 0.3, np))
            .allowsHitTesting(false)
    }
}
