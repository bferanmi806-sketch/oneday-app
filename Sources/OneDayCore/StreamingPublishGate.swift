import Foundation

/// 流式发布门（§494）：装配器只管精确累积，本门把
/// 累积全文按拍发布为呈现快照。
///
/// 节流口径（2026-11-30 学 OpenBot；2026-12-02
/// 流式体感小修修订两处，见下）：
/// - 本门只做「正文进呈现」的轻节流（护 Markdown
///   重切成本），慢感主责在视图词级 reveal
/// - 32ms 一拍（对齐 OpenBot STREAM_WORD_INTERVAL）
/// - CJK 至多 3 字一拍（2026-12-02 由一字一拍
///   放宽，见 cjkStep）、拉丁遇空格切、单拍 ≤4 字
/// - 积压 ≥600 才跳尾窗（2026-12-02 由 180 抬
///   高，见 charThreshold）；尾窗按时间预算留
///   （见 keepTail），不再写死字数——快模型下
///   不再整段瞬间亮相
/// - 首拍只发首组字，禁止首拍全量甩出
///
/// 不变量：已发布恒为全文前缀；flush 后与全文逐字
/// 相等；非追加形态整门重置后按首拍重发。
public struct StreamingPublishGate: Equatable {
    /// 积压跳尾窗阈值（字）：2026-12-02 流式体感
    /// 小修由 180 抬高到 600——按最慢滴速（CJK
    /// 3 字/拍≈94 字/秒）折算，积压自然排空需
    /// 约 6 秒以上才允许跳，不再动辄整段追上
    public static let charThreshold = 600
    public static let intervalThreshold: TimeInterval = 0.032
    public static let minInterval: TimeInterval = 0.032
    public static let maxStep = 4
    /// CJK 单拍步长（字）：2026-12-02 由 1 放宽
    /// 到 3，尖端滴速约 31→94 字/秒；StreamWord-
    /// Reveal 的 CJK 词步与本值同源对齐（同文件）
    public static let cjkStep = 3
    private static let backlogSkipThreshold = charThreshold
    /// 跳尾窗的时间预算（秒）：跳完保留的未发布
    /// 尾巴按最慢滴速折算本秒数（见 keepTail），
    /// 尖端继续滴约 2 秒、不整段瞬间亮相
    private static let skipTailSeconds: TimeInterval = 2
    /// 保留尾窗（字）：时间预算派生＝最慢滴速
    /// （cjkStep 字/拍）× skipTailSeconds，向上
    /// 取整（现值 3/0.032×2＝187.5→188 字）；
    /// CJK 是最慢口径，拉丁词步滴速更快、同尾
    /// 窗体感只会更短
    private static var keepTail: Int {
        Int(
            (Double(cjkStep) / intervalThreshold
                * skipTailSeconds).rounded(.up)
        )
    }

    /// 当前已发布快照（呈现侧唯一读口）
    public private(set) var publishedText = ""
    /// 已发布拍数（入场计划的批次判读输入）
    public private(set) var publishCount = 0
    /// 最新累积全文
    private var targetText = ""
    /// 上一拍发布时刻（注入时刻系）
    private var lastPublishAt: TimeInterval?

    public init() {}

    /// 是否还有未发布积压
    public var hasUnpublished: Bool {
        publishedText != targetText
    }

    /// 本轮是否已发布过任何快照
    public var hasPublished: Bool { publishCount > 0 }

    /// 喂入最新累积全文并按词级节拍裁定
    @discardableResult
    public mutating func offer(
        _ fullText: String, now: TimeInterval
    ) -> String? {
        if fullText != targetText {
            targetText = fullText
            if !fullText.hasPrefix(publishedText) {
                publishedText = ""
                lastPublishAt = nil
                publishCount = 0
            }
        }
        return publishIfDue(now: now)
    }

    /// 心跳排空积压
    @discardableResult
    public mutating func tick(
        now: TimeInterval
    ) -> String? {
        publishIfDue(now: now)
    }

    /// 终态/边界全量发布（仅落定／半截落盘等边界用；
    /// 活跃流状态口与转录续屏不许走本口）
    @discardableResult
    public mutating func flush() -> String? {
        guard publishedText != targetText else {
            return nil
        }
        publishedText = targetText
        publishCount += 1
        return publishedText
    }

    /// 新一轮流开始时归零
    public mutating func reset() {
        self = StreamingPublishGate()
    }

    // MARK: - OpenBot 词级尾窗推进

    private mutating func publishIfDue(
        now: TimeInterval
    ) -> String? {
        let backlog = targetText.count - publishedText.count
        guard backlog > 0 else { return nil }
        guard let last = lastPublishAt else {
            // 首拍：只推第一组字，立刻有字、不整段甩出
            let start = targetText.startIndex
            let end = nextWordBoundary(from: start, in: targetText)
            return commit(String(targetText[..<end]), now: now)
        }
        let elapsed = now - last
        guard elapsed >= Self.intervalThreshold else { return nil }

        // OpenBot waiting.size > 10 → skip：大段突发
        // 跳到尾窗附近，尖端继续滴、前面瞬间追上
        // （阈值与尾窗口径 2026-12-02 修订，见
        // charThreshold／keepTail 注释）
        if backlog >= Self.backlogSkipThreshold {
            let targetCount = max(
                publishedText.count + Self.maxStep,
                targetText.count - Self.keepTail
            )
            let end = targetText.index(
                targetText.startIndex,
                offsetBy: min(targetCount, targetText.count)
            )
            return commit(String(targetText[..<end]), now: now)
        }

        let startIdx = targetText.index(
            targetText.startIndex, offsetBy: publishedText.count
        )
        let nextIdx = nextWordBoundary(from: startIdx, in: targetText)
        return commit(String(targetText[..<nextIdx]), now: now)
    }

    private func nextWordBoundary(
        from start: String.Index, in text: String
    ) -> String.Index {
        var idx = start
        var stepped = 0
        var cjkStepped = 0
        let limit = min(
            Self.maxStep,
            text.distance(from: start, to: text.endIndex)
        )
        while idx < text.endIndex && stepped < limit {
            let ch = text[idx]
            idx = text.index(after: idx)
            stepped += 1
            if ch.isWhitespace || ch.isNewline {
                break
            }
            // CJK 至多 cjkStep 字一拍（2026-12-02
            // 前为一字一拍）——中文尖端更接近「在写」
            if let scalar = ch.unicodeScalars.first,
               scalar.value >= 0x4E00 && scalar.value <= 0x9FFF {
                cjkStepped += 1
                if cjkStepped >= Self.cjkStep { break }
            }
        }
        return idx
    }

    private mutating func commit(
        _ snapshot: String, now: TimeInterval
    ) -> String {
        publishedText = snapshot
        lastPublishAt = now
        publishCount += 1
        return snapshot
    }
}

// MARK: - StreamWordReveal（学 OpenBot；与门控同文件以免 Tuist 未 regenerate 漏编）

/// 词级揭示状态（学 OpenBot stream-reveal-pool）：
/// 目标全文可先到位，屏幕只推进已揭示前缀。
///
/// - 32ms 节奏由调用方 tick 驱动（与 OpenBot
///   STREAM_WORD_INTERVAL_MS 对齐）
/// - 等待词数 >10 时 skip 到只留 10 词在尖端
///   （对齐 waiting.size > 10 → skip）
/// - CJK 至多 3 字一词（2026-12-02 由一字一词
///   放宽，与发布门 cjkStep 同源对齐：只改门不
///   改本处，reveal 立成新瓶颈、其积压 skip 反
///   制造跳变）；拉丁按空白切词——中文产品优先
///   「尖端在写」体感
public struct StreamWordReveal: Equatable, Sendable {
    public static let intervalMs = 32
    public static let maxWaitingWords = 10

    /// 已完全显形的前缀（呈现侧稳定墨）
    public private(set) var revealed = ""
    /// 最新目标全文
    public private(set) var target = ""

    public init() {}

    public var hasPending: Bool { revealed != target }

    /// 喂入目标全文；非前缀扩展时整段重置
    public mutating func setTarget(_ text: String) {
        if text.hasPrefix(revealed) {
            target = text
        } else {
            revealed = ""
            target = text
        }
        skipBacklogIfNeeded()
    }

    /// 推进一个词；有变化返回 true
    @discardableResult
    public mutating func tick() -> Bool {
        skipBacklogIfNeeded()
        guard revealed != target else { return false }
        let end = nextWordEnd(
            in: target, from: revealed.count
        )
        let next = String(target.prefix(end))
        guard next != revealed else { return false }
        revealed = next
        return true
    }

    /// 终态：立刻对齐目标
    public mutating func flush() {
        revealed = target
    }

    public mutating func reset() {
        self = StreamWordReveal()
    }

    // MARK: - OpenBot skip

    private mutating func skipBacklogIfNeeded() {
        let waiting = wordCount(
            in: target, from: revealed.count
        )
        guard waiting > Self.maxWaitingWords else { return }
        let keepStart = indexLeavingWords(
            Self.maxWaitingWords, in: target
        )
        if keepStart > revealed.count {
            revealed = String(target.prefix(keepStart))
        }
    }

    // MARK: - 分词

    /// 从 `from` 起下一个词结尾的 UTF-16/Character 偏移
    /// （用 String.Index 距离，按 Character 计）
    static func nextWordEnd(
        in text: String, from offset: Int
    ) -> Int {
        guard offset < text.count else { return text.count }
        var idx = text.index(text.startIndex, offsetBy: offset)
        // 先吞前导空白为一词（与 OpenBot `\s+` 段同形）
        if idx < text.endIndex, text[idx].isWhitespace {
            while idx < text.endIndex, text[idx].isWhitespace {
                idx = text.index(after: idx)
            }
            return text.distance(from: text.startIndex, to: idx)
        }
        let first = text[idx]
        idx = text.index(after: idx)
        if isCJK(first) {
            // CJK 一词至多 cjkStep 字（2026-12-02
            // 前为一字一词，与发布门同源对齐）
            var cjkCount = 1
            while idx < text.endIndex,
                  cjkCount < StreamingPublishGate.cjkStep,
                  isCJK(text[idx]) {
                idx = text.index(after: idx)
                cjkCount += 1
            }
            return text.distance(from: text.startIndex, to: idx)
        }
        while idx < text.endIndex {
            let ch = text[idx]
            if ch.isWhitespace || isCJK(ch) { break }
            idx = text.index(after: idx)
        }
        // 拉丁词后随空白并进本词（OpenBot `\s*\S+\s*`）
        while idx < text.endIndex, text[idx].isWhitespace {
            idx = text.index(after: idx)
        }
        return text.distance(from: text.startIndex, to: idx)
    }

    private static func wordCount(
        in text: String, from offset: Int
    ) -> Int {
        var count = 0
        var cursor = offset
        while cursor < text.count {
            let end = nextWordEnd(in: text, from: cursor)
            if end <= cursor { break }
            count += 1
            cursor = end
        }
        return count
    }

    private static func indexLeavingWords(
        _ words: Int, in text: String
    ) -> Int {
        guard words > 0, !text.isEmpty else { return 0 }
        var ends: [Int] = []
        var cursor = 0
        while cursor < text.count {
            let end = nextWordEnd(in: text, from: cursor)
            if end <= cursor { break }
            ends.append(end)
            cursor = end
        }
        guard ends.count > words else { return 0 }
        return ends[ends.count - words - 1]
    }

    private func nextWordEnd(
        in text: String, from offset: Int
    ) -> Int {
        Self.nextWordEnd(in: text, from: offset)
    }

    private func wordCount(
        in text: String, from offset: Int
    ) -> Int {
        Self.wordCount(in: text, from: offset)
    }

    private func indexLeavingWords(
        _ words: Int, in text: String
    ) -> Int {
        Self.indexLeavingWords(words, in: text)
    }

    private static func isCJK(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first else {
            return false
        }
        return scalar.value >= 0x4E00 && scalar.value <= 0x9FFF
    }
}
