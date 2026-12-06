import SwiftUI

// MARK: - 卡片原地展开详情页（Shared-Element Card Expand）
//
// 参考实现：https://stringers.io/motion/code/swiftui/shared-element-card-expand.swift
// （463 行，已拉取存档 ~/workspace/card-expand-20261206/ref.swift；实录
// shared-element-card-expand.mp4?v=3，540×540/3.89s，已逐帧核对，见 PARAMS.md）
//
// 机制说明（与简报括号里的 matchedGeometryEffect 不同，以参考实现为准）：
// 参考实现不用 matchedGeometryEffect——它是「单视图树＋一条 animatable
// progress 值」：封面、标题、摘要在收起与展开态是同一批视图，progress
// 插值几何，交接天然无缝。本组件同样走 progress 驱动的单树 morph，
// 不另造 matchedGeometryEffect 配对（跨页配对要改四处详情页，风险大、
// 收益与参考实现相同）。颜色与圆角走项目令牌（抄形不抄色）。
//
// 演示专用的 5.5s 自动循环（2.4s 展开、3.1s 静置）不移植——与胶囊水滴
// 线同一口径：演示循环只留在参考 demo 里，产品里只响应用户点按。

// MARK: - 参数（逐字照抄参考实现）

/// 参考实现的弹簧、时序与缓动参数（逐字）。
public enum CardExpandSprings {
    /// 打开弹簧：spring(response: 0.42, dampingFraction: 0.84)
    public static let open: Animation = .spring(response: 0.42, dampingFraction: 0.84)
    /// 收起弹簧：spring(response: 0.38, dampingFraction: 0.86)
    public static let close: Animation = .spring(response: 0.38, dampingFraction: 0.86)
    /// 按压弹簧：spring(response: 0.22, dampingFraction: 0.80)
    public static let press: Animation = .spring(response: 0.22, dampingFraction: 0.80)
}

/// 参考实现的几何与时序常数（逐字；带 * 的两项按项目令牌适配，见 PARAMS.md）。
public enum CardExpandMetrics {
    /// 按压缩放：0.972
    public static let pressScale: CGFloat = 0.972
    /// 按压保持：120ms（Task.sleep 120_000_000 ns）
    public static let pressHoldNanoseconds: UInt64 = 120_000_000
    /// 收起态头部淡出终点：headerO = 1 - min(1, pc / 0.24)
    public static let headerFadeEnd: CGFloat = 0.24
    /// 详情淡入起点：detailT = clamp((pc - 0.62) / 0.34, 0, 1)
    public static let detailStart: CGFloat = 0.62
    /// 详情淡入跨度：0.34
    public static let detailSpan: CGFloat = 0.34
    /// 关闭钮缩放：0.8 + 0.2 * detailT
    public static let closeButtonMinScale: CGFloat = 0.8
    /// 收起态圆角 *：参考 34 → 项目统一卡圆角 12（OneDayMetrics.radiusCard）
    public static let collapsedRadius: CGFloat = 12
    /// 展开态圆角 *：参考 38 → 详情 sheet 圆角 28（IdeaDetailSheet 同值）
    public static let expandedRadius: CGFloat = 28
    /// 遮罩最大不透明度 *：参考无遮罩；本组件取 0.32（与 HubCardPresentation
    /// 遮罩同档，点按遮罩可收起）
    public static let backdropMaxOpacity: Double = 0.32
    /// 收起动画后解除呈现的等待：close 弹簧沉降约 0.5s
    public static let closeSettleNanoseconds: UInt64 = 550_000_000
    /// 展开面板边距与最大宽：屏宽 - 32，上限 420
    public static let panelMargin: CGFloat = 16
    public static let panelMaxWidth: CGFloat = 420
}

// MARK: - 卡片帧偏好键

private struct CardExpandFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

// MARK: - 通用组件

/// 点卡原地展开详情页：收起态就是调用方原样传进来的卡片；点按后先按压
/// （0.972，120ms），再以 progress 驱动面板从卡片矩形长到展开矩形，
/// 详情内容在 progress 过 0.62 后淡入；点 × 或遮罩收起。
///
/// 调用方只负责三件事：收起态内容、展开态详情内容（带 dismiss 回调，
/// 详情里的主动作先 dismiss 再做原有导航）、无障碍标题。
public struct SharedElementCard<Collapsed: View, Detail: View>: View {
    private let accessibilityLabel: String
    private let collapsed: () -> Collapsed
    private let detail: (_ dismiss: @escaping () -> Void) -> Detail

    @State private var isPresented = false
    @State private var pressed = false
    @State private var anchor: CGRect = .zero

    public init(
        accessibilityLabel: String,
        @ViewBuilder collapsed: @escaping () -> Collapsed,
        @ViewBuilder detail: @escaping (_ dismiss: @escaping () -> Void) -> Detail
    ) {
        self.accessibilityLabel = accessibilityLabel
        self.collapsed = collapsed
        self.detail = detail
    }

    public var body: some View {
        collapsed()
            .contentShape(Rectangle())
            .scaleEffect(pressed ? CardExpandMetrics.pressScale : 1)
            .animation(CardExpandSprings.press, value: pressed)
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(
                        key: CardExpandFrameKey.self,
                        value: proxy.frame(in: .global)
                    )
                }
            )
            .onPreferenceChange(CardExpandFrameKey.self) { anchor = $0 }
            .onTapGesture { expand() }
            .fullScreenCover(isPresented: $isPresented) {
                CardExpandOverlay(
                    anchor: anchor,
                    collapsed: collapsed,
                    detail: detail
                )
                .presentationBackground(.clear)
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(Text(accessibilityLabel))
            .accessibilityHint(Text("查看详情"))
    }

    /// 参考 tapThen：按压弹簧 → 保持 120ms → 松开 → 展开。
    private func expand() {
        guard !isPresented else { return }
        Task { @MainActor in
            withAnimation(CardExpandSprings.press) { pressed = true }
            try? await Task.sleep(nanoseconds: CardExpandMetrics.pressHoldNanoseconds)
            withAnimation(CardExpandSprings.press) { pressed = false }
            isPresented = true
        }
    }
}

// MARK: - 展开遮罩（progress 驱动的单树 morph）

private struct CardExpandOverlay<Collapsed: View, Detail: View>: View {
    let anchor: CGRect
    let collapsed: () -> Collapsed
    let detail: (_ dismiss: @escaping () -> Void) -> Detail

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0
    @State private var isClosing = false

    var body: some View {
        GeometryReader { geo in
            let screen = geo.size
            let from = anchor.isEmpty ? fallbackRect(in: screen) : anchor
            let to = expandedRect(in: screen)
            let rect = interpolatedRect(from: from, to: to, p: progress)
            let detailT = min(1, max(0, (progress - CardExpandMetrics.detailStart) / CardExpandMetrics.detailSpan))
            let radius = CardExpandMetrics.collapsedRadius
                + (CardExpandMetrics.expandedRadius - CardExpandMetrics.collapsedRadius) * progress

            ZStack {
                Color.black
                    .opacity(CardExpandMetrics.backdropMaxOpacity * Double(progress))
                    .ignoresSafeArea()
                    .onTapGesture { close() }

                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Palette.surface)
                        .shadow(color: .black.opacity(0.12), radius: 24, x: 0, y: 12)
                        .shadow(color: .black.opacity(0.05), radius: 1.5, x: 0, y: 1)
                        .overlay(
                            RoundedRectangle(cornerRadius: radius, style: .continuous)
                                .strokeBorder(Color.black.opacity(0.07), lineWidth: 0.5)
                        )

                    // 展开卡高度跟内容走：外框定死面板高，收起态取自
                    // 身理想高，详情 ScrollView 吃剩余空间、装不下
                    // 就卡内滚。不再用 rect.height - from.height
                    // 减法算详情高——收起态在面板里重排后的实际高
                    // 与锚点一次实测高未必相等，减法一错详情就被
                    // 裁成一条缝（2026-12-06 点子展开卡正文拦腰
                    // 裁断：标题全显、正文首行只剩上半截、下方
                    // 大片空白）。
                    VStack(alignment: .leading, spacing: 0) {
                        // 收起态内容原样复现（禁交互，点按走遮罩/关闭钮）；
                        // 宽度锁死卡片宽，展开过程不重排（参考：摘要同量不换行）。
                        collapsed()
                            .disabled(true)
                            .frame(width: from.width, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)

                        // 详情在 progress 过 0.62 后淡入（参考 detailT 口径）。
                        ScrollView {
                            detail { close() }
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .opacity(Double(detailT))
                    }
                    .frame(width: rect.width, height: rect.height)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))

                }
                .overlay(alignment: .topTrailing) {
                    Button { close() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(Color.black.opacity(0.34)))
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
                    }
                    .scaleEffect(CardExpandMetrics.closeButtonMinScale + 0.2 * detailT)
                    .opacity(Double(detailT))
                    .padding(12)
                    .accessibilityLabel(Text("收起"))
                }
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            if reduceMotion {
                progress = 1
            } else {
                withAnimation(CardExpandSprings.open) { progress = 1 }
            }
        }
    }

    private func close() {
        guard !isClosing else { return }
        isClosing = true
        if reduceMotion {
            dismiss()
            return
        }
        withAnimation(CardExpandSprings.close) { progress = 0 }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: CardExpandMetrics.closeSettleNanoseconds)
            dismiss()
        }
    }

    /// 展开态矩形：居中，宽＝屏宽 - 32（上限 420），高取宽的 1.15 倍、
    /// 不超屏高 - 120（留状态栏与底部手势区）。
    private func expandedRect(in screen: CGSize) -> CGRect {
        let width = min(screen.width - CardExpandMetrics.panelMargin * 2, CardExpandMetrics.panelMaxWidth)
        let height = min(screen.height - 120, max(width * 1.15, 320))
        return CGRect(
            x: (screen.width - width) / 2,
            y: (screen.height - height) / 2,
            width: width,
            height: height
        )
    }

    /// 帧未量到时的兜底：屏中央 320 方块。
    private func fallbackRect(in screen: CGSize) -> CGRect {
        CGRect(x: (screen.width - 320) / 2, y: (screen.height - 320) / 2, width: 320, height: 320)
    }

    /// 参考 L(a, b)＝a + (b - a) * p：矩形四值同 progress 线性插值，
    /// 弹簧作用在 progress 本身（与参考 Stage 完全一致）。
    private func interpolatedRect(from: CGRect, to: CGRect, p: CGFloat) -> CGRect {
        CGRect(
            x: from.minX + (to.minX - from.minX) * p,
            y: from.minY + (to.minY - from.minY) * p,
            width: from.width + (to.width - from.width) * p,
            height: from.height + (to.height - from.height) * p
        )
    }
}

// MARK: - SwiftUI Previews（参考 demo 的静态两态，不含自动循环）

#if DEBUG
#Preview("SharedElementCard — collapsed") {
    SharedElementCard(accessibilityLabel: "Quiet Coast") {
        VStack(alignment: .leading, spacing: 8) {
            RoundedRectangle(cornerRadius: 12).fill(Palette.fillSecondary).frame(height: 120)
            Text("Quiet Coast").font(.headline)
            Text("Three slow days along a fog-lit shoreline.")
                .font(.subheadline).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
    } detail: { _ in
        Text("Detail content fades in after progress passes 0.62.")
            .font(.body).padding()
    }
    .padding(16)
    .background(Palette.pageBG)
}
#endif
