import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - TabBarMorph（底部导航栏变形）
//
// Stringers `liquid-glass-floating-tabbar`（W2_30，2026-12-06 留档
// ~/workspace/tabbar-morph-20261206/ref.swift）按本项目红线落点：
// 原生 TabView 不动、不自绘悬浮底栏、不用 Metal 折射 shader 玻璃条；
// 只取参考的弹簧积分器与「选中图标弹性位移＋抬升放大」的手感，
// 落在原生 TabView 的 tabItem 自定义 Label 的图标上。
// 「+」morph 成动作抽屉是演示装饰，不移植。
// 颜色走 Ivory Tide：图标色仍由 TabView tint（.primary）派生，
// 本文件不引入参考的彩色 feed 配色。
// 参数对照见 ~/workspace/tabbar-morph-20261206/PARAMS.md。

/// 参考 `Spring` 逐字移植（ref.swift:20-35）：
/// 半隐式欧拉积分：a = -k(x - target) - c·v；v += a·dt；x += v·dt。
public struct TabBarSpring: Equatable, Sendable {
    public var x: Double
    public var v: Double = 0
    public var target: Double
    public var k: Double
    public var c: Double

    public init(_ x: Double, k: Double, c: Double) {
        self.x = x; self.target = x; self.k = k; self.c = c
    }

    public mutating func step(_ dt: Double) {
        let a = -k * (x - target) - c * v
        v += a * dt
        x += v * dt
    }

    /// 是否已静止在目标上（供引擎停表用）。
    public var isSettled: Bool {
        abs(x - target) < 0.001 && abs(v) < 0.001
    }

    /// 减弱动效：直达终态。
    public mutating func snapToTarget() {
        x = target; v = 0
    }
}

/// 参考弹簧参数逐字保留（ref.swift:110-115）。
/// open / titleT / tilePress 是抽屉、标题、磁贴的参数——演示装饰
/// 不移植，只留档作对照（见 PARAMS.md），不参与落点计算。
public enum TabBarMorphParameters {
    /// sel：选中跟随。落点：每格选中量 morph 的弹性。
    public static let selK = 230.0
    public static let selC = 22.0
    /// lift：抬升。落点：选中格图标抬升量。
    public static let liftK = 340.0
    public static let liftC = 27.0
    /// open：抽屉展开。未移植（无抽屉），留档。
    public static let openK = 150.0
    public static let openC = 15.0
    /// plusPress：按压。落点：点按脉冲的按压量。
    public static let plusPressK = 520.0
    public static let plusPressC = 30.0
    /// titleT：标题切换。未移植（标题不切换），留档。
    public static let titleTK = 130.0
    public static let titleTC = 23.0
    /// tilePress：磁贴按压。未移植（无磁贴），留档。
    public static let tilePressK = 420.0
    public static let tilePressC = 30.0

    /// 参考 tap 选中时 lift 的目标（ref.swift:183/187，fire(3)/(5)）。
    public static let tapLiftTarget = 0.6
    /// 参考透镜横向宽放大（ref.swift:1121，pw: 1 + 0.34 * lf）。
    public static let widthGrowth = 0.34
    /// 参考透镜纵向高放大（ref.swift:1122，ph: 1 + 0.52 * lf）。
    public static let heightGrowth = 0.52
    /// 参考按压缩放（ref.swift:1133，pr: 1 - 0.11 * pp）。
    public static let pressShrink = 0.11
    /// 参考速度拉伸（ref.swift:1117-1118）。
    public static let stretchPerVelocity = 0.055
    public static let stretchCap = 0.5
    public static let squashPerVelocity = 0.014
    public static let squashCap = 0.14
    /// 参考速度前导（ref.swift:1123，lead = clamp(vel * 0.02) * 3 * s）。
    public static let leadPerVelocity = 0.02
    public static let leadPoints = 3.0
    /// 落点抬升高度：参考 lensC.y = pc0.y - lf * 1.5 * s，
    /// s 为参考场景缩放（约 2.7pt）→ 1.5 * 2.7 ≈ 4pt。
    public static let liftPoints = 4.0
    /// 按压脉冲保持时长：参考 plusPress 由手指抬起释放；
    /// 落点无手势源，改由定时释放（见 PARAMS.md）。
    public static let pressHoldSeconds = 0.12
}

/// 单格 morph 快照（视图每帧读取）。
public struct TabBarMorphValues: Equatable, Sendable {
    /// 选中量（sel 弹簧，0…1，带过冲）。
    public var morph: Double = 0
    /// 抬升量（lift 弹簧，0…tapLiftTarget）。
    public var lift: Double = 0
    /// 按压量（plusPress 弹簧，0…1）。
    public var press: Double = 0
    /// 选中量弹簧速度（供速度拉伸／前导用，取自 sel 的 v）。
    public var morphVelocity: Double = 0
}

/// 底栏 morph 引擎：持有五格弹簧状态，逐帧积分，静止即停表。
/// 驱动源只有两处——ContentView 的选中变化（select）与点按
/// （pulsePress）；不接手势、不碰 TabView 结构。
@MainActor
public final class TabBarMorphEngine: NSObject, ObservableObject {
    /// 五格 id（与 TabBarSymbols 的 Tab 顺序同序）。
    public static let tabIDs = ["chat", "feed", "ideas", "goals", "files"]

    private var morphSprings: [String: TabBarSpring] = [:]
    private var liftSprings: [String: TabBarSpring] = [:]
    private var pressSprings: [String: TabBarSpring] = [:]
    /// 按压脉冲剩余保持时间（秒），到期释放按压目标。
    private var pressHoldRemaining: [String: Double] = [:]

    /// 当前快照（视图读取；每帧整体替换一次即触发刷新）。
    @Published public private(set) var values: [String: TabBarMorphValues] = [:]
    /// 帧序号（视图读取，保底逐帧刷新）。
    @Published public private(set) var generation: UInt64 = 0

    /// 减弱动效开关（由视图从环境同步）。
    public var reduceMotion = false

#if canImport(UIKit)
    private var displayLink: CADisplayLink?
    private var lastTimestamp: Double?
#else
    private var timer: Timer?
#endif

    public init(selectedTabID: String = "chat") {
        super.init()
        for id in Self.tabIDs {
            let isSelected = (id == selectedTabID)
            morphSprings[id] = TabBarSpring(
                isSelected ? 1 : 0,
                k: TabBarMorphParameters.selK, c: TabBarMorphParameters.selC
            )
            liftSprings[id] = TabBarSpring(
                isSelected ? TabBarMorphParameters.tapLiftTarget : 0,
                k: TabBarMorphParameters.liftK, c: TabBarMorphParameters.liftC
            )
            pressSprings[id] = TabBarSpring(
                0,
                k: TabBarMorphParameters.plusPressK, c: TabBarMorphParameters.plusPressC
            )
        }
        publish()
    }

    /// 选中变化：选中格 morph→1、lift→0.6，其余格回落到 0。
    public func select(_ tabID: String) {
        guard Self.tabIDs.contains(tabID) else { return }
        for id in Self.tabIDs {
            let isSelected = (id == tabID)
            morphSprings[id]?.target = isSelected ? 1 : 0
            liftSprings[id]?.target = isSelected ? TabBarMorphParameters.tapLiftTarget : 0
        }
        if reduceMotion {
            snapAll()
            publish()
            return
        }
        start()
    }

    /// 点按脉冲：按压弹簧目标置 1，0.12s 后自动释放回 0。
    public func pulsePress(_ tabID: String) {
        guard Self.tabIDs.contains(tabID) else { return }
        if reduceMotion { return }
        pressSprings[tabID]?.target = 1
        pressHoldRemaining[tabID] = TabBarMorphParameters.pressHoldSeconds
        start()
    }

    /// 减弱动效：开启即全部弹簧直达终态并停表。
    public func setReduceMotion(_ reduce: Bool) {
        reduceMotion = reduce
        if reduce {
            snapAll()
            publish()
            stop()
        }
    }

    /// 供视图读取的单格快照。
    public func value(for tabID: String) -> TabBarMorphValues {
        values[tabID] ?? TabBarMorphValues()
    }

    private func snapAll() {
        for id in Self.tabIDs {
            morphSprings[id]?.snapToTarget()
            liftSprings[id]?.snapToTarget()
            pressSprings[id]?.snapToTarget()
        }
        pressHoldRemaining.removeAll()
    }

    private func publish() {
        var next: [String: TabBarMorphValues] = [:]
        for id in Self.tabIDs {
            next[id] = TabBarMorphValues(
                morph: morphSprings[id]?.x ?? 0,
                lift: liftSprings[id]?.x ?? 0,
                press: pressSprings[id]?.x ?? 0,
                morphVelocity: morphSprings[id]?.v ?? 0
            )
        }
        values = next
        generation += 1
    }

    private func allSettled() -> Bool {
        guard pressHoldRemaining.isEmpty else { return false }
        for id in Self.tabIDs {
            if !(morphSprings[id]?.isSettled ?? true) { return false }
            if !(liftSprings[id]?.isSettled ?? true) { return false }
            if !(pressSprings[id]?.isSettled ?? true) { return false }
        }
        return true
    }

    /// 单步推进 dt（秒）：按压脉冲到期释放＋240Hz 子步积分。
    private func advance(_ dt: Double) {
        guard dt > 0 else { return }
        let clamped = min(dt, 0.1)
        for id in Self.tabIDs {
            if let remaining = pressHoldRemaining[id] {
                let next = remaining - clamped
                if next <= 0 {
                    pressSprings[id]?.target = 0
                    pressHoldRemaining.removeValue(forKey: id)
                } else {
                    pressHoldRemaining[id] = next
                }
            }
        }
        // 240Hz 子步（ref.swift:234-239）。
        let n = max(1, Int((clamped * 240).rounded(.up)))
        let h = clamped / Double(n)
        for _ in 0..<n {
            for id in Self.tabIDs {
                morphSprings[id]?.step(h)
                liftSprings[id]?.step(h)
                pressSprings[id]?.step(h)
            }
        }
        publish()
        if allSettled() { stop() }
    }

    private func start() {
#if canImport(UIKit)
        guard displayLink == nil else { return }
        lastTimestamp = nil
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
#else
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            Task { @MainActor in self.advance(1.0 / 60.0) }
        }
#endif
    }

    private func stop() {
#if canImport(UIKit)
        displayLink?.invalidate()
        displayLink = nil
        lastTimestamp = nil
#else
        timer?.invalidate()
        timer = nil
#endif
    }

#if canImport(UIKit)
    @objc private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        guard let last = lastTimestamp else { lastTimestamp = now; return }
        let dt = now - last
        lastTimestamp = now
        advance(dt)
    }
#endif
}

// MARK: - TabBarMorphIcon

/// 原生 TabView tabItem 的图标 morph 包装：选中图标按 sel 弹簧
/// 做弹性位移＋抬升放大，未选中图标回落；按压走 plusPress。
/// 只做 scale／offset 渲染变换，不改布局、不改颜色、不挂手势
/// （手势会与 UITabBar 的点按竞争，见 PARAMS.md），
/// 无障碍标签由调用方传入、原值透传。
public struct TabBarMorphIcon<Content: View>: View {
    @ObservedObject var engine: TabBarMorphEngine
    let tabID: String
    let accessibilityLabel: String?
    let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        engine: TabBarMorphEngine,
        tabID: String,
        accessibilityLabel: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.engine = engine
        self.tabID = tabID
        self.accessibilityLabel = accessibilityLabel
        self.content = content()
    }

    public var body: some View {
        let values = engine.value(for: tabID)
        let _ = engine.generation
        let lift = values.lift
        let velocity = values.morphVelocity
        // 速度拉伸／压扁（ref.swift:1117-1118，逐字公式）。
        let stretch = 1 + min(
            TabBarMorphParameters.stretchCap,
            abs(velocity) * TabBarMorphParameters.stretchPerVelocity
        )
        let squashY = 1 - min(
            TabBarMorphParameters.squashCap,
            abs(velocity) * TabBarMorphParameters.squashPerVelocity
        )
        // 速度前导（ref.swift:1123）。
        let lead = max(-1, min(1, velocity * TabBarMorphParameters.leadPerVelocity))
            * TabBarMorphParameters.leadPoints
        let pressScale = 1 - TabBarMorphParameters.pressShrink * values.press
        morphedContent
            .scaleEffect(
                x: (1 + TabBarMorphParameters.widthGrowth * lift) * stretch * pressScale,
                y: (1 + TabBarMorphParameters.heightGrowth * lift) * squashY * pressScale
            )
            .offset(x: lead, y: -TabBarMorphParameters.liftPoints * lift)
            .onAppear { engine.setReduceMotion(reduceMotion) }
            .onChange(of: reduceMotion) { _, newValue in
                engine.setReduceMotion(newValue)
            }
    }

    @ViewBuilder
    private var morphedContent: some View {
        if let accessibilityLabel {
            content.accessibilityLabel(accessibilityLabel)
        } else {
            content
        }
    }
}
