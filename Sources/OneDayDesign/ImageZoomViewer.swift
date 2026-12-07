import OneDayCore
import SwiftUI
import UIKit

/// 图片缩放查看（Stringers B32 fluid-card-fullscreen-morph 形态口径）。
///
/// 纯 SwiftUI 通用组件：点缩略图，图从原位流畅长到全屏；全屏后捏合 1–4×、
/// 双击 1×↔2.5×、放大后拖动平移、下拉/点按关闭。减弱动效直达终态。
///
/// 参考实现：https://stringers.io/motion/code/swiftui/fluid-card-fullscreen-morph.swift
/// （实录 540×540/4.34s/60fps，26 帧已核对；参数对照见 PARAMS.md）
/// 参考是手写弹簧驱动的 Canvas 卡片→全屏变形；本组件把它的弹簧逐值映射为
/// SwiftUI `.spring(response:dampingFraction:)`——参考的手写弹簧正是
/// k=(2π/response)²、c=2·damping·√k，与 SwiftUI 弹簧同构，数值一一对应。
/// 捏合/双击/下拉的数值与既有图库查看器同口径（1–4×、2.5×、110pt）——
/// Stringers 100 条里没有单独的捏合缩放条目，捏合部分走苹果原生 MagnifyGesture。
///
/// 多图翻页仍走既有 ImageViewerView 图库；本组件只接单图快看。
/// 呈现方式：由调用方以 overlay 挂在页面根（与被盖内容同层），这样背景
/// 才能随变形同步模糊/后退/变暗——fullScreenCover 会另起一层，做不到。
/// 调用方把根内容 `.blur(radius: 14 * progress).scaleEffect(1 - 0.07 * progress)`
/// 挂在 progressBinding 上，即得参考的背景 blur 14·pc／scale 1−0.07·pc。
public struct ImageZoomViewer: View {
    public let image: UIImage
    /// 缩略图在全局坐标系里的帧；nil＝自屏心长出（仍走同一弹簧）。
    public let sourceRect: CGRect?
    public var imageLabel: String = "图片"
    public var closeLabel: String = "关闭"
    public var zoomHint: String = "双击放大，再次双击还原"
    /// 变形进度（0→1，供调用方同步模糊/后退背景；nil＝只用本层黑纱）。
    public var progressBinding: Binding<CGFloat>? = nil
    public var onDismiss: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // MARK: 变形进度（参考 Engine 的 sPos/sW/sH 三条弹簧，各自独立的 response/damping）
    @State private var posT: CGFloat = 0
    @State private var wT: CGFloat = 0
    @State private var hT: CGFloat = 0
    @State private var contentT: CGFloat = 0
    // MARK: 缩放
    @State private var zoomScale: CGFloat = 1
    @State private var zoomOffset: CGSize = .zero
    @GestureState private var gestureScale: CGFloat = 1
    @GestureState private var panTranslation: CGSize = .zero
    // MARK: 下拉关闭
    @State private var dragging = false
    @State private var dragShiftY: CGFloat = 0
    @State private var isClosing = false

    public init(
        image: UIImage,
        sourceRect: CGRect? = nil,
        imageLabel: String = "图片",
        closeLabel: String = "关闭",
        zoomHint: String = "双击放大，再次双击还原",
        progressBinding: Binding<CGFloat>? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.image = image
        self.sourceRect = sourceRect
        self.imageLabel = imageLabel
        self.closeLabel = closeLabel
        self.zoomHint = zoomHint
        self.progressBinding = progressBinding
        self.onDismiss = onDismiss
    }

    public var body: some View {
        GeometryReader { proxy in
            let container = proxy.size
            let origin = proxy.frame(in: .global).origin
            let full = fittedRect(for: image.size, in: container)
            let src = sourceRect.map { $0.offsetBy(dx: -origin.x, dy: -origin.y) }
                ?? CGRect(
                    x: container.width / 2, y: container.height / 2,
                    width: 0, height: 0
                )
            let rect = morphRect(from: src, to: full)
            let fullness = min(wT, hT)
            // 圆角：参考 26→58（smooth(0, 0.9, fullness)）；图片查看器取
            // 本仓卡圆角 radiusCard→0，插值公式与参考同一条。
            let corner = zoomLerp(
                OneDayMetrics.radiusCard, 0,
                zoomSmooth(0, 0.9, fullness)
            )
            ZStack {
                // 黑纱：参考 dim 0.22·pc 是盖在浅色页上的；图片查看器按
                // 既有沉浸态口径走黑底，纱浓 0.85·contentT。
                DesignTokens.scrimBlack.opacity(0.85 * contentT)
                imageLayer(rect: rect, full: full, container: container, corner: corner)
                chrome(safeInsets: proxy.safeAreaInsets)
            }
            .frame(width: container.width, height: container.height)
            .onAppear { open() }
            .onChange(of: wT) { _, newValue in
                progressBinding?.wrappedValue = newValue
            }
        }
        .ignoresSafeArea()
        .imageViewerEdgeDismiss(perform: close)
    }

    // MARK: - 几何

    private func fittedRect(for imageSize: CGSize, in container: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              container.width > 0, container.height > 0
        else { return CGRect(origin: .zero, size: container) }
        let s = min(
            container.width / imageSize.width,
            container.height / imageSize.height
        )
        let w = imageSize.width * s
        let h = imageSize.height * s
        return CGRect(
            x: (container.width - w) / 2,
            y: (container.height - h) / 2,
            width: w, height: h
        )
    }

    private func morphRect(from src: CGRect, to full: CGRect) -> CGRect {
        let cx = zoomLerp(src.midX, full.midX, posT)
        let cy = zoomLerp(src.midY, full.midY, posT)
        let w = zoomLerp(src.width, full.width, wT)
        let h = zoomLerp(src.height, full.height, hT)
        return CGRect(x: cx - w / 2, y: cy - h / 2, width: w, height: h)
    }

    /// 平移夹紧：放大后的图边不许越过容器边（与既有 ZoomableImageView 同效）。
    private func clampedOffset(
        _ offset: CGSize, scale: CGFloat, full: CGRect, container: CGSize
    ) -> CGSize {
        let maxX = max(0, (full.width * scale - container.width) / 2)
        let maxY = max(0, (full.height * scale - container.height) / 2)
        return CGSize(
            width: min(max(offset.width, -maxX), maxX),
            height: min(max(offset.height, -maxY), maxY)
        )
    }

    // MARK: - 图层与铬件

    @ViewBuilder
    private func imageLayer(
        rect: CGRect, full: CGRect, container: CGSize, corner: CGFloat
    ) -> some View {
        let scale = zoomScale * gestureScale
        let zoomed = scale > 1.01
        let liveOffset = clampedOffset(
            CGSize(
                width: zoomOffset.width + panTranslation.width,
                height: zoomOffset.height + panTranslation.height
            ),
            scale: scale, full: full, container: container
        )
        let imageView = Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .frame(width: rect.width, height: rect.height)
            .scaleEffect(scale, anchor: .center)
            .offset(x: liveOffset.width, y: liveOffset.height + dragShiftY)
        Group {
            if zoomed {
                imageView
            } else {
                imageView.clipShape(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                )
            }
        }
        .frame(width: rect.width, height: rect.height)
        .position(x: rect.midX, y: rect.midY)
        .gesture(combinedGesture(full: full, container: container))
        .accessibilityLabel(imageLabel)
        .accessibilityHint(zoomHint)
    }

    @ViewBuilder
    private func chrome(safeInsets: EdgeInsets) -> some View {
        VStack {
            HStack {
                Spacer()
                Button(action: { close() }) {
                    Image(systemName: "xmark")
                        .font(DesignTokens.meta.weight(.semibold))
                        .foregroundStyle(DesignTokens.onAccent)
                        .frame(width: 44, height: 44)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(closeLabel)
            }
            .padding(.horizontal, 12)
            .padding(.top, safeInsets.top + 4)
            Spacer()
            if zoomScale <= 1.01 {
                Text(zoomHint)
                    .font(.footnote)
                    .foregroundStyle(DesignTokens.onAccent.opacity(0.75))
                    .padding(.bottom, safeInsets.bottom + 20)
            }
        }
        .opacity(contentT)
    }

    // MARK: - 手势

    private func combinedGesture(full: CGRect, container: CGSize) -> some Gesture {
        let magnify = MagnifyGesture()
            .updating($gestureScale) { value, state, _ in
                state = value.magnification
            }
            .onEnded { value in
                commitMagnify(value.magnification)
            }
        let drag = DragGesture(minimumDistance: 8)
            .updating($panTranslation) { value, state, _ in
                state = zoomScale > 1 ? value.translation : .zero
            }
            .onChanged { value in dragChanged(value) }
            .onEnded { value in dragEnded(value, full: full, container: container) }
        // 双击优先于单击（参考：点按关闭；双击是放大——与既有承载的
        // 识别器失败依赖同构，单击须等双击落空才触发）。
        let tap = TapGesture(count: 2)
            .onEnded { toggleZoom() }
            .exclusively(before: TapGesture(count: 1).onEnded { close() })
        return magnify
            .simultaneously(with: drag)
            .simultaneously(with: tap)
    }

    /// 捏合落定：1–4× 夹紧（与既有承载 min 1×／max 4× 同口径）；捏回 1× 以下弹回 1× 并复位平移。
    private func commitMagnify(_ magnification: CGFloat) {
        let target = min(max(zoomScale * magnification, 1), 4)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            zoomScale = target
            if target <= 1.01 { zoomOffset = .zero }
        }
    }

    /// 双击：1×↔2.5×（与既有承载双击 2.5× 同口径；弹簧自取 0.35/0.85，无参考值）。
    private func toggleZoom() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            if zoomScale > 1 {
                zoomScale = 1
                zoomOffset = .zero
            } else {
                zoomScale = 2.5
            }
        }
    }

    private func dragChanged(_ value: DragGesture.Value) {
        // 放大态：平移归 panTranslation（updating 接管），此处不碰变形。
        guard zoomScale <= 1 else { return }
        let dy = value.translation.height
        // 下拉关闭：纵向主导、只跟下行（与既有查看器下拉关闭同口径）；
        // 拖动期三条弹簧切快档（参考 dragging 分支）。
        guard dy > 0, abs(dy) > abs(value.translation.width) else { return }
        dragging = true
        // dragP = max(0.35, 1 − dy/560)，跟手位移 ×0.45（参考原值）。
        let dragP = max(0.35, 1 - dy / 560)
        dragShiftY = max(-30, dy) * 0.45
        withAnimation(.spring(response: 0.22, dampingFraction: 1.0)) { posT = dragP }
        withAnimation(.spring(response: 0.24, dampingFraction: 0.9)) { wT = dragP }
        withAnimation(.spring(response: 0.30, dampingFraction: 0.85)) { hT = dragP }
    }

    private func dragEnded(
        _ value: DragGesture.Value, full: CGRect, container: CGSize
    ) {
        if zoomScale > 1 {
            // 平移落定＋夹紧。
            zoomOffset = clampedOffset(
                CGSize(
                    width: zoomOffset.width + value.translation.width,
                    height: zoomOffset.height + value.translation.height
                ),
                scale: zoomScale, full: full, container: container
            )
            return
        }
        guard dragging else { return }
        dragging = false
        dragShiftY = 0
        let dy = value.translation.height
        // 关闭阈值：dy > 110 或预测甩 > 320（参考原值；110 与既有查看器同值）。
        if dy > 110 || value.predictedEndTranslation.height > 320 {
            close()
        } else {
            reopen()
        }
    }

    // MARK: - 开合

    private func open() {
        guard !reduceMotion else {
            posT = 1; wT = 1; hT = 1; contentT = 1
            return
        }
        // 参考 opening 弹簧逐值：pos 0.44/0.84、宽 0.46/0.80、高 0.58/0.70、
        // 内容 0.50/1.0。
        withAnimation(.spring(response: 0.44, dampingFraction: 0.84)) { posT = 1 }
        withAnimation(.spring(response: 0.46, dampingFraction: 0.80)) { wT = 1 }
        withAnimation(.spring(response: 0.58, dampingFraction: 0.70)) { hT = 1 }
        withAnimation(.spring(response: 0.50, dampingFraction: 1.0)) { contentT = 1 }
    }

    private func reopen() {
        withAnimation(.spring(response: 0.44, dampingFraction: 0.84)) { posT = 1 }
        withAnimation(.spring(response: 0.46, dampingFraction: 0.80)) { wT = 1 }
        withAnimation(.spring(response: 0.58, dampingFraction: 0.70)) { hT = 1 }
    }

    private func close() {
        guard !isClosing else { return }
        isClosing = true
        guard !reduceMotion else {
            onDismiss?()
            return
        }
        // 参考 closing 弹簧逐值：pos 0.46/0.88、宽 0.44/0.82、高 0.54/0.76、
        // 内容 0.36/1.0；弹簧落定约 0.6s 后再撤呈现。
        withAnimation(.spring(response: 0.46, dampingFraction: 0.88)) { posT = 0 }
        withAnimation(.spring(response: 0.44, dampingFraction: 0.82)) { wT = 0 }
        withAnimation(.spring(response: 0.54, dampingFraction: 0.76)) { hT = 0 }
        withAnimation(.spring(response: 0.36, dampingFraction: 1.0)) { contentT = 0 }
        Task {
            try? await Task.sleep(for: .milliseconds(650))
            onDismiss?()
        }
    }
}

public extension View {
    /// Give the leading edge a dedicated hit target so the image pan cannot take its drag.
    func imageViewerEdgeDismiss(perform dismiss: @escaping () -> Void) -> some View {
        overlay(alignment: .leading) {
            Color.clear
                .frame(width: HubEdgeSwipe.edgeWidth)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: HubEdgeSwipe.minimumDistance, coordinateSpace: .global)
                        .onEnded { value in
                            let delta = value.translation
                            if delta.width > HubEdgeSwipe.triggerTranslation,
                               delta.width > abs(delta.height) {
                                dismiss()
                            }
                        }
                )
                .accessibilityHidden(true)
        }
    }
}

// MARK: - 参考同构小量（命名加 zoom 前缀，防与仓内同名 helper 撞）

@inline(__always) private func zoomLerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat {
    a + (b - a) * t
}

@inline(__always) private func zoomClamp01(_ x: CGFloat) -> CGFloat {
    min(1, max(0, x))
}

@inline(__always) private func zoomSmooth(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat {
    let t = zoomClamp01((x - a) / (b - a))
    return t * t * (3 - 2 * t)
}
