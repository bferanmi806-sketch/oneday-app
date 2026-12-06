import OneDayCore
import SwiftUI
import UIKit

// MARK: - 多档位吸附底部抽屉（Multi-Detent Spring Sheet）
//
// 参考实现：stringers.io E15《Multi-Detent Spring Sheet》
// （真机 60fps 实录验证，2026-12-06 拉取，见 workspace/multi-detent-sheet-20261206/
// ref.swift；实录 540×540/5.37s/547 帧）。弹簧、时序、缓动参数逐值照抄
// 参考实现 Motion enum；颜色走项目既有令牌（Palette），不抄参考的地图配色
// （抄形不抄色）。参考是 340pt 方卡演示（地图＋抽屉）；本组件只搬抽屉本体
// （三档吸附弹簧＋橡皮筋拖拽＋速度预判＋抓手弯折＋遮罩跟随＋分段揭示），
// 地图层、自动播放、手形光标三个演示件不搬。
//
// 与参考的差异（有意改动，非参数漂移）：
// 1. 档位高度：参考是方卡内绝对高度（98/216/290）；本组件按容器高度比例
//    取同比例（98/340、216/340、290/340），屏高自适应。
// 2. 关闭：参考演示无关闭（循环播放）；本组件加下滑关闭（预判高度低于
//    Peek 档 90pt 即关闭）＋点遮罩关闭。
// 3. 键盘：表单类抽屉弹键盘时可用高度扣掉键盘高，避免输入框被盖住。
// 4. 减弱动效：开启时不走弹簧，直接跳到目标档位（与胶囊水滴／登录环同口径）。

// MARK: - 动效令牌（逐值照抄参考实现 Motion enum）

public enum MultiDetentMotion {
    /// 吸附：弹簧 0.42s / 阻尼 0.84（参考 Motion.snap）
    public static let snap = Animation.spring(response: 0.42, dampingFraction: 0.84)
    /// 回落到 Peek：弹簧 0.44s / 阻尼 0.86（参考 Motion.drop）
    public static let drop = Animation.spring(response: 0.44, dampingFraction: 0.86)
    /// 按压：弹簧 0.34s / 阻尼 0.82（参考 Motion.press）
    public static let press = Animation.spring(response: 0.34, dampingFraction: 0.82)
    /// 橡皮筋越界系数 0.22（参考 drag 越界分支）
    public static let rubberBand: CGFloat = 0.22
    /// 拖拽最小距离 3pt（参考 DragGesture minimumDistance）
    public static let dragMinimumDistance: CGFloat = 3
    /// 抓手弯折量 3.2 × lift（参考 Grabber bend: 3.2 * unit(b)）
    public static let grabberBend: CGFloat = 3.2
    /// 抓手尺寸 36 × 8、线宽 5（参考 Grabber）
    public static let grabberWidth: CGFloat = 36
    public static let grabberHeight: CGFloat = 8
    public static let grabberLineWidth: CGFloat = 5
    /// 抓取时抓手横向拉伸 1.14（参考 scaleEffect x: grabbing ? 1.14 : 1）
    public static let grabberPressedScaleX: CGFloat = 1.14
    /// 抓手区高度 22（参考 .frame(height: 22)）
    public static let grabberAreaHeight: CGFloat = 22
    /// 遮罩不透明度：0.035 × rise ＋ 0.18 × lift（参考 Stage 遮罩公式）
    public static let scrimRiseOpacity: Double = 0.035
    public static let scrimLiftOpacity: Double = 0.18
    /// 抽屉顶圆角 30（参考 UnevenRoundedRectangle top 30）
    public static let topCornerRadius: CGFloat = 30
    /// 分段揭示：上浮 7pt、模糊 2pt（参考 Reveal）
    public static let revealRise: CGFloat = 7
    public static let revealBlur: CGFloat = 2
    /// 下滑关闭：预判高度低于 Peek 档此距离即关闭（本组件新增，参考无关闭）
    public static let dismissDistance: CGFloat = 90
}

/// 档位：Peek → Half → Full。高度取参考在 340pt 方卡内的同比例。
public enum MultiDetent: CaseIterable {
    case peek
    case half
    case full

    /// 占容器高度的比例（参考 98/340、216/340、290/340）
    public var fraction: CGFloat {
        switch self {
        case .peek: return 98 / 340
        case .half: return 216 / 340
        case .full: return 290 / 340
        }
    }
}

private func detentUnit(_ x: CGFloat) -> CGFloat { min(1, max(0, x)) }

/// 分段揭示进度：0 在 Peek → 1 在 Half；0 在 Half → 1 在 Full（参考 rise/lift）。
public enum MultiDetentProgress {
    public static func rise(height: CGFloat, peekHeight: CGFloat, halfHeight: CGFloat) -> CGFloat {
        detentUnit((height - peekHeight) / max(1, halfHeight - peekHeight))
    }

    public static func lift(height: CGFloat, halfHeight: CGFloat, fullHeight: CGFloat) -> CGFloat {
        detentUnit((height - halfHeight) / max(1, fullHeight - halfHeight))
    }
}

/// 当前抽屉高度（pt）：内容可用它算 rise/lift 进度做分段揭示。
private struct MultiDetentSheetHeightKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

public extension EnvironmentValues {
    var multiDetentSheetHeight: CGFloat {
        get { self[MultiDetentSheetHeightKey.self] }
        set { self[MultiDetentSheetHeightKey.self] = newValue }
    }
}

// MARK: - 分段揭示（逐值照抄参考 Reveal：不透明度＋上浮 7pt＋模糊 2pt）

public struct MultiDetentReveal: ViewModifier {
    public let progress: CGFloat

    public init(progress: CGFloat) {
        self.progress = progress
    }

    public func body(content: Content) -> some View {
        content
            .opacity(progress)
            .offset(y: MultiDetentMotion.revealRise * (1 - progress))
            .blur(radius: MultiDetentMotion.revealBlur * (1 - progress))
    }
}

public extension View {
    /// 分段揭示：progress 0 → 1 时内容淡入＋上浮＋去模糊。
    func multiDetentReveal(_ progress: CGFloat) -> some View {
        modifier(MultiDetentReveal(progress: progress))
    }
}

// MARK: - 抓手（逐值照抄参考 Grabber：平 pill 在顶档弯成浅下 chevron）

struct MultiDetentGrabber: Shape {
    var bend: CGFloat

    var animatableData: CGFloat {
        get { bend }
        set { bend = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let y = rect.midY - bend / 2
        p.move(to: CGPoint(x: rect.minX + 2.5, y: y))
        p.addLine(to: CGPoint(x: rect.midX, y: y + bend))
        p.addLine(to: CGPoint(x: rect.maxX - 2.5, y: y))
        return p
    }
}

// MARK: - 抽屉宿主（overlay 实现，与 BlurScaleModalHost 同口径）

private struct MultiDetentSheetHost<Content: View>: View {
    @Binding var isPresented: Bool
    let detents: [MultiDetent]
    let initialDetent: MultiDetent
    let dismissOnScrimTap: Bool
    let onDismiss: (() -> Void)?
    let content: () -> Content

    @State private var height: CGFloat = 0
    @State private var detent: MultiDetent
    @State private var grabbing = false
    @State private var dragStart: CGFloat? = nil
    @State private var keyboardHeight: CGFloat = 0
    @State private var dismissNotified = false
    /// 320：内容是否挂载。host 是 overlay 常驻，旧形态下
    /// content() 求值无条件，其中 NavigationStack 会在
    /// 服务器页推页过渡期被构造，顶坏外层 boundPathChange
    /// （2026-12-06 真机 crash-1，EXC_BREAKPOINT）。与
    /// 317/318 修过的 blurScaleSheet 宿主同病同治：只在
    /// 打开或退场动画期间挂载内容，关后卸载。
    @State private var contentMounted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        isPresented: Binding<Bool>,
        detents: [MultiDetent],
        initialDetent: MultiDetent,
        dismissOnScrimTap: Bool,
        onDismiss: (() -> Void)?,
        @ViewBuilder content: @escaping () -> Content
    ) {
        _isPresented = isPresented
        self.detents = detents
        self.initialDetent = initialDetent
        self.dismissOnScrimTap = dismissOnScrimTap
        self.onDismiss = onDismiss
        self.content = content
        _detent = State(initialValue: initialDetent)
    }

    private var sortedDetents: [MultiDetent] {
        detents.sorted { $0.fraction < $1.fraction }
    }

    private func detentHeight(_ d: MultiDetent, availableHeight: CGFloat) -> CGFloat {
        availableHeight * d.fraction
    }

    private func heights(availableHeight: CGFloat) -> (lo: CGFloat, mid: CGFloat, hi: CGFloat) {
        let sorted = sortedDetents
        let lo = detentHeight(sorted.first ?? .peek, availableHeight: availableHeight)
        let hi = detentHeight(sorted.last ?? .full, availableHeight: availableHeight)
        let mid: CGFloat
        if sorted.count >= 3 {
            mid = detentHeight(sorted[sorted.count / 2], availableHeight: availableHeight)
        } else {
            mid = (lo + hi) / 2
        }
        return (lo, mid, hi)
    }

    var body: some View {
        GeometryReader { geo in
            let available = max(0, geo.size.height - keyboardHeight)
            let h = heights(availableHeight: available)
            let riseProgress = MultiDetentProgress.rise(height: height, peekHeight: h.lo, halfHeight: h.mid)
            let liftProgress = MultiDetentProgress.lift(height: height, halfHeight: h.mid, fullHeight: h.hi)
            ZStack(alignment: .bottom) {
                // 遮罩：不透明度跟抽屉高度 1:1（参考 Stage 遮罩公式逐值照抄）。
                DesignTokens.scrimBlack
                    .opacity(
                        MultiDetentMotion.scrimRiseOpacity * Double(riseProgress)
                            + MultiDetentMotion.scrimLiftOpacity * Double(liftProgress)
                    )
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard dismissOnScrimTap else { return }
                        requestDismiss()
                    }
                    .accessibilityHidden(true)
                    .allowsHitTesting(isPresented)
                // 抽屉本体。
                VStack(spacing: 0) {
                    grabber(liftProgress: liftProgress, availableHeight: available)
                    if contentMounted {
                        content()
                            .environment(\.multiDetentSheetHeight, height)
                    }
                }
                .frame(width: geo.size.width, height: max(0, height), alignment: .top)
                .background(sheetShape.fill(DesignTokens.pageBackground))
                .overlay(sheetShape.strokeBorder(DesignTokens.shadowBase.opacity(0.06), lineWidth: 0.5))
                .shadow(color: DesignTokens.shadowBase.opacity(0.12), radius: 20, x: 0, y: -6)
                .shadow(color: DesignTokens.shadowBase.opacity(0.05), radius: 1.5, x: 0, y: -0.5)
                .offset(y: geo.size.height - keyboardHeight - height)
                .gesture(drag(availableHeight: available))
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .ignoresSafeArea()
            .opacity(isPresented || height > 1 ? 1 : 0)
            .allowsHitTesting(isPresented)
            .onChange(of: isPresented) { _, newValue in
                if newValue {
                    contentMounted = true
                    dismissNotified = false
                    present(availableHeight: available)
                } else {
                    withAnimation(settleAnimation(for: .peek)) {
                        height = 0
                        grabbing = false
                    }
                    notifyDismissIfNeeded()
                    // 退场动画（drop 0.44s）跑完再卸载内容，避免
                    // 抽屉先变空；期间若又被重新打开，不碰挂载态。
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(0.45))
                        if !isPresented {
                            contentMounted = false
                        }
                    }
                }
            }
            .onAppear {
                if isPresented {
                    contentMounted = true
                    present(availableHeight: available)
                }
            }
            .onChange(of: keyboardHeight) { _, _ in
                guard isPresented else { return }
                withAnimation(settleAnimation(for: detent)) {
                    height = detentHeight(detent, availableHeight: available)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
                if let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect {
                    keyboardHeight = frame.height
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardHeight = 0
            }
        }
        .ignoresSafeArea()
    }

    private var sheetShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: MultiDetentMotion.topCornerRadius,
            topTrailingRadius: MultiDetentMotion.topCornerRadius,
            style: .continuous
        )
    }

    private func grabber(liftProgress: CGFloat, availableHeight: CGFloat) -> some View {
        MultiDetentGrabber(bend: MultiDetentMotion.grabberBend * detentUnit(liftProgress))
            .stroke(
                grabbing ? DesignTokens.secondaryText : DesignTokens.quaternaryText,
                style: StrokeStyle(lineWidth: MultiDetentMotion.grabberLineWidth, lineCap: .round, lineJoin: .round)
            )
            .frame(width: MultiDetentMotion.grabberWidth, height: MultiDetentMotion.grabberHeight)
            .scaleEffect(x: grabbing ? MultiDetentMotion.grabberPressedScaleX : 1, y: 1)
            .frame(maxWidth: .infinity)
            .frame(height: MultiDetentMotion.grabberAreaHeight)
            .contentShape(Rectangle())
            .onTapGesture { cycleDetent(availableHeight: availableHeight) }
            .accessibilityLabel(L10n.string("切换抽屉高度"))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("multiDetent.grabber")
    }

    private func settleAnimation(for d: MultiDetent) -> Animation {
        if reduceMotion { return .linear(duration: 0) }
        return d == .peek ? MultiDetentMotion.drop : MultiDetentMotion.snap
    }

    private func present(availableHeight: CGFloat) {
        detent = initialDetent
        if reduceMotion {
            height = detentHeight(initialDetent, availableHeight: availableHeight)
        } else {
            withAnimation(MultiDetentMotion.snap) {
                height = detentHeight(initialDetent, availableHeight: availableHeight)
            }
        }
    }

    /// 抓手点按循环档位（参考 onHandleTap → cycleDetent）。
    private func cycleDetent(availableHeight: CGFloat) {
        let sorted = sortedDetents
        guard let index = sorted.firstIndex(of: detent) else { return }
        let next = sorted[(index + 1) % sorted.count]
        settle(to: next, availableHeight: availableHeight)
    }

    private func settle(to d: MultiDetent, availableHeight: CGFloat) {
        detent = d
        let target = detentHeight(d, availableHeight: availableHeight)
        if reduceMotion {
            height = target
            grabbing = false
        } else {
            withAnimation(settleAnimation(for: d)) {
                height = target
                grabbing = false
            }
        }
    }

    private func requestDismiss() {
        isPresented = false
    }

    private func notifyDismissIfNeeded() {
        guard !dismissNotified else { return }
        dismissNotified = true
        onDismiss?()
    }

    // MARK: 拖拽——橡皮筋＋速度预判吸附（参考 TripCard.drag 逐值照抄）

    private func drag(availableHeight: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: MultiDetentMotion.dragMinimumDistance)
            .onChanged { g in
                if dragStart == nil {
                    dragStart = height
                    withAnimation(MultiDetentMotion.press) {
                        grabbing = true
                    }
                }
                let raw = (dragStart ?? height) - g.translation.height
                let h = heights(availableHeight: availableHeight)
                var v = raw
                if raw > h.hi { v = h.hi + (raw - h.hi) * MultiDetentMotion.rubberBand }
                if raw < h.lo { v = h.lo - (h.lo - raw) * MultiDetentMotion.rubberBand }
                height = v
            }
            .onEnded { g in
                let start = dragStart ?? height
                dragStart = nil
                let projected = start - g.predictedEndTranslation.height
                let h = heights(availableHeight: availableHeight)
                if projected < h.lo - MultiDetentMotion.dismissDistance {
                    requestDismiss()
                    return
                }
                let target = sortedDetents.min {
                    abs(detentHeight($0, availableHeight: availableHeight) - projected)
                        < abs(detentHeight($1, availableHeight: availableHeight) - projected)
                } ?? .peek
                settle(to: target, availableHeight: availableHeight)
            }
    }
}

// MARK: - 修饰器

private struct MultiDetentSheetModifier<ModalContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let detents: [MultiDetent]
    let initialDetent: MultiDetent
    let dismissOnScrimTap: Bool
    let onDismiss: (() -> Void)?
    let modalContent: () -> ModalContent

    func body(content: Content) -> some View {
        content.overlay {
            MultiDetentSheetHost(
                isPresented: $isPresented,
                detents: detents,
                initialDetent: initialDetent,
                dismissOnScrimTap: dismissOnScrimTap,
                onDismiss: onDismiss,
                content: modalContent
            )
        }
    }
}

public extension View {
    /// 多档位吸附底部抽屉：Peek → Half → Full 三档弹簧吸附，拖拽＋速度预判。
    /// - Parameters:
    ///   - isPresented: 呈现绑定；置 false 即下滑退场。
    ///   - detents: 启用的档位（默认三档全开）。
    ///   - initialDetent: 打开时的起始档位（默认 Peek，与参考一致）。
    ///   - dismissOnScrimTap: 点遮罩是否关闭（默认可关）。
    ///   - onDismiss: 关闭后回调（只调一次）。
    func multiDetentSheet<Content: View>(
        isPresented: Binding<Bool>,
        detents: [MultiDetent] = MultiDetent.allCases,
        initialDetent: MultiDetent = .peek,
        dismissOnScrimTap: Bool = true,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(MultiDetentSheetModifier(
            isPresented: isPresented,
            detents: detents,
            initialDetent: initialDetent,
            dismissOnScrimTap: dismissOnScrimTap,
            onDismiss: onDismiss,
            modalContent: content
        ))
    }
}
