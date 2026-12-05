import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Ghost Glyph 统一设计令牌
// 单一真源：根目录 DESIGN.md（stringers.io ghost-glyph 风格，version alpha）。
// 本文件是 Ghost Glyph 全部数值的唯一落点：颜色、字阶、圆角、间距、
// 光晕、瓦片色相。组件与界面只许引用 GhostGlyph.*，不许再写字面量。
// 与 Palette 的关系：Palette 仍服务既有页面（钉值测试守护）；
// Ghost Glyph 令牌服务按本风格重做的界面。二者不互相覆盖。

public enum GhostGlyph {

    // MARK: 颜色（十六进制单源，供测试逐值对账）

    public enum Hex {
        // 浅色
        public static let canvas: UInt32 = 0xF6F8FB
        public static let mist: UInt32 = 0xE4ECFA
        public static let surface: UInt32 = 0xFFFFFF
        public static let well: UInt32 = 0xEDF1F6
        public static let hairline: UInt32 = 0xDFE5EE
        public static let ink: UInt32 = 0x0E1420
        public static let slate: UInt32 = 0x6B7A90
        public static let fog: UInt32 = 0xA3AFC0
        public static let signal: UInt32 = 0x3F86F0
        public static let signalDeep: UInt32 = 0x2A63D6
        public static let signalSoft: UInt32 = 0x8DB8F7

        // 深色（DESIGN.md dark 段）
        public static let darkCanvas: UInt32 = 0x0B0F17
        public static let darkMist: UInt32 = 0x16223A
        public static let darkSurface: UInt32 = 0x151B26
        public static let darkWell: UInt32 = 0x1C2431
        public static let darkHairline: UInt32 = 0x273142
        public static let darkInk: UInt32 = 0xF2F5FA
        public static let darkSlate: UInt32 = 0x93A0B4
        public static let darkFog: UInt32 = 0x5F6B7E
        public static let darkSignal: UInt32 = 0x5C9DF7
        public static let darkSignalDeep: UInt32 = 0x3F86F0
        public static let darkSignalSoft: UInt32 = 0x2C4F8C

        /// 阴影色（DESIGN.md §4：数据卡 #1F3A6E 7%）
        public static let shadowTint: UInt32 = 0x1F3A6E
    }

    // MARK: 动态颜色（浅/深随外观自动切换）

    public enum Color {
        public static let canvas = GhostGlyph.dynamic(Hex.canvas, Hex.darkCanvas)
        public static let mist = GhostGlyph.dynamic(Hex.mist, Hex.darkMist)
        public static let surface = GhostGlyph.dynamic(Hex.surface, Hex.darkSurface)
        public static let well = GhostGlyph.dynamic(Hex.well, Hex.darkWell)
        public static let hairline = GhostGlyph.dynamic(Hex.hairline, Hex.darkHairline)
        public static let ink = GhostGlyph.dynamic(Hex.ink, Hex.darkInk)
        public static let slate = GhostGlyph.dynamic(Hex.slate, Hex.darkSlate)
        public static let fog = GhostGlyph.dynamic(Hex.fog, Hex.darkFog)
        public static let signal = GhostGlyph.dynamic(Hex.signal, Hex.darkSignal)
        public static let signalDeep = GhostGlyph.dynamic(Hex.signalDeep, Hex.darkSignalDeep)
        public static let signalSoft = GhostGlyph.dynamic(Hex.signalSoft, Hex.darkSignalSoft)
        public static let white = SwiftUI.Color.white
    }

    /// 玻璃光晕的 CTA 渐变：#5C9DF7 → #2A63D6，自上而下
    public static let ctaGradient = LinearGradient(
        colors: [
            dynamic(0x5C9DF7, 0x5C9DF7),
            dynamic(Hex.signalDeep, 0x3F86F0),
        ],
        startPoint: .top, endPoint: .bottom
    )

    /// 禁用态 CTA：同一渐变降至 35% 不透明（DESIGN.md 禁用口径）
    public static let ctaGradientDisabled = LinearGradient(
        colors: [
            dynamic(0x5C9DF7, 0x5C9DF7).opacity(0.35),
            dynamic(Hex.signalDeep, 0x3F86F0).opacity(0.35),
        ],
        startPoint: .top, endPoint: .bottom
    )

    // MARK: 瓦片色相（内容色，只许出现在瓦片、徽章与图例上）

    public struct Tile: Sendable {
        public let name: String
        public let topLeft: UInt32
        public let bottomRight: UInt32
        public let symbol: String
    }

    public static let tiles: [Tile] = [
        Tile(name: "warm", topLeft: 0xFFB629, bottomRight: 0xB5351A, symbol: "sun.max.fill"),
        Tile(name: "deep", topLeft: 0x3A4658, bottomRight: 0x070B12, symbol: "moon.stars.fill"),
        Tile(name: "lush", topLeft: 0x8CCB3A, bottomRight: 0x1F3A1C, symbol: "leaf.fill"),
        Tile(name: "glassy", topLeft: 0x5BA2FF, bottomRight: 0x12275E, symbol: "drop.fill"),
        Tile(name: "neon", topLeft: 0xE252F4, bottomRight: 0x4A1E9E, symbol: "sparkles"),
        Tile(name: "airy", topLeft: 0x32D6EA, bottomRight: 0x0D4A5C, symbol: "wind"),
    ]

    /// 瓦片渐变：左上亮色相 → 右下同色相近黑
    public static func tileGradient(_ tile: Tile) -> LinearGradient {
        LinearGradient(
            colors: [hex(tile.topLeft), hex(tile.bottomRight)],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
    }

    // MARK: 字阶（DESIGN.md §3；New York = .serif 设计，SF Pro = .default）

    public enum Font {
        public static let displaySerif = SwiftUI.Font.system(size: 40, weight: .bold, design: .serif)
        public static let figure = SwiftUI.Font.system(size: 54, weight: .bold, design: .serif)
        public static let heroName = SwiftUI.Font.system(size: 32, weight: .bold, design: .serif)
        public static let title = SwiftUI.Font.system(size: 31, weight: .bold, design: .default)
        public static let ledeSerif = SwiftUI.Font.system(size: 17, weight: .regular, design: .serif)
        public static let ledeSans = SwiftUI.Font.system(size: 16, weight: .regular, design: .default)
        public static let tileLabel = SwiftUI.Font.system(size: 14, weight: .heavy, design: .default)
        public static let eyebrow = SwiftUI.Font.system(size: 11, weight: .semibold, design: .monospaced)
        public static let button = SwiftUI.Font.system(size: 17, weight: .semibold, design: .default)
        public static let meta = SwiftUI.Font.system(size: 13, weight: .medium, design: .default)
        public static let row = SwiftUI.Font.system(size: 15, weight: .semibold, design: .default)
        public static let tab = SwiftUI.Font.system(size: 10.5, weight: .semibold, design: .default)
    }

    /// 字距（pt），与字阶一一对应
    public enum Tracking {
        public static let displaySerif: CGFloat = -0.8
        public static let figure: CGFloat = -1.4
        public static let heroName: CGFloat = -0.6
        public static let title: CGFloat = -0.6
        public static let tileLabel: CGFloat = 1.3
        public static let eyebrow: CGFloat = 2.2
    }

    // MARK: 圆角（pt）

    public enum Radius {
        public static let tile: CGFloat = 20
        public static let tileHero: CGFloat = 28
        public static let sleeve: CGFloat = 20
        public static let card: CGFloat = 24
        public static let iconChip: CGFloat = 11
        /// 胶囊按钮：9999 即全圆角，用 Capsule 实现
    }

    // MARK: 间距（pt）

    public enum Space {
        public static let margin: CGFloat = 20
        public static let ctaMargin: CGFloat = 24
        public static let gridGap: CGFloat = 10
        public static let cardPadding: CGFloat = 18
        public static let cardGap: CGFloat = 12
        public static let sectionGap: CGFloat = 26
        public static let buttonHeight: CGFloat = 58
        public static let circleButton: CGFloat = 42
        public static let tabHeight: CGFloat = 64
    }

    // MARK: 阴影与光晕

    public enum Shadow {
        /// 数据卡：#1F3A6E 7%、半径 18、纵向 8
        public static let cardOpacity: Double = 0.07
        public static let cardRadius: CGFloat = 18
        public static let cardY: CGFloat = 8
        /// CTA 光晕：Signal 42%、半径 18、纵向 10
        public static let ctaOpacity: Double = 0.42
        public static let ctaRadius: CGFloat = 18
        public static let ctaY: CGFloat = 10
        /// 瓦片光晕：瓦片自身色相 32%、半径 14、纵向 8
        public static let tileOpacity: Double = 0.32
        public static let tileRadius: CGFloat = 14
        public static let tileY: CGFloat = 8
        /// 选中瓦片：光晕抬到 55%、半径 20
        public static let tileSelectedOpacity: Double = 0.55
        public static let tileSelectedRadius: CGFloat = 20
    }

    // MARK: 瓦片内部比例（DESIGN.md §4）

    public enum TileLayout {
        /// 幽灵符号占瓦片宽度比例
        public static let glyphScale: CGFloat = 0.55
        /// 幽灵符号偏移：右 20%、上 16%
        public static let glyphOffsetX: CGFloat = 0.20
        public static let glyphOffsetY: CGFloat = 0.16
        /// 幽灵符号不透明度（白 22%）
        public static let glyphOpacity: Double = 0.22
        /// 幽灵符号旋转（度）
        public static let glyphRotation: Double = -10
        /// 底部黑色渐隐：自中线向下 0→28%
        public static let fadeOpacity: Double = 0.28
        /// 标签内边距
        public static let labelPadding: CGFloat = 14
        /// 内描边：白 14%，1pt
        public static let innerStrokeOpacity: Double = 0.14
        public static let innerStrokeWidth: CGFloat = 1
        /// 选中描边：白 95%，3pt
        public static let selectedStrokeOpacity: Double = 0.95
        public static let selectedStrokeWidth: CGFloat = 3
    }

    // MARK: 工具

    /// 十六进制转 SwiftUI Color（不随外观变化）
    public static func hex(_ value: UInt32) -> SwiftUI.Color {
        SwiftUI.Color(
            red: Double((value >> 16) & 0xFF) / 255.0,
            green: Double((value >> 8) & 0xFF) / 255.0,
            blue: Double(value & 0xFF) / 255.0
        )
    }

    /// 浅/深两档动态色
    public static func dynamic(_ light: UInt32, _ dark: UInt32) -> SwiftUI.Color {
        #if canImport(UIKit)
        return SwiftUI.Color(UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hexValue: dark)
                : UIColor(hexValue: light)
        })
        #else
        return hex(light)
        #endif
    }
}

#if canImport(UIKit)
private extension UIColor {
    convenience init(hexValue: UInt32) {
        self.init(
            red: CGFloat((hexValue >> 16) & 0xFF) / 255.0,
            green: CGFloat((hexValue >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hexValue & 0xFF) / 255.0,
            alpha: 1
        )
    }
}
#endif
