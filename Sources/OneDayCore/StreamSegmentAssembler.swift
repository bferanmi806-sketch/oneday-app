import Foundation

/// 按可见消息身份和交互卡片记录正文边界。后台活动只更新进度。
/// 没有消息 ID 的连续增量留在当前段，落定后以会话记录的可见行校正。
public struct StreamSegmentAssembler: Equatable {
    /// 已封存段的全文（按事件序，只读）：封段时取
    /// 当前段精确全文，非空才入列——空段不存在
    public private(set) var sealedSegments: [String] = []
    /// 当前打开段的累积器（本段增量在此入账）
    public private(set) var currentGate = StreamPublishGate()

    private var openMessageID: String?

    public func startsNewMessage(id: String?) -> Bool {
        guard let id, let openMessageID else { return false }
        return hasCurrentContent && id != openMessageID
    }

    public init() {}

    /// 当前段精确全文：收尾判定与落盘走它
    public var currentFullText: String {
        currentGate.fullText
    }

    /// 当前段是否已有任何内容
    public var hasCurrentContent: Bool {
        currentGate.hasContent
    }

    /// 全部段的精确全文（事件序）：封存段＋当前段
    /// （有内容才计入）——半截落盘按段成条的源头
    public var fullSegments: [String] {
        var all = sealedSegments
        if currentGate.hasContent {
            all.append(currentGate.fullText)
        }
        return all
    }

    /// 落定合并口径的全文：各段以空行连接——与
    /// RunTranscriptSettle 对 transcript 各段正文的
    /// 拼接（"\n\n"）逐字同制，直播期的兜底落定与
    /// transcript 落定自此同文
    public var mergedFullText: String {
        fullSegments.joined(separator: "\n\n")
    }

    /// 喂入当前段一个增量（立即入账）
    public mutating func offer(_ delta: String, messageID: String? = nil) {
        if let messageID, !delta.isEmpty { openMessageID = messageID }
        currentGate.offer(delta)
    }

    /// 段边界（工具调用开始）：封存当前段——取精
    /// 确全文，非空才入封存列，随后当前累积器归
    /// 零，下一段增量从空起步。当前段为空时无段
    /// 可封（并行工具连发多次边界、工具先行轮次
    /// 都走此支），返回 nil 且不产空段。返回封存
    /// 的段全文（未封成时 nil）
    @discardableResult
    public mutating func sealCurrentSegment() -> String? {
        let text = currentGate.fullText
        guard !text.isEmpty else { return nil }
        openMessageID = nil
        sealedSegments.append(text)
        currentGate.reset()
        return text
    }

    public enum OrderItem: Equatable {
        case reasoning, text, sealedText(Int), tool(String)
    }

    /// 事件到达时就固定段号。显示队列稍后排空时只负责呈现。
    public mutating func sealCurrentSegment(recording order: inout [OrderItem]) -> String? {
        let index = sealedSegments.count
        guard let text = sealCurrentSegment() else {
            order.removeAll { $0 == .text }
            return nil
        }
        if let open = order.firstIndex(of: .text) {
            order[open] = .sealedText(index)
        } else {
            order.append(.sealedText(index))
        }
        return text
    }

    /// 新一轮流开始时整器归零（封存列与当前段同清）
    public mutating func reset() {
        self = StreamSegmentAssembler()
    }

    /// 恢复回填（半截落盘后重进本轮）：封存段与打
    /// 开段按落盘原序装回——打开段整段入一只新累
    /// 积器，其后续增量只许拼进打开段、永不回流
    /// 封存段
    public mutating func restore(
        sealed: [String], current: String
    ) {
        reset()
        sealedSegments = sealed.filter { !$0.isEmpty }
        if !current.isEmpty {
            currentGate.offer(current)
        }
    }

    /// 终态 output 可能只包含最后一条消息。已有可见边界时保留前段。
    public mutating func applyTerminalOutput(_ output: String) {
        guard !output.isEmpty else { return }
        if applyCumulativeSnapshot(output) { return }
        if !hasCurrentContent && sealedSegments.last == output { return }
        currentGate.reset()
        currentGate.offer(output)
    }

    /// 累积快照应用（2026-12-02 同轮去重包）：状态
    /// 口 output／transcript 续屏给的是**整轮累积全
    /// 文**，不是当前段文本。旧消费口把它整段
    /// restore 成（sealed: []、current: 全文）——已
    /// 封存段的身份被抹掉、全文重作打开段；下一道
    /// 工具边界封段晋级时，晋级条目＝此前全部段＋
    /// 新尾巴的累积全文，与先前已晋级的条目构成逐
    /// 字前缀链——用户截图实证的「后一条＝前一条
    /// 全文＋续写」重复气泡正是此环所产（服务端
    /// transcript 本是逐行短消息、App 侧装配把行
    /// 拼成了累积快照条目）。
    ///
    /// 本口径按段身份对账：快照须逐段含住已封存段
    /// （按封存序、段间分隔容忍 ""／"\n"／"\n\n"
    /// ——服务端累积拼接无分隔、本地合并口径用
    /// "\n\n"，两侧都认）；含住 → 封存列原样保留、
    /// 仅以剥除已封存前缀后的剩余部分替换当前段。
    /// 任一段对不上（快照与本地已封存段分叉／快照
    /// 短于已封存内容）→ 返回 false 且装配器一字
    /// 不动，真相留给 transcript 逐行续屏收敛——
    /// 绝不许再整段甩回装配器重造累积条目。无封存
    /// 段时与旧 restore(sealed: [], current:) 同效。
    @discardableResult
    public mutating func applyCumulativeSnapshot(
        _ snapshot: String
    ) -> Bool {
        guard !snapshot.isEmpty else { return false }
        var rest = snapshot[...]
        for (index, segment) in sealedSegments.enumerated() {
            if !rest.hasPrefix(segment), index > 0 {
                rest = Self.consumeSeparator(rest)
            }
            guard rest.hasPrefix(segment) else { return false }
            rest = rest.dropFirst(segment.count)
        }
        // 已收到的打开段前缀可以区分正文换行和序列化分隔符。
        if !sealedSegments.isEmpty,
           currentFullText.isEmpty || !rest.hasPrefix(currentFullText) {
            rest = Self.consumeSeparator(rest)
        }
        let remainder = String(rest)
        currentGate.reset()
        if !remainder.isEmpty {
            currentGate.offer(remainder)
        }
        return true
    }

    /// 快照段间分隔消费：""（直拼）优先、其次
    /// "\n\n"／"\n"——只在后续段能对上时才有意义，
    /// 本函数只负责在段匹配前剥一层可能的分隔；
    /// 直拼时返回原文。剥离次序取最长分隔优先于
    /// 换行单字，防 "\n\n" 被剥成一层剩一层
    private static func consumeSeparator(
        _ text: Substring
    ) -> Substring {
        if text.hasPrefix("\n\n") {
            return text.dropFirst(2)
        }
        if text.hasPrefix("\n") {
            return text.dropFirst(1)
        }
        return text
    }
}
