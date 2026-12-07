import Foundation

/// 管理面写后回读对账（2026-12-02，审计
/// oneday-receipt-reconcile-audit-20261202 的 9b/9c/9d
/// 收口）：管理面写操作（网关启停、凭据写入、定时
/// 任务编辑一类）旧形态是「写回执即定性」——回执在
/// 回程丢失（超时/瞬断/5xx）时服务端其实已写成，
/// App 却只凭本地请求结果报失败；或写回执 2xx 到手
/// 却从不回读核对，服务端静默没落值也冒充成功。
///
/// 本件是纯判定（无网络），与 ApprovalReceipt-
/// Reconcile 同族：调用方负责在写后（或写失败且回
/// 执不明时）回读一次真实状态，把快照喂进来定性。
/// 判定口径三档（全件统一）：
/// - delivered（已送达）：回读证实目标状态已达成
///   → 按成功收尾，不许再报失败
/// - notApplied（未生效）：回读证实目标状态未达成
///   → 保持失败呈现
/// - unconfirmed（未确认）：回读本身失败或快照无
///   足够证据 → 只许报「未确认」，不许冒充成功
///   也不许断言失败
public enum WriteReadbackVerdict: String, Sendable, Equatable {
    case delivered
    case notApplied
    case unconfirmed
}

/// 回执是否「不明」：只有回执真可能丢失的失败才
/// 值得回读对账；服务端明确拒绝（4xx/鉴权/限流/
/// 业务码）与设备侧确定未发出（notSentOffline）
/// 都是定性事实，不许拿回读去翻案。
public enum ReceiptAmbiguity {
    public static func isAmbiguous(_ error: Error) -> Bool {
        guard let hermes = error as? HermesError else { return false }
        switch hermes {
        case .unreachable, .transientNetwork:
            // 连不上/瞬断：请求可能已达服务端、回执
            // 丢在回程——正是要对账的形态
            return true
        case .decodingFailed:
            // 响应已回程但解不出：服务端多半已处理
            // 完这笔写，按回执不明处理
            return true
        case .unexpectedStatus(_, let status):
            return status >= 500
        case .serverError(_, let status, _):
            return status >= 500
        default:
            // notSentOffline（确定未发出）、4xx 家族、
            // 鉴权/限流/会话类：都是定性回执，不对账
            return false
        }
    }
}

// MARK: - 网关动作（审计 9b）

/// 网关启停/重启/排空的回读定性。状态真源 GET
/// /api/status 的 ServerStatus：gatewayRunning 布
/// 尔优先，缺失时看 gatewayState 词（running/
/// stopped 为定态；draining/starting 是过渡态，
/// 对启停不表态）。
public enum GatewayActionReadback {
    public enum Action: String, Sendable, Equatable {
        case start
        case stop
        case restart
        case drain
        case cancelDrain
    }

    /// 状态词/布尔折算运行定态：true=在跑，
    /// false=已停，nil=过渡态或无证据
    public static func runningState(of status: ServerStatus) -> Bool? {
        if let running = status.gatewayRunning { return running }
        switch status.gatewayState?.lowercased() {
        case "running": return true
        case "stopped": return false
        default: return nil
        }
    }

    /// status 为 nil＝回读本身失败。
    /// restart 的不对称口径：在跑只证明「指令已送
    /// 达或网关本就在跑」——回执不明的前提下二者
    /// 都不该报失败，故判 delivered；已停则可能正
    /// 在重启中途，判 unconfirmed 而非未生效。
    /// drain 看状态词：draining/stopped 为已受理，
    /// running 为未生效。
    public static func verdict(
        action: Action, status: ServerStatus?
    ) -> WriteReadbackVerdict {
        guard let status else { return .unconfirmed }
        if action == .cancelDrain {
            switch status.gatewayState?.lowercased() {
            case "running": return .delivered
            case "draining": return .notApplied
            default: return .unconfirmed
            }
        }
        if action == .drain {
            switch status.gatewayState?.lowercased() {
            case "draining", "stopped":
                return .delivered
            case "running":
                return .notApplied
            default:
                if runningState(of: status) == false { return .delivered }
                return .unconfirmed
            }
        }
        switch (action, runningState(of: status)) {
        case (.start, .some(true)), (.stop, .some(false)):
            return .delivered
        case (.start, .some(false)), (.stop, .some(true)):
            return .notApplied
        case (.restart, .some(true)):
            return .delivered
        case (.restart, _):
            return .unconfirmed
        default:
            return .unconfirmed
        }
    }
}

// MARK: - 定时任务编辑（审计 9d）

/// cron 编辑回读核对：把表单实际提交的 updates 与
/// 回读到的 job 本体逐字段比。字段以枚举报出，
/// 人话标签归呈现面。
public enum CronEditReadback {
    public enum Field: String, Sendable, Equatable, CaseIterable {
        case name
        case prompt
        case schedule
        case deliver
        case enabled
        case jobMissing
    }

    /// 编辑预期：deliver 为 nil＝本次没改投递、不核
    /// 对；enabled＝编辑前 job 的开关（编辑不许顺
    /// 手翻开关，翻了就是对不上）
    public struct Expected: Sendable, Equatable {
        public let name: String
        public let prompt: String
        public let schedule: String
        public let deliver: String?
        public let enabled: Bool

        public init(
            name: String, prompt: String, schedule: String,
            deliver: String?, enabled: Bool
        ) {
            self.name = name
            self.prompt = prompt
            self.schedule = schedule
            self.deliver = deliver
            self.enabled = enabled
        }
    }

    public struct Assessment: Sendable, Equatable {
        /// 回读与预期对不上的字段
        public let mismatched: [Field]
        /// 回读形态判不了的字段（如计划被服务端存
        /// 成无表达式的对象）：不算对不上，但也不
        /// 算核过
        public let unverifiable: [Field]

        public var isVerified: Bool {
            mismatched.isEmpty && unverifiable.isEmpty
        }
    }

    public static func assess(
        expected: Expected, actual: CronJob?
    ) -> Assessment {
        guard let actual else {
            return Assessment(mismatched: [.jobMissing], unverifiable: [])
        }
        var mismatched: [Field] = []
        var unverifiable: [Field] = []

        if trimmed(actual.name ?? "") != trimmed(expected.name) {
            mismatched.append(.name)
        }
        if trimmed(actual.prompt ?? "") != trimmed(expected.prompt) {
            mismatched.append(.prompt)
        }
        if let expression = scheduleExpression(of: actual) {
            if normalizedSchedule(expression)
                != normalizedSchedule(expected.schedule) {
                mismatched.append(.schedule)
            }
        } else {
            unverifiable.append(.schedule)
        }
        if let expectedDeliver = expected.deliver,
           trimmed(actual.deliver ?? "") != trimmed(expectedDeliver) {
            mismatched.append(.deliver)
        }
        if actual.enabled != expected.enabled {
            mismatched.append(.enabled)
        }
        return Assessment(mismatched: mismatched, unverifiable: unverifiable)
    }

    /// 从回读 job 的 schedule 原始形态里取 cron 表
    /// 达式：字符串直取；对象取 expression/expr/
    /// cron 三键之一（与 CronJob.scheduleText 的
    /// 取词口径同源，但不拿 display 人话串冒充表
    /// 达式）
    public static func scheduleExpression(of job: CronJob) -> String? {
        switch job.scheduleRaw {
        case .string(let value):
            return value.isEmpty ? nil : value
        case .object(let object):
            for key in ["expression", "expr", "cron"] {
                if let value = object[key]?.stringValue,
                   !value.trimmingCharacters(in: .whitespaces).isEmpty {
                    return value
                }
            }
            return nil
        default:
            return nil
        }
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalizedSchedule(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }
}

// MARK: - 凭据写入（审计 9c）

/// 凭据逐字段回读核对：GET /api/env 的条目只带
/// is_set 与脱敏值（形如 "sk-…1234"），核对只核
/// 存在性与脱敏指纹——明文不回显、不入日志。键
/// 不在服务端变量目录里时返回 notInCatalog，调
/// 用方再走 reveal 单键回读兜底（明文只在内存里
/// 比对，一样不回显）。
public enum EnvWriteReadback {
    public enum KeyState: String, Sendable, Equatable {
        case verified
        case mismatch
        case notInCatalog
    }

    public static func assess(
        key: String, value: String, entries: [EnvVarEntry]
    ) -> KeyState {
        guard let entry = entries.first(where: { $0.key == key }) else {
            return .notInCatalog
        }
        guard entry.isSet else { return .mismatch }
        guard let redacted = entry.redactedValue,
              redacted.contains("…") else {
            // 无脱敏值或脱敏形态不带省略号：只核到
            // 存在性，按已核过计
            return .verified
        }
        let parts = redacted.split(separator: "…", maxSplits: 1)
        let head = parts.first.map(String.init) ?? ""
        let tail = parts.count > 1 ? String(parts[1]) : ""
        if !head.isEmpty && !value.hasPrefix(head) { return .mismatch }
        if !tail.isEmpty && !value.hasSuffix(tail) { return .mismatch }
        return .verified
    }

    /// reveal 兜底比对：回读明文与写入值逐字相等
    /// 才算落账（reveal 读不到/为空＝没落账）
    public static func revealMatches(value: String, revealed: String?) -> Bool {
        guard let revealed, !revealed.isEmpty else { return false }
        return revealed == value
    }
}
