import OneDayDesign
import SwiftUI

// MARK: - 居中缩放模糊弹窗（Blur-Scale Modal Dialog）
//
// 参考实现：stringers.io「E16 · Blur-Scale Modal」
// （blur-scale-modal-dialog.swift，真机 60fps 实录）。
// 取其弹窗机制：背景页退后（模糊＋缩小＋压暗）、前景卡
// 0.92→1 弹簧放大并去模糊、下拉橡皮筋关闭、点暗区取消。
// 参考里的极光背景、播放卡、自动演示循环不接。
//
// 参数纪律：弹簧／时序／缓动／退后系数／橡皮筋公式／关闭
// 阈值逐值照抄参考（BlurScaleDialogMotion）；配色走项目
// Palette、圆角/间距走 OneDayMetrics。系统「减少动态效果」
// 开启时：无缩放无模糊，只做透明度淡入淡出。
//
// 用法：在要被「退后」的页面根上挂
//   .blurScaleDialog(isPresented: $flag, title:…, message:…,
//                    confirm: …, cancel: …)

/// 参考 Motion 枚举，逐值照抄
enum BlurScaleDialogMotion {
    static let present = Animation.spring(response: 0.52, dampingFraction: 0.68)
    static let depthIn = Animation.smooth(duration: 0.60)
    static let dismiss = Animation.smooth(duration: 0.42)
    static let settle = Animation.spring(response: 0.42, dampingFraction: 0.78)
    static let press = Animation.snappy(duration: 0.16)

    /// 背景退后：模糊 16·d、缩放 1−0.06·d、压暗 0.36·d
    static let backdropBlur: CGFloat = 16
    static let backdropShrink: CGFloat = 0.06
    static let dimOpacity: Double = 0.36
    /// 前景卡：未呈现 0.92、模糊 2.5
    static let restScale: CGFloat = 0.92
    static let restBlur: CGFloat = 2.5
    /// 下拉：240pt 拉满、拉满时退后量减 55%、卡缩 6%
    static let dragFull: CGFloat = 240
    static let dragDepthRelief: CGFloat = 0.55
    static let dragShrink: CGFloat = 0.06
    /// 关闭阈值：位移 >110 或预测落点 >260
    static let dismissDistance: CGFloat = 110
    static let dismissPredicted: CGFloat = 260
    /// 橡皮筋：横向/上拉软限 46，下拉跟手 0.86
    static let rubberLimit: CGFloat = 46
    static let downFollow: CGFloat = 0.86
    /// 卡宽：屏宽 0.80、上限 330
    static let widthFraction: CGFloat = 0.80
    static let maxWidth: CGFloat = 330
    /// 卡圆角（参考 36）
    static let cardRadius: CGFloat = 36
}

/// 一个按钮的描述（取消/确认）
struct BlurScaleDialogAction {
    var title: String
    var role: ButtonRole?
    var action: () -> Void

    init(_ title: String, role: ButtonRole? = nil, action: @escaping () -> Void = {}) {
        self.title = title
        self.role = role
        self.action = action
    }
}

extension View {
    /// 居中缩放模糊弹窗：挂在要退后的页面根上
    func blurScaleDialog(
        isPresented: Binding<Bool>,
        title: String,
        message: String? = nil,
        systemImage: String? = nil,
        confirm: BlurScaleDialogAction,
        cancel: BlurScaleDialogAction
    ) -> some View {
        modifier(BlurScaleDialogModifier(
            isPresented: isPresented,
            title: title,
            message: message,
            systemImage: systemImage,
            confirm: confirm,
            cancel: cancel
        ))
    }
}

private struct BlurScaleDialogModifier: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    let message: String?
    let systemImage: String?
    let confirm: BlurScaleDialogAction
    let cancel: BlurScaleDialogAction

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 参考 presented：前景卡呈现位（驱动卡缩放/模糊/透明）
    @State private var presented = false
    /// 参考 depth：背景退后量 0…1
    @State private var depth: CGFloat = 0
    /// 参考 drag：橡皮筋后的拖拽位移
    @State private var drag: CGSize = .zero
    /// 卡层是否在树上（关闭动画跑完才摘）
    @State private var mounted = false
    @State private var dismissTask: Task<Void, Never>?

    private var dragProgress: CGFloat {
        min(max(drag.height / BlurScaleDialogMotion.dragFull, 0), 1)
    }

    /// 参考 effectiveDepth
    private var effectiveDepth: CGFloat {
        depth * (1 - BlurScaleDialogMotion.dragDepthRelief * dragProgress)
    }

    func body(content: Content) -> some View {
        let d = reduceMotion ? 0 : effectiveDepth
        content
            .scaleEffect(1 - BlurScaleDialogMotion.backdropShrink * d)
            .blur(radius: BlurScaleDialogMotion.backdropBlur * d)
            .allowsHitTesting(!presented)
            .accessibilityHidden(presented)
            .overlay {
                if mounted {
                    GeometryReader { geo in
                        ZStack {
                            dimLayer
                            card(width: geo.size.width)
                        }
                        .frame(width: geo.size.width, height: geo.size.height)
                    }
                    .ignoresSafeArea()
                }
            }
            .onChange(of: isPresented, initial: true) { _, wanted in
                wanted ? present() : dismiss(runAction: nil)
            }
    }

    // MARK: 层

    private var dimLayer: some View {
        Palette.scrim
            .opacity(BlurScaleDialogMotion.dimOpacity * Double(
                reduceMotion ? (presented ? 1 : 0) : effectiveDepth
            ))
            .contentShape(Rectangle())
            .onTapGesture { dismiss(runAction: cancel.action) }
            .allowsHitTesting(presented)
            .accessibilityHidden(true)
    }

    private func card(width: CGFloat) -> some View {
        let baseScale: CGFloat = presented ? 1 : BlurScaleDialogMotion.restScale
        let dragScale: CGFloat = 1 - BlurScaleDialogMotion.dragShrink * dragProgress
        return BlurScaleDialogCard(
            width: min(
                width * BlurScaleDialogMotion.widthFraction,
                BlurScaleDialogMotion.maxWidth
            ),
            visible: presented,
            reduceMotion: reduceMotion,
            title: title,
            message: message,
            systemImage: systemImage,
            confirm: confirm,
            cancel: cancel,
            onCancel: { dismiss(runAction: cancel.action) },
            onConfirm: { dismiss(runAction: confirm.action) }
        )
        .scaleEffect(reduceMotion ? 1 : baseScale * dragScale)
        .offset(reduceMotion ? .zero : drag)
        .gesture(modalDrag)
        .allowsHitTesting(presented)
    }

    // MARK: 手势（参考 modalDrag / rubberBand / soften，逐值照抄）

    private var modalDrag: some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { value in
                guard !reduceMotion else { return }
                drag = rubberBand(value.translation)
            }
            .onEnded { value in
                guard !reduceMotion else { return }
                let far = value.translation.height > BlurScaleDialogMotion.dismissDistance
                let flung = value.predictedEndTranslation.height > BlurScaleDialogMotion.dismissPredicted
                if far || flung {
                    dismiss(runAction: cancel.action)
                } else {
                    withAnimation(BlurScaleDialogMotion.settle) { drag = .zero }
                }
            }
    }

    private func rubberBand(_ t: CGSize) -> CGSize {
        let limit = BlurScaleDialogMotion.rubberLimit
        let x: CGFloat = soften(t.width, limit: limit)
        let y: CGFloat = t.height > 0
            ? t.height * BlurScaleDialogMotion.downFollow
            : soften(t.height, limit: limit)
        return CGSize(width: x, height: y)
    }

    private func soften(_ v: CGFloat, limit: CGFloat) -> CGFloat {
        let sign: CGFloat = v < 0 ? -1 : 1
        let a: CGFloat = abs(v)
        return sign * limit * (1 - 1 / (a / limit * 0.55 + 1))
    }

    // MARK: 状态迁移（参考 present / dismiss）

    private func present() {
        guard !presented else { return }
        dismissTask?.cancel()
        drag = .zero
        mounted = true
        // 先上树（未呈现位），下一拍再动画到呈现位，过渡从 0.92 起
        Task { @MainActor in
            await Task.yield()
            withAnimation(reduceMotion ? BlurScaleDialogMotion.dismiss : BlurScaleDialogMotion.present) {
                presented = true
            }
            withAnimation(BlurScaleDialogMotion.depthIn) { depth = 1 }
        }
    }

    /// 关闭：动画跑完摘卡。`runAction` 在关闭起拍同步执行
    /// （业务不等动画），且**先于**回写 isPresented——调用方
    /// 的绑定 setter 常顺手清掉业务状态（如待确认草稿），
    /// 先回写会让确认动作读不到它
    private func dismiss(runAction: (() -> Void)?) {
        guard presented || mounted else { return }
        let wasPresented = presented
        withAnimation(BlurScaleDialogMotion.dismiss) {
            presented = false
            depth = 0
            drag = .zero
        }
        if wasPresented { runAction?() }
        if isPresented { isPresented = false }
        dismissTask?.cancel()
        dismissTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.42))
            guard !Task.isCancelled, !presented else { return }
            mounted = false
        }
    }
}

// MARK: - 前景卡（参考 GlassModal：毛玻璃留在模糊/透明组外，持续取样背景）

private struct BlurScaleDialogCard: View {
    let width: CGFloat
    let visible: Bool
    let reduceMotion: Bool
    let title: String
    let message: String?
    let systemImage: String?
    let confirm: BlurScaleDialogAction
    let cancel: BlurScaleDialogAction
    let onCancel: () -> Void
    let onConfirm: () -> Void

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: BlurScaleDialogMotion.cardRadius, style: .continuous)
    }

    var body: some View {
        content
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 20)
            .frame(width: width)
            .background(sheen)
            .overlay(rim)
            .blur(radius: visible || reduceMotion ? 0 : BlurScaleDialogMotion.restBlur)
            .opacity(visible ? 1 : 0)
            .background(frost)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
    }

    private var frost: some View {
        shape
            .fill(.ultraThinMaterial)
            .shadow(color: Color.black.opacity(0.25), radius: 34, x: 0, y: 22)
            .opacity(visible ? 1 : 0)
    }

    private var sheen: some View {
        shape.fill(LinearGradient(
            colors: [Color.white.opacity(0.20), Color.white.opacity(0.03), Color.white.opacity(0.07)],
            startPoint: .top, endPoint: .bottom
        ))
    }

    private var rim: some View {
        shape
            .strokeBorder(LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(0.85), location: 0.0),
                    .init(color: Color.white.opacity(0.16), location: 0.34),
                    .init(color: Color.white.opacity(0.06), location: 0.72),
                    .init(color: Color.white.opacity(0.24), location: 1.0),
                ],
                startPoint: .top, endPoint: .bottom
            ), lineWidth: 0.8)
            .allowsHitTesting(false)
    }

    private var content: some View {
        VStack(spacing: 0) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 54, height: 54)
                    .background(Circle().fill(Palette.primaryPale))
                    .padding(.bottom, 14)
            }
            Text(title)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
            if let message, !message.isEmpty {
                Text(message)
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
            HStack(spacing: 10) {
                Button(cancel.title, action: onCancel)
                    .buttonStyle(BlurScaleDialogButtonStyle(kind: .secondary))
                Button(confirm.title, action: onConfirm)
                    .buttonStyle(BlurScaleDialogButtonStyle(
                        kind: confirm.role == .destructive ? .destructive : .prominent
                    ))
            }
            .padding(.top, 18)
        }
    }
}

/// 参考 GlassButtonStyle：按下 0.94 缩放、亮度 −0.08，snappy 0.16
private struct BlurScaleDialogButtonStyle: ButtonStyle {
    enum Kind { case secondary, prominent, destructive }
    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let fill: Color
        let text: Color
        switch kind {
        case .secondary:
            fill = Palette.ink.opacity(0.08)
            text = Palette.ink
        case .prominent:
            fill = Palette.primary
            text = Palette.onPrimary
        case .destructive:
            fill = Palette.danger
            text = .white
        }
        return configuration.label
            .font(.system(size: 16, weight: .semibold, design: .rounded))
            .foregroundStyle(text)
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(Capsule().fill(fill))
            .overlay(Capsule().strokeBorder(
                Palette.ink.opacity(kind == .secondary ? 0.12 : 0), lineWidth: 0.8
            ))
            .contentShape(Capsule())
            .brightness(pressed ? -0.08 : 0)
            .scaleEffect(pressed ? 0.94 : 1)
            .animation(BlurScaleDialogMotion.press, value: pressed)
    }
}
