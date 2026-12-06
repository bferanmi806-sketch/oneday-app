import Foundation

/// 客户端工具协议（Client Tool Protocol，2026-12-02
/// 试点）的客户端共享口径：工具名册、建 run 声明形
/// 状、答复错误码、以及「优先调用、注入仅作回落」
/// 的分流判定。设计真源：client-tool-protocol-
/// design-20261202.md §1.3/§3.5；服务端补丁未装时
/// 声明被原装 Hermes 忽略、回执字段缺席，App 全量
/// 回落带外注入（既有行为一字不变）。
///
/// 优先级口径（用户 2026-12-02 亲定）：取手机数据
/// 只许一条路——本轮类目被服务端 accepted → 只走
/// 现调（client_tool），不注入；未被 accepted（字
/// 段缺席/空集/该类目不在接受内）→ 才走带外注入。
/// 不许双发、不许 accepted 后仍保险起见附带注入。

// MARK: - 工具名册（v1 四件：三件只读＋一件写外观）

public enum ClientToolName {
    public static let location = "device_location"
    public static let calendar = "device_calendar"
    public static let reminders = "device_reminders"
    /// 写外观：改模式／主题／强调色（2026-12-06 主题简化新增；
    /// 不是设备数据源，执行器在 source() 守门之前单独分支）
    public static let setAppearance = "set_appearance"

    /// 声明顺序恒定（定位/日历/提醒/外观），与注入器的
    /// 类目序一致，抓包对账时一眼可比
    public static let all: [String] = [location, calendar, reminders, setAppearance]

    /// 工具名 → 本机数据源（执行器与分流判定共用
    /// 的唯一映射；名册外的工具名一律 nil，执行器
    /// 据此回 unknown_tool、绝不猜）
    public static func source(forToolName name: String) -> DeviceSourceID? {
        switch name {
        case location: return .location
        case calendar: return .calendar
        case reminders: return .reminders
        default: return nil
        }
    }

    /// 本机数据源 → 工具名（分流判定查 accepted 用）
    public static func name(forSource source: DeviceSourceID) -> String? {
        switch source {
        case .location: return location
        case .calendar: return calendar
        case .reminders: return reminders
        }
    }
}

// MARK: - 建 run 声明

public enum ClientToolDeclaration {
    /// POST /v1/runs 的 `client_tools` 字段形状（设
    /// 计稿 §1.3）：只传工具名、不传 schema（schema
    /// 由服务端工具目录自有）；超时用服务端默认，
    /// 故不带 timeout_s。原装服务端忽略未知字段、
    /// 行为不变
    public static var payload: [[String: String]] {
        ClientToolName.all.map { ["name": $0] }
    }
}

// MARK: - 答复错误码

/// POST /v1/runs/{id}/client-tool 的 error 载荷词
/// 表（客户端侧失败只回码、不回自由文本细节——细
/// 节留本地诊断，模型只需要知道取不到以及为什么
/// 类取不到）
public enum ClientToolErrorCode {
    /// 系统权限已拒绝/受限，或 App 内开关关闭（单
    /// 一真源不放行）：立即答复、不让模型空等
    public static let permissionDenied = "permission_denied"
    /// 名册外工具名（服务端目录与客户端名册漂移）：
    /// 不猜不执行
    public static let unknownTool = "unknown_tool"
    /// 本机执行异常（引擎抛错/定位超时等）
    public static let executionFailed = "execution_failed"
}

// MARK: - 分流判定（优先调用、注入仅作回落）

/// 一轮发送的分流结论：每个「本轮想要的类目」恰
/// 落一格——现调（accepted，注入跳过）或注入回落
/// （未 accepted）。判定是纯函数：输入＝意图类目
/// 集＋该服务器能力缓存里的 accepted 集（缓存未
/// 知/不支持时传空集＝全量注入，与今日行为一致）
public struct ClientToolRouting: Sendable, Equatable {
    /// 被 accepted 的类目：本轮只走现调，注入器跳
    /// 过对应段——不双发、不附带
    public let callOnlySources: Set<DeviceSourceID>
    /// 未被 accepted 的类目：照旧走带外注入
    public let injectSources: Set<DeviceSourceID>

    public init(
        callOnlySources: Set<DeviceSourceID>,
        injectSources: Set<DeviceSourceID>
    ) {
        self.callOnlySources = callOnlySources
        self.injectSources = injectSources
    }

    public static func decide(
        wanted: Set<DeviceSourceID>,
        acceptedTools: Set<String>
    ) -> ClientToolRouting {
        var callOnly: Set<DeviceSourceID> = []
        var inject: Set<DeviceSourceID> = []
        for source in wanted {
            if let name = ClientToolName.name(forSource: source),
               acceptedTools.contains(name) {
                callOnly.insert(source)
            } else {
                inject.insert(source)
            }
        }
        return ClientToolRouting(
            callOnlySources: callOnly, injectSources: inject
        )
    }
}
