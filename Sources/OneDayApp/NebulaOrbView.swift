// MARK: - 头像星云液态光球（Nebula Orb）
//
// 来源：stringers.io 参考实现 nebula-liquid-orb.swift（472 行，Metal 运行时编译 MSL，
// 真机 60fps 实录逐帧核对：540×540 / 120fps / 约 4.5s，白顶蓝底云球＋呼吸天际线＋上升羽流）。
// 移植口径：
//   · 运动数学逐字保留——5.0s 无缝循环、三道错峰羽流、双层反向 curl 流场、五次插值 fBm、
//     呼吸 ±1.75%、弹簧（刚度 38／阻尼 9.5）、触摸能量缓起 9／缓落 3.5、触点跟随 14/s、
//     云流位移回零 0.9／2.6、拖动限幅 0.55、边缘 1.5px 羽化、外辉光 0.070／0.020 双指数。
//   · 只改两处：① 配色参数化进 uniforms，用自家晨蓝（BotCharacterSpec blob-blue 系），
//     不抄参考的 #1778FF→#4DA3FF→#B6DCFF→#FFFFFF；② 背景由 #040507 不透明改为透明＋
//     混合输出（头像底可透出聊天底色），辉光区 alpha 取辉光强度、球内 alpha 取覆盖度。
//   · 触摸拨动代码原样保留，但头像层关闭手势（isUserInteractionEnabled = false），
//     能量恒为 0，头像点按照常走原有入口。
//   · 昼夜自适应：浅色用晨蓝浅色光晕（偏白、低饱和），深色用深底亮色光晕，随 colorScheme 自动切。

import SwiftUI
import MetalKit
import simd

// MARK: - 配色（自家晨蓝，源自 BotCharacterSpec blob-blue）

struct NebulaOrbPalette {
    let deep: SIMD4<Float>
    let mid: SIMD4<Float>
    let light: SIMD4<Float>
    let softWhite: SIMD4<Float>
    let pureWhite: SIMD4<Float>
    let glow: SIMD4<Float>

    /// 浅色模式：偏白、低饱和的晨蓝浅色光晕
    static let lightMode = NebulaOrbPalette(
        deep: SIMD4<Float>(0.30, 0.58, 0.98, 1),
        mid: SIMD4<Float>(0.45, 0.70, 1.00, 1),
        light: SIMD4<Float>(0.78, 0.89, 1.00, 1),
        softWhite: SIMD4<Float>(0.97, 0.99, 1.00, 1),
        pureWhite: SIMD4<Float>(1, 1, 1, 1),
        glow: SIMD4<Float>(0.45, 0.68, 1.00, 1)
    )

    /// 深色模式：深底亮色光晕（blob-blue 本色）
    static let darkMode = NebulaOrbPalette(
        deep: SIMD4<Float>(0.18, 0.42, 0.92, 1),
        mid: SIMD4<Float>(0.34, 0.65, 1.00, 1),
        light: SIMD4<Float>(0.71, 0.86, 1.00, 1),
        softWhite: SIMD4<Float>(0.94, 0.97, 1.00, 1),
        pureWhite: SIMD4<Float>(1, 1, 1, 1),
        glow: SIMD4<Float>(0.36, 0.64, 1.00, 1)
    )
}

// MARK: - Metal Shader（MSL，运行时编译；运动数学与参考实现逐字一致）

let nebulaOrbShaderSource = """
#include <metal_stdlib>
using namespace metal;

struct Uniforms {
    float2 resolution;   // drawable 像素尺寸
    float  phase;        // 0..2π，5 秒一圈
    float  energy;       // 0..1 触摸能量（平滑）
    float2 touch;        // 触点，球坐标（球半径 = 1，y 向上）
    float2 push;         // 拖动产生的云流位移（球坐标，弹性回零）
    float4 deepBlue;     // 自家晨蓝（参数化配色，下同）
    float4 midBlue;
    float4 lightBlue;
    float4 softWhite;
    float4 pureWhite;
    float4 glowTint;
};

struct VOut {
    float4 pos [[position]];
    float2 uv;
};

vertex VOut orb_vertex(uint vid [[vertex_id]])
{
    float2 p = float2(float((vid << 1) & 2), float(vid & 2));
    VOut o;
    o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv  = float2(p.x, 1.0 - p.y);
    return o;
}

// ---------- 周期梯度噪声（整数哈希，y / z 方向按 2 的幂取模） ----------

static float3 lattice_grad(int cx, int cy, int cz)
{
    uint h = uint(cx) * 0x8da6b343u + uint(cy) * 0xd8163841u + uint(cz) * 0xcb1ab31fu;
    h ^= h >> 16; h *= 0x7feb352du;
    h ^= h >> 15; h *= 0x846ca68bu;
    h ^= h >> 16;
    return float3(float(h & 1023u), float((h >> 10) & 1023u), float((h >> 20) & 1023u)) * (2.0 / 1023.0) - 1.0;
}

static float corner(int3 i, float3 f, int3 o, int my, int mz)
{
    float3 g = lattice_grad(i.x + o.x, (i.y + o.y) & my, (i.z + o.z) & mz);
    return dot(g, f - float3(o));
}

// py / pz 必须是 2 的幂
static float gnoise(float3 p, int py, int pz)
{
    float3 fl = floor(p);
    int3   i  = int3(fl);
    float3 f  = p - fl;
    float3 u  = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);   // 五次插值：C2 连续，无块状折痕
    int my = py - 1;
    int mz = pz - 1;

    float n000 = corner(i, f, int3(0, 0, 0), my, mz);
    float n100 = corner(i, f, int3(1, 0, 0), my, mz);
    float n010 = corner(i, f, int3(0, 1, 0), my, mz);
    float n110 = corner(i, f, int3(1, 1, 0), my, mz);
    float n001 = corner(i, f, int3(0, 0, 1), my, mz);
    float n101 = corner(i, f, int3(1, 0, 1), my, mz);
    float n011 = corner(i, f, int3(0, 1, 1), my, mz);
    float n111 = corner(i, f, int3(1, 1, 1), my, mz);

    float a = mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y);
    float b = mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y);
    return mix(a, b, u.z);
}

// 基础 y 周期 = 2、z 周期 = 2；第 i 倍频 xy 频率 ×2^i，y 周期同步 ×2^i
static float fbm(float3 p, int octaves, float gain)
{
    const float3 offs[5] = {
        float3(  0.00, 0.5, 0.00),
        float3( 17.31, 5.5, 0.37),
        float3( -9.73, 3.5, 0.71),
        float3(  4.19, 7.5, 0.13),
        float3(-23.57, 1.5, 0.59)
    };
    float sum = 0.0;
    float amp = 0.5;
    float tot = 0.0;
    for (int i = 0; i < octaves; i++) {
        float fr = float(1 << i);
        float3 pp = float3(p.xy * fr, p.z) + offs[i];
        sum += amp * gnoise(pp, 2 << i, 2);
        tot += amp;
        amp *= gain;
    }
    return sum / tot;
}

// ---------- 双层反向 curl 流场（解析流函数，时间项全为 phase 整数倍 → 严格周期） ----------

// 大尺度流函数：波峰沿 +y 上行
static float psi_a(float2 p, float ph)
{
    return sin(1.6 * p.x + 0.7 * sin(ph) + 0.4) * cos(1.3 * p.y - ph)
         + 0.5 * sin(2.3 * p.y - ph + 1.1 * p.x);
}

// 小尺度流函数：两倍节拍上行，使用时取反号 → 与大尺度层反向旋转
static float psi_b(float2 p, float ph)
{
    return sin(3.1 * p.x - 0.8 * sin(ph + 1.3) + 1.7) * cos(2.7 * p.y - 2.0 * ph + 1.9)
         + 0.5 * cos(3.7 * p.x + 2.1 * p.y - ph);
}

// 无散速度 = (∂ψ/∂y, -∂ψ/∂x)
static float2 curl_a(float2 p, float ph)
{
    const float h = 0.02;
    float dy = psi_a(p + float2(0.0, h), ph) - psi_a(p - float2(0.0, h), ph);
    float dx = psi_a(p + float2(h, 0.0), ph) - psi_a(p - float2(h, 0.0), ph);
    return float2(dy, -dx) * (0.5 / h);
}

static float2 curl_b(float2 p, float ph)
{
    const float h = 0.02;
    float dy = psi_b(p + float2(0.0, h), ph) - psi_b(p - float2(0.0, h), ph);
    float dx = psi_b(p + float2(h, 0.0), ph) - psi_b(p - float2(h, 0.0), ph);
    return float2(dy, -dx) * (0.5 / h);
}

// ---------- 三道错峰涌起的羽流（返回“蓝色上涌高度”，球坐标） ----------
static float plumes(float x, float ph)
{
    const float cx[3] = { -0.50, 0.06, 0.56 };     // 峰位
    const float fz[3] = {  0.00, 2.25, 4.30 };     // 错峰相位
    const float am[3] = {  0.50, 0.40, 0.32 };     // 峰高
    const float wd[3] = {  0.27, 0.23, 0.25 };     // 峰宽
    const float nb[3] = {  1.00, 1.00, 2.00 };     // 每圈涌起次数（整数）
    float sum = 0.0;
    for (int i = 0; i < 3; i++) {
        float th  = nb[i] * ph - fz[i];
        float s   = 0.5 + 0.5 * sin(th + 0.5 * sin(th));   // 相位偏斜：快涌、慢落
        float env = s * s * (3.0 - 2.0 * s);
        float c   = cx[i] + 0.11 * sin(ph + 1.7 * fz[i] + 1.0);   // 峰位左右轻摆
        float d   = (x - c) / wd[i];
        sum += am[i] * (0.10 + 0.90 * env) * exp(-d * d);
    }
    return sum;
}

// 仅用于外辉光的亚 LSB 去色带抖动（静态，不可见）
static float ign(float2 px)
{
    return fract(52.9829189 * fract(dot(px, float2(0.06711056, 0.00583715))));
}

fragment float4 orb_fragment(VOut in [[stage_in]], constant Uniforms &u [[buffer(0)]])
{
    // 适配点：背景透明（头像底可透出页面底色），原 #040507 不透明底改 0
    const float3 bg = float3(0.0);

    float2 res    = max(u.resolution, float2(1.0, 1.0));
    float  aspect = res.x / res.y;

    // 以屏幕宽度为 1 的居中坐标，aspect 校正 → 严格 1:1 正圆
    float2 p = float2(in.uv.x - 0.5, (0.5 - in.uv.y) / aspect);
    // 半径 = 0.36 × 宽（直径 72% 屏宽）；横屏时退回以短边为准，保证不出界
    float  radius = 0.36 * min(1.0, 1.0 / aspect);

    float ph = u.phase;
    float t  = ph * (1.0 / 6.28318530718);     // 0..1
    float e  = clamp(u.energy, 0.0, 1.0);

    // ---------- 生命呼吸：吸 2.5s / 呼 2.5s，球半径 ±1.75% ----------
    float breath  = sin(ph);                                   // 天际线主呼吸
    float breathR = sin(ph - 0.35) + 0.12 * sin(2.0 * ph + 0.6);   // 球体略滞后于天际线，带一点不对称
    radius *= 1.0 + 0.0156 * breathR;                          // 峰值约 ±1.75%

    float2 q  = p / radius;                    // 球半径 = 1（已含呼吸缩放）
    float  r  = length(q);
    float  px = 1.0 / (radius * res.x);        // 一个像素在球坐标里的大小

    if (r > 1.56) {
        return float4(0.0);
    }

    // ---------- 外辉光：极轻的天蓝，1.55R 处严格归零 ----------
    float ro   = max(r - 1.0, 0.0);
    float fade = 1.0 - smoothstep(1.0, 1.55, r);
    float glow = (0.070 * exp(-ro * 11.0) + 0.020 * exp(-ro * 3.6)) * fade * fade;
    glow *= 0.94 + 0.14 * breathR + 0.25 * e;                  // 辉光与球体同步呼吸
    float3 glowCol = u.glowTint.rgb * glow;
    float3 outside = 1.0 - (1.0 - bg) * (1.0 - glowCol);
    float  dn = ign(in.pos.xy + float2(17.0, 43.0)) - 0.5;
    outside += dn * (1.0 / 255.0) * smoothstep(0.0, 0.012, glow);

    float3 col = outside;

    if (r < 1.0 + 2.0 * px) {
        // ---------- 手指拨动：云场在触点附近被轻轻带走 ----------
        float2 d  = q - u.touch;
        float  g  = exp(-dot(d, d) * 1.8);
        float2 qq = q - u.push * (0.22 + 0.78 * g);

        // ---------- 双层反向 curl 平流：大涡托举上涌，小涡反向卷舒 ----------
        float  low = 0.55 + 0.45 * smoothstep(0.7, -0.5, qq.y);   // 下半球流动更强
        float2 f1  = qq + 0.075 * low * curl_a(qq, ph);
        float2 f2  = f1 - 0.030 * low * curl_b(f1, ph);

        // ---------- 云场坐标：向上平移一个 y 周期 + 时间轴走一个 z 周期 ----------
        float3 P = float3(f2 * 1.15, t * 2.0);
        P.y -= t * 2.0;

        // 域扭曲（3 倍频，极柔）
        float wx = fbm(P + float3( 3.7, 1.0, 0.5), 3, 0.5);
        float wy = fbm(P + float3(-2.1, 6.0, 1.5), 3, 0.5);
        float3 Pw = P + float3(0.9 * wx, 0.9 * wy, 0.0);

        // 主云浪（5 倍频丝滑 fBm）与底层深蓝云浪（4 倍频）
        float nA = fbm(Pw, 5, 0.36);
        float nB = fbm(Pw + float3(11.3, 4.0, 1.0), 4, 0.36);

        // ---------- 羽流：在被流场卷过的坐标里取值 → 峰顶侧倾、回卷；三层逐层滞后跟涌 ----------
        float  boost = 1.0 + 0.25 * e;
        float  xs = f2.x + 0.30 * wx;
        float  pA = plumes(xs, ph) * boost;                        // 浅蓝云絮前锋
        float  pC = plumes(xs + 0.10 * wy, ph - 0.45) * boost;     // 蔚蓝主体
        float  pB = plumes(f1.x + 0.16 * wy, ph - 0.90) * boost;   // 钴蓝内核

        // ---------- 呼吸天际线：中间鼓、两侧收的穹形起伏 ----------
        float dome   = 1.0 - 0.45 * qq.x * qq.x;
        float swell  = (0.080 * breath + 0.022 * sin(2.0 * ph + 0.9)) * dome;
        float swellL = 0.050 * sin(ph - 0.5) * dome;               // 下层滞后、幅度更小
        float lift   = 0.10 * e * g;
        float y      = f2.y;

        // 三层“云高”场：>0 一侧更亮；羽流与吸气让蓝色向上涌
        float hA = y + 0.12 - swell  + 1.15 * nA + 0.45 * wx - 1.00 * pA + lift;   // 白 / 蓝 分界
        float hC = y + 0.47 - swell  + 0.90 * nA + 0.80 * wy - 0.86 * pC + lift;   // 蔚蓝 / 浅天蓝 云絮
        float hB = y + 0.66 - swellL + 0.80 * nB + 0.40 * nA - 0.62 * pB;          // 钴蓝 / 蔚蓝 分界

        // 适配点：配色取 uniforms（自家晨蓝），数值见 NebulaOrbPalette
        const float3 deepBlue  = u.deepBlue.rgb;
        const float3 midBlue   = u.midBlue.rgb;
        const float3 lightBlue = u.lightBlue.rgb;
        const float3 softWhite = u.softWhite.rgb;
        const float3 pureWhite = u.pureWhite.rgb;

        float3 c = mix(deepBlue, midBlue, smoothstep(-0.20, 0.20, hB));
        c = mix(c, lightBlue, smoothstep(-0.24, 0.28, hC) * 0.94);
        float3 white = mix(softWhite, pureWhite, smoothstep(0.05, 0.50, hA));
        c = mix(c, white, smoothstep(-0.17, 0.20, hA));

        // ---------- 边缘：仅 1.5px 抗锯齿羽化，无描边、无高光 ----------
        float cover = 1.0 - smoothstep(1.0 - 0.75 * px, 1.0 + 0.75 * px, r);
        col = mix(outside, c, cover);
    }

    // 适配点：透明输出——球内 alpha 取覆盖度（边缘羽化跟着淡出），辉光区 alpha 取辉光强度
    float alpha = 1.0 - smoothstep(1.0 - 0.75 * px, 1.0 + 0.75 * px, r);
    if (r >= 1.0) {
        alpha = clamp(max(glowCol.r, max(glowCol.g, glowCol.b)), 0.0, 1.0);
    }
    return float4(clamp(col, 0.0, 1.0), alpha);
}
"""

// MARK: - Uniforms（与 MSL 结构体逐字节对齐：128 字节）

struct NebulaOrbUniforms {
    var resolution: SIMD2<Float> = .zero
    var phase: Float = 0
    var energy: Float = 0
    var touch: SIMD2<Float> = .zero
    var push: SIMD2<Float> = .zero
    var deepBlue: SIMD4<Float> = .zero
    var midBlue: SIMD4<Float> = .zero
    var lightBlue: SIMD4<Float> = .zero
    var softWhite: SIMD4<Float> = .zero
    var pureWhite: SIMD4<Float> = .zero
    var glowTint: SIMD4<Float> = .zero
}

// MARK: - Renderer（时序／弹簧参数与参考实现逐字一致）

final class NebulaOrbRenderer: NSObject, MTKViewDelegate {
    static let loopPeriod: Double = 5.0
    static let radiusFraction: CGFloat = 0.36      // 半径 / 屏宽 → 直径 72%

    var palette: NebulaOrbPalette = .darkMode
    var isStatic = false

    private let queue: MTLCommandQueue
    private var pipeline: MTLRenderPipelineState?

    private var uniforms = NebulaOrbUniforms()
    private var startTime: CFTimeInterval = 0
    private var lastTime: CFTimeInterval = 0

    // 触摸状态（主线程读写；MTKView 的 draw 也在主线程）
    // 头像层关闭手势，能量恒为 0；代码保留与参考一致，不删。
    var isTouching = false
    var touchTarget = SIMD2<Float>(0, 0)
    var pushTarget = SIMD2<Float>(0, 0)
    private var touchPos = SIMD2<Float>(0, 0)
    private var push = SIMD2<Float>(0, 0)
    private var pushVel = SIMD2<Float>(0, 0)
    private var energy: Float = 0

    init?(view: MTKView) {
        guard let dev = view.device ?? MTLCreateSystemDefaultDevice(),
              let q = dev.makeCommandQueue() else { return nil }
        queue = q
        super.init()

        do {
            let lib = try dev.makeLibrary(source: nebulaOrbShaderSource, options: nil)
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = lib.makeFunction(name: "orb_vertex")
            desc.fragmentFunction = lib.makeFunction(name: "orb_fragment")
            desc.colorAttachments[0].pixelFormat = view.colorPixelFormat
            // 适配点：透明底需要混合（源 alpha／一减源 alpha）
            desc.colorAttachments[0].isBlendingEnabled = true
            desc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
            desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            desc.colorAttachments[0].sourceAlphaBlendFactor = .sourceAlpha
            desc.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipeline = try dev.makeRenderPipelineState(descriptor: desc)
        } catch {
            print("[NebulaOrb] Metal shader compile failed: \(error)")
            pipeline = nil
        }
    }

    /// 拖动增量（球坐标）累加进云流位移目标，限幅保证拨动始终轻柔
    func addDrag(_ delta: SIMD2<Float>) {
        var target = pushTarget + delta * 0.55
        let len = simd_length(target)
        let maxLen: Float = 0.55
        if len > maxLen { target *= maxLen / len }
        pushTarget = target
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        // 静帧模式：尺寸定下来后补画一帧（创建时 frame 为零，首帧是空的）
        if isStatic { view.draw() }
    }

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        if startTime == 0 { startTime = now; lastTime = now }
        let dt = Float(min(max(now - lastTime, 0), 1.0 / 20.0))
        lastTime = now

        // 相位只由墙钟决定：严格 5.0 秒一圈，触摸不改变循环节拍
        let loopT = (now - startTime).truncatingRemainder(dividingBy: Self.loopPeriod) / Self.loopPeriod
        let phase = Float(loopT * 2.0 * Double.pi)

        // 触摸能量：按下缓起，松手缓落
        let eTarget: Float = isTouching ? 1 : 0
        energy += (eTarget - energy) * (1 - exp(-dt * (isTouching ? 9 : 3.5)))

        // 触点平滑跟随
        touchPos += (touchTarget - touchPos) * (1 - exp(-dt * 14))

        // 云流位移：目标持续回零（松手更快），位移本身用欠阻尼弹簧追目标 → 柔软的回荡
        pushTarget *= exp(-dt * (isTouching ? 0.9 : 2.6))
        let stiffness: Float = 38
        let damping: Float = 9.5
        pushVel += (stiffness * (pushTarget - push) - damping * pushVel) * dt
        push += pushVel * dt

        guard let pipeline,
              let pass = view.currentRenderPassDescriptor,
              let drawable = view.currentDrawable,
              let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }

        uniforms.resolution = SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height))
        uniforms.phase = phase
        uniforms.energy = energy
        uniforms.touch = touchPos
        uniforms.push = push
        uniforms.deepBlue = palette.deep
        uniforms.midBlue = palette.mid
        uniforms.lightBlue = palette.light
        uniforms.softWhite = palette.softWhite
        uniforms.pureWhite = palette.pureWhite
        uniforms.glowTint = palette.glow

        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&uniforms, length: MemoryLayout<NebulaOrbUniforms>.stride, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }
}

// MARK: - MTKView（手势关闭，头像点按直通；触摸方法保留与参考一致）

final class NebulaOrbMTKView: MTKView {
    var renderer: NebulaOrbRenderer?
    private var lastPoint: SIMD2<Float>?

    /// 屏幕点 → 球坐标（球半径 = 1，y 向上），与 shader 的半径定义保持一致
    private func orbPoint(_ t: UITouch) -> SIMD2<Float> {
        let pt = t.location(in: self)
        let w = max(bounds.width, 1)
        let h = max(bounds.height, 1)
        let rPts = NebulaOrbRenderer.radiusFraction * min(w, h)
        return SIMD2<Float>(Float((pt.x - bounds.midX) / rPts), Float((bounds.midY - pt.y) / rPts))
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let renderer, let t = touches.first else { return }
        let p = orbPoint(t)
        lastPoint = p
        renderer.touchTarget = p
        renderer.isTouching = true
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let renderer, let t = touches.first else { return }
        let p = orbPoint(t)
        if let last = lastPoint { renderer.addDrag(p - last) }
        lastPoint = p
        renderer.touchTarget = p
        renderer.isTouching = true
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        lastPoint = nil
        renderer?.isTouching = false
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        lastPoint = nil
        renderer?.isTouching = false
    }
}

// MARK: - SwiftUI 封装

struct NebulaOrbMetalView: UIViewRepresentable {
    let diameter: CGFloat
    let palette: NebulaOrbPalette
    let isStatic: Bool

    func makeUIView(context: Context) -> NebulaOrbMTKView {
        let view = NebulaOrbMTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 60
        view.enableSetNeedsDisplay = isStatic
        view.isPaused = isStatic
        view.autoResizeDrawable = true
        view.isMultipleTouchEnabled = false
        // 头像点按直通：光球不吃手势
        view.isUserInteractionEnabled = false

        let renderer = NebulaOrbRenderer(view: view)
        renderer?.palette = palette
        renderer?.isStatic = isStatic
        view.renderer = renderer
        view.delegate = renderer
        return view
    }

    func updateUIView(_ uiView: NebulaOrbMTKView, context: Context) {
        uiView.renderer?.palette = palette
        uiView.renderer?.isStatic = isStatic
        uiView.isPaused = isStatic
        if isStatic { uiView.draw() }
    }
}

/// 头像星云光球底：环绕头像、不挡脸、不抢字。
/// 外框取头像直径 ×1.4——光球直径 ≈ 头像直径（0.72×1.4），辉光漫到约 1.56 倍头像直径。
/// 昼夜随 colorScheme 自动切（浅色＝晨蓝浅色光晕，深色＝深底亮色光晕）。
struct NebulaOrbView: View {
    let diameter: CGFloat
    var isStatic: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NebulaOrbMetalView(
            diameter: diameter,
            palette: colorScheme == .dark ? .darkMode : .lightMode,
            isStatic: isStatic
        )
        .frame(width: diameter, height: diameter)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
