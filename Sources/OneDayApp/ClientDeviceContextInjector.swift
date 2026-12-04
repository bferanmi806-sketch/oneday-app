import Foundation
import OneDayCore

/// 纯原生客户端本机上下文注入器（大厂标准单一真源 + Just-In-Time 按需索权架构）：
/// 1. 单一权限真源：严格同时校验 `iOS 系统权限` 与 `DevicePreferences.agentCallEnabled(source)`，
///    彻底消灭「连接器开关归死桥、聊天注入绕开关」的双账割裂。
/// 2. Just-In-Time（用到才问，启动绝不弹窗）：聊天命中位置 / 日历 / 提醒意图且系统权限为
///    `.notDetermined` 时，直接在当前发送链路拉起系统授权窗；用户点允许后自动打开对应真源开关并立刻附带上下文。
/// 3. 取数走共用层 ClientDeviceDataProvider（与客户端工具执行器同一份实现与
///    上限）：本类只管意图判定、权限门与文本组装，不再自备取数机理。
/// 4. 分流（客户端工具协议，2026-12-02 用户亲定「优先调用、没有则注入」）：
///    被服务端 accepted 的类目由发送链经 excluding 排除出注入——只走现调、
///    不双发；未 accepted 的类目才落到这里注入。
@MainActor
enum ClientDeviceContextInjector {

    private static let locationKeywords: [String] = [
        "我在哪", "在哪儿", "在哪里", "在哪个", "哪座城市", "哪个城市", "城市", "位置", "坐标",
        "当前位置", "定位", "我的位置", "什么位置",
        "附近", "周边", "周围", "这里", "本地", "当地", "离我", "多远", "距离",
        "天气", "气温", "温度", "下雨", "带伞", "空气质量",
        "路线", "导航", "怎么去", "怎么走", "地铁", "公交", "打车", "停车", "加油", "充电",
        "吃什么", "吃饭", "餐厅", "饭店", "美食", "好吃", "午饭", "晚饭", "早餐", "宵夜",
        "火锅", "烧烤", "咖啡", "奶茶", "外卖", "超市", "商场", "酒店", "景点", "医院", "药店",
        "where am i", "nearby", "weather", "my location", "current location", "restaurant", "location",
    ]

    private static let calendarKeywords: [String] = [
        "日程", "日历", "安排", "会议", "开会", "行程",
        "今天有什么", "明天有什么", "后天有什么", "这周有什么", "本周", "下周",
        "有空", "空吗", "忙吗", "几点开会",
        "schedule", "calendar", "meeting", "meetings",
    ]

    private static let reminderKeywords: [String] = [
        "待办", "提醒", "清单", "没做完", "未完成", "过期",
        "要做什么", "要做啥", "忘了吗", "提醒事项",
        "todo", "to-do", "reminder", "reminders",
    ]

    struct Intent: Sendable {
        let location: Bool
        let calendar: Bool
        let reminders: Bool

        var any: Bool { location || calendar || reminders }
    }

    struct EnrichmentOutcome: Sendable {
        /// 正文恒为用户原话（带外通道包，2026-12-02）：
        /// 本机上下文不再拼进正文——正文要落服务端存
        /// 档、要回读渲染，拼进去必然露在气泡里且与本
        /// 地条目判同失败补出双份（真机截图实证）
        let outgoingText: String
        /// 本机实时上下文块（方括号全文）：改走 runs
        /// 提交的 instructions 带外通道（服务端作
        /// ephemeral_system_prompt 本轮拼进系统提
        /// 示、不落存档）；无注入时 nil
        let contextBlock: String?
        /// 若用户此前在系统里拒绝了所需权限，返回一条温和引导文案（不阻塞发送）
        let deniedPermissionHint: String?
    }

    /// 单一权限真源判定（Opt-out 原则）：系统权限已授权时，除非用户在 App 内显式关闭过开关，
    /// 否则默认放行，彻底避免「iOS 设置里已授权定位但 AI 依然不知道位置」。
    private static func userDisabled(_ source: DeviceSourceID) -> Bool {
        DevicePreferences.hasExplicitAgentCallPreference(source) && !DevicePreferences.agentCallEnabled(source)
    }

    static func isAllowedBySingleTruth(_ source: DeviceSourceID) -> Bool {
        let sysState = systemState(for: source)
        guard sysState.isUsable else { return false }
        if DevicePreferences.hasExplicitAgentCallPreference(source) {
            return DevicePreferences.agentCallEnabled(source)
        }
        return true
    }

    static func systemState(for source: DeviceSourceID) -> DevicePermissionState {
        switch source {
        case .location: return LocationEngine.systemState()
        case .calendar: return DevicePermissions.calendarState()
        case .reminders: return DevicePermissions.remindersState()
        default: return DevicePermissions.currentStates()[source] ?? .notDetermined
        }
    }

    /// 供「定位详情页」或前台预热回写已解析的真实位置，切回聊天后 0ms 瞬用
    /// （缓存本体在共用取数层，本口只转发）
    static func recordResolvedLocation(
        placeName: String?,
        address: String?,
        latitude: Double?,
        longitude: Double?,
        at date: Date = Date()
    ) {
        ClientDeviceDataProvider.recordResolvedLocation(
            placeName: placeName, address: address,
            latitude: latitude, longitude: longitude, at: date
        )
    }

    /// 静默预热位置缓存（仅当单一真源已放行时触发，绝不在未授权时弹窗）
    static func warmLocationCacheIfAuthorized() {
        guard isAllowedBySingleTruth(.location) else { return }
        ClientDeviceDataProvider.warmLocationCache()
    }

    static var latestCachedLocationSummary: String? {
        ClientDeviceDataProvider.latestCachedLocationLabel
    }

    /// 按需索权共用口（注入器与客户端工具执行器同
    /// 一条 JIT 纪律）：系统权限未决定时才发那一次
    /// 请求，获准后同步打开单一真源开关；已决定
    /// （含已拒绝/受限）绝不重走异步请求、只回读
    /// 现状态。返回索权后的系统状态
    static func requestAccessIfUndetermined(
        for source: DeviceSourceID,
        sessionController: DeviceSessionController? = nil
    ) async -> DevicePermissionState {
        var state = systemState(for: source)
        guard state == .notDetermined else { return state }
        if let sessionController {
            await sessionController.requestAccess(for: source)
        } else {
            await requestDirectSystemAccess(for: source)
        }
        state = systemState(for: source)
        if state.isUsable {
            DevicePreferences.setAgentCallEnabled(source, true)
            sessionController?.setAgentCallEnabled(source, true)
        }
        return state
    }

    static func detectIntent(in text: String) -> Intent {
        let lower = text.lowercased()
        let wantsLocation = locationKeywords.contains { lower.contains($0) }
        let wantsCalendar = calendarKeywords.contains { lower.contains($0) }
        let wantsReminders = reminderKeywords.contains { lower.contains($0) }
        return Intent(
            location: wantsLocation,
            calendar: wantsCalendar,
            reminders: wantsReminders
        )
    }

    /// 快速判定本次发送是否需要走异步链路（包括：已授权读取 OR 首次按需 JIT 弹窗索权）。
    /// excluding＝本轮已被服务端 accepted 的类目（走现调、不注入）：判定与组装
    /// 同步排除，不许 accepted 后仍附带注入（优先调用口径）
    static func needsEnrichment(
        for text: String, excluding: Set<DeviceSourceID> = []
    ) -> Bool {
        let intent = detectIntent(in: text)
        guard intent.any else { return false }
        let candidates: [(Bool, DeviceSourceID)] = [
            (intent.location, .location),
            (intent.calendar, .calendar),
            (intent.reminders, .reminders),
        ]
        for (wanted, source) in candidates
        where wanted && !excluding.contains(source) {
            if source == .location && userDisabled(source) { continue }
            let state = systemState(for: source)
            if state == .notDetermined { return true } // JIT 按需索权
            if isAllowedBySingleTruth(source) { return true }
            if state == .denied || state == .restricted { return true } // 温和提示去系统设置
        }
        return false
    }

    /// JIT 按需索权 + 组装本机上下文：正文恒回用户
    /// 原话，上下文块单独经 contextBlock 交发送链走
    /// instructions 带外通道（UI 气泡与服务端存档
    /// 都只见原话，模型经系统提示见上下文）
    static func enrichOutgoingText(
        _ rawText: String,
        sessionController: DeviceSessionController? = nil,
        now: Date = Date(),
        excluding: Set<DeviceSourceID> = []
    ) async -> EnrichmentOutcome {
        let intent = detectIntent(in: rawText)
        guard intent.any else {
            return EnrichmentOutcome(
                outgoingText: rawText, contextBlock: nil,
                deniedPermissionHint: nil
            )
        }

        // 1. Just-In-Time 按需申请：仅当系统权限为 .notDetermined 时主动弹系统框，
        // 用户允许后自动同步打开统一真源开关（DevicePreferences + DeviceSessionController），一次到位。
        // 已被 accepted 的类目（excluding）不索权、不组装——本轮只走现调。
        let requestedSources: [DeviceSourceID] = [
            intent.location ? .location : nil,
            intent.calendar ? .calendar : nil,
            intent.reminders ? .reminders : nil,
        ].compactMap { $0 }.filter { !excluding.contains($0) }

        var deniedNames: [String] = []
        for source in requestedSources {
            if source == .location && userDisabled(source) { continue }
            let state = await requestAccessIfUndetermined(
                for: source, sessionController: sessionController
            )
            if state == .denied || state == .restricted {
                deniedNames.append(DeviceSourceDirectory.descriptor(source).name)
            }
        }

        let deniedHint: String? = deniedNames.isEmpty
            ? nil
            : "「\(deniedNames.joined(separator: "、"))」系统权限未开启，如需自动读取请前往系统设置开启。"

        var lines: [String] = []

        // 2. 当前本机时间与时区
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "yyyy年M月d日 EEEE HH:mm"
        let tz = TimeZone.current.abbreviation() ?? TimeZone.current.identifier
        lines.append("当前时间：\(fmt.string(from: now))（\(tz)）")

        // 3. 位置（严格过单一真源；取数走共用层）
        if intent.location && !excluding.contains(.location)
            && isAllowedBySingleTruth(.location) {
            if let loc = await ClientDeviceDataProvider.locationData(
                now: now
            ) {
                lines.append("当前位置：\(loc.label)")
            }
        }

        // 4. 日历（严格过单一真源；上限与现调同口径：今起 4 天/8 条）
        if intent.calendar && !excluding.contains(.calendar)
            && isAllowedBySingleTruth(.calendar) {
            let events = ClientDeviceDataProvider.calendarEvents(
                daysAhead: 4, limit: 8, now: now
            )
            if events.isEmpty {
                lines.append("近期日历（今起 4 天）：暂无已排定日程")
            } else {
                let evFmt = DateFormatter()
                evFmt.locale = Locale(identifier: "zh_CN")
                evFmt.dateFormat = "M月d日 HH:mm"
                let items = events.map { ev -> String in
                    let timeStr = ev.isAllDay ? "全天" : evFmt.string(from: ev.start)
                    if let place = ev.location, !place.isEmpty {
                        return "- \(timeStr) \(ev.title)（\(place)）"
                    }
                    return "- \(timeStr) \(ev.title)"
                }
                lines.append("近期日历（今起 4 天）：\n" + items.joined(separator: "\n"))
            }
        }

        // 5. 提醒事项（严格过单一真源；上限与现调同口径：未完成 8 条）
        if intent.reminders && !excluding.contains(.reminders)
            && isAllowedBySingleTruth(.reminders) {
            let incomplete = await ClientDeviceDataProvider.reminders(
                includeCompleted: false, limit: 8
            )
            if incomplete.isEmpty {
                lines.append("未完成待办提醒：暂无")
            } else {
                let list = incomplete.map { item -> String in
                    item.isOverdue ? "- [已过期] \(item.title)" : "- \(item.title)"
                }
                lines.append("未完成待办提醒：\n" + list.joined(separator: "\n"))
            }
        }

        guard lines.count > 1 else {
            return EnrichmentOutcome(
                outgoingText: rawText, contextBlock: nil,
                deniedPermissionHint: deniedHint
            )
        }

        // 块的组装走 Core 单一真源（DeviceContext-
        // Block.compose）：块头行与存量剥离口径同出
        // 一处——块内容与旧正文拼接口径逐字一致（同
        // 内容、换通道），只是不再与原话拼接
        return EnrichmentOutcome(
            outgoingText: rawText,
            contextBlock: DeviceContextBlock.compose(lines: lines),
            deniedPermissionHint: deniedHint
        )
    }

    private static func requestDirectSystemAccess(for source: DeviceSourceID) async {
        switch source {
        case .location:
            _ = await LocationEngine().requestAccess()
        case .calendar:
            _ = await EventKitEngine().requestCalendarAccess()
        case .reminders:
            _ = await EventKitEngine().requestRemindersAccess()
        default:
            break
        }
    }

    // 定位取数（缓存/上次坐标/现读三级）已整段迁
    // 入 ClientDeviceDataProvider（与执行器共用），
    // 本类经 provider.locationData 取标签，不再自
    // 备机理——见 provider 文件头注
}
