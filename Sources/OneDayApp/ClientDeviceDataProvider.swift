import CoreLocation
import Foundation
import OneDayCore

/// 本机三源取数共用层（客户端工具协议施工，2026-
/// 12-02）：注入器（回落模式）与执行器（现调模式）
/// 共用同一份取数实现与同一套上限（日历今起 4 天/
/// 8 条、待办 8 条——与设计稿 §1.4 的工具参数默认
/// 值对齐），杜绝两种模式两套口径。本层只管「过门
/// 之后怎么取」：权限判定不在这里——调用方先过
/// ClientDeviceContextInjector 的单一真源，本层不
/// 复核也不绕过。
@MainActor
enum ClientDeviceDataProvider {

    // MARK: - 结构化产物（执行器组装 tool result 用）

    struct LocationData: Sendable {
        /// 人话标签（与注入器历史口径逐字一致：
        /// 「地名 | 纬度, 经度（精度约 N 米）」）
        let label: String
        /// 坐标可缺：详情页回写口径允许只有地名没
        /// 有坐标（原注入器缓存同此）；执行器组装
        /// tool result 时校验非空、缺了现读补
        let latitude: Double?
        let longitude: Double?
        let accuracyM: Double?
        let fetchedAt: Date
    }

    struct CalendarEventData: Sendable {
        let title: String
        let start: Date
        let end: Date
        let isAllDay: Bool
        let location: String?
    }

    struct ReminderData: Sendable {
        let title: String
        let due: Date?
        let isOverdue: Bool
        let isCompleted: Bool
    }

    // MARK: - 日历（今起 N 天、上限 M 条）

    static func calendarEvents(
        daysAhead: Int, limit: Int, now: Date = Date()
    ) -> [CalendarEventData] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: now)
        let end = cal.date(
            byAdding: .day, value: daysAhead, to: start
        ) ?? now
        return EventKitEngine().events(from: start, to: end)
            .prefix(limit)
            .map {
                CalendarEventData(
                    title: $0.title, start: $0.start, end: $0.end,
                    isAllDay: $0.isAllDay, location: $0.location
                )
            }
    }

    // MARK: - 提醒（默认只未完成，按到期升序、上限 M 条）

    static func reminders(
        includeCompleted: Bool, limit: Int
    ) async -> [ReminderData] {
        let items = await EventKitEngine().reminderItems()
        let filtered = includeCompleted
            ? items
            : items.filter { !$0.isCompleted }
        let sorted = filtered.sorted {
            ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture)
        }
        return sorted.prefix(limit).map {
            ReminderData(
                title: $0.title, due: $0.due,
                isOverdue: $0.isOverdue,
                isCompleted: $0.isCompleted
            )
        }
    }

    // MARK: - 定位（缓存/上次坐标/现读三级，自注入器迁入）

    private struct CachedLocation {
        let data: LocationData
        let cachedAt: Date
    }

    private static var cachedLocation: CachedLocation?
    private static let locationCacheTTL: TimeInterval = 900 // 15 分钟缓存
    private static var warmUpInFlight = false

    static var latestCachedLocationLabel: String? {
        cachedLocation?.data.label
    }

    /// 定位详情页回写已解析的真实位置（原注入器
    /// recordResolvedLocation 的落点迁入本层）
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
        cachedLocation = CachedLocation(
            data: LocationData(
                label: parts.joined(separator: " | "),
                latitude: latitude, longitude: longitude,
                accuracyM: nil, fetchedAt: date
            ),
            cachedAt: date
        )
    }

    /// 静默预热（调用方先过单一真源，本层只管缓存
    /// 新鲜度与防重入）
    static func warmLocationCache(now: Date = Date()) {
        if let cached = cachedLocation,
           now.timeIntervalSince(cached.cachedAt) < locationCacheTTL {
            return
        }
        guard !warmUpInFlight else { return }
        warmUpInFlight = true
        Task { @MainActor in
            defer { warmUpInFlight = false }
            if let fetched = await fetchBoundedLocation(
                timeoutMs: 4500
            ) {
                cachedLocation = CachedLocation(
                    data: fetched, cachedAt: Date()
                )
            }
        }
    }

    /// 定位取数主口：缓存 → 系统上次坐标（1 小时
    /// 内）→ 现读（4 秒有界）→ 上次坐标兜底 → 过
    /// 期缓存。fresh=true 时跳过缓存直走现读（现
    /// 调工具的 fresh 参数）
    static func locationData(
        now: Date = Date(), fresh: Bool = false
    ) async -> LocationData? {
        if !fresh,
           let cached = cachedLocation,
           now.timeIntervalSince(cached.cachedAt) < locationCacheTTL {
            return cached.data
        }
        if !fresh {
            let lastKnown = CLLocationManager().location
            if let lastKnown,
               now.timeIntervalSince(lastKnown.timestamp) < 3600 {
                let data = await formatLocationWithBoundedGeocode(
                    lastKnown, geocodeTimeoutMs: 1200
                )
                cachedLocation = CachedLocation(
                    data: data, cachedAt: now
                )
                warmLocationCache(now: now)
                return data
            }
        }
        if let fetched = await fetchBoundedLocation(timeoutMs: 4000) {
            cachedLocation = CachedLocation(
                data: fetched, cachedAt: now
            )
            return fetched
        }
        if let lastKnown = CLLocationManager().location {
            let data = await formatLocationWithBoundedGeocode(
                lastKnown, geocodeTimeoutMs: 1000
            )
            cachedLocation = CachedLocation(
                data: data, cachedAt: now
            )
            return data
        }
        return cachedLocation?.data
    }

    private static func formatLocationWithBoundedGeocode(
        _ location: CLLocation,
        geocodeTimeoutMs: Int
    ) async -> LocationData {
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

        let label = (place != nil && !place!.isEmpty)
            ? "\(place!) | \(coordText)"
            : coordText
        return LocationData(
            label: label,
            latitude: lat, longitude: lon,
            accuracyM: location.horizontalAccuracy >= 0
                ? location.horizontalAccuracy : nil,
            fetchedAt: location.timestamp
        )
    }

    private static func fetchBoundedLocation(
        timeoutMs: Int
    ) async -> LocationData? {
        await withTaskGroup(of: LocationData?.self) { group in
            group.addTask {
                let engine = LocationEngine()
                guard let result = try? await engine.currentResult(
                    LocationCurrentArgs()
                ),
                case .object(let dict) = result else {
                    return nil
                }
                guard let lat = dict["latitude"]?.numberValue,
                      let lon = dict["longitude"]?.numberValue
                else { return nil }
                var parts: [String] = []
                if let address = dict["address"]?.stringValue, !address.isEmpty {
                    parts.append(address)
                } else if let place = dict["placeName"]?.stringValue, !place.isEmpty {
                    parts.append(place)
                }
                parts.append(String(format: "%.4f, %.4f", lat, lon))
                return LocationData(
                    label: parts.joined(separator: " | "),
                    latitude: lat, longitude: lon,
                    accuracyM: dict["accuracyMeters"]?.numberValue,
                    fetchedAt: Date()
                )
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
