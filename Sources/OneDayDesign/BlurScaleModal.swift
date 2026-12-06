import SwiftUI

// MARK: - 居中缩放模糊弹窗（Blur-Scale Modal Dialog）
//
// 参考实现：stringers.io E16《Blur-Scale Modal — Aurora Frosted Glass Modal》
// （真机 60fps 实录验证，2026-12-06 拉取，见 workspace/blur-scale-modal-20261206/
// ref-blur-scale-modal-dialog.swift）。动效参数逐值照抄参考实现，不自调；
// 颜色与文案走项目既有令牌（DesignTokens.accent / DesignTokens.danger / .primary /
// .secondary），不抄参考的极光配色（抄形不抄色）。
// 三件齐全：背景模糊（backdrop blur 16＋后退缩放 0.94）＋居中缩放（0.92→1.0）
// ＋弹簧收尾（settle spring 0.42/0.78）；点穿拦截（底衬禁点＋遮罩拦点）、
// 单弹（每处修饰器只持一个绑定）、拖拽关闭（橡皮筋＋110/260 阈值）。
//
// 适用范围：仅页面级 sheet。二次确认/.alert/.confirmationDialog
// 已回系统原生（2026-12-06：居中浮卡巨卡误用，见 ConfirmAction 注释）。系统分享单（UIActivityViewController）、全屏查看器
// （fullScreenCover：图片/浏览器/相机/文档选择）、依赖系统 dismiss 环境
// 的编辑器 sheet 保留原生（清单见
// workspace/blur-scale-modal-20261206/modal-inventory.md）。
// 原因（已实查）：DismissAction 无公开初始化器，\.dismiss 环境值只读
// （SwiftUI.swiftinterface，Xcode 27.2 SDK），overlay 内 content 调
// dismiss() 会静默失效——编辑器取消按钮会点不动，故不强行换。

// MARK: - 动效令牌（逐值照抄参考实现 Motion enum）

public enum BlurScaleMotion {
    /// 出场：弹簧 0.52s / 阻尼 0.68
    public static let present = Animation.spring(response: 0.52, dampingFraction: 0.68)
    /// 纵深进入：平滑 0.60s
    public static let depthIn = Animation.smooth(duration: 0.60)
    /// 退场：平滑 0.42s
    public static let dismiss = Animation.smooth(duration: 0.42)
    /// 落定回弹：弹簧 0.42s / 阻尼 0.78
    public static let settle = Animation.spring(response: 0.42, dampingFraction: 0.78)
    /// 按压：snappy 0.16s
    public static let press = Animation.snappy(duration: 0.16)
    /// 卡片静止缩放 0.92 → 1.0
    public static let restScale: CGFloat = 0.92
    /// 卡片隐藏时模糊 2.5
    public static let hiddenBlur: CGFloat = 2.5
    /// 背景模糊 16 × depth
    public static let backdropBlur: CGFloat = 16
    /// 遮罩不透明度 0.36 × depth
    public static let dimOpacity: Double = 0.36
    /// 背景后退缩放 1 → 0.94
    public static let backdropRecede: CGFloat = 0.06
    /// 拖拽关闭：下滑超 110pt 或预判超 260pt
    public static let dragDismissDistance: CGFloat = 110
    public static let dragDismissFling: CGFloat = 260
    /// 橡皮筋上限 46pt；下滑自由行程系数 0.86；拖拽卡片缩放 0.06
    public static let rubberBandLimit: CGFloat = 46
    public static let dragFreeFactor: CGFloat = 0.86
    public static let dragScale: CGFloat = 0.06
    /// 卡片圆角（参考 GlassModal radius 36）
    public static let cornerRadius: CGFloat = 36
    /// 卡片宽度：对话 min(84%, 360)；sheet min(92%, 560)
    public static let dialogMaxWidth: CGFloat = 360
    public static let sheetMaxWidth: CGFloat = 560
    /// 卡片最大高度占屏 86%
    public static let maxHeightFraction: CGFloat = 0.86
}

/// 弹窗尺寸：对话（确认/提示）或 sheet（编辑器/列表页）。
public enum BlurScaleModalSize: Equatable {
    case dialog
    case sheet
}

/// sheet 高度档：large＝占屏 86%（默认，原值不动），medium＝占屏 50%
/// （系统 `.medium` detent 对位；H5 补齐）。
public enum BlurScaleDetent: Equatable {
    case large
    case medium
}

// MARK: - 弹窗宿主（overlay 实现）

private struct BlurScaleModalHost<Content: View>: View {
    @Binding var isPresented: Bool
    @Binding var depth: CGFloat
    let size: BlurScaleModalSize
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
                modalCard(width: cardWidth(geo.size.width), maxHeight: sheetMaxHeight(geo.size.height))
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
        if size == .sheet && detent == .medium {
            return screenHeight * 0.5
        }
        return screenHeight * BlurScaleMotion.maxHeightFraction
    }

    private func cardWidth(_ screenWidth: CGFloat) -> CGFloat {
        switch size {
        case .dialog:
            return min(screenWidth * 0.84, BlurScaleMotion.dialogMaxWidth)
        case .sheet:
            return min(screenWidth * 0.92, BlurScaleMotion.sheetMaxWidth)
        }
    }

    private func modalCard(width: CGFloat, maxHeight: CGFloat) -> some View {
        let baseScale: CGFloat = shown ? 1.0 : BlurScaleMotion.restScale
        let dragScale: CGFloat = 1 - BlurScaleMotion.dragScale * dragProgress
        return VStack(spacing: 0) {
            // H5：sheet 尺寸补系统式抓手（36x5），拖拽关闭的可见把手；
            // 纯装饰，VoiceOver 忽略。
            if size == .sheet {
                Capsule()
                    .fill(Color.primary.opacity(0.35))
                    .frame(width: 36, height: 5)
                    .padding(.top, 8)
                    .accessibilityHidden(true)
            }
            if contentMounted {
                content()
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

private struct BlurScaleBackdropModifier: ViewModifier {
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

public struct BlurScaleModalModifier<ModalContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let size: BlurScaleModalSize
    let detent: BlurScaleDetent
    let dismissDisabled: Bool
    let onDismiss: (() -> Void)?
    let modalContent: () -> ModalContent

    @State private var depth: CGFloat = 0

    public func body(content: Content) -> some View {
        content
            .modifier(BlurScaleBackdropModifier(depth: depth, active: isPresented))
            .overlay {
                BlurScaleModalHost(
                    isPresented: $isPresented,
                    depth: $depth,
                    size: size,
                    detent: detent,
                    dismissDisabled: dismissDisabled,
                    onDismiss: onDismiss,
                    content: modalContent
                )
            }
    }
}

public extension View {
    /// 居中缩放模糊弹窗（对话尺寸，等价 .sheet 的 overlay 形态）。
    func blurScaleModal<Content: View>(
        isPresented: Binding<Bool>,
        dismissDisabled: Bool = false,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(BlurScaleModalModifier(
            isPresented: isPresented, size: .dialog, detent: .large,
            dismissDisabled: dismissDisabled, onDismiss: onDismiss,
            modalContent: content
        ))
    }

    /// 居中缩放模糊弹窗（item 形态；退场动画期间保留最后一次内容，
    /// 避免绑定先置 nil 导致卡片瞬间坍缩）。
    func blurScaleModal<Item: Identifiable, Content: View>(
        item: Binding<Item?>,
        dismissDisabled: Bool = false,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping (Item) -> Content
    ) -> some View {
        modifier(BlurScaleItemModifier(item: item, dismissDisabled: dismissDisabled, onDismiss: onDismiss, size: .dialog, detent: .large, modalContent: content))
    }

    /// 居中缩放模糊弹窗（sheet 尺寸，等价 .sheet 的 overlay 形态）。
    func blurScaleSheet<Content: View>(
        isPresented: Binding<Bool>,
        detent: BlurScaleDetent = .large,
        dismissDisabled: Bool = false,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        modifier(BlurScaleModalModifier(
            isPresented: isPresented, size: .sheet, detent: detent,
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
        modifier(BlurScaleItemModifier(item: item, dismissDisabled: dismissDisabled, onDismiss: onDismiss, size: .sheet, detent: detent, modalContent: content))
    }
}

/// item 形态的宿主：记住最后一次非 nil 内容，供退场动画使用。
private struct BlurScaleItemModifier<Item: Identifiable, ModalContent: View>: ViewModifier {
    @Binding var item: Item?
    let dismissDisabled: Bool
    let onDismiss: (() -> Void)?
    let size: BlurScaleModalSize
    let detent: BlurScaleDetent
    let modalContent: (Item) -> ModalContent

    @State private var lastValue: Item?

    func body(content: Content) -> some View {
        Group {
            if size == .dialog {
                content.blurScaleModal(
                    isPresented: Binding(
                        get: { item != nil },
                        set: { if !$0 { item = nil } }
                    ),
                    dismissDisabled: dismissDisabled,
                    onDismiss: onDismiss
                ) {
                    if let value = item ?? lastValue {
                        modalContent(value)
                    }
                }
            } else {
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
