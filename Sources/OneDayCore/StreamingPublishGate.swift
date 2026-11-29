import Foundation

/// 流式发布门（§494）：装配器只管精确累积，本门把
/// 累积全文按拍发布为呈现快照。
///
/// 节流口径（2026-11-30 对标 OpenBot stream-reveal-
/// pool 实测）：
/// - OpenBot：32ms 起一词淡入、尾窗最多 14 词、等
///   待队列 >10 才 skip；观感是「尖端在写、前面已稳」
/// - 本门无词级淡入层，用更慢的字级推进补同等体感：
///   48ms 一拍、CJK 两字一拍、单拍 ≤6 字
/// - 积压 ≥96 才跳尾窗（留 40 字继续滴），避免大段
///   SSE 一到就整坨上屏
/// - 首拍只发首词／首组字（首字延迟 ≤1 拍），不再
///   「首拍全量」——那是感觉「很快」的主因
///
/// 不变量：已发布恒为全文前缀；flush 后与全文逐字
/// 相等；非追加形态整门重置后按首拍重发。
public struct StreamingPublishGate: Equatable {
    public static let charThreshold = 96
    public static let intervalThreshold: TimeInterval = 0.048
    public static let minInterval: TimeInterval = 0.048
    public static let maxStep = 6
    private static let backlogSkipThreshold = 96
    private static let keepTail = 40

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

    /// 终态/边界全量发布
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
            // CJK 两字一拍——比三字更接近 OpenBot 词感
            if let scalar = ch.unicodeScalars.first,
               scalar.value >= 0x4E00 && scalar.value <= 0x9FFF,
               stepped >= 2 {
                break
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
