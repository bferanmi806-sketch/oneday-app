import CoreGraphics
import Foundation

/// 聊天个性化（台账 179，OB-I1；DESIGN §391）：气泡样式
/// 与聊天背景做成可选开关——默认恒为自家风格定版（台账
/// 146/188/197），用户在外观页主动改才变。智能体专属
/// backdrop 未在本包落地（缺口登记见 §391：需逐智能体
/// 资产与身份 plumbing，不在本包硬造）。
///
/// §503 扩容：背景一期补课——新增「跟随主题」档（消费
/// 主题整包背景行）、两款取样纯色（微信灰/浅灰）与三款
/// 内置低对比图案（点阵/网格/斜纹）；相册自定义图片列
/// 二期缺件（§503 明示）。文字大小新设五档（跟随系统＋
/// 四个固定档），映射在 App 层（DynamicTypeSize 是
/// SwiftUI 型、Core 只存档位）。
///
/// 本文件只管「选了哪档」的值与几何/色值口径；持久化键
/// 归 AppearanceStorageKeys、读写口归 AppearancePrefer-
/// ences（与主题/形象档同制），呈现层（Palette）现读现解。

/// 气泡样式三档：定版＝现行圆角原值（22/22/7，与
/// OneDayMetrics 旧常量逐值相同，未设置时呈现零变化）。
/// §503 归位：外观页行名自「气泡样式」改「气泡圆角」
/// （原名暗示整套样式、实只辖圆角——假名行取消）；键与
/// 枚举本体不动，存量值零漂移
public enum ChatBubbleStyle: String, CaseIterable, Equatable, Sendable {
    /// 自家定版（默认）
    case standard
    /// 圆润：三角放大
    case rounded
    /// 利落：三角收紧
    case squared

    public var displayName: String {
        switch self {
        case .standard: return "定版"
        case .rounded: return "圆润"
        case .squared: return "利落"
        }
    }

    /// 用户泡圆角
    public var bubbleCorner: CGFloat {
        switch self {
        case .standard: return 22
        case .rounded: return 28
        case .squared: return 12
        }
    }

    /// AI 卡圆角（§503 改名注：原 assistantBubbleCorner
    /// ——助手面自 §503 起为全宽底衬卡、圆角与用户泡同
    /// 源同值，沿 0.6.1 双边同圆角口径）
    public var assistantBubbleCorner: CGFloat {
        bubbleCorner
    }

    /// 气泡尾角
    public var bubbleTailCorner: CGFloat {
        switch self {
        case .standard: return 7
        case .rounded: return 10
        case .squared: return 4
        }
    }
}

public enum ChatTextSizeTier: String, CaseIterable, Equatable, Sendable {
    case system
    case small
    case standard
    case large
    case xlarge

    public var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .small: return "小"
        case .standard: return "标准"
        case .large: return "大"
        case .xlarge: return "特大"
        }
    }
}
