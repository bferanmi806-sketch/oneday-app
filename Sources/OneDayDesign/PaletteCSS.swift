import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Palette → CSS hex（Muse 卡片内嵌 CSS 与内嵌 HTML 预览共用单源）：
/// 同一 Palette 色按浅/深两档解析成 `#RRGGBB`，深浅两档都进 CSS，
/// 由 WebView 的 prefers-color-scheme 切换，不在 Swift 侧写死 hex。
public enum PaletteCSS {
    public static func hex(_ color: Color, dark: Bool) -> String {
        #if canImport(UIKit)
        let ui = UIColor(color)
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        let resolved = ui.resolvedColor(with: traits)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(
            format: "#%02X%02X%02X",
            Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded())
        )
        #elseif os(macOS)
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua) ?? .current
        var result = "#FFFFFF"
        appearance.performAsCurrentDrawingAppearance {
            let ns = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(color)
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            ns.getRed(&r, green: &g, blue: &b, alpha: &a)
            result = String(
                format: "#%02X%02X%02X",
                Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded())
            )
        }
        return result
        #else
        return dark ? "#1C1C1E" : "#FFFFFF"
        #endif
    }
}
