import SwiftUI

// Stringers E16: https://stringers.io/motion/code/swiftui/blur-scale-modal-dialog.swift
public enum BlurScaleMotion {
    public static let present = Animation.spring(response: 0.52, dampingFraction: 0.68)
    public static let depthIn = Animation.smooth(duration: 0.60)
    public static let dismiss = Animation.smooth(duration: 0.42)
    public static let settle = Animation.spring(response: 0.42, dampingFraction: 0.78)
    public static let press = Animation.snappy(duration: 0.16)

    public static let restScale: CGFloat = 0.92
    public static let hiddenBlur: CGFloat = 2.5
    public static let backdropBlur: CGFloat = 16
    public static let dimOpacity: Double = 0.36
    public static let backdropRecede: CGFloat = 0.06
    public static let dragDismissDistance: CGFloat = 110
    public static let dragDismissFling: CGFloat = 260
    public static let rubberBandLimit: CGFloat = 46
    public static let dragFreeFactor: CGFloat = 0.86
    public static let dragScale: CGFloat = 0.06
    public static let cornerRadius: CGFloat = 36
    public static let dialogMaxWidth: CGFloat = 330
    public static let sheetMaxWidth: CGFloat = 560
    public static let maxHeightFraction: CGFloat = 0.86
}

@Observable
private final class BlurScaleBackdrop {
    var owner: UUID?
    var depth: CGFloat = 0
}

extension EnvironmentValues {
    @Entry fileprivate var blurScaleBackdrop: BlurScaleBackdrop?
}

private struct BlurScaleStage: ViewModifier {
    @State private var backdrop = BlurScaleBackdrop()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let depth = reduceMotion ? 0 : backdrop.depth
        content
            .scaleEffect(1 - BlurScaleMotion.backdropRecede * depth)
            .blur(radius: BlurScaleMotion.backdropBlur * depth)
            .environment(\.blurScaleBackdrop, backdrop)
    }
}

private struct BlurScaleModalHost<Content: View>: View {
    @Binding var isPresented: Bool
    let backdrop: BlurScaleBackdrop
    let dismissDisabled: Bool
    let onFinish: () -> Void
    let content: () -> Content

    @State private var shown = false
    @State private var depth: CGFloat = 0
    @State private var drag: CGSize = .zero
    @State private var transitionID = UUID()
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var dragProgress: CGFloat { min(max(drag.height / 240, 0), 1) }
    private var effectiveDepth: CGFloat { depth * (1 - 0.55 * dragProgress) }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                DesignTokens.scrimBlack
                    .opacity(BlurScaleMotion.dimOpacity * Double(effectiveDepth))
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if !dismissDisabled { requestDismiss() }
                    }
                    .accessibilityHidden(true)

                card(in: geometry.size)
                    .allowsHitTesting(shown)
                    .accessibilityHidden(!shown)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .blurScaleStage()
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) {
            if !dismissDisabled { requestDismiss() }
        }
        .task {
            await Task.yield()
            guard !Task.isCancelled else { return }
            if isPresented { present() } else { dismiss() }
        }
        .onChange(of: isPresented) { _, presented in
            if presented { present() } else { dismiss() }
        }
    }

    private func card(in available: CGSize) -> some View {
        let shape = RoundedRectangle(cornerRadius: BlurScaleMotion.cornerRadius)
        let visibility: Double = shown ? 1 : 0
        let scale = reduceMotion ? 1 : (shown ? 1 : BlurScaleMotion.restScale) * (1 - BlurScaleMotion.dragScale * dragProgress)

        return content()
            .frame(width: min(available.width * 0.80, BlurScaleMotion.dialogMaxWidth))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.8).allowsHitTesting(false))
            .blur(radius: shown || reduceMotion ? 0 : BlurScaleMotion.hiddenBlur)
            .opacity(visibility)
            .background {
                Group {
                    if !reduceTransparency {
                        shape.fill(.ultraThinMaterial)
                            .overlay(shape.fill(DesignTokens.sheetBackground.opacity(0.72)))
                    } else {
                        shape.fill(DesignTokens.sheetBackground)
                    }
                }
                    .shadow(color: DesignTokens.shadowBase.opacity(0.28), radius: 34, x: 0, y: 22)
                    .opacity(visibility)
            }
            .contentShape(shape)
            .gesture(modalDrag, isEnabled: !dismissDisabled && !reduceMotion)
            .scaleEffect(scale)
            .offset(drag)
    }

    private var modalDrag: some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .global)
            .onChanged { value in
                guard shown, !reduceMotion, !dismissDisabled else { return }
                let t = value.translation
                drag = CGSize(
                    width: soften(t.width),
                    height: t.height > 0 ? t.height * BlurScaleMotion.dragFreeFactor : soften(t.height)
                )
                backdrop.depth = effectiveDepth
            }
            .onEnded { value in
                guard shown, !dismissDisabled else { return }
                if value.translation.height > BlurScaleMotion.dragDismissDistance ||
                    value.predictedEndTranslation.height > BlurScaleMotion.dragDismissFling {
                    requestDismiss()
                } else {
                    withAnimation(reduceMotion ? nil : BlurScaleMotion.settle) {
                        drag = .zero
                        backdrop.depth = depth
                    }
                }
            }
    }

    private func soften(_ value: CGFloat) -> CGFloat {
        let limit = BlurScaleMotion.rubberBandLimit
        let sign: CGFloat = value < 0 ? -1 : 1
        return sign * limit * (1 - 1 / (abs(value) / limit * 0.55 + 1))
    }

    private func present() {
        guard !shown else { return }
        transitionID = UUID()
        drag = .zero
        withAnimation(reduceMotion ? nil : BlurScaleMotion.present) { shown = true }
        withAnimation(reduceMotion ? nil : BlurScaleMotion.depthIn) {
            depth = 1
            backdrop.depth = 1
        }
    }

    private func dismiss() {
        guard shown else { onFinish(); return }
        let id = UUID()
        transitionID = id
        withAnimation(reduceMotion ? nil : BlurScaleMotion.dismiss, completionCriteria: .removed) {
            shown = false
            depth = 0
            backdrop.depth = 0
        } completion: {
            guard transitionID == id, !isPresented else { return }
            onFinish()
        }
    }

    private func requestDismiss() {
        isPresented = false
    }
}

private struct BlurScaleModalModifier<ModalContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let dismissDisabled: Bool
    let onDismiss: (() -> Void)?
    @ViewBuilder let modalContent: () -> ModalContent

    @State private var id = UUID()
    @State private var fallbackBackdrop = BlurScaleBackdrop()
    @State private var mounted = false
    @State private var finishedAnimation = false
    @Environment(\.blurScaleBackdrop) private var inheritedBackdrop
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var backdrop: BlurScaleBackdrop { inheritedBackdrop ?? fallbackBackdrop }

    func body(content: Content) -> some View {
        Group {
            if inheritedBackdrop == nil {
                let depth = reduceMotion ? 0 : fallbackBackdrop.depth
                content
                    .scaleEffect(1 - BlurScaleMotion.backdropRecede * depth)
                    .blur(radius: BlurScaleMotion.backdropBlur * depth)
            } else {
                content
            }
        }
            // Keep the cover alive until SwiftUI finishes the card's exit.
            .fullScreenCover(isPresented: $mounted, onDismiss: didDismiss) {
                BlurScaleModalHost(
                    isPresented: $isPresented,
                    backdrop: backdrop,
                    dismissDisabled: dismissDisabled,
                    onFinish: {
                        finishedAnimation = true
                        setMounted(false)
                    },
                    content: modalContent
                )
                .presentationBackground(.clear)
                .interactiveDismissDisabled()
            }
            .onChange(of: isPresented, initial: true) { _, _ in presentIfAvailable() }
            .onChange(of: backdrop.owner) { _, _ in presentIfAvailable() }
    }

    private func presentIfAvailable() {
        guard isPresented, !mounted, backdrop.owner == nil else { return }
        backdrop.owner = id
        finishedAnimation = false
        setMounted(true)
    }

    private func setMounted(_ mounted: Bool) {
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) { self.mounted = mounted }
    }

    private func didDismiss() {
        guard backdrop.owner == id else { return }
        if !finishedAnimation && isPresented { isPresented = false }
        backdrop.depth = 0
        backdrop.owner = nil
        onDismiss?()
        presentIfAvailable()
    }
}

public extension View {
    /// 每个窗口及每张弹窗各自为下一层呈现提供底衬。
    func blurScaleStage() -> some View {
        modifier(BlurScaleStage())
    }

    func blurScaleModal<Content: View>(
        isPresented: Binding<Bool>,
        dismissDisabled: Bool = false,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(BlurScaleModalModifier(
            isPresented: isPresented,
            dismissDisabled: dismissDisabled, onDismiss: onDismiss, modalContent: content
        ))
    }

}

// MARK: - Existing sheet presentation

/// sheet 高度档：large＝占屏 86%（默认，原值不动），medium＝占屏 50%
/// （系统 `.medium` detent 对位；H5 补齐）。
public enum BlurScaleDetent: Equatable {
    case large
    case medium
}

// MARK: - 弹窗宿主（overlay 实现）

private struct BlurScaleSheetHost<Content: View>: View {
    @Binding var isPresented: Bool
    @Binding var depth: CGFloat
    let detent: BlurScaleDetent
    let dismissDisabled: Bool
    let onDismiss: (() -> Void)?
    let content: () -> Content

    @State private var shown = false
    @State private var drag: CGSize = .zero
    /// 317：内容是否挂载。blurScaleSheet 是 overlay，内容常驻时其
    /// NavigationStack 的 toolbar 会泄漏进外层 NavigationStack 的
    /// 导航栏（启动即见「完成/取消/完成/关闭」四钮）；只在打开或退
    /// 场动画期间挂载内容，关后卸载，工具栏随之消失。
    @State private var contentMounted = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var dragProgress: CGFloat {
        min(max(drag.height / 240, 0), 1)
    }

    /// 0 = 底衬静止，1 = 底衬完全退到弹窗后（拖拽时按 0.55 回弹）。
    private var effectiveDepth: CGFloat {
        depth * (1 - 0.55 * dragProgress)
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // 遮罩：点按关闭（禁关时不响应），拦住到底衬的点按。
                DesignTokens.scrimBlack
                    .opacity(BlurScaleMotion.dimOpacity * Double(effectiveDepth))
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        guard !dismissDisabled else { return }
                        requestDismiss()
                    }
                    .allowsHitTesting(isPresented)
                // 卡片：居中。
                modalCard(width: min(geo.size.width * 0.92, BlurScaleMotion.sheetMaxWidth), maxHeight: sheetMaxHeight(geo.size.height))
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .ignoresSafeArea()
        .opacity(isPresented || depth > 0.01 ? 1 : 0)
        .allowsHitTesting(isPresented)
        .onChange(of: isPresented) { _, newValue in
            if newValue {
                contentMounted = true
                present()
            } else {
                // 外部把绑定置 false：直接收场，不再回调 onDismiss。
                withAnimation(BlurScaleMotion.dismiss) {
                    shown = false
                    depth = 0
                    drag = .zero
                }
                // 退场动画 0.42s 跑完再卸载内容，避免卡片先变空；
                // 期间若又被重新打开，不碰挂载态。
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
                present()
            }
        }
    }

    /// sheet 高度：medium 档占屏一半，其余沿用 86% 上限。
    private func sheetMaxHeight(_ screenHeight: CGFloat) -> CGFloat {
        if detent == .medium {
            return screenHeight * 0.5
        }
        return screenHeight * BlurScaleMotion.maxHeightFraction
    }

    private func modalCard(width: CGFloat, maxHeight: CGFloat) -> some View {
        let baseScale: CGFloat = shown ? 1.0 : BlurScaleMotion.restScale
        let dragScale: CGFloat = 1 - BlurScaleMotion.dragScale * dragProgress
        return VStack(spacing: 0) {
            // H5：sheet 尺寸补系统式抓手（36x5），拖拽关闭的可见把手；
            // 纯装饰，VoiceOver 忽略。
            Capsule()
                .fill(Color.primary.opacity(0.35))
                .frame(width: 36, height: 5)
                .padding(.top, 8)
                .accessibilityHidden(true)
            if contentMounted {
                content().blurScaleStage()
            }
        }
        .frame(width: width)
            .frame(maxHeight: maxHeight)
            .background(cardBackground)
            .overlay(cardRim)
            .blur(radius: reduceMotion ? 0 : (shown ? 0 : BlurScaleMotion.hiddenBlur))
            .opacity(shown ? 1 : 0)
            .scaleEffect(baseScale * dragScale)
            .offset(drag)
            .gesture(modalDrag)
            .allowsHitTesting(isPresented)
            .shadow(color: DesignTokens.shadowBase.opacity(0.28), radius: 34, x: 0, y: 22)
    }

    /// 卡面：令牌实色（DesignTokens.sheetBackground）。原磨砂材质
    /// （.ultraThinMaterial）盖在浅色纸底上发白，审计 U-1 定案换掉；
    /// sheet 底不许手铺 material（令牌文件同口径）。
    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: BlurScaleMotion.cornerRadius, style: .continuous)
            .fill(DesignTokens.sheetBackground)
    }

    private var cardRim: some View {
        RoundedRectangle(cornerRadius: BlurScaleMotion.cornerRadius, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.8)
            .allowsHitTesting(false)
    }

    private var modalDrag: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard !dismissDisabled else { return }
                drag = rubberBand(value.translation)
            }
            .onEnded { value in
                guard !dismissDisabled else { return }
                let far = value.translation.height > BlurScaleMotion.dragDismissDistance
                let flung = value.predictedEndTranslation.height > BlurScaleMotion.dragDismissFling
                if far || flung {
                    requestDismiss()
                } else {
                    withAnimation(BlurScaleMotion.settle) { drag = .zero }
                }
            }
    }

    /// 下滑自由行程，其余方向橡皮筋阻力（照抄参考 rubberBand/soften）。
    private func rubberBand(_ t: CGSize) -> CGSize {
        let x: CGFloat = soften(t.width, limit: BlurScaleMotion.rubberBandLimit)
        let y: CGFloat = t.height > 0 ? t.height * BlurScaleMotion.dragFreeFactor : soften(t.height, limit: BlurScaleMotion.rubberBandLimit)
        return CGSize(width: x, height: y)
    }

    private func soften(_ v: CGFloat, limit: CGFloat) -> CGFloat {
        let sign: CGFloat = v < 0 ? -1 : 1
        let a: CGFloat = abs(v)
        return sign * limit * (1 - 1 / (a / limit * 0.55 + 1))
    }

    private func present() {
        guard !shown else { return }
        drag = .zero
        if reduceMotion {
            shown = true
            depth = 1
        } else {
            withAnimation(BlurScaleMotion.present) { shown = true }
            withAnimation(BlurScaleMotion.depthIn) { depth = 1 }
        }
    }

    private func requestDismiss() {
        guard isPresented else { return }
        if reduceMotion {
            shown = false
            depth = 0
            drag = .zero
            isPresented = false
            onDismiss?()
            return
        }
        withAnimation(BlurScaleMotion.dismiss) {
            shown = false
            depth = 0
            drag = .zero
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.42))
            // 退场期间若又被重新打开，不碰绑定。
            if !shown {
                isPresented = false
                onDismiss?()
            }
        }
    }
}

// MARK: - 底衬后退（背景模糊＋缩放，照抄参考 backdrop）

private struct BlurScaleSheetBackdropModifier: ViewModifier {
    let depth: CGFloat
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .blur(radius: reduceMotion ? 0 : BlurScaleMotion.backdropBlur * depth)
            .scaleEffect(1 - BlurScaleMotion.backdropRecede * depth)
            .allowsHitTesting(!active)
    }
}

// MARK: - 修饰器（对齐 .sheet API，用法与系统 sheet 同形）

private struct BlurScaleSheetModifier<ModalContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let detent: BlurScaleDetent
    let dismissDisabled: Bool
    let onDismiss: (() -> Void)?
    let modalContent: () -> ModalContent

    @State private var depth: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .modifier(BlurScaleSheetBackdropModifier(depth: depth, active: isPresented))
            .overlay {
                BlurScaleSheetHost(
                    isPresented: $isPresented,
                    depth: $depth,
                    detent: detent,
                    dismissDisabled: dismissDisabled,
                    onDismiss: onDismiss,
                    content: modalContent
                )
            }
    }
}

public extension View {
    /// 居中缩放模糊弹窗（sheet 尺寸，等价 .sheet 的 overlay 形态）。
    func blurScaleSheet<Content: View>(
        isPresented: Binding<Bool>,
        detent: BlurScaleDetent = .large,
        dismissDisabled: Bool = false,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(BlurScaleSheetModifier(
            isPresented: isPresented, detent: detent,
            dismissDisabled: dismissDisabled, onDismiss: onDismiss,
            modalContent: content
        ))
    }

    /// 居中缩放模糊弹窗（sheet 尺寸，item 形态；退场动画期间保留最后一次内容）。
    func blurScaleSheet<Item: Identifiable, Content: View>(
        item: Binding<Item?>,
        detent: BlurScaleDetent = .large,
        dismissDisabled: Bool = false,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        modifier(BlurScaleSheetItemModifier(item: item, dismissDisabled: dismissDisabled, onDismiss: onDismiss, detent: detent, modalContent: content))
    }
}

/// item 形态的宿主：记住最后一次非 nil 内容，供退场动画使用。
private struct BlurScaleSheetItemModifier<Item: Identifiable, ModalContent: View>: ViewModifier {
    @Binding var item: Item?
    let dismissDisabled: Bool
    let onDismiss: (() -> Void)?
    let detent: BlurScaleDetent
    let modalContent: (Item) -> ModalContent

    @State private var lastValue: Item?

    func body(content: Content) -> some View {
        content.blurScaleSheet(
            isPresented: Binding(
                get: { item != nil },
                set: { if !$0 { item = nil } }
            ),
            detent: detent,
            dismissDisabled: dismissDisabled,
            onDismiss: onDismiss
        ) {
            if let value = item ?? lastValue {
                modalContent(value)
            }
        }
        .onChange(of: item?.id) { _, _ in
            if let item {
                lastValue = item
            }
        }
        .onAppear {
            lastValue = item
        }
    }
}
