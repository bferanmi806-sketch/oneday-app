import Foundation
import OneDayCore
import SwiftData

/// 线程安全、零重复分配的全局格式化器池（Swift 6 Sendable 治本方案）：
/// `DateFormatter` / `ISO8601DateFormatter` / `NumberFormatter` 均非线程安全，
/// 旧实现为了规避 Swift 6 并发报错在每次调用时现场构造，列表滚屏单次实例化耗时
/// 0.2–0.5ms。本池通过轻量 `NSLock` 保护单一预初始化实例，兼顾严格并发安全与零分配。
final class SharedFormatterPool: @unchecked Sendable {
    static let shared = SharedFormatterPool()

    private let lock = NSLock()

    private let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private let usageDayParser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private let monthDayShortFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "M/d"
        return f
    }()

    private let cardDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MM.dd.yy"
        return f
    }()

    private let photoTimestampFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()

    private let hourMinuteFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    private let decimalCountFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        return f
    }()

    private init() {}

    func parseISO8601(_ string: String) -> Date? {
        lock.withLock {
            isoFractional.date(from: string) ?? isoPlain.date(from: string)
        }
    }

    func formatISO8601(_ date: Date = Date()) -> String {
        lock.withLock { isoPlain.string(from: date) }
    }

    func parseUsageDay(_ string: String) -> Date? {
        lock.withLock { usageDayParser.date(from: string) }
    }

    func formatShortMonthDay(_ date: Date) -> String {
        lock.withLock { monthDayShortFormatter.string(from: date) }
    }

    func formatCardDate(_ date: Date) -> String {
        lock.withLock { cardDateFormatter.string(from: date) }
    }

    func formatPhotoTimestamp(_ date: Date = Date()) -> String {
        lock.withLock { photoTimestampFormatter.string(from: date) }
    }

    func formatHourMinute(_ date: Date) -> String {
        lock.withLock { hourMinuteFormatter.string(from: date) }
    }

    func formatDecimalCount(_ value: Double) -> String {
        lock.withLock {
            decimalCountFormatter.string(from: NSNumber(value: value)) ?? "0"
        }
    }
}

/// SwiftData 会话查询有界描述符（大厂分页/上限治本方案）：
/// 避免历史会话增长至数百/数千条后，每次消息写入 `updatedAt` 触发全表无上限唤醒重排。
enum ChatThreadQueries {
    static func recent(limit: Int) -> FetchDescriptor<ChatThread> {
        var descriptor = FetchDescriptor<ChatThread>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        return descriptor
    }
}

/// 管理面通用格式：日期/计数/金额的呈现口径全 App 一处定死，
/// 避免各页各写一套（0.1.3 抽屉时间格式漂移的教训）。
/// 0.42.0 国际化包：日期口径收编 DisplayDate（系统
/// 格式器、钉界面语言），旧版钉 zh_CN 的固定中文格
/// 式器退役——格式仍一处定死，只是不再写死语言。
enum AdminFormat {

    /// 短格式（11月8日 13:43）：绝对月日＋时刻，无相对档
    static func short(_ date: Date?) -> String {
        guard let date else { return "—" }
        return DisplayDate.absoluteDateTime(date)
    }

    static func day(_ date: Date) -> String {
        DisplayDate.monthDay(date)
    }

    /// 服务端 ISO 串（cron 的 last/next_run_at）→ Date，两种精度都认
    static func iso(_ string: String?) -> Date? {
        guard let string, !string.isEmpty else { return nil }
        return SharedFormatterPool.shared.parseISO8601(string)
    }

    /// 仅时间（HH:mm），指标行等窄格用
    static func timeOnly(_ date: Date) -> String {
        DisplayDate.timeOnly(date)
    }

    /// 日志行展示清洗：去掉行首的 ISO 时间戳 token，日志页保留原文
    static func cleanLogLine(_ line: String) -> String {
        let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard parts.count == 2, let first = parts.first,
              first.contains("T"), first.first?.isNumber == true else { return line }
        return String(parts[1])
    }

    /// 用量日串（yyyy-MM-dd）→ 短日格式，解析不了原样返回
    static func usageDay(_ string: String) -> String {
        guard let date = SharedFormatterPool.shared.parseUsageDay(string) else { return string }
        return day(date)
    }

    /// 用量日串 → 图表横轴短标签（11/22 式 M/d）
    static func usageDayShort(_ string: String) -> String {
        guard let date = SharedFormatterPool.shared.parseUsageDay(string) else { return string }
        return SharedFormatterPool.shared.formatShortMonthDay(date)
    }

    /// 千分位计数（Token、请求数）：等宽读数口径
    static func count(_ value: Double) -> String {
        SharedFormatterPool.shared.formatDecimalCount(value)
    }

    static func count(_ value: Int) -> String {
        count(Double(value))
    }

    /// 估算费用（美元，两位小数；极小值给 <0.01 而不是 0.00 的假精确）
    static func cost(_ value: Double) -> String {
        if value == 0 { return "$0" }
        if value < 0.01 { return "<$0.01" }
        return String(format: "$%.2f", value)
    }
}
