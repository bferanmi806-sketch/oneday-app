import SwiftUI

/// 骨架屏扫光（Skeleton Shimmer，2026-12-06 施工线）。
///
/// 准绳：stringers.io 站内唯一与 shimmer 相关的实现
/// aurora-shimmer-text（站内无骨架屏／加载占位专属实现，
/// 见 PARAMS.md）。扫光带机制逐项取自该文件原文；骨架
/// 本体按 SwiftUI 成熟做法（灰色骨条＋扫光带 mask，
/// 内容到达即 crossfade，不等扫光走完）；减弱动效分支
/// 只留静止灰块。
///
/// 参数对照见 ~/workspace/skeleton-shimmer-20261206/PARAMS.md：
/// 哪些值取自参考原文、哪些是骨架适配新增（注明新增，
/// 不冒充参考值）。

// MARK: - 参考数学（aurora-shimmer-text 原文逐字保留）

/// 参考缓动函数包：函数体与
/// ref-aurora-shimmer-text.swift 内定义逐字一致。
/// clamp01／smooth（smoothstep）／easeOutCubic 由扫光
/// 与入场实现直接消费；easeInOut 随包保留（参考内用于
/// 行宽滑移，骨架无滑移行宽，本文件不调用），crossfade
/// 曲线走 MotionTokens.pageCrossfade（easeInOut 0.25，
/// 与参考 easeInOut 同族）。
public enum SkeletonShimmerMath {
    @inline(__always) public static func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }
    @inline(__always) public static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = clamp01((x - a) / (b - a))
        return t * t * (3 - 2 * t)
    }
    @inline(__always) public static func easeOutCubic(_ x: Double) -> Double {
        let t = 1 - clamp01(x)
        return 1 - t * t * t
    }
    @inline(__always) public static func easeInOut(_ x: Double) -> Double {
        let t = clamp01(x)
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }
}

// MARK: - 参数

/// 扫光参数。来源逐项见 PARAMS.md 对照表。
public enum SkeletonShimmerSpec {
    /// 参考：带宽 ＝ 字号 × 1.9（原文 bandW）。
    public static let bandWidthFactor: Double = 1.9
    /// 参考：扫过窗口 0.90s（原文 bandP 分母）。
    public static let sweepDuration: TimeInterval = 0.90
    /// 参考：单点亮度峰值系数 0.9（原文 h ＝ exp(-dx²) · bandGain · 0.9）。
    public static let bandGainPeak: Double = 0.9
    /// 新增：整周期 1.8s —— 扫 0.90s＋静 0.90s，扫完停半拍再扫。
    public static let cycleDuration: TimeInterval = 1.8
    /// 新增：带宽参照尺寸。参考以字号计；骨架以行主标题字号
    /// .rowTitle（Body 17）计，带宽 ＝ 17 × 1.9 ≈ 32pt。
    public static let bandReferenceSize: CGFloat = 17
    /// 新增：骨架入场 0.25s（淡入＋上浮 4pt，缓动走参考
    /// smooth／easeOutCubic 的出生口径）。
    public static let entranceDuration: TimeInterval = 0.25
    /// 新增：骨架入场上浮高度 4pt。
    public static let entranceRise: CGFloat = 4
    /// 新增：高斯带 Canvas 横向采样条数（±3 带宽内）。
    public static let stripCount: Int = 32
    /// 新增：高斯截断半宽（±3 带宽，exp(-9) ≈ 0.0001 可忽略）。
    public static let bandHalfSpanFactor: Double = 3
}

// MARK: - 扫光修饰器

/// 扫光修饰器：把参考的扫光带（高斯衰减 × sin 增益）
/// 叠在骨架内容上，只亮骨条本身（mask＝内容形状）。
/// 减弱动效开启时不启动 TimelineView，只留静止灰块。
public struct SkeletonShimmerModifier: ViewModifier {
    public var bandReferenceSize: CGFloat
    public var cycleDuration: TimeInterval

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startDate = Date()

    public init(
        bandReferenceSize: CGFloat = SkeletonShimmerSpec.bandReferenceSize,
        cycleDuration: TimeInterval = SkeletonShimmerSpec.cycleDuration
    ) {
        self.bandReferenceSize = bandReferenceSize
        self.cycleDuration = cycleDuration
    }

    public func body(content: Content) -> some View {
        Group {
            if reduceMotion {
                content
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
                    let now = timeline.date
                    let p = SkeletonShimmerMath.clamp01(
                        now.timeIntervalSince(startDate) / SkeletonShimmerSpec.entranceDuration
                    )
                    content
                        .opacity(SkeletonShimmerMath.smooth(0, 1, p))
                        .offset(y: SkeletonShimmerSpec.entranceRise * (1 - SkeletonShimmerMath.easeOutCubic(p)))
                        .overlay {
                            shimmerCanvas(now: now)
                                .mask { content }
                        }
                }
            }
        }
    }

    /// 扫光带 Canvas：沿横向逐条采样高斯亮度。
    /// bandP、bandGain、bandW、dx、高斯式逐项与参考原文同式。
    private func shimmerCanvas(now: Date) -> some View {
        GeometryReader { _ in
            Canvas { ctx, size in
                let width = Double(size.width)
                guard width > 0 else { return }
                let elapsed = now.timeIntervalSince(startDate)
                let cycle = elapsed.truncatingRemainder(dividingBy: cycleDuration)
                let bandP = cycle / SkeletonShimmerSpec.sweepDuration
                guard bandP > 0, bandP < 1 else { return }
                let bandGain = sin(SkeletonShimmerMath.clamp01(bandP) * .pi)
                let bandW = Double(bandReferenceSize) * SkeletonShimmerSpec.bandWidthFactor
                let bandX = -bandW + (width + 2 * bandW) * bandP
                let halfSpan = SkeletonShimmerSpec.bandHalfSpanFactor * bandW
                let strips = SkeletonShimmerSpec.stripCount
                let stripW = (2 * halfSpan) / Double(strips)
                for i in 0..<strips {
                    let x = bandX - halfSpan + (Double(i) + 0.5) * stripW
                    let dx = (x - bandX) / bandW
                    let alpha = exp(-dx * dx) * bandGain * SkeletonShimmerSpec.bandGainPeak
                    guard alpha > 0.004 else { continue }
                    var g = ctx
                    g.opacity = alpha
                    g.fill(
                        Path(CGRect(
                            x: x - stripW / 2,
                            y: 0,
                            width: stripW + 0.5,
                            height: Double(size.height)
                        )),
                        with: .color(DesignTokens.highlightWhite)
                    )
                }
            }
        }
    }
}

public extension View {
    /// 骨架扫光：参考扫光带叠加到骨架内容上。
    func skeletonShimmer(
        bandReferenceSize: CGFloat = SkeletonShimmerSpec.bandReferenceSize,
        cycleDuration: TimeInterval = SkeletonShimmerSpec.cycleDuration
    ) -> some View {
        modifier(SkeletonShimmerModifier(
            bandReferenceSize: bandReferenceSize,
            cycleDuration: cycleDuration
        ))
    }
}

// MARK: - 骨条

/// 骨条：圆角灰条。色走 DesignTokens.cardSurface（与既有
/// ListSkeletonPlaceholder 同源），副行用 opacity 0.7。
public struct SkeletonBone: View {
    public var width: CGFloat?
    public var height: CGFloat
    public var cornerRadius: CGFloat
    public var opacity: Double

    public init(
        width: CGFloat? = nil,
        height: CGFloat,
        cornerRadius: CGFloat = 4,
        opacity: Double = 1
    ) {
        self.width = width
        self.height = height
        self.cornerRadius = cornerRadius
        self.opacity = opacity
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(DesignTokens.cardSurface.opacity(opacity))
            .frame(width: width, height: height)
    }
}

// MARK: - 列表骨架行

/// 会话骨架行：与 AllConversationsView.rowLabel 同形——
/// 标题（.rowTitle 17）＋副题（.meta footnote 13），行最小高
/// sessionListRowMinHeight 68。骨条宽为示意值（真实标题长短
/// 不一），高与间距与真行一致、切换不跳版。
public struct SessionSkeletonRow: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: OneDayMetrics.stackGap) {
            SkeletonBone(width: 180, height: 17)
            SkeletonBone(width: 120, height: 13, opacity: 0.7)
        }
        .frame(
            maxWidth: .infinity,
            minHeight: OneDayMetrics.sessionListRowMinHeight,
            alignment: .leading
        )
        .contentShape(Rectangle())
        .skeletonShimmer()
    }
}

/// 动态骨架行：与 FeedView.postRow 同形——类别 chip 胶囊＋
/// 时间骨、标题两行（.contentListTitle title3 20）、正文两行
/// （Body 17）、动作行骨；纵向边距 spacingS、横向边距
/// pageGutter 与真行 listRowInsets 同值。
public struct FeedSkeletonRow: View {
    public init() {}

    public var body: some View {
        VStack(alignment: .leading, spacing: OneDayMetrics.spacingSM) {
            HStack(spacing: OneDayMetrics.spacingS) {
                SkeletonBone(width: 64, height: 22, cornerRadius: 11)
                Spacer(minLength: OneDayMetrics.spacingS)
                SkeletonBone(width: 44, height: 12, opacity: 0.7)
            }
            SkeletonBone(height: 20)
            SkeletonBone(width: 220, height: 20)
            SkeletonBone(height: 17, opacity: 0.7)
            SkeletonBone(width: 160, height: 17, opacity: 0.7)
            SkeletonBone(width: 140, height: 14, opacity: 0.7)
        }
        .padding(.vertical, OneDayMetrics.spacingS)
        .padding(.horizontal, OneDayMetrics.pageGutter)
        .skeletonShimmer()
    }
}

/// 动态骨架列表：5 行 FeedSkeletonRow，行间分隔线与真列表
/// 同色（List 默认 separator）。
public struct FeedSkeletonList: View {
    public var rows: Int

    public init(rows: Int = 5) {
        self.rows = rows
    }

    public var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { index in
                FeedSkeletonRow()
                if index < rows - 1 {
                    Divider()
                }
            }
        }
        .redacted(reason: .placeholder)
        .accessibilityLabel("正在加载")
    }
}

/// 资源库骨架行：与 DeliverablesView.deliverableRow 同形——
/// 42×42 圆角图标盒＋标题（.rowTitleL 17）＋类型小字
/// （.rowSubtitle 15）＋行尾 ⋮ 骨；行最小高 64、横向边距
/// spacingM 与真行同值。
public struct LibrarySkeletonRow: View {
    public init() {}

    public var body: some View {
        HStack(spacing: OneDayMetrics.spacingSM) {
            SkeletonBone(width: 42, height: 42, cornerRadius: 8)
            VStack(alignment: .leading, spacing: OneDayMetrics.spacingMicro) {
                SkeletonBone(width: 180, height: 17)
                SkeletonBone(width: 120, height: 15, opacity: 0.7)
            }
            Spacer(minLength: OneDayMetrics.spacingS)
            SkeletonBone(width: 4, height: 16, cornerRadius: 2, opacity: 0.7)
        }
        .padding(.horizontal, OneDayMetrics.spacingM)
        .frame(minHeight: 64)
        .skeletonShimmer()
    }
}

/// 资源库骨架列表：5 行 LibrarySkeletonRow，行间全宽分隔线
/// 与真列表 GroupDivider（inset 0）同形。
public struct LibrarySkeletonList: View {
    public var rows: Int

    public init(rows: Int = 5) {
        self.rows = rows
    }

    public var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { index in
                LibrarySkeletonRow()
                if index < rows - 1 {
                    Divider()
                }
            }
        }
        .redacted(reason: .placeholder)
        .accessibilityLabel("正在加载")
    }
}
