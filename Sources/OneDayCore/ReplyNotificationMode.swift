import Foundation

/// 回复完成通知三档（ChatGPT 同款口径：从不／仅后台／始终，
/// 默认仅后台）：run 完成时是否推一条「天天」通知。
///
/// - never：run 完成不推。
/// - backgroundOnly：只在 App 在后台时推（默认）。
/// - always：后台推；前台切走了别的页面也推；前台正在看
///   这轮仍不推（见 shouldNotify）。
public enum ReplyNotificationMode: String, CaseIterable, Codable, Equatable, Sendable {
    case never
    case backgroundOnly
    case always

    public func label(locale: Locale = AppLocale.uiLocale) -> String {
        switch self {
        case .never: return L10n.string("从不", locale: locale)
        case .backgroundOnly: return L10n.string("仅后台", locale: locale)
        case .always: return L10n.string("始终", locale: locale)
        }
    }
}

/// 回复完成通知偏好口（设置页 Picker 与 ChatView 落定
/// 点共用 `notify.reply.mode` 键，缺省仅后台；偏好键
/// 改名即断档，不许漂移）。
public enum ReplyNotificationPreferences {

    public static let key = "notify.reply.mode"

    public static func mode(
        defaults: UserDefaults = .standard
    ) -> ReplyNotificationMode {
        guard let raw = defaults.string(forKey: key),
              let mode = ReplyNotificationMode(rawValue: raw)
        else { return .backgroundOnly }
        return mode
    }

    public static func setMode(
        _ mode: ReplyNotificationMode,
        defaults: UserDefaults = .standard
    ) {
        defaults.set(mode.rawValue, forKey: key)
    }

    /// 终局判定（纯函数）：前台正在看这轮一律不推；
    /// 从不不推；仅后台只在后台推；始终后台推、前台
    /// 看别处也推。
    public static func shouldNotify(
        mode: ReplyNotificationMode,
        appIsActive: Bool,
        viewingThisRun: Bool
    ) -> Bool {
        if appIsActive && viewingThisRun { return false }
        switch mode {
        case .never: return false
        case .backgroundOnly: return !appIsActive
        case .always: return true
        }
    }
}
