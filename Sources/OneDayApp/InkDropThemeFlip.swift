import SwiftUI
import UIKit
import OneDayDesign

// MARK: - 墨滴破屏暗黑切换（Ink Drop Circular Theme Flip）
//
// 参考实现：https://stringers.io/motion/code/swiftui/ink-drop-circular-theme-flip.swift
// 效果实录（真机 60fps，已逐帧核对）：
// https://stringers.io/motion/videos/swiftui/ink-drop-circular-theme-flip.mp4?v=3
// 实录形态：墨滴自切换钮蓄墨、垂滴、掐断下落、溅落成带波浪边缘与皇冠水滴的
// 墨池，墨池扩散铺满全屏、新主题自墨池内揭示；与参考代码的 pool() 形态一致。
//
// 完整保留的参考参数：时序（tImpact 1.26s／pourDur 1.02s／halfPeriod 2.75s）、
// 缓动（smoothstep）、墨池扩散式（splat 44*(1-exp(-e*20))、增长 pow(p,1.7)*
// (1-0.35p)/0.65、140 点波浪边缘、四谐波权重 0.50/0.34/0.22/0.12、指状凸起
// 系数 0.9、11 颗皇冠水滴）、metaball 画布（alphaThreshold 0.5 + blur 5）、
// 接触阴影（blur 9／opacity 0.30／下移 5pt）、墨滴脚本（钮内蓄墨 24.5pt、
// 垂滴 40pt、掐断点 0.90s、下落拉伸 1+0.75q、回弹 2.5*sin(q*π*2.2)）。
//
// 本项目适配（不改效果本体）：
// - 参考的自动循环与「点任意处倾倒」不用；只由左上胶囊的切换钮触发一次
//   完整墨滴脚本（tapDur 1.05s 属点任意处分支，不参与本次时序，见对照表）。
// - 参考的 Palette 双屏渲染不用：本项目主题由窗口 overrideUserInterfaceStyle
//   驱动、Palette 为 trait 动态色；改用新旧主题快照对（切换前后各拍一张，
//   倾倒中以墨池遮罩揭示新主题快照），不复制整棵实时视图树、不引新依赖。
// - 墨滴原点取切换钮中心（inkDropRoot 坐标系量测），落点为原点下 27% 屏高
//   （与参考 I = (T.x, T.y + height*0.27) 同口径）。

// MARK: - 时序（参考值逐值保留）

enum InkDropTiming {
    /// 一次翻转的半周期（参考自动循环用，本集成只作脚本总长备查）
    static let halfPeriod: Double = 2.75
    /// 墨滴撞击时刻（脚本起点起算）
    static let tImpact: Double = 1.26
    /// 墨汁铺满全屏的时长
    static let pourDur: Double = 1.02
    /// 参考「点任意处直接倾倒」分支的时长；本集成只走钮触发的完整墨滴
    /// 脚本，不参与时序，留此常量备查。
    static let tapDur: Double = 1.05
    /// 本次翻转总时长：撞击＋铺满
    static var flipDuration: Double { tImpact + pourDur }
}

@inline(__always) private func inkClamp01(_ x: Double) -> Double { min(1, max(0, x)) }
@inline(__always) private func inkSmooth(_ x: Double) -> Double {
    let p = inkClamp01(x)
    return p * p * (3 - 2 * p)
}
@inline(__always) private func inkHash(_ i: Int, _ s: Double) -> Double {
    let v = sin(Double(i) * 127.1 + s * 311.7) * 43758.5453
    return v - floor(v)
}

// MARK: - 墨汁几何（参考 ink geometry 逐值移植，仅改名）

struct InkDropGeometry {
    var shapes: [Path] = []
    var full = false
}

/// 扩散中的波浪墨池＋皇冠水滴。`e` = 撞击后秒数。
private func inkPool(
    at c: CGPoint, e: Double, size: CGSize, seed: Double, into g: inout InkDropGeometry
) {
    guard e >= 0 else { return }
    if e >= InkDropTiming.pourDur { g.full = true; return }
    let corners = [
        CGPoint.zero,
        CGPoint(x: size.width, y: 0),
        CGPoint(x: 0, y: size.height),
        CGPoint(x: size.width, y: size.height),
    ]
    let far = corners.map { hypot($0.x - c.x, $0.y - c.y) }.max() ?? 1000
    let rMax = far * 1.12 + 20
    let p = e / InkDropTiming.pourDur
    // 快速溅落，随后重力倾倒、先快后缓
    let splat = 44 * (1 - exp(-e * 20))
    let grow = pow(p, 1.7) * (1 - 0.35 * p) / 0.65
    let R = splat + rMax * min(1, grow * (0.55 + 0.45 * inkSmooth(p * 1.2)))
    let amp = 0.15 * exp(-e * 3.4) + 0.016 * (1 - p)

    var path = Path()
    let n = 140
    for i in 0..<n {
        let th = Double(i) / Double(n) * 2 * .pi
        var w = 0.0
        w += sin(th * 3 + seed * 6.1 + e * 1.3) * 0.50
        w += sin(th * 5 - seed * 3.7 - e * 2.1) * 0.34
        w += sin(th * 8 + seed * 9.3 + e * 3.0) * 0.22
        w += sin(th * 13 - seed * 1.9 - e * 4.2) * 0.12
        // 指状凸起：锐化正向波瓣
        let finger = max(0, w) * max(0, w) * 0.9
        let r = R * (1 + amp * (w + finger))
        let pt = CGPoint(x: c.x + cos(th) * r, y: c.y + sin(th) * r)
        if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
    }
    path.closeSubpath()
    g.shapes.append(path)

    // 皇冠水滴
    if e < 0.5 {
        let count = 11
        for i in 0..<count {
            let a = (Double(i) + inkHash(i, seed) * 0.7) / Double(count) * 2 * .pi + seed
            let reach = 70 + inkHash(i + 20, seed) * 90
            let d = 10 + reach * (1 - exp(-e * 9)) + e * 60
            let rr = (4.5 + inkHash(i + 40, seed) * 5.5) * (1 - inkSmooth(e / 0.5) * 0.5)
            let pt = CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d * 0.92 + e * e * 160)
            g.shapes.append(
                Path(ellipseIn: CGRect(x: pt.x - rr, y: pt.y - rr, width: rr * 2, height: rr * 2))
            )
            // 小卫星滴
            let d2 = d * 0.62
            let r2 = rr * 0.62
            let p2 = CGPoint(x: c.x + cos(a + 0.16) * d2, y: c.y + sin(a + 0.16) * d2)
            g.shapes.append(
                Path(ellipseIn: CGRect(x: p2.x - r2, y: p2.y - r2, width: r2 * 2, height: r2 * 2))
            )
        }
    }
}

/// 墨滴脚本：钮内蓄墨、垂滴、掐断、下落、倾倒。
private func inkDropSequence(
    u: Double, toggle T: CGPoint, impact I: CGPoint, size: CGSize, seed: Double
) -> InkDropGeometry {
    var g = InkDropGeometry()
    func circle(_ c: CGPoint, _ r: Double, sx: Double = 1, sy: Double = 1) {
        guard r > 0.3 else { return }
        g.shapes.append(
            Path(ellipseIn: CGRect(x: c.x - r * sx, y: c.y - r * sy, width: r * 2 * sx, height: r * 2 * sy))
        )
    }
    let e = u - InkDropTiming.tImpact
    if e >= InkDropTiming.pourDur { g.full = true; return g }

    // 1. 墨汁在钮内涌起
    let f = inkSmooth((u - 0.22) / 0.30)
    if f > 0 {
        let breathe = 1 + 0.05 * sin(u * 9) * (1 - inkSmooth((u - 0.9) / 0.3))
        circle(T, 24.5 * f * breathe)
    }
    // 2. 钮下垂滴
    let hang = 40.0
    let b = inkSmooth((u - 0.46) / 0.42)
    let tPinch = 0.90
    let q = inkClamp01((u - tPinch) / (InkDropTiming.tImpact - tPinch))
    if b > 0 && u < tPinch {
        let y = T.y + 6 + b * hang
        let r = 7 + 5.5 * b
        circle(CGPoint(x: T.x, y: y), r, sx: 1 - 0.06 * b, sy: 1 + 0.12 * b)
        // 颈
        let steps = 5
        for i in 1..<steps {
            let k = Double(i) / Double(steps)
            let ny = T.y + 14 + (y - T.y - 14) * k
            let nr = (10.5 - 5.0 * sin(k * .pi) * b) * (1 - 0.25 * b * k)
            circle(CGPoint(x: T.x, y: ny), nr)
        }
    }
    // 3. 掐断与下落
    if u >= tPinch && e < 0 {
        let y0 = T.y + 6 + hang
        let fall = q * q * (0.75 + 0.25 * q)
        let y = y0 + (I.y - y0) * fall
        let stretch = 1 + 0.75 * q
        circle(CGPoint(x: T.x, y: y), 12.5, sx: 1 - 0.16 * q, sy: stretch)
        // 尾线
        for i in 1...4 {
            let k = Double(i)
            let ty = y - 12.5 * stretch - k * (3 + 10 * q)
            if ty > T.y + 20 {
                circle(CGPoint(x: T.x, y: ty), max(0, 8.5 - k * 1.5) * (1 - 0.3 * q))
            }
        }
        // 颈回弹进钮
        let back = 1 - inkSmooth(q * 3.2)
        if back > 0 {
            circle(CGPoint(x: T.x, y: T.y + 14 + 20 * back), 9.5 * back + 2)
            circle(CGPoint(x: T.x, y: T.y + 14 + 9 * back), 10.5 * back + 2)
        }
        // 钮回弹
        circle(T, 24.5 + 2.5 * sin(q * .pi * 2.2) * (1 - q))
    }
    // 4. 倾倒
    inkPool(at: I, e: e, size: size, seed: seed, into: &g)
    return g
}

// MARK: - 墨汁画布（metaball：模糊＋透明度阈值，参考值逐值保留）

struct InkDropCanvas: View {
    let geo: InkDropGeometry
    var body: some View {
        Canvas(rendersAsynchronously: false) { ctx, size in
            if geo.full {
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(DesignTokens.highlightWhite))
                return
            }
            guard !geo.shapes.isEmpty else { return }
            ctx.addFilter(.alphaThreshold(min: 0.5, color: DesignTokens.highlightWhite))
            ctx.addFilter(.blur(radius: 5))
            ctx.drawLayer { layer in
                for s in geo.shapes { layer.fill(s, with: .color(DesignTokens.highlightWhite)) }
            }
        }
    }
}

// MARK: - 翻转控制器

/// 墨滴翻转的状态机。RootView 持有唯一实例并经 environment 下发；
/// 切换钮只调 requestFlip()，遮罩层只读倾倒状态。
@Observable
@MainActor
final class InkDropThemeFlipController {
    /// 一次倾倒的快照对与目标外观。
    struct Pour {
        let start: Date
        let origin: CGPoint
        let targetDark: Bool
        let oldImage: UIImage
        let newImage: UIImage
    }

    /// 遮罩准备期盖住实时树的旧主题快照（防临时翻转闪屏）。
    private(set) var coveringImage: UIImage?
    /// 进行中的倾倒；nil 表示无倾倒。
    private(set) var pour: Pour?
    /// 切换钮中心（inkDropRoot 坐标系），由钮的 onGeometryChange 量测。
    var toggleOrigin: CGPoint?

    var isOverlayVisible: Bool { coveringImage != nil || pour != nil }

    private var flipTask: Task<Void, Never>?
    private var clearTask: Task<Void, Never>?
    /// 备罩期暂存的切换前外观档，供 cancelFlip() 在备罩期取消时恢复。
    private var flipPreviousRaw: String?

    /// 当前生效外观（窗口 trait 解析后，system 档已落到实值）。
    var isDarkNow: Bool {
        guard let window = Self.keyWindow else { return false }
        return window.traitCollection.userInterfaceStyle == .dark
    }

    /// 切换钮入口：倾倒进行中重复点按直接忽略（遮罩层本身也拦手势）。
    @MainActor
    func requestFlip() {
        guard pour == nil, coveringImage == nil, flipTask == nil else { return }
        Haptics.selection()
        // H4 减弱分支：减弱动效开启时不走 2.28s 墨滴脚本，直接切换。
        if UIAccessibility.isReduceMotionEnabled {
            commitDirect()
            return
        }
        guard let origin = toggleOrigin else {
            // 钮中心尚未量到：退化为直接切换，不假装有效果。
            commitDirect()
            return
        }
        flipTask = Task { @MainActor [weak self] in
            await self?.runFlip(from: origin)
            self?.flipTask = nil
        }
    }

    /// H4 取消入口：进行中的墨滴可随时取消等待，直接落到目标
    /// 外观，不许用户干等 2.28s。重复点按切换钮仍直接忽略
    /// （requestFlip 的 guard 不变）；遮罩点按即调本方法。
    @MainActor
    func cancelFlip() {
        let hadPour = pour
        flipTask?.cancel()
        flipTask = nil
        clearTask?.cancel()
        clearTask = nil
        if let pour = hadPour {
            // 已在倾倒：直接提交目标外观，不等墨池铺满。
            UserDefaults.standard.set(
                pour.targetDark ? AppearanceMode.dark.rawValue : AppearanceMode.light.rawValue,
                forKey: "appearanceMode"
            )
            coveringImage = pour.newImage
            self.pour = nil
            flipPreviousRaw = nil
            // 新主题快照多留一拍再撤，等实时树追上。
            clearTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(200))
                self?.coveringImage = nil
                self?.clearTask = nil
            }
        } else if coveringImage != nil {
            // 还在备罩期：撤罩并恢复备罩前的外观档（未临时翻转
            // 时 flipPreviousRaw 为 nil，只撤罩，不动窗口）。
            if let previousRaw = flipPreviousRaw {
                AppearanceWindowStyle.apply(previousRaw)
            }
            coveringImage = nil
            flipPreviousRaw = nil
        }
    }

    /// 倾倒帧的纯几何：u = 脚本起点起算秒数。
    func geometry(for pour: Pour, now: Date, size: CGSize) -> InkDropGeometry {
        let u = now.timeIntervalSince(pour.start)
        let impact = CGPoint(x: pour.origin.x, y: pour.origin.y + size.height * 0.27)
        return inkDropSequence(u: u, toggle: pour.origin, impact: impact, size: size, seed: 0.7)
    }

    /// 墨池铺满时提交：只写 appearanceMode 一处，窗口样式由 RootView
    /// 的 onChange 接力；遮罩多留一张新主题快照，等实时树追上再撤，
    /// 避免撤罩瞬间闪回旧主题。
    func commitPour(_ pour: Pour) {
        guard self.pour?.start == pour.start else { return }
        UserDefaults.standard.set(
            pour.targetDark ? AppearanceMode.dark.rawValue : AppearanceMode.light.rawValue,
            forKey: "appearanceMode"
        )
        coveringImage = pour.newImage
        self.pour = nil
        clearTask?.cancel()
        clearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            self?.coveringImage = nil
            self?.clearTask = nil
        }
    }

    // MARK: - 私有：快照对与临时翻转

    @MainActor
    private func runFlip(from origin: CGPoint) async {
        guard let window = Self.keyWindow else { commitDirect(); return }
        let targetDark = !isDarkNow
        guard let oldImage = Self.snapshot(window) else { commitDirect(); return }
        // 先盖旧快照，再在罩后做两次临时翻转：实时树闪两次，用户看不见。
        coveringImage = oldImage
        try? await Task.sleep(for: .milliseconds(100))
        // H4：被 cancelFlip() 取消时直接返回，结算（恢复旧档／
        // 落到目标）由 cancelFlip() 负责，不许已取消的任务继续
        // 往下走、把状态再翻一次。
        guard !Task.isCancelled else { return }
        let previousRaw = UserDefaults.standard.string(forKey: "appearanceMode")
            ?? AppearanceMode.system.rawValue
        flipPreviousRaw = previousRaw
        AppearanceWindowStyle.apply(
            targetDark ? AppearanceMode.dark.rawValue : AppearanceMode.light.rawValue
        )
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled else { return }
        guard let newImage = Self.snapshot(window) else {
            AppearanceWindowStyle.apply(previousRaw)
            coveringImage = nil
            flipPreviousRaw = nil
            commitDirect()
            return
        }
        AppearanceWindowStyle.apply(previousRaw)
        coveringImage = nil
        flipPreviousRaw = nil
        pour = Pour(
            start: Date(), origin: origin, targetDark: targetDark,
            oldImage: oldImage, newImage: newImage
        )
    }

    /// 直接切换（快照失败或钮中心未量到的退化路径）。
    private func commitDirect() {
        let targetDark = !isDarkNow
        UserDefaults.standard.set(
            targetDark ? AppearanceMode.dark.rawValue : AppearanceMode.light.rawValue,
            forKey: "appearanceMode"
        )
    }

    private static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
    }

    private static func snapshot(_ window: UIWindow) -> UIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.screen.scale
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        return renderer.image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }
}

// MARK: - 倾倒遮罩层（RootView 最上层，只读控制器状态）

struct InkDropThemeFlipOverlay: View {
    let controller: InkDropThemeFlipController

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            TimelineView(.animation) { timeline in
                let now = timeline.date
                if let pour = controller.pour {
                    let geo = controller.geometry(for: pour, now: now, size: size)
                    ZStack {
                        Image(uiImage: pour.oldImage)
                            .resizable()
                            .frame(width: size.width, height: size.height)
                        if !geo.shapes.isEmpty || geo.full {
                            // 柔和接触阴影：给墨汁一点厚度
                            InkDropCanvas(geo: geo)
                                .colorMultiply(DesignTokens.scrimBlack)
                                .blur(radius: 9)
                                .opacity(geo.full ? 0 : 0.30)
                                .offset(y: 5)
                                .allowsHitTesting(false)
                            Image(uiImage: pour.newImage)
                                .resizable()
                                .frame(width: size.width, height: size.height)
                                .mask(InkDropCanvas(geo: geo).blur(radius: 0.5))
                                .allowsHitTesting(false)
                        }
                    }
                    .onChange(of: geo.full) { _, full in
                        if full { controller.commitPour(pour) }
                    }
                } else if let cover = controller.coveringImage {
                    Image(uiImage: cover)
                        .resizable()
                        .frame(width: size.width, height: size.height)
                }
            }
        }
        .ignoresSafeArea()
        // H4 取消入口：倾倒进行中点按遮罩即取消等待、直接落到目标外观。
        .onTapGesture { controller.cancelFlip() }
    }
}
