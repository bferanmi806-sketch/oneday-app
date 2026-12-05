import Foundation

/// 一轮助手回复的有序部件（2026-12-05 架构重构）。
///
/// 照 ChatBox `contentParts` / LibreChat parts / Open WebUI
/// display items：一轮只有一个部件数组，直播事件只追加
/// 部件或更新部件状态，渲染器只走本数组的投影。活动行
/// 不再是独立实体——它由末个运行部件派生；终条落定即
/// 无活动行，机制上消灭「终条气泡下挂正在回复」。
///
/// 持久化仍用既有 ChatEntry（不迁库）：历史条目读入时
/// 映射为同一数组（见 `init(history:)`），直播与历史同
/// 一呈现口径。
public enum TurnPartKind: String, Equatable, Sendable {
    /// 旁白文本（工具前的中间文本；直播期未定性的文本
    /// 先以此入列，落定时最后一个文本晋升 final）
    case narration
    case thinking
    case tool
    /// 终条文本（落定后定性；直播期不提前定性）
    case final
    /// 交互卡（要用户看/点的工具卡，恒在过程折叠外）
    case interactive

    public var isText: Bool { self == .narration || self == .final }
    public var isProcess: Bool {
        self == .narration || self == .thinking || self == .tool
    }
}

public enum TurnPartStatus: String, Equatable, Sendable {
    case running
    case completed
    case failed
}

/// 有序部件数组中的一件。id 整轮恒定，视图行键取它。
public struct TurnPart: Equatable, Sendable, Identifiable {
    public let id: String
    public var kind: TurnPartKind
    public var status: TurnPartStatus
    /// 思考原文 / 旁白 / 终条全文（文本类部件专用）
    public var text: String
    /// 工具卡 id（tool/interactive 专用）
    public var toolID: String?
    /// 工具名（英文原名，详情与落定重建用）
    public var toolName: String?
    /// 卡面标题（中文人话名）
    public var toolTitle: String?
    /// 参数摘要（已净化，不露原始命令）
    public var toolSummary: String?
    /// 工具卡载荷（直播交互卡与历史工具卡共用）
    public var toolCard: ToolCard?
    /// 历史来源条目 id（UUID 字符串；直播部件为 nil）
    public var sourceID: String?
    /// 服务端行 id（历史钉桩；摘要锚与回补对账用）
    public var serverRowID: Int?
    /// 文本段序号（文本部件专用，段身份对账用）
    public var segmentIndex: Int?
    public var startedAt: TimeInterval
    public var endedAt: TimeInterval?

    public init(
        id: String,
        kind: TurnPartKind,
        status: TurnPartStatus,
        text: String = "",
        toolID: String? = nil,
        toolName: String? = nil,
        toolTitle: String? = nil,
        toolSummary: String? = nil,
        toolCard: ToolCard? = nil,
        sourceID: String? = nil,
        serverRowID: Int? = nil,
        segmentIndex: Int? = nil,
        startedAt: TimeInterval,
        endedAt: TimeInterval? = nil
    ) {
        self.id = id
        self.kind = kind
        self.status = status
        self.text = text
        self.toolID = toolID
        self.toolName = toolName
        self.toolTitle = toolTitle
        self.toolSummary = toolSummary
        self.toolCard = toolCard
        self.sourceID = sourceID
        self.serverRowID = serverRowID
        self.segmentIndex = segmentIndex
        self.startedAt = startedAt
        self.endedAt = endedAt
    }

    public var isOpen: Bool { status == .running }
    public var toolFailed: Bool { status == .failed }

    public func elapsedSeconds(now: TimeInterval) -> Double {
        max(0, (endedAt ?? now) - startedAt)
    }
}

/// 活动状态（派生，不是实体）：渲染投影据此决定是否
/// 成行、成什么行。`replying` 不生成独立尾行——文本
/// 部件本身就是尾元素。
public enum TurnActivity: Equatable, Sendable {
    case none
    /// 轮外相位（等待发送/同步等，文案由 App 提供）
    case phase
    /// 思考中：滚动标题优先，无标题回落思考尾巴
    case thinking(title: String?)
    /// 工具执行中（部件 id，人话短语由 App 派生）
    case tool(partID: String)
    /// 正文在流（不生成独立活动行）
    case replying

    /// 是否生成独立活动行：replying/none 不成行
    public var rendersAsRow: Bool {
        switch self {
        case .none, .replying: return false
        case .phase, .thinking, .tool: return true
        }
    }
}

/// 渲染投影项：渲染器只走它，不再自行排序。
public enum TurnRenderItem: Equatable, Sendable, Identifiable {
    case part(TurnPart)
    /// 整轮过程折叠（settled）：连续 thinking/tool/
    /// narration 收成一行表头，展开态由调用方账本决定
    case processFold(parts: [TurnPart], expanded: Bool)
    case activity(TurnActivity)

    public var id: String {
        switch self {
        case .part(let part): return part.id
        case .processFold(let parts, _):
            return "process-fold-" + (parts.first?.id ?? "empty")
        case .activity: return "turn-activity"
        }
    }
}

/// 历史条目 → 部件的输入描述（App 层从 ChatEntry 组装，
/// Core 只认值快照）。输入序即呈现序，不在此重排。
public struct OrderedTurnHistoryItem: Equatable, Sendable {
    public var kind: TurnPartKind
    public var id: String
    public var text: String
    public var toolCard: ToolCard?
    public var sourceID: String?
    public var serverRowID: Int?
    public var startedAt: TimeInterval
    public var endedAt: TimeInterval?
    public var failed: Bool

    public init(
        kind: TurnPartKind,
        id: String,
        text: String = "",
        toolCard: ToolCard? = nil,
        sourceID: String? = nil,
        serverRowID: Int? = nil,
        startedAt: TimeInterval,
        endedAt: TimeInterval? = nil,
        failed: Bool = false
    ) {
        self.kind = kind
        self.id = id
        self.text = text
        self.toolCard = toolCard
        self.sourceID = sourceID
        self.serverRowID = serverRowID
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.failed = failed
    }
}

/// 断线恢复/续屏回填的一项（最小事实，开闭由模型维护）。
public enum OrderedTurnRestoreItem: Equatable, Sendable {
    case thinking(String)
    case tool(ToolCard, interactive: Bool)
    case text(segmentIndex: Int, text: String)
}

public struct OrderedTurnParts: Equatable, Sendable {
    public private(set) var parts: [TurnPart] = []
    public private(set) var isSettled = false
    private var serial = 0

    public init() {}

    public init(parts: [TurnPart], isSettled: Bool) {
        self.parts = parts
        self.isSettled = isSettled
        serial = parts.count
    }

    /// 历史映射：输入序即部件序；最后一个文本部件晋升
    /// final、其余文本定格 narration（输入已标 final 的
    /// 尊重输入，但多 final 时只留最后一个）。
    public init(history items: [OrderedTurnHistoryItem]) {
        var built: [TurnPart] = []
        var textSerial = 0
        for item in items {
            var part = TurnPart(
                id: item.id,
                kind: item.kind,
                status: item.failed ? .failed : .completed,
                text: item.text,
                toolID: item.toolCard?.id,
                toolName: item.toolCard?.toolName,
                toolTitle: item.toolCard?.title,
                toolSummary: item.toolCard?.summary,
                toolCard: item.toolCard,
                sourceID: item.sourceID,
                serverRowID: item.serverRowID,
                segmentIndex: item.kind.isText ? textSerial : nil,
                startedAt: item.startedAt,
                endedAt: item.endedAt ?? item.startedAt
            )
            if item.kind.isText { textSerial += 1 }
            if part.kind == .final { part.kind = .narration }
            built.append(part)
        }
        if let lastText = built.lastIndex(where: { $0.kind.isText }) {
            built[lastText].kind = .final
        }
        parts = built
        isSettled = true
        serial = built.count
    }

    public var isEmpty: Bool { parts.isEmpty }

    /// 结构指纹：部件数＋已闭合部件 id 集＋落定位。
    /// 文本增长不进指纹——视图据此判断「只是长字」。
    public var structureToken: String {
        var token = "\(parts.count)\(isSettled ? "S" : "L")"
        for part in parts where !part.isOpen {
            token += "|\(part.id):\(part.kind.rawValue)"
            if part.toolFailed { token += "!" }
        }
        return token
    }

    // MARK: - 文本段视图（原装配器口径，改读部件）

    private var textParts: [TurnPart] {
        parts.filter { $0.kind.isText }
    }

    /// 已封存文本段全文（completed 文本部件，按序）
    public var sealedTextSegments: [String] {
        textParts
            .filter { $0.status != .running && !$0.text.isEmpty }
            .map(\.text)
    }

    /// 当前打开文本段全文（running 文本部件至多一件）
    public var currentText: String {
        textParts.last(where: { $0.status == .running })?.text ?? ""
    }

    public var hasCurrentText: Bool { !currentText.isEmpty }

    /// 全部文本段全文（事件序）
    public var fullTextSegments: [String] {
        textParts.map(\.text).filter { !$0.isEmpty }
    }

    /// 落定合并口径全文（段间空行，与 transcript 拼接同制）
    public var mergedFullText: String {
        fullTextSegments.joined(separator: "\n\n")
    }

    public var toolCards: [ToolCard] {
        parts.compactMap { part in
            guard part.kind == .tool || part.kind == .interactive
            else { return nil }
            return part.toolCard
        }
    }

    // MARK: - 直播事件（只追加/更新部件）

    public mutating func reset() {
        parts = []
        isSettled = false
        serial = 0
    }

    private mutating func makeID(_ kind: TurnPartKind) -> String {
        serial += 1
        return "\(kind.rawValue)-\(serial)"
    }

    private mutating func closeParts(
        kinds: Set<TurnPartKind>, now: TimeInterval
    ) {
        for index in parts.indices
        where parts[index].status == .running
            && kinds.contains(parts[index].kind) {
            parts[index].status = .completed
            if parts[index].endedAt == nil {
                parts[index].endedAt = now
            }
        }
    }

    /// 思考增量：末尾是运行中思考部件就并入，否则新起。
    /// 思考与正文互不打断（正文部件不因思考插队关闭）。
    @discardableResult
    public mutating func appendThinking(
        _ delta: String, now: TimeInterval
    ) -> String {
        if let last = parts.last,
           last.kind == .thinking, last.status == .running {
            if !delta.isEmpty {
                parts[parts.count - 1].text += delta
            }
            return last.id
        }
        closeParts(kinds: [.thinking], now: now)
        let id = makeID(.thinking)
        parts.append(TurnPart(
            id: id, kind: .thinking, status: .running,
            text: delta, startedAt: now
        ))
        return id
    }

    /// 正文增量：并入运行中文本部件；无则新起 narration。
    /// 思考插队后正文增量回到原文本部件（同段同气泡）。
    @discardableResult
    public mutating func appendTextDelta(
        _ delta: String, now: TimeInterval
    ) -> String {
        if let index = parts.lastIndex(where: {
            $0.kind.isText && $0.status == .running
        }) {
            if !delta.isEmpty { parts[index].text += delta }
            return parts[index].id
        }
        return openTextSegment(
            index: textParts.count, now: now, initialText: delta
        )
    }

    /// 正文段开始（恢复/续屏/发布口用）：同段幂等，
    /// 被思考插队后回到同段重开原部件。
    @discardableResult
    public mutating func openTextSegment(
        index: Int, now: TimeInterval, initialText: String = ""
    ) -> String {
        if let existing = parts.lastIndex(where: {
            $0.kind.isText && $0.segmentIndex == index
        }) {
            if parts[existing].status != .running {
                closeParts(kinds: [.thinking], now: now)
                _ = sealCurrentText(now: now)
                parts[existing].status = .running
                parts[existing].endedAt = nil
            }
            if !initialText.isEmpty {
                parts[existing].text += initialText
            }
            return parts[existing].id
        }
        closeParts(kinds: [.thinking], now: now)
        // 切段即封前段：运行中文本部件恒至多一件
        _ = sealCurrentText(now: now)
        let id = makeID(.narration)
        parts.append(TurnPart(
            id: id, kind: .narration, status: .running,
            text: initialText, segmentIndex: index,
            startedAt: now
        ))
        return id
    }

    /// 段边界封存：关闭运行中文本部件并返回其全文；
    /// 空段不存在（移除空文本部件，返回 nil）。
    @discardableResult
    public mutating func sealCurrentText(
        now: TimeInterval
    ) -> String? {
        guard let index = parts.lastIndex(where: {
            $0.kind.isText && $0.status == .running
        }) else { return nil }
        let text = parts[index].text
        if text.isEmpty {
            parts.remove(at: index)
            return nil
        }
        parts[index].status = .completed
        if parts[index].endedAt == nil {
            parts[index].endedAt = now
        }
        return text
    }

    /// 工具开始：先封思考与正文，再追加 tool/interactive
    /// 部件。同 id 重放不重起。返回部件 id。
    @discardableResult
    public mutating func appendTool(
        card: ToolCard, interactive: Bool, now: TimeInterval
    ) -> String {
        if let existing = parts.first(where: {
            ($0.kind == .tool || $0.kind == .interactive)
                && $0.toolID == card.id
        }) {
            return existing.id
        }
        closeParts(kinds: [.thinking], now: now)
        _ = sealCurrentText(now: now)
        let kind: TurnPartKind = interactive ? .interactive : .tool
        let id = makeID(kind)
        parts.append(TurnPart(
            id: id, kind: kind,
            status: card.result == nil
                ? .running
                : (card.resultFailed ? .failed : .completed),
            toolID: card.id, toolName: card.toolName,
            toolTitle: card.title, toolSummary: card.summary,
            toolCard: card, startedAt: now,
            endedAt: card.result == nil ? nil : now
        ))
        return id
    }

    /// 工具更新/完成：只改那一件，位置不动。完成时若
    /// 升级为交互卡，kind 同步转 interactive（仍原位）。
    public mutating func updateTool(
        card: ToolCard, interactive: Bool, now: TimeInterval
    ) {
        guard let index = parts.firstIndex(where: {
            ($0.kind == .tool || $0.kind == .interactive)
                && $0.toolID == card.id
        }) else {
            // 未知工具完成事件忽略，不凭空起部件
            return
        }
        parts[index].toolCard = card
        parts[index].toolName = card.toolName
        parts[index].toolTitle = card.title
        parts[index].toolSummary = card.summary
        if interactive { parts[index].kind = .interactive }
        if card.result != nil {
            parts[index].status = card.resultFailed
                ? .failed : .completed
            if parts[index].endedAt == nil {
                parts[index].endedAt = now
            }
        }
    }

    /// 思考移交：首个封存段落盘带走思考全文后，直播
    /// 部件撤掉思考件防重影（落定条目已同屏）。
    public mutating func dropThinkingParts() {
        parts.removeAll { $0.kind == .thinking }
    }

    /// 落定：全部运行部件定格，最后一个文本晋升 final、
    /// 其余文本定格 narration，活动自此恒为 none。
    public mutating func settle(now: TimeInterval) {
        for index in parts.indices where parts[index].status == .running {
            parts[index].status = .completed
            if parts[index].endedAt == nil {
                parts[index].endedAt = now
            }
        }
        // 空文本部件不入落定呈现
        parts.removeAll { $0.kind.isText && $0.text.isEmpty }
        if let lastText = parts.lastIndex(where: { $0.kind.isText }) {
            for index in parts.indices where parts[index].kind.isText {
                parts[index].kind = index == lastText
                    ? .final : .narration
            }
        }
        isSettled = true
    }

    /// 终态/落定前收尾（不晋升终条的定格，如断线半截）。
    public mutating func closeAll(now: TimeInterval) {
        for index in parts.indices where parts[index].status == .running {
            parts[index].status = .completed
            if parts[index].endedAt == nil {
                parts[index].endedAt = now
            }
        }
    }

    // MARK: - 快照对账（原装配器算法，改操作文本部件）

    /// 累积快照应用：快照须逐段含住已封存段（段间
    /// 分隔容忍 ""/"\n"/"\n\n"），含住才以剩余部分替
    /// 换当前段；对不上返回 false 且一字不动——绝不
    /// 整段重造累积条目（重复气泡病根，见沿革）。
    @discardableResult
    public mutating func applyCumulativeSnapshot(
        _ snapshot: String, now: TimeInterval
    ) -> Bool {
        guard !snapshot.isEmpty else { return false }
        let sealed = sealedTextSegments
        var rest = snapshot[...]
        for (index, segment) in sealed.enumerated() {
            if !rest.hasPrefix(segment), index > 0 {
                rest = Self.consumeSeparator(rest)
            }
            guard rest.hasPrefix(segment) else { return false }
            rest = rest.dropFirst(segment.count)
        }
        if !sealed.isEmpty,
           currentText.isEmpty || !rest.hasPrefix(currentText) {
            rest = Self.consumeSeparator(rest)
        }
        let remainder = String(rest)
        if let index = parts.lastIndex(where: {
            $0.kind.isText && $0.status == .running
        }) {
            parts[index].text = remainder
            if remainder.isEmpty {
                parts.remove(at: index)
            }
        } else if !remainder.isEmpty {
            openTextSegment(
                index: textParts.count, now: now,
                initialText: remainder
            )
        }
        return true
    }

    /// 终态 output：可能只含最后一条消息；已有可见
    /// 边界时保留前段（累积快照对账优先）。
    public mutating func applyTerminalOutput(
        _ output: String, now: TimeInterval
    ) {
        guard !output.isEmpty else { return }
        if applyCumulativeSnapshot(output, now: now) { return }
        if !hasCurrentText && sealedTextSegments.last == output {
            return
        }
        if let index = parts.lastIndex(where: {
            $0.kind.isText && $0.status == .running
        }) {
            parts[index].text = output
        } else {
            openTextSegment(
                index: textParts.count, now: now,
                initialText: output
            )
        }
    }

    private static func consumeSeparator(
        _ text: Substring
    ) -> Substring {
        if text.hasPrefix("\n\n") { return text.dropFirst(2) }
        if text.hasPrefix("\n") { return text.dropFirst(1) }
        return text
    }

    // MARK: - 恢复回填

    /// 按事件序整轮重建（断线恢复/续屏）：开闭边界由
    /// 各 append 自行维护，最后文本段保持打开。
    public mutating func restore(
        _ items: [OrderedTurnRestoreItem], now: TimeInterval
    ) {
        reset()
        for item in items {
            switch item {
            case .thinking(let text):
                guard !text.isEmpty else { continue }
                appendThinking(text, now: now)
            case .tool(let card, let interactive):
                appendTool(
                    card: card, interactive: interactive, now: now
                )
            case .text(let index, let text):
                openTextSegment(
                    index: index, now: now, initialText: text
                )
            }
        }
    }

    /// 文本段恢复（半截落盘后重进）：封存段 completed、
    /// 打开段 running，其余部件（思考/工具）原位保留——
    /// 文本部件按段号对位替换，不动其他部件序。
    public mutating func restoreTextSegments(
        sealed: [String], current: String, now: TimeInterval
    ) {
        let wanted = sealed.filter { !$0.isEmpty }
        // 移除既有文本部件，稍后按原文本部件位置回填；
        // 无既有文本时追加到尾（恢复轮常态）
        let firstTextIndex = parts.firstIndex { $0.kind.isText }
        parts.removeAll { $0.kind.isText }
        var rebuilt: [TurnPart] = []
        for (index, text) in wanted.enumerated() {
            rebuilt.append(TurnPart(
                id: makeID(.narration), kind: .narration,
                status: .completed, text: text,
                segmentIndex: index, startedAt: now, endedAt: now
            ))
        }
        if !current.isEmpty {
            rebuilt.append(TurnPart(
                id: makeID(.narration), kind: .narration,
                status: .running, text: current,
                segmentIndex: wanted.count, startedAt: now
            ))
        }
        if let firstTextIndex, firstTextIndex <= parts.count {
            parts.insert(contentsOf: rebuilt, at: firstTextIndex)
        } else {
            parts.append(contentsOf: rebuilt)
        }
    }

    // MARK: - 活动派生与渲染投影

    /// 活动派生（规格层级）：运行中工具优先（在干什么
    /// 比在想什么更实）；正文已上屏为 replying（不成
    /// 行）；滚动标题替思考尾巴；无标题回落最新思考段
    /// 尾巴；再否则相位。settled 恒 none。
    public func activity(
        liveTitle: String? = nil,
        hasPublishedText: Bool = false
    ) -> TurnActivity {
        guard !isSettled else { return .none }
        if let tool = parts.last(where: {
            ($0.kind == .tool || $0.kind == .interactive)
                && $0.status == .running
        }) {
            return .tool(partID: tool.id)
        }
        if hasPublishedText { return .replying }
        if let liveTitle, !liveTitle.isEmpty {
            return .thinking(title: liveTitle)
        }
        for part in parts.reversed() where part.kind == .thinking {
            let collapsed = part.text
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ")
            if !collapsed.isEmpty {
                return .thinking(title: collapsed)
            }
        }
        if parts.contains(where: {
            $0.kind.isText && $0.status == .running
                && !$0.text.isEmpty
        }) {
            return .replying
        }
        return .phase
    }

    /// 渲染投影：直播逐部件成项＋活动行（replying 不
    /// 成行）；落定连续过程部件收 fold、final/interactive
    /// 在折叠外。userExpandedProcess 为用户展开账本值。
    public func renderItems(
        userExpandedProcess: Bool = false,
        liveTitle: String? = nil,
        hasPublishedText: Bool = false
    ) -> [TurnRenderItem] {
        if !isSettled {
            var items: [TurnRenderItem] = parts
                .filter { !($0.kind.isText && $0.text.isEmpty) }
                .map { .part($0) }
            let activity = activity(
                liveTitle: liveTitle,
                hasPublishedText: hasPublishedText
            )
            if activity.rendersAsRow {
                items.append(.activity(activity))
            }
            return items
        }
        var items: [TurnRenderItem] = []
        var processBuffer: [TurnPart] = []
        func flushProcess() {
            guard !processBuffer.isEmpty else { return }
            let hasStep = processBuffer.contains {
                $0.kind == .thinking || $0.kind == .tool
            }
            if hasStep {
                items.append(.processFold(
                    parts: processBuffer,
                    expanded: userExpandedProcess
                ))
            } else {
                // 只有旁白：不制造空过程头，旁白原气泡呈现
                items.append(contentsOf: processBuffer.map { .part($0) })
            }
            processBuffer = []
        }
        for part in parts {
            if part.kind.isProcess {
                processBuffer.append(part)
            } else {
                flushProcess()
                items.append(.part(part))
            }
        }
        flushProcess()
        return items
    }

    /// 过程折叠步数：思考＋工具（旁白是文本不计步）
    public static func processStepCount(
        _ processParts: [TurnPart]
    ) -> Int {
        processParts.filter {
            $0.kind == .thinking || $0.kind == .tool
        }.count
    }

    /// 过程折叠总时长：部件时刻包络跨度，<1 秒不可派生
    public static func processDuration(
        _ processParts: [TurnPart]
    ) -> Double? {
        guard let start = processParts.map(\.startedAt).min(),
              let end = processParts
                .map({ $0.endedAt ?? $0.startedAt }).max(),
              end - start >= 1
        else { return nil }
        return end - start
    }
}
