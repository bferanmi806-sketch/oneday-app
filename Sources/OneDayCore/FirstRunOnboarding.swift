import Foundation

/// 首次登录渐进式激活漏斗（Model-First + Progressive Permission Priming + Speculative Pre-warming）：
///
/// 流程顺序：
/// 1. 模型配置与连通性实测（前置第 1 步：自动识别网页端已配好的模型；新配服务商自动设为默认）
/// 2. 权限预热（逐项单屏＋进度条，授权或拒绝均平滑推进，绝不卡死）
///    日历 → 待办提醒 → 位置 → 照片 → 通知
/// 3. 后台预热生成首条问候，进入「初次见面」旁聊即刻呈现
public enum FirstRunStep: String, CaseIterable, Identifiable, Sendable, Equatable {
    case modelSetup
    case calendar
    case reminders
    case location
    case photos
    case notifications

    public var id: String { rawValue }

    /// 是否为设备权限预热步骤
    public var isPermissionStep: Bool {
        self != .modelSetup
    }

    /// 对应的设备数据源 ID（模型配置步为 nil）
    public var deviceSourceID: DeviceSourceID? {
        switch self {
        case .calendar: return .calendar
        case .reminders: return .reminders
        case .location: return .location
        case .photos: return .photos
        case .notifications: return .notifications
        case .modelSetup: return nil
        }
    }

    /// 图标（单色线性 SF Symbols，遵循 iOS 26 极简审美）
    public var symbol: String {
        switch self {
        case .calendar: return "calendar"
        case .reminders: return "checklist"
        case .location: return "location"
        case .photos: return "photo.on.rectangle"
        case .notifications: return "bell"
        case .modelSetup: return "cpu"
        }
    }

    /// 步骤标题
    public func title(locale: Locale = AppLocale.uiLocale) -> String {
        switch self {
        case .calendar:
            return L10n.string("日历", locale: locale)
        case .reminders:
            return L10n.string("待办与提醒", locale: locale)
        case .location:
            return L10n.string("位置", locale: locale)
        case .photos:
            return L10n.string("照片", locale: locale)
        case .notifications:
            return L10n.string("通知", locale: locale)
        case .modelSetup:
            return L10n.string("配置并测试模型", locale: locale)
        }
    }

    /// 权限预热主文案（价值前置：先讲清为什么需要让 AI 更懂你）
    public func headline(
        agentName: String,
        locale: Locale = AppLocale.uiLocale
    ) -> String {
        let name = agentName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? L10n.string("软圆", locale: locale)
            : agentName
        switch self {
        case .calendar:
            return L10n.format("让 %@ 了解你最近的日程", locale: locale, name)
        case .reminders:
            return L10n.format("让 %@ 记住你还没忙完的事", locale: locale, name)
        case .location:
            return L10n.format("让 %@ 知道你所在的城市语境", locale: locale, name)
        case .photos:
            return L10n.format("需要时让 %@ 读懂你的相册瞬间", locale: locale, name)
        case .notifications:
            return L10n.format("重要事情完成时，让 %@ 及时叫你", locale: locale, name)
        case .modelSetup:
            return L10n.format("为 %@ 接通大脑模型", locale: locale, name)
        }
    }

    /// 简短场景说明（2 行以内，克制具体）
    public func detail(locale: Locale = AppLocale.uiLocale) -> String {
        switch self {
        case .calendar:
            return L10n.string(
                "开启后，可以结合你今天和未来几天的安排主动提醒、帮你整理节奏，避免撞车。",
                locale: locale
            )
        case .reminders:
            return L10n.string(
                "读取系统「提醒事项」中的待办清单，帮你盯住快到期或积压的小事。",
                locale: locale
            )
        case .location:
            return L10n.string(
                "仅在使用时读取大致城市与周边位置，用来提供更贴合你当下的生活与出行建议。",
                locale: locale
            )
        case .photos:
            return L10n.string(
                "仅在你主动提及或授权整理时读取相册元数据，原图绝不自动上传。",
                locale: locale
            )
        case .notifications:
            return L10n.string(
                "定时任务到点或长任务在服务器跑完时，第一时间发一条通知把你带回来。",
                locale: locale
            )
        case .modelSetup:
            return L10n.string(
                "确认至少有一个可用的对话模型并测通连接，进入聊天后就能立刻开始第一次见面。",
                locale: locale
            )
        }
    }

    /// 具体用途条目（最多两条，对齐 Apple HIG Permission Priming）
    public func benefits(locale: Locale = AppLocale.uiLocale) -> [GuidePermissionUse] {
        switch self {
        case .calendar:
            return [
                GuidePermissionUse(
                    symbol: "sun.max",
                    title: L10n.string("见面即懂你的近期安排", locale: locale),
                    detail: L10n.string("首次对话就能结合你这几天的日程打招呼。", locale: locale)
                ),
                GuidePermissionUse(
                    symbol: "lock.shield",
                    title: L10n.string("只留在你的设备与自有服务器", locale: locale),
                    detail: L10n.string("随时可在设置里关闭，拒绝也不影响正常使用。", locale: locale)
                ),
            ]
        case .reminders:
            return [
                GuidePermissionUse(
                    symbol: "checkmark.circle",
                    title: L10n.string("串联待办与日常对话", locale: locale),
                    detail: L10n.string("一句话就能帮你查待办、加提醒或勾选完成。", locale: locale)
                ),
                GuidePermissionUse(
                    symbol: "lock.shield",
                    title: L10n.string("按需读取，随时可控", locale: locale),
                    detail: L10n.string("不开启也能正常聊天，之后随时在设置中打开。", locale: locale)
                ),
            ]
        case .location:
            return [
                GuidePermissionUse(
                    symbol: "mappin.and.ellipse",
                    title: L10n.string("更贴合你当下的城市与出行", locale: locale),
                    detail: L10n.string("聊天气、通勤或附近去处时，不用每次重复报坐标。", locale: locale)
                ),
                GuidePermissionUse(
                    symbol: "hand.raised",
                    title: L10n.string("仅在使用 App 期间按需读取", locale: locale),
                    detail: L10n.string("不后台持续追踪你的行踪。", locale: locale)
                ),
            ]
        case .photos:
            return [
                GuidePermissionUse(
                    symbol: "sparkles.rectangle.stack",
                    title: L10n.string("理解你的视觉记录", locale: locale),
                    detail: L10n.string("帮你更快找到截图、票据或近期生活照片。", locale: locale)
                ),
                GuidePermissionUse(
                    symbol: "lock.shield",
                    title: L10n.string("最小化读取原则", locale: locale),
                    detail: L10n.string("可以选择「部分照片」或直接跳过，完全由你决定。", locale: locale)
                ),
            ]
        case .notifications:
            return NotificationGuideSegment.useCases(locale: locale)
        case .modelSetup:
            return []
        }
    }

    /// 权限页主按钮文案
    public func primaryButtonTitle(
        permissionState: DevicePermissionState,
        locale: Locale = AppLocale.uiLocale
    ) -> String {
        guard isPermissionStep else {
            return L10n.string("完成设置，开始第一次见面", locale: locale)
        }
        if permissionState.isUsable {
            return L10n.string("已开启，继续下一步", locale: locale)
        }
        if permissionState == .denied || permissionState == .restricted {
            return L10n.string("跳过此项，继续下一步", locale: locale)
        }
        return L10n.string("开启权限，让它更懂我", locale: locale)
    }
}

/// 首次登录渐进式引导纯状态机（可完整单测）
public struct FirstRunOnboardingMachine: Sendable, Equatable {
    public let steps: [FirstRunStep]
    public private(set) var currentIndex: Int

    public init(steps: [FirstRunStep] = FirstRunStep.allCases, currentIndex: Int = 0) {
        self.steps = steps.isEmpty ? FirstRunStep.allCases : steps
        self.currentIndex = min(max(currentIndex, 0), self.steps.count - 1)
    }

    public var currentStep: FirstRunStep {
        steps[currentIndex]
    }

    public var isLastStep: Bool {
        currentIndex >= steps.count - 1
    }

    /// 进度比例（1/N ... 1.0），用于顶部线性进度条
    public var progress: Double {
        guard !steps.isEmpty else { return 1.0 }
        return Double(currentIndex + 1) / Double(steps.count)
    }

    /// 步数标签（例如 "1 / 6"）
    public var stepCounterText: String {
        "\(currentIndex + 1) / \(steps.count)"
    }

    /// 推进到下一步；若已在最后一步返回 false（表示整个引导流程结束）
    @discardableResult
    public mutating func advance() -> Bool {
        guard currentIndex + 1 < steps.count else {
            return false
        }
        currentIndex += 1
        return true
    }

    /// 回退到上一步；若已在第一步返回 false
    @discardableResult
    public mutating func goBack() -> Bool {
        guard currentIndex > 0 else {
            return false
        }
        currentIndex -= 1
        return true
    }

    /// 直接跳到模型配置步
    public mutating func skipToModelSetup() {
        if let idx = steps.firstIndex(of: .modelSetup) {
            currentIndex = idx
        }
    }

    /// 跳过剩余所有权限步，直接准备进入首聊
    public mutating func skipToEnd() {
        currentIndex = max(0, steps.count - 1)
    }
}

/// 首次登录引导完成状态持久化键（按规范化服务器地址隔离，
/// 同一服务器重登不重复打扰，切换新服务器自动触发完整激活漏斗）。
public enum FirstRunOnboardingPersistence {
    private static let completedServersKey = "oneday.firstRunOnboarding.completedServers.v1"

    public static func normalizedServerKey(_ baseURL: String) -> String {
        baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .lowercased()
    }

    public static func isCompleted(
        for baseURL: String,
        defaults: UserDefaults = .standard
    ) -> Bool {
        let key = normalizedServerKey(baseURL)
        guard !key.isEmpty else { return false }
        let set = Set(defaults.stringArray(forKey: completedServersKey) ?? [])
        return set.contains(key)
    }

    public static func markCompleted(
        for baseURL: String,
        defaults: UserDefaults = .standard
    ) {
        let key = normalizedServerKey(baseURL)
        guard !key.isEmpty else { return }
        var set = Set(defaults.stringArray(forKey: completedServersKey) ?? [])
        set.insert(key)
        defaults.set(Array(set).sorted(), forKey: completedServersKey)
    }

    public static func reset(
        for baseURL: String,
        defaults: UserDefaults = .standard
    ) {
        let key = normalizedServerKey(baseURL)
        guard !key.isEmpty else { return }
        var set = Set(defaults.stringArray(forKey: completedServersKey) ?? [])
        set.remove(key)
        defaults.set(Array(set).sorted(), forKey: completedServersKey)
    }
}
