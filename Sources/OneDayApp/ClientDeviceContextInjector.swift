import CoreLocation
import Foundation
import OneDayCore

/// 纯原生客户端本机上下文注入器（大厂标准单一真源 + Just-In-Time 按需索权架构）：
/// 1. 单一权限真源：严格同时校验 `iOS 系统权限` 与 `DevicePreferences.agentCallEnabled(source)`，
///    彻底消灭「连接器开关归死桥、聊天注入绕开关」的双账割裂。
/// 2. Just-In-Time（用到才问，启动绝不弹窗）：聊天命中位置 / 日历 / 提醒意图且系统权限为
///    `.notDetermined` 时，直接在当前发送链路拉起系统授权窗；用户点允许后自动打开对应真源开关并立刻附带上下文。
/// 3. 0ms 瞬取缓存：15 分钟位置缓存 + `CLLocationManager.location` 系统上次坐标兜底 + 后台静默刷新，
///    坐标与地理编码解耦，绝不因冷启动超时静默吞掉坐标。
@MainActor
enum ClientDeviceContextInjector {

    private struct CachedLocation {
        let label: String
        let fetchedAt: Date
    }

    private static var cachedLocation: CachedLocation?
    private static let locationCacheTTL: TimeInterval = 900 // 15 分钟缓存
    private static var warmUpInFlight = false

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
    static func recordResolvedLocation(
        placeName: String?,
        address: String?,
        latitude: Double?,
        longitude: Double?,
        at date: Date = Date()
    ) {
        var parts: [String] = []
        if let address, !address.isEmpty {
            parts.append(address)
        } else if let placeName, !placeName.isEmpty {
            parts.append(placeName)
        }
        if let latitude, let longitude {
            parts.append(String(format: "%.4f, %.4f", latitude, longitude))
        }
        guard !parts.isEmpty else { return }
        cachedLocation = CachedLocation(label: parts.joined(separator: " | "), fetchedAt: date)
    }

    /// 静默预热位置缓存（仅当单一真源已放行时触发，绝不在未授权时弹窗）
    static func warmLocationCacheIfAuthorized() {
        guard isAllowedBySingleTruth(.location) else { return }
        let now = Date()
        if let cached = cachedLocation, now.timeIntervalSince(cached.fetchedAt) < locationCacheTTL {
            return
        }
        guard !warmUpInFlight else { return }
        warmUpInFlight = true
        Task { @MainActor in
            defer { warmUpInFlight = false }
            if let fetched = await fetchBoundedLocation(timeoutMs: 4500), !fetched.isEmpty {
                cachedLocation = CachedLocation(label: fetched, fetchedAt: Date())
            }
        }
    }

    static var latestCachedLocationSummary: String? {
        cachedLocation?.label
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

    /// 快速判定本次发送是否需要走异步链路（包括：已授权读取 OR 首次按需 JIT 弹窗索权）
    static func needsEnrichment(for text: String) -> Bool {
        let intent = detectIntent(in: text)
        guard intent.any else { return false }
        let candidates: [(Bool, DeviceSourceID)] = [
            (intent.location, .location),
            (intent.calendar, .calendar),
            (intent.reminders, .reminders),
        ]
        for (wanted, source) in candidates where wanted {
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
        now: Date = Date()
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
        let requestedSources: [DeviceSourceID] = [
            intent.location ? .location : nil,
            intent.calendar ? .calendar : nil,
            intent.reminders ? .reminders : nil,
        ].compactMap { $0 }

        var deniedNames: [String] = []
        for source in requestedSources {
            var state = systemState(for: source)
            if state == .notDetermined {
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
            }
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

        // 3. 位置（严格过单一真源）
        if intent.location && isAllowedBySingleTruth(.location) {
            if let loc = await resolveLocation(now: now) {
                lines.append("当前位置：\(loc)")
            }
        }

        // 4. 日历（严格过单一真源）
        if intent.calendar && isAllowedBySingleTruth(.calendar) {
            let cal = Calendar.current
            let start = cal.startOfDay(for: now)
            let end = cal.date(byAdding: .day, value: 4, to: start) ?? now
            let events = EventKitEngine().events(from: start, to: end)
            if events.isEmpty {
                lines.append("近期日历（今起 4 天）：暂无已排定日程")
            } else {
                let evFmt = DateFormatter()
                evFmt.locale = Locale(identifier: "zh_CN")
                evFmt.dateFormat = "M月d日 HH:mm"
                let items = events.prefix(8).map { ev -> String in
                    let timeStr = ev.isAllDay ? "全天" : evFmt.string(from: ev.start)
                    if let place = ev.location, !place.isEmpty {
                        return "- \(timeStr) \(ev.title)（\(place)）"
                    }
                    return "- \(timeStr) \(ev.title)"
                }
                lines.append("近期日历（今起 4 天）：\n" + items.joined(separator: "\n"))
            }
        }

        // 5. 提醒事项（严格过单一真源）
        if intent.reminders && isAllowedBySingleTruth(.reminders) {
            let items = await EventKitEngine().reminderItems()
            let incomplete = items.filter { !$0.isCompleted }.sorted {
                ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture)
            }
            if incomplete.isEmpty {
                lines.append("未完成待办提醒：暂无")
            } else {
                let list = incomplete.prefix(8).map { item -> String in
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

    private static func resolveLocation(now: Date) async -> String? {
        if let cached = cachedLocation,
           now.timeIntervalSince(cached.fetchedAt) < locationCacheTTL {
            return cached.label
        }
        let lastKnown = CLLocationManager().location
        if let lastKnown, now.timeIntervalSince(lastKnown.timestamp) < 3600 {
            let quickLabel = await formatLocationWithBoundedGeocode(lastKnown, geocodeTimeoutMs: 1200)
            cachedLocation = CachedLocation(label: quickLabel, fetchedAt: now)
            warmLocationCacheIfAuthorized()
            return quickLabel
        }
        let fetched = await fetchBoundedLocation(timeoutMs: 4000)
        if let fetched, !fetched.isEmpty {
            cachedLocation = CachedLocation(label: fetched, fetchedAt: now)
            return fetched
        }
        if let lastKnown {
            let fallbackLabel = await formatLocationWithBoundedGeocode(lastKnown, geocodeTimeoutMs: 1000)
            cachedLocation = CachedLocation(label: fallbackLabel, fetchedAt: now)
            return fallbackLabel
        }
        return cachedLocation?.label
    }

    private static func formatLocationWithBoundedGeocode(
        _ location: CLLocation,
        geocodeTimeoutMs: Int
    ) async -> String {
        let lat = location.coordinate.latitude
        let lon = location.coordinate.longitude
        // 坐标带精度（大厂上下文口径：lat/lng 之外给
        // accuracy，模型才知道这点可信到什么粒度）
        let coordText = location.horizontalAccuracy >= 0
            ? String(
                format: "%.4f, %.4f（精度约 %.0f 米）",
                lat, lon, location.horizontalAccuracy
            )
            : String(format: "%.4f, %.4f", lat, lon)

        let place: String? = await withTaskGroup(of: String?.self) { group in
            group.addTask {
                let geocoder = CLGeocoder()
                guard let marks = try? await geocoder.reverseGeocodeLocation(location),
                      let mark = marks.first else { return nil }
                let addr = [
                    mark.administrativeArea, mark.locality,
                    mark.subLocality, mark.thoroughfare, mark.subThoroughfare,
                ]
                .compactMap { $0 }
                .filter { !$0.isEmpty }
                .joined()
                if !addr.isEmpty { return addr }
                if let name = mark.name, !name.isEmpty { return name }
                return nil
            }
            group.addTask {
                try? await Task.sleep(for: .milliseconds(geocodeTimeoutMs))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }

        if let place, !place.isEmpty {
            return "\(place) | \(coordText)"
        }
        return coordText
    }

    private static func fetchBoundedLocation(timeoutMs: Int) async -> String? {
        await withTaskGroup(of: String?.self) { group in
            group.addTask {
                let engine = LocationEngine()
                guard let result = try? await engine.currentResult(
                    LocationCurrentArgs()
                ),
                case .object(let dict) = result else {
                    return nil
                }
                var parts: [String] = []
                if let address = dict["address"]?.stringValue, !address.isEmpty {
                    parts.append(address)
                } else if let place = dict["placeName"]?.stringValue, !place.isEmpty {
                    parts.append(place)
                }
                if let lat = dict["latitude"]?.numberValue,
                   let lon = dict["longitude"]?.numberValue {
                    parts.append(String(format: "%.4f, %.4f", lat, lon))
                }
                return parts.isEmpty ? nil : parts.joined(separator: " | ")
            }
            group.addTask {
                try? await Task.sleep(for: .milliseconds(timeoutMs))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }
}
