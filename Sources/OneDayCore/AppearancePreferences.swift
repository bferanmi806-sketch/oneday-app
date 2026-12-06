import Foundation

/// 外观存储键（单套令牌后仅留四键：模式／头像档／气泡形状／文字大小档。
/// 主题与自定义色键随主题系统退役；设备上残留的旧键值不再被读取。）
public enum AppearanceStorageKeys {
    public static let appearanceMode = "appearanceMode"
    public static let avatarSize = "avatarSize"
    public static let chatBubbleStyle = "chatBubbleStyle"
    public static let chatTextSize = "chatTextSize"
}

/// 虚拟形象大小三档（0.26.0）：作用面＝聊天页顶部身
/// 份胶囊头像＋聊天空态形象（枢纽大头像 110 与连接页
/// 吉祥物不在辖区——那是品牌呈现面、非聊天形象）。
/// 中档 28＝现行胶囊头像边长锚（0.22.0 定版），小
/// 24/大 34 按胶囊 ViewThatFits 布局不破落值：名字
/// 恒 fixedSize＋最高优先级、胶囊宽随内容自适应，
/// 头像 ±6 不挤断名字（构造论证见 §53）。
public enum AvatarSizeTier: String, CaseIterable, Identifiable, Sendable {
    case small
    case medium
    case large

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .small: return "小"
        case .medium: return "中"
        case .large: return "大"
        }
    }

    /// 身份胶囊头像边长（聊天胶囊与 IdentityAnchor
    /// 三面同源共用此档，见 §53 的同源顺带登记）
    public var capsulePointSize: CGFloat {
        switch self {
        case .small: return 24
        case .medium: return 28
        case .large: return 34
        }
    }

    /// 聊天空态形象边长：胶囊档的等比放大呈现
    /// （×2，同源同比例；随 ChatTheme 误删、323 接回）
    public var emptyStatePointSize: CGFloat {
        capsulePointSize * 2
    }
}

/// 外观偏好读口（单套令牌后仅留模式／头像档／气泡形状／文字大小档）。
public enum AppearancePreferences {
    /// 写外观模式；传 nil＝删键回跟随系统。
    public static func setAppearanceMode(
        _ raw: String?, in defaults: UserDefaults = .standard
    ) {
        if let raw {
            defaults.set(raw, forKey: AppearanceStorageKeys.appearanceMode)
        } else {
            defaults.removeObject(forKey: AppearanceStorageKeys.appearanceMode)
        }
    }

    public static func avatarTier(
        in defaults: UserDefaults = .standard
    ) -> AvatarSizeTier {
        let raw = defaults.string(forKey: AppearanceStorageKeys.avatarSize)
        return AvatarSizeTier(rawValue: raw ?? "") ?? .medium
    }

    public static func setAvatarTier(
        _ tier: AvatarSizeTier, in defaults: UserDefaults = .standard
    ) {
        defaults.set(
            tier.rawValue, forKey: AppearanceStorageKeys.avatarSize
        )
    }

    /// 气泡样式（形状：定版／圆润／利落，未设/脏值回定版 standard）
    public static func bubbleStyle(
        in defaults: UserDefaults = .standard
    ) -> ChatBubbleStyle {
        let raw = defaults.string(
            forKey: AppearanceStorageKeys.chatBubbleStyle
        )
        return ChatBubbleStyle(rawValue: raw ?? "") ?? .standard
    }

    public static func setBubbleStyle(
        _ style: ChatBubbleStyle,
        in defaults: UserDefaults = .standard
    ) {
        defaults.set(
            style.rawValue,
            forKey: AppearanceStorageKeys.chatBubbleStyle
        )
    }

    public static func textSizeTier(
        in defaults: UserDefaults = .standard
    ) -> ChatTextSizeTier {
        let raw = defaults.string(
            forKey: AppearanceStorageKeys.chatTextSize
        )
        return ChatTextSizeTier(rawValue: raw ?? "") ?? .system
    }

    public static func setTextSizeTier(
        _ tier: ChatTextSizeTier,
        in defaults: UserDefaults = .standard
    ) {
        defaults.set(
            tier.rawValue, forKey: AppearanceStorageKeys.chatTextSize
        )
    }
}
