import SwiftUI

// MARK: - Ghost Glyph 组件层
// 只消费 GhostGlyph 令牌。组件不得写字面量颜色、字号、圆角。

/// 薄雾画布：冷白底 + 顶部偏中央的淡蓝径向光晕（DESIGN.md §1）
public struct GhostMistCanvas: View {
    public init() {}

    public var body: some View {
        ZStack {
            GhostGlyph.Color.canvas
            RadialGradient(
                colors: [GhostGlyph.Color.mist, GhostGlyph.Color.mist.opacity(0)],
                center: UnitPoint(x: 0.5, y: 0.38),
                startRadius: 0,
                endRadius: 330
            )
        }
        .ignoresSafeArea()
    }
}

/// 幽灵瓦片：渐变 + 超大半透明符号右上角出血 + 底部黑渐隐 + 大写标签
/// 与 DESIGN.md §4 的分层顺序一致：渐变 → 幽灵符号 → 黑渐隐 → 标签。
public struct GhostTile: View {
    private let tile: GhostGlyph.Tile
    private let label: String?
    private let size: CGSize
    private let radius: CGFloat
    private let selected: Bool

    public init(
        _ tile: GhostGlyph.Tile,
        label: String? = nil,
        size: CGSize,
        radius: CGFloat = GhostGlyph.Radius.tile,
        selected: Bool = false
    ) {
        self.tile = tile
        self.label = label
        self.size = size
        self.radius = radius
        self.selected = selected
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let glyphSize = size.width * GhostGlyph.TileLayout.glyphScale
        let glow = GhostGlyph.hex(tile.topLeft)
        ZStack(alignment: .bottomLeading) {
            GhostGlyph.tileGradient(tile)

            Image(systemName: tile.symbol)
                .font(.system(size: glyphSize, weight: .semibold))
                .foregroundStyle(Color.white.opacity(GhostGlyph.TileLayout.glyphOpacity))
                .rotationEffect(.degrees(GhostGlyph.TileLayout.glyphRotation))
                .offset(
                    x: size.width * GhostGlyph.TileLayout.glyphOffsetX,
                    y: -size.height * GhostGlyph.TileLayout.glyphOffsetY
                )
                .frame(width: size.width, height: size.height, alignment: .topTrailing)
                .clipped()
                .accessibilityHidden(true)

            LinearGradient(
                colors: [.clear, Color.black.opacity(GhostGlyph.TileLayout.fadeOpacity)],
                startPoint: .center, endPoint: .bottom
            )

            if let label {
                Text(label.uppercased())
                    .font(GhostGlyph.Font.tileLabel)
                    .tracking(GhostGlyph.Tracking.tileLabel)
                    .foregroundStyle(.white)
                    .padding(GhostGlyph.TileLayout.labelPadding)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(
                selected
                    ? Color.white.opacity(GhostGlyph.TileLayout.selectedStrokeOpacity)
                    : Color.white.opacity(GhostGlyph.TileLayout.innerStrokeOpacity),
                lineWidth: selected ? GhostGlyph.TileLayout.selectedStrokeWidth
                    : GhostGlyph.TileLayout.innerStrokeWidth
            )
        }
        .shadow(
            color: glow.opacity(selected
                ? GhostGlyph.Shadow.tileSelectedOpacity
                : GhostGlyph.Shadow.tileOpacity),
            radius: selected ? GhostGlyph.Shadow.tileSelectedRadius : GhostGlyph.Shadow.tileRadius,
            y: GhostGlyph.Shadow.tileY
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label ?? tile.name)
    }
}

/// 唯一主操作：58pt 高的蓝色渐变胶囊，带蓝色光晕与顶部高光描边。
/// 每屏只放一个，且永远在底部（DESIGN.md §4）。
public struct GhostCTAButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        GhostCTAButtonBody(configuration: configuration)
    }

    private struct GhostCTAButtonBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(GhostGlyph.Font.button)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: GhostGlyph.Space.buttonHeight)
                .background(GhostGlyph.ctaGradient, in: Capsule(style: .continuous))
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [Color.white.opacity(0.45), Color.white.opacity(0)],
                                startPoint: .top, endPoint: .center
                            ),
                            lineWidth: 1
                        )
                }
                .shadow(
                    color: GhostGlyph.Color.signal.opacity(GhostGlyph.Shadow.ctaOpacity),
                    radius: GhostGlyph.Shadow.ctaRadius,
                    y: GhostGlyph.Shadow.ctaY
                )
                .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
                .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
        }
    }
}

public extension ButtonStyle where Self == GhostCTAButtonStyle {
    static var ghostCTA: GhostCTAButtonStyle { GhostCTAButtonStyle() }
}

/// 数据卡：白面、24pt 圆角、0.5pt 发丝描边、蓝灰柔影（DESIGN.md §4）
public struct GhostDataCard<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: GhostGlyph.Radius.card, style: .continuous)
        content
            .padding(GhostGlyph.Space.cardPadding)
            .background(GhostGlyph.Color.surface, in: shape)
            .overlay { shape.strokeBorder(GhostGlyph.Color.hairline, lineWidth: 0.5) }
            .shadow(
                color: GhostGlyph.hex(GhostGlyph.Hex.shadowTint).opacity(GhostGlyph.Shadow.cardOpacity),
                radius: GhostGlyph.Shadow.cardRadius,
                y: GhostGlyph.Shadow.cardY
            )
    }
}

/// 圆形浅凹按钮：42pt，Well 底，无阴影（DESIGN.md §7：圆钮不加任何阴影）
public struct GhostCircleButtonStyle: ButtonStyle {
    public init() {}

    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(GhostGlyph.Color.ink)
            .frame(width: GhostGlyph.Space.circleButton, height: GhostGlyph.Space.circleButton)
            .background(GhostGlyph.Color.well, in: Circle())
            .opacity(configuration.isPressed ? 0.7 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

public extension ButtonStyle where Self == GhostCircleButtonStyle {
    static var ghostCircle: GhostCircleButtonStyle { GhostCircleButtonStyle() }
}

/// 蓝色眉标：SF Mono 11pt、宽字距、大写（DESIGN.md §3 eyebrow）
public struct GhostEyebrow: View {
    private let text: String

    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        Text(text.uppercased())
            .font(GhostGlyph.Font.eyebrow)
            .tracking(GhostGlyph.Tracking.eyebrow)
            .foregroundStyle(GhostGlyph.Color.signal)
    }
}

/// 步进进度段：当前段加高，已完成段半透明，未到段为 Well 色
public struct GhostStepBar: View {
    private let count: Int
    private let index: Int

    public init(count: Int, index: Int) {
        self.count = count
        self.index = index
    }

    public var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<max(count, 1), id: \.self) { idx in
                let done = idx < index
                let current = idx == index
                Capsule(style: .continuous)
                    .fill(
                        done || current
                            ? GhostGlyph.Color.signal.opacity(current ? 1 : 0.55)
                            : GhostGlyph.Color.well
                    )
                    .frame(height: current ? 5.5 : 4.5)
            }
        }
        .accessibilityHidden(true)
    }
}
