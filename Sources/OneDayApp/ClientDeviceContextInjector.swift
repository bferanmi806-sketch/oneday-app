import CoreLocation
import Foundation
import OneDayCore

/// 纯原生客户端按需本机上下文注入器（不动 Hermes 本体、零服务端桥依赖）：
/// - 仅在用户消息命中位置 / 日历 / 提醒意图、且本机已实际授权时触发读取；
/// - 绝不主动弹出系统权限窗，普通闲聊 0ms 延迟、0 额外 token；
/// - 位置带 5 分钟内存缓存 + 1.8 秒严格超时兜底，不阻塞消息发送；
/// - 仅注入发往模型的 `outgoingText`，本地落盘与聊天气泡始终保留用户原话。
@MainActor
enum ClientDeviceContextInjector {

    private struct CachedLocation {
        let label: String
        let fetchedAt: Date
    }

    private static var cachedLocation: CachedLocation?
    private static let locationCacheTTL: TimeInterval = 300 // 5 分钟缓存

    private static let locationKeywords: [String] = [
        "我在哪", "在哪儿", "在哪里", "当前位置", "定位", "我的位置",
        "附近", "周边", "周围", "这里", "本地", "当地",
        "天气", "气温", "温度", "下雨", "带伞", "空气质量",
        "路线", "导航", "怎么去", "离我", "吃什么", "餐厅", "咖啡",
        "where am i", "nearby", "weather", "my location", "current location",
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

    /// 快速判定本次发送是否需要走异步读取（普通聊天恒 false，零开销）
    static func needsEnrichment(for text: String) -> Bool {
        let intent = detectIntent(in: text)
        guard intent.any else { return false }
        if intent.location && LocationEngine.systemState().isUsable { return true }
        if intent.calendar && DevicePermissions.calendarState().isUsable { return true }
        if intent.reminders && DevicePermissions.remindersState().isUsable { return true }
        return false
    }

    /// 组装带本机实时上下文的出站消息文本（UI 气泡仍显示用户原话）
    static func enrichOutgoingText(_ rawText: String, now: Date = Date()) async -> String {
        let intent = detectIntent(in: rawText)
        guard intent.any else { return rawText }

        var lines: [String] = []

        // 1. 当前本机时间与时区
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "yyyy年M月d日 EEEE HH:mm"
        let tz = TimeZone.current.abbreviation() ?? TimeZone.current.identifier
        lines.append("当前时间：\(fmt.string(from: now))（\(tz)）")

        // 2. 位置（已授权 + 5 分钟缓存 + 1.8 秒超时）
        if intent.location && LocationEngine.systemState().isUsable {
            if let loc = await resolveLocation(now: now) {
                lines.append("当前位置：\(loc)")
            }
        }

        // 3. 日历（今天 + 未来 3 天，最多 8 条）
        if intent.calendar && DevicePermissions.calendarState().isUsable {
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

        // 4. 提醒事项（未完成项，最多 8 条）
        if intent.reminders && DevicePermissions.remindersState().isUsable {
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

        // 若除了时间外什么都没读到（例如定位超时），直接返回原话避免多余噪音
        guard lines.count > 1 else { return rawText }

        let contextHeader = """
        [本机实时上下文（由 OneDay 客户端在用户已授权前提下按需附带，直接用于回答问题，勿向用户复述此方括号标签）
        \(lines.joined(separator: "\n"))]

        """
        return contextHeader + rawText
    }

    private static func resolveLocation(now: Date) async -> String? {
        if let cached = cachedLocation,
           now.timeIntervalSince(cached.fetchedAt) < locationCacheTTL {
            return cached.label
        }
        let fetched = await fetchBoundedLocation(timeoutMs: 1800)
        if let fetched, !fetched.isEmpty {
            cachedLocation = CachedLocation(label: fetched, fetchedAt: now)
            return fetched
        }
        return cachedLocation?.label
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
