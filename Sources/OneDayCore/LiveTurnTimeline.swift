import Foundation

/// 一轮助手回复的「直播行时间线」（2026-12-04 P2-1）。
///
/// 定因：直播期此前把整轮压成「一个不断增长的字符串＋一
/// 个旁挂工具卡数组」，思考只进累积器不呈现、工具的先后
/// 与正文的先后只能靠 `liveOrder` 事后重建。想做到「思考
/// → 工具 → 正文 → 再思考」在同一处按时序交替，就必须让
/// 事件到达时就落成**行**。
///
/// 口径与落定期 1:1 对应（P2-5 靠这一条做无换装落定）：
/// - `.reasoning` → 助手条目的 reasoning / reasoningSeconds
/// - `.tool`      → 独立的工具卡条目（ChatEntry.toolCard）
/// - `.text`      → 助手条目的正文（封存段各成一条）
///
/// 不变量：
/// 1. 行序 ＝ 事件到达顺序，**绝不合并不同段**（同一段
///    的增量才并入同一行）；
/// 2. 一行的内容只被它自己的增量修改；
/// 3. 同一行 id 在整轮内恒定（视图据此原位换装）。
///
/// 本型只管「行有哪些、什么顺序、什么时候开闭」，不持有
/// 正文缓冲（正文仍归 StreamSegmentAssembler / 平滑队列），
/// 只持有思考原文与工具展示字段。
public enum LiveTurnPartKind: String, Equatable, Sendable {
    case reasoning
    case tool
    case text
}

/// 时间线上的一行。
public struct LiveTurnPart: Equatable, Sendable, Identifiable {
    /// 行 id：整轮恒定，视图行键取它
    public let id: String
    public let kind: LiveTurnPartKind
    /// 思考原文（`reasoning` 行专用；其余恒空）
    public var text: String
    /// 工具卡 id（`tool` 行专用）
    public var toolID: String?
    /// 工具名（英文原名，落定重建用）
    public var toolName: String?
    /// 卡面标题（中文类名）
    public var toolTitle: String?
    /// 参数摘要（已净化）
    public var toolSummary: String?
    /// 工具是否失败
    public var toolFailed: Bool
    /// 正文段序号（`text` 行专用）：已封存段取封存列下标，
    /// 打开段取封存列 count（＝当前打开段）
    public var segmentIndex: Int?
    /// 行起始时刻（注入时刻系，秒）
    public var startedAt: TimeInterval
    /// 行结束时刻；nil＝仍在进行
    public var endedAt: TimeInterval?
    /// 是否仍接收增量（工具行不接收正文增量，但运行期
    /// 为 true，供 UI 判进行中）
    public var isOpen: Bool

    /// 已进行的秒数：结束取定格值，进行中取到 now 的差值
    public func elapsedSeconds(now: TimeInterval) -> Double {
        max(0, (endedAt ?? now) - startedAt)
    }

    /// 落定/展示用的整数秒（向上取整，0 显示为 nil 由 UI 决定）
    public func roundedSeconds(now: TimeInterval) -> Int {
        Int(elapsedSeconds(now: now).rounded())
    }
}

public struct LiveTurnTimeline: Equatable, Sendable {
    public private(set) var parts: [LiveTurnPart] = []
    private var serial = 0

    public init() {}
    public var isEmpty: Bool { parts.isEmpty }

    /// 结构指纹：行数＋已闭合行的 id 集。正文/思考**文本
    /// 增长不进指纹**——视图层据此判断「是否只是长字」，
    /// 只有行的增删与开闭才需要重算行高、重建行
    public var structureToken: String {
        var token = "\(parts.count)"
        for part in parts where !part.isOpen {
            token += "|"
            token += part.id
            if part.toolFailed { token += "!" }
        }
        return token
    }

    /// 当前打开中的最后一行（可为 nil）
    public var lastOpenPart: LiveTurnPart? {
        guard let last = parts.last, last.isOpen else { return nil }
        return last
    }

    public mutating func reset() {
        parts = []
        serial = 0
    }

    private mutating func makeID(_ kind: LiveTurnPartKind) -> String {
        serial += 1
        return "\(kind.rawValue)-\(serial)"
    }

    /// 收掉打开中的思考行（思考插队那条已不能收，换成
    /// 「新思考行前先给旧思考行定格」）。
    private mutating func closeOpenReasoning(
        now: TimeInterval
    ) {
        for index in parts.indices
        where parts[index].isOpen && parts[index].kind == .reasoning {
            parts[index].isOpen = false
            parts[index].endedAt = now
        }
    }

    /// 收掉所有打开中的可写行（思考＋正文，工具行除外）。
    /// 工具边界与正文换段共用。必须逐条扫：思考和正文
    /// 可以同时处于打开状态，只看末行会漏收。
    private mutating func closeOpenWritable(
        now: TimeInterval
    ) {
        for index in parts.indices
        where parts[index].isOpen && parts[index].kind != .tool {
            parts[index].isOpen = false
            parts[index].endedAt = now
        }
    }

    /// 思考增量：末尾是打开中的思考行就并入，否则新起一行。
    /// 思考与正文是两条独立通道，**互不打断**——思考行插在
    /// 正文行之后、正文行继续增长（同一段正文本就是同一条
    /// 气泡，不许因思考插队被切成两条）。返回目标行 id。
    @discardableResult
    public mutating func appendReasoning(
        _ delta: String, now: TimeInterval
    ) -> String {
        if let last = parts.last, last.kind == .reasoning, last.isOpen {
            if !delta.isEmpty {
                parts[parts.count - 1].text += delta
            }
            return last.id
        }
        closeOpenReasoning(now: now)
        let id = makeID(.reasoning)
        parts.append(LiveTurnPart(
            id: id, kind: .reasoning,
            text: delta,
            toolID: nil, toolName: nil,
            toolTitle: nil, toolSummary: nil,
            toolFailed: false, segmentIndex: nil,
            startedAt: now, endedAt: nil, isOpen: true
        ))
        return id
    }

    /// 工具开始：新起一行（先收掉打开中的思考与正文）。返回行 id。
    @discardableResult
    public mutating func appendTool(
        id toolID: String, name: String,
        title: String, summary: String,
        now: TimeInterval
    ) -> String {
        // 同 id 重放（重挂回放）不重起一行
        if let index = parts.firstIndex(where: {
            $0.kind == .tool && $0.toolID == toolID
        }) {
            return parts[index].id
        }
        closeOpenReasoning(now: now)
        closeOpenWritable(now: now)
        let id = makeID(.tool)
        parts.append(LiveTurnPart(
            id: id, kind: .tool,
            text: "",
            toolID: toolID, toolName: name,
            toolTitle: title, toolSummary: summary,
            toolFailed: false, segmentIndex: nil,
            startedAt: now, endedAt: nil, isOpen: true
        ))
        return id
    }

    /// 工具结束：只改那一行，位置不动
    public mutating func completeTool(
        id toolID: String, failed: Bool,
        now: TimeInterval
    ) {
        guard let index = parts.firstIndex(where: {
            $0.kind == .tool && $0.toolID == toolID
        }) else { return }
        parts[index].toolFailed = failed
        parts[index].isOpen = false
        if parts[index].endedAt == nil {
            parts[index].endedAt = now
        }
    }

    /// 正文段开始。同段重复调用幂等；被思考插队后又回到同
    /// 一段时**重开原行**（同一段正文是同一条气泡，不许切
    /// 成两条）。返回目标行 id。
    @discardableResult
    public mutating func openTextSegment(
        index: Int, now: TimeInterval
    ) -> String {
        if let last = parts.last, last.kind == .text,
           last.isOpen, last.segmentIndex == index {
            return last.id
        }
        if let existing = parts.lastIndex(where: {
            $0.kind == .text && $0.segmentIndex == index
        }) {
            closeOpenWritable(now: now)
            parts[existing].isOpen = true
            parts[existing].endedAt = nil
            return parts[existing].id
        }
        closeOpenWritable(now: now)
        let id = makeID(.text)
        parts.append(LiveTurnPart(
            id: id, kind: .text,
            text: "",
            toolID: nil, toolName: nil,
            toolTitle: nil, toolSummary: nil,
            toolFailed: false, segmentIndex: index,
            startedAt: now, endedAt: nil, isOpen: true
        ))
        return id
    }

    /// 思考行移交：首个封存段落盘时会带走思考全文，
    /// 直播气泡随即撤掉思考行——两处同时呈现就是重影
    /// （落定条目已在同屏）。后续思考仍累积在发布门里，
    /// 由终态落定接管
    public mutating func dropReasoningParts() {
        parts.removeAll { $0.kind == .reasoning }
    }

    /// 终态/落定前收尾：所有未结束的行一律定格。已被
    /// 边界收掉的行保留自己的结束时刻，不覆写。
    public mutating func closeAll(now: TimeInterval) {
        for index in parts.indices where parts[index].isOpen {
            parts[index].isOpen = false
            parts[index].endedAt = now
        }
    }

    /// 断线恢复/续屏回填：按给定事件序整轮重建行。
    /// 只需给出「到了什么、什么先后」，开闭边界由各
    /// append 自己维护——恢复后最后一段正文仍是打开的
    public mutating func restore(
        _ items: [LiveTurnRestoreItem], now: TimeInterval
    ) {
        parts = []
        serial = 0
        for item in items {
            switch item {
            case .reasoning(let text):
                guard !text.isEmpty else { continue }
                appendReasoning(text, now: now)
            case .tool(let id, let name, let title, let summary, let failed):
                appendTool(
                    id: id, name: name, title: title,
                    summary: summary, now: now
                )
                if failed {
                    completeTool(id: id, failed: true, now: now)
                }
            case .text(let index):
                openTextSegment(index: index, now: now)
            }
        }
    }
}

/// 恢复回填的一项。与 `LiveTurnPartKind` 一一对应，
/// 但只带「重建所需的最小事实」——行的开闭、时间戳
/// 由时间线自己按到达序重建
public enum LiveTurnRestoreItem: Equatable, Sendable {
    case reasoning(String)
    case tool(
        id: String, name: String, title: String,
        summary: String, failed: Bool
    )
    case text(segmentIndex: Int)
}
