import Foundation

/// 外观存储键（单套令牌后仅留四键：模式／头像档／气泡形状／文字大小档。
/// 主题与自定义色键随主题系统退役；设备上残留的旧键值不再被读取。）
public enum AppearanceStorageKeys {
    public static let appearanceMode = "appearanceMode"
    public static let avatarSize = "avatarSize"
    public static let chatBubbleStyle = "chatBubbleStyle"
    public static let chatTextSize = "chatTextSize"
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
