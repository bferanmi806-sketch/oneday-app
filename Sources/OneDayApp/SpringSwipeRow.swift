import OneDayDesign
import SwiftUI
import UIKit

// MARK: - 侧滑快捷操作弹性行（Swipe-to-Action Spring Row）
//
// 参考实现：stringers.io「E18 · Swipe-to-Action Spring Row」
// （swipe-to-action-spring-row.swift，真机 60fps 实录）。
// 全 App 统一取代系统 .swipeActions（2026-12-06）：
// - 拖到 open 止点前 1:1 跟手，之后橡皮筋 ×0.5，反向 ×0.15；
// - 动作胶囊由正圆长出，宽过 0.6 基宽后渐显文字，超拉继续拉伸；
// - 松手 >72pt 弹到 open（spring 0.36/0.80），否则回弹关闭
//   （spring 0.36/0.84）；
// - 点动作：带 doneTitle 的动作「涨满整行」（spring 0.40/0.86）
//   ＋完成文案，0.34s 后执行（参考 commit→collapse 间隔）；
//   不带的（需二次确认的删除等）回弹关闭后执行；
// - 点开着的行本体＝关闭。
// 几何、橡皮筋、胶囊公式逐值照抄参考（SpringSwipeGeometry /
// SpringSwipePill）；参考只有尾侧，首侧为镜像。
// 减少动态效果：拖拽仍跟手，回弹/涨满改 0.2s easeOut。
// 无障碍：每个动作同挂 accessibilityAction（系统左滑同等可达）。

/// 参考实现的动作配色（逐值保留）：归档蓝 #2F6BFF、删除橙红 #FF5533。
/// 单独成组而不改用主题色——侧滑动作是「破坏性/收纳性」的强语义色，
/// 跟随主题会削弱它的警示功能，也与参考实录不一致。
enum SpringSwipePalette {
    static let archive = Color(.sRGB, red: 47.0 / 255, green: 107.0 / 255, blue: 255.0 / 255, opacity: 1)
    static let delete = Color(.sRGB, red: 255.0 / 255, green: 85.0 / 255, blue: 51.0 / 255, opacity: 1)
}

/// 一个侧滑动作
struct SpringSwipeAction: Identifiable {
    let id: String
    var title: String
    var systemImage: String
    var tint: Color
    /// 涨满后显示的完成文案（如「已归档」）；nil＝不涨满、
    /// 回弹关闭后再执行（适合会弹二次确认的动作）
    var doneTitle: String?
    var isEnabled: Bool
    var action: () -> Void

    init(
        _ title: String,
        systemImage: String,
        tint: Color = DesignTokens.accent,
        doneTitle: String? = nil,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.id = title
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.doneTitle = doneTitle
        self.isEnabled = isEnabled
        self.action = action
    }

    /// 破坏性动作（参考 ember 红橙 → 项目 DesignTokens.danger）
    static func destructive(
        _ title: String = "删除",
        systemImage: String = "trash.fill",
        doneTitle: String? = nil,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) -> SpringSwipeAction {
        SpringSwipeAction(
            title, systemImage: systemImage, tint: SpringSwipePalette.delete,
            doneTitle: doneTitle, isEnabled: isEnabled, action: action
        )
    }

    /// 收纳类动作（参考 Archive 蓝）
    static func archive(
        _ title: String = "归档",
        systemImage: String = "archivebox.fill",
        doneTitle: String? = nil,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) -> SpringSwipeAction {
        SpringSwipeAction(
            title, systemImage: systemImage, tint: SpringSwipePalette.archive,
            doneTitle: doneTitle, isEnabled: isEnabled, action: action
        )
    }
}

extension View {
    /// 弹性侧滑：trailing＝左滑露出（右侧），leading＝右滑露出。
    /// 动作数组为空的一侧不响应。`allowsFullSwipe`：超拉过
    /// open＋80pt 松手直接执行该侧第一个动作（系统同名语义）
    func springSwipeActions(
        leading: [SpringSwipeAction] = [],
        trailing: [SpringSwipeAction] = [],
        allowsFullSwipe: Bool = false
    ) -> some View {
        modifier(SpringSwipeRowModifier(
            leading: leading.filter(\.isEnabled),
            trailing: trailing.filter(\.isEnabled),
            allowsFullSwipe: allowsFullSwipe
        ))
    }
}

// MARK: - 参考参数（逐值照抄）

enum SpringSwipeMotion {
    static let open = Animation.spring(response: 0.36, dampingFraction: 0.80)
    static let close = Animation.spring(response: 0.36, dampingFraction: 0.84)
    static let commit = Animation.spring(response: 0.40, dampingFraction: 0.86)
    /// commit→collapse（参考 Score.collapse − Score.commit）
    static let commitToAction: Double = 2.20 - 1.86
    /// 松手打开阈值（参考 dragEnd v > 72）
    static let openThreshold: CGFloat = 72
    /// 关方向单独阈值（新规则，2026-12-06 先生亲裁「关方向单独设低阈值」；
    /// 不在 Stringers E18 原文里——原文只定开阈值 72，关靠点行本体 tapRow，
    /// 3 动作行无口径）：行已打开时往右拉回的距离达到此值即松手关上。
    /// 取 open 的三成、下限 24pt：开用 open×0.6 的比例，关取其一半，
    /// 关永远比开便宜；下限防最小行（open 62）关得太灵敏。
    /// pending 行（open 234.5）：拉回 70.4pt 即关（原需 162.5pt）；
    /// 单动作窄行（open 81.5）：拉回 24.5pt（原需 32.6pt，不变坏）。
    static func closeDragThreshold(open: CGFloat) -> CGFloat {
        max(24, open * 0.3)
    }
    /// 全滑执行：越过 open 后再拉的距离
    static let fullSwipeOvershoot: CGFloat = 80
}

enum SpringSwipeGeometry {
    static let pillH: CGFloat = 44
    static let gap: CGFloat = 6
    /// pills ↔ 行缘
    static let edge: CGFloat = 10
    /// pills ↔ 滑动面
    static let lead: CGFloat = 8
    /// 胶囊内：图标 12.5、图文距 5、文字 13.5 semibold；左右内距
    /// 按参考 Archive 胶囊 86pt 反推（≈9pt/侧）
    static let iconSize: CGFloat = 12.5
    static let labelSize: CGFloat = 13.5
    static let inner: CGFloat = 18

    /// 参考 Geo.rubber：1:1 至 open，之后 ×0.5；反向 ×0.15
    static func rubber(_ x: CGFloat, open: CGFloat) -> CGFloat {
        if x < 0 { return x * 0.15 }
        if x <= open { return x }
        return open + (x - open) * 0.5
    }

    static func textWidth(_ s: String, size: CGFloat, weight: UIFont.Weight) -> CGFloat {
        let font = UIFont.systemFont(ofSize: size, weight: weight)
        return ceil((s as NSString).size(withAttributes: [.font: font]).width) + 1
    }

    /// 胶囊基宽（参考 archiveW/deleteW 的等价：图标＋距＋文字＋内距）
    static func baseWidth(_ title: String) -> CGFloat {
        max(pillH, iconSize + 5 + textWidth(title, size: labelSize, weight: .semibold) + inner)
    }

    /// open 止点：edge + Σ基宽 + gaps + lead
    static func openStop(_ actions: [SpringSwipeAction]) -> CGFloat {
        guard !actions.isEmpty else { return 0 }
        let widths = actions.map { baseWidth($0.title) }.reduce(0, +)
        return edge + widths + gap * CGFloat(actions.count - 1) + lead
    }

    @inline(__always) static func clamp01(_ x: Double) -> Double { min(max(x, 0), 1) }
    @inline(__always) static func smooth(_ x: Double) -> Double {
        let t = clamp01(x); return t * t * (3 - 2 * t)
    }
}

// MARK: - 全局「同时只开一行」

@MainActor
@Observable
final class SpringSwipeOpenRow {
    static let shared = SpringSwipeOpenRow()
    var id: UUID?
}

// MARK: - 行修饰

private struct SpringSwipeRowModifier: ViewModifier {
    let leading: [SpringSwipeAction]
    let trailing: [SpringSwipeAction]
    let allowsFullSwipe: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layoutDirection

    @State private var rowID = UUID()
    /// 带号拉开量：>0 尾侧（左滑）、<0 首侧（右滑）
    @State private var reveal: CGFloat = 0
    /// 涨满进度（参考 c）
    @State private var commit: CGFloat = 0
    @State private var committedID: String?
    @State private var pressedID: String?
    @State private var dragBase: CGFloat?
    @State private var axisLocked: Bool?
    @State private var size: CGSize = .zero

    private var openRow: SpringSwipeOpenRow { .shared }

    func body(content: Content) -> some View {
        if leading.isEmpty && trailing.isEmpty {
            content
        } else {
            track(content)
        }
    }

    private func track(_ content: Content) -> some View {
        SpringSwipeTrack(
            reveal: reveal,
            commit: commit,
            size: size,
            leading: leading,
            trailing: trailing,
            committedID: committedID,
            pressedID: pressedID,
            content: AnyView(content
                .contentShape(Rectangle())
                .allowsHitTesting(reveal == 0 && commit == 0)
            ),
            onTapAction: tap,
            onPress: { pressedID = $0 }
        )
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .contentShape(Rectangle())
        // 开着时点行本体＝关闭（参考 tapRow）
        // 开着的行点本体＝关闭
        .onTapGesture { if reveal != 0 { close() } }
        // 手势仲裁走 UIKit（照 SwipeReplyPanBridge 同构）：
        // SwiftUI 的 simultaneousGesture 不取消行内 Button，
        // 松手会被当成点击打开详情（真机报障 2026-12-06）。
        // 方向锁识别器只认横滑，began 即 cancelsTouchesInView
        // 掐掉按钮触摸；竖向判死让给列表滚动。
        .background(
            SpringSwipePanBridge(
                onChanged: panChanged,
                onEnded: panEnded
            )
            .allowsHitTesting(false)
        )
        .clipped()
        .onChange(of: openRow.id) { _, other in
            if other != rowID, reveal != 0, commit == 0 { close() }
        }
        .accessibilityActions {
            ForEach(leading + trailing) { action in
                Button(action.title) { action.action() }
            }
        }
    }

    // MARK: 手势回调（UIKit 桥）

    private func panChanged(_ translationX: CGFloat) {
        guard commit == 0 else { return }
        if dragBase == nil {
            dragBase = reveal
            openRow.id = rowID
        }
        // 左滑为尾侧（reveal 正），右滑为首侧（负）
        let dx = layoutDirection == .rightToLeft ? translationX : -translationX
        reveal = rubbered((dragBase ?? 0) + dx)
    }

    private func panEnded() {
        guard let base = dragBase else { return }
        dragBase = nil
        release(from: base)
    }

    /// 两侧各自走参考橡皮筋（越过该侧 open ×0.5、该侧无动作 ×0.15）
    private func rubbered(_ x: CGFloat) -> CGFloat {
        if x >= 0 {
            guard !trailing.isEmpty else { return x * 0.15 }
            return SpringSwipeGeometry.rubber(x, open: SpringSwipeGeometry.openStop(trailing))
        } else {
            guard !leading.isEmpty else { return x * 0.15 }
            return -SpringSwipeGeometry.rubber(-x, open: SpringSwipeGeometry.openStop(leading))
        }
    }

    /// 松手裁决。from 是本次手势起点的拉开量：0＝从合着的行打开，
    /// ≠0＝从已打开的行关回。关方向走单独的低阈值（拉回距离），
    /// 开方向沿用原规则（min(72, open×0.6)）不动。
    private func release(from dragBase: CGFloat) {
        let side = reveal >= 0 ? trailing : leading
        let open = SpringSwipeGeometry.openStop(side)
        let magnitude = abs(reveal)
        if allowsFullSwipe, let first = side.first,
           magnitude > open + SpringSwipeMotion.fullSwipeOvershoot * 0.5 {
            // 超拉 80pt（橡皮筋后 ×0.5＝40）：直接执行首个动作
            tap(first)
            return
        }
        if abs(dragBase) > 0 {
            // 关方向：拉回距离够了即关，不够弹回打开
            if abs(dragBase) - magnitude >= SpringSwipeMotion.closeDragThreshold(open: open) {
                close()
            } else {
                Haptics.selection()
                withAnimation(anim(SpringSwipeMotion.open)) {
                    reveal = reveal >= 0 ? open : -open
                }
            }
            return
        }
        if magnitude > min(SpringSwipeMotion.openThreshold, open * 0.6), !side.isEmpty {
            Haptics.selection()
            withAnimation(anim(SpringSwipeMotion.open)) {
                reveal = reveal >= 0 ? open : -open
            }
        } else {
            close()
        }
    }

    private func close() {
        withAnimation(anim(SpringSwipeMotion.close)) { reveal = 0 }
        if openRow.id == rowID { openRow.id = nil }
    }

    private func anim(_ a: Animation) -> Animation {
        reduceMotion ? .easeOut(duration: 0.2) : a
    }

    // MARK: 点动作（参考 commit）

    private func tap(_ action: SpringSwipeAction) {
        guard commit == 0 else { return }
        guard action.doneTitle != nil else {
            close()
            action.action()
            return
        }
        Haptics.impact(.light)
        committedID = action.id
        withAnimation(anim(SpringSwipeMotion.commit)) { commit = 1 }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(SpringSwipeMotion.commitToAction))
            action.action()
            // 行若因动作被移除，以下复位不可见；仍在则回原样
            try? await Task.sleep(for: .seconds(0.42))
            var t = Transaction(animation: nil)
            t.disablesAnimations = true
            withTransaction(t) {
                commit = 0
                reveal = 0
                committedID = nil
            }
            if openRow.id == rowID { openRow.id = nil }
        }
    }
}

// MARK: - 轨道层（Animatable：拉开量/涨满逐帧重算几何，同参考纯函数）

private struct SpringSwipeTrack: View, Animatable {
    nonisolated var reveal: CGFloat
    nonisolated var commit: CGFloat
    let size: CGSize
    let leading: [SpringSwipeAction]
    let trailing: [SpringSwipeAction]
    let committedID: String?
    let pressedID: String?
    let content: AnyView
    let onTapAction: (SpringSwipeAction) -> Void
    let onPress: (String?) -> Void

    nonisolated var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(reveal, commit) }
        set { reveal = newValue.first; commit = newValue.second }
    }

    var body: some View {
        let W = max(size.width, 1)
        let trailingSide = reveal >= 0
        let actions = trailingSide ? trailing : leading
        let r = max(abs(reveal), 0)
        let c = Double(commit)
        let open = SpringSwipeGeometry.openStop(actions)
        // 参考 heroRow：滑动面位移与动作轨
        let shift = r + CGFloat(c) * (W - r)
        let left = W - (r + CGFloat(c) * (W - r)) + SpringSwipeGeometry.lead + 2 * CGFloat(c)
        let avail = max(0, W - SpringSwipeGeometry.edge - left)
        let n = CGFloat(max(actions.count, 1))
        let gap = SpringSwipeGeometry.gap * CGFloat(1 - c) * min(1, avail / 60)
        let pillSpan = max(0, avail - gap * (n - 1))
        let bases = actions.map { SpringSwipeGeometry.baseWidth($0.title) }
        let total = max(bases.reduce(0, +), 1)
        let widths: [CGFloat] = actions.indices.map { i in
            let share = bases[i] / total
            let mine = actions[i].id == committedID
            return pillSpan * share * CGFloat(1 - c) + (mine ? pillSpan * CGFloat(c) : 0)
        }
        let sheetOpacity = 1 - 0.42 * min(1, Double(r / max(open, 1)))
        let pillH = min(SpringSwipeGeometry.pillH, max(size.height - 8, 24))

        ZStack(alignment: .topLeading) {
            // 动作轨（在滑动面之下）
            ForEach(Array(actions.enumerated()), id: \.element.id) { i, action in
                let before = widths[..<i].reduce(0, +) + gap * CGFloat(i)
                let x = left + before + widths[i] / 2
                SpringSwipePill(
                    width: widths[i],
                    base: bases[i],
                    height: pillH,
                    color: action.tint,
                    icon: action.systemImage,
                    label: action.title,
                    doneLabel: action.doneTitle ?? action.title,
                    done: action.id == committedID ? c : 0,
                    pressed: pressedID == action.id ? 1 : 0
                )
                .onTapGesture { onTapAction(action) }
                .onLongPressGesture(minimumDuration: 0, maximumDistance: 20, pressing: { down in
                    onPress(down ? action.id : nil)
                }, perform: {})
                .position(
                    x: trailingSide ? x : W - x,
                    y: size.height / 2
                )
                .allowsHitTesting(r > 4)
            }
            content
                .frame(width: size.width == 0 ? nil : W,
                       height: size.height == 0 ? nil : size.height)
                .opacity(sheetOpacity)
                .offset(x: trailingSide ? -shift : shift)
        }
    }
}

// MARK: - 胶囊（参考 ActionPill，逐式照抄；u＝1）

private struct SpringSwipePill: View {
    let width: CGFloat
    let base: CGFloat
    let height: CGFloat
    let color: Color
    let icon: String
    let label: String
    let doneLabel: String
    let done: Double
    let pressed: Double

    var body: some View {
        let full = height
        let w = max(width, 0)
        let side = min(full, w)                    // 长到高度前一直是正圆
        let k = SpringSwipeGeometry.smooth(Double((w - base * 0.60) / (base * 0.30)))
        let iconIn = SpringSwipeGeometry.smooth(Double((w - 14) / 16))
        let dn = SpringSwipeGeometry.smooth(done * 1.5)
        let labelW = SpringSwipeGeometry.textWidth(
            label, size: SpringSwipeGeometry.labelSize, weight: .semibold
        )

        Capsule(style: .continuous)
            .fill(color)
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(LinearGradient(
                        colors: [DesignTokens.highlightWhite.opacity(0.34), DesignTokens.highlightWhite.opacity(0.04)],
                        startPoint: .top, endPoint: .bottom
                    ), lineWidth: 0.5)
            )
            .frame(width: w, height: side)
            .shadow(color: color.opacity(0.26 * iconIn), radius: 7, x: 0, y: 4)
            .overlay(
                ZStack {
                    HStack(spacing: 5 * CGFloat(k)) {
                        Image(systemName: icon)
                            .font(.system(size: SpringSwipeGeometry.iconSize, weight: .semibold))
                        Text(label)
                            .font(.system(size: SpringSwipeGeometry.labelSize, weight: .semibold))
                            .fixedSize()
                            .frame(width: labelW * CGFloat(k), alignment: .leading)
                            .clipped()
                            .opacity(k)
                    }
                    .opacity(1 - dn)

                    HStack(spacing: 6) {
                        Image(systemName: "checkmark")
                            .font(.system(size: SpringSwipeGeometry.iconSize, weight: .bold))
                        Text(doneLabel)
                            .font(.system(size: SpringSwipeGeometry.labelSize, weight: .semibold))
                            .fixedSize()
                    }
                    .opacity(dn)
                    .scaleEffect(0.94 + 0.06 * dn)
                }
                .foregroundStyle(DesignTokens.onAccent)
                .blur(radius: 1.5 * CGFloat(dn * (1 - dn) * 4))
                .scaleEffect(min(1, side / full) * 0.2 + 0.8)
                .opacity(iconIn)
            )
            .scaleEffect(1 - 0.045 * pressed)
            .animation(.snappy(duration: 0.16), value: pressed)
            .opacity(Double(min(1, w / 12)))
            .contentShape(Capsule())
            .accessibilityHidden(true)
    }
}

// MARK: - 横滑手势桥（UIKit 方向锁，照 SwipeReplyPanBridge 同构）
//
// 为什么不用 SwiftUI `DragGesture`：行内容多为 Button/NavigationLink，
// `.simultaneousGesture` 只是「同时识别」，不会取消行按钮——横向拖完
// 松手，按钮照常触发，页面被打开（真机报障 2026-12-06）。
// 这里换成 UIKit 识别器：方向锁只认横滑；一旦 began，
// `cancelsTouchesInView` 当场取消行内控件的触摸；纵向判死让列表滚动。

private struct SpringSwipePanBridge: UIViewRepresentable {
    let onChanged: (CGFloat) -> Void
    let onEnded: () -> Void

    func makeUIView(context: Context) -> SpringSwipePanHost {
        let view = SpringSwipePanHost()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.onChanged = onChanged
        view.onEnded = onEnded
        return view
    }

    func updateUIView(_ uiView: SpringSwipePanHost, context: Context) {
        uiView.onChanged = onChanged
        uiView.onEnded = onEnded
        uiView.installIfNeeded()
    }

    static func dismantleUIView(_ uiView: SpringSwipePanHost, coordinator: ()) {
        uiView.uninstall()
    }
}

/// 行侧滑识别器的 UIKit 宿主：与 SwipeReplyPanBridge 同构——
/// 识别器装在宿主滚动视图（List 的 UITableView/UICollectionView）
/// 上、而非 background 容器的直接父级；滚动视图的纵滚经
/// require(toFail:) 等横滑先失败。根因（2026-12-06 实查）：
/// 旧实现把识别器挂在 background 容器的直接父级上，List
/// 纵滚的 pan 先认出并取消行内触摸，横滑识别器永远等不到
/// began；且无失败依赖、无辖区圈定、无承载换人重装。
final class SpringSwipePanHost: UIView, UIGestureRecognizerDelegate {
    var onChanged: ((CGFloat) -> Void)?
    var onEnded: (() -> Void)?

    private weak var installedScrollView: UIScrollView?
    private var pan: HorizontalSwipePanGestureRecognizer?
    private var retryScheduled = false

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        installIfNeeded()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        installIfNeeded()
    }

    /// 定位宿主滚动视图并安装（幂等：已装在同一滚动视图上
    /// 直接返回；承载换人时旧识别器随旧视图走、本视图在
    /// 新视图上补装——与 SwipeReplyPanInstallerView 同口径）
    func installIfNeeded() {
        guard let scrollView = findHostingScrollView() else {
            if window != nil, !retryScheduled {
                retryScheduled = true
                DispatchQueue.main.async { [weak self] in
                    self?.retryScheduled = false
                    self?.installIfNeeded()
                }
            }
            return
        }
        if installedScrollView === scrollView, pan != nil {
            return
        }
        uninstall()
        let recognizer = HorizontalSwipePanGestureRecognizer(
            target: self, action: #selector(handlePan(_:))
        )
        // began 后取消行内控件触摸——这是修掉「侧滑变点击」的关键
        recognizer.cancelsTouchesInView = true
        recognizer.delaysTouchesEnded = false
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = self
        scrollView.addGestureRecognizer(recognizer)
        // 失败依赖（纵滚让行）：列表纵滚须等本行横滑先失败才开始
        scrollView.panGestureRecognizer.require(toFail: recognizer)
        installedScrollView = scrollView
        pan = recognizer
    }

    func uninstall() {
        if let pan, let installedScrollView {
            installedScrollView.removeGestureRecognizer(pan)
        }
        pan = nil
        installedScrollView = nil
    }

    /// 桥视图是行内容的 background、恒在宿主滚动视图子树内——
    /// ascend 直达（与 SwipeReplyPanInstallerView 同口径）
    private func findHostingScrollView() -> UIScrollView? {
        var ancestor = superview
        var hops = 0
        while let current = ancestor, hops < 16 {
            if let scroll = current as? UIScrollView {
                return scroll
            }
            ancestor = current.superview
            hops += 1
        }
        return nil
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .changed:
            onChanged?(recognizer.translation(in: recognizer.view).x)
        case .ended, .cancelled, .failed:
            if recognizer.state == .ended || recognizer.state == .cancelled {
                onEnded?()
            }
        default:
            break
        }
    }

    // MARK: - UIGestureRecognizerDelegate（仲裁）

    /// 辖区圈定：触点起始位置落在本行帧内才接收
    /// （桥视图＝行内容 background、其帧即行帧；
    /// 坐标换算到滚动视图内容系，与触点同系比对）
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldReceive touch: UITouch
    ) -> Bool {
        guard let scrollView = installedScrollView else { return false }
        let point = touch.location(in: scrollView)
        let rowFrame = convert(bounds, to: scrollView)
        return rowFrame.contains(point)
    }

    /// 与任何识别器都不同时识别：成败只走方向锁
    /// 与失败依赖两条明路，不留并行含糊面
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRequireFailureOf otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
    }
}

/// 方向锁横滑识别器：began 之前吞掉位移自判方向——
/// 横滑放行（左右都算），竖向当场判死，交还列表滚动
final class HorizontalSwipePanGestureRecognizer: UIPanGestureRecognizer {
    private var startPoint: CGPoint?
    /// 锁距（与参考 DragGesture(minimumDistance: 6) 一致）
    static let lockDistance: CGFloat = 6

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        startPoint = touches.first?.location(in: view)
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible else {
            super.touchesMoved(touches, with: event)
            return
        }
        guard let start = startPoint, let view, let touch = touches.first else {
            super.touchesMoved(touches, with: event)
            return
        }
        let point = touch.location(in: view)
        let dx = point.x - start.x
        let dy = point.y - start.y
        if abs(dx) < Self.lockDistance, abs(dy) < Self.lockDistance { return }
        if abs(dx) > abs(dy) * 1.2 {
            super.touchesMoved(touches, with: event)
        } else {
            state = .failed
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible {
            state = .failed
        } else {
            super.touchesEnded(touches, with: event)
        }
        startPoint = nil
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible {
            state = .failed
        } else {
            super.touchesCancelled(touches, with: event)
        }
        startPoint = nil
    }

    override func reset() {
        super.reset()
        startPoint = nil
    }
}
