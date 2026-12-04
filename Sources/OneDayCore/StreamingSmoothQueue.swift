import Foundation

/// 流式单一匀速平滑队列（2026-12-02 立项换代，
/// 设计见 streaming-smooth-queue-design-20261202）：
/// 取代「发布门 StreamingPublishGate ＋ 词级
/// reveal StreamWordReveal」双门串联——旧制两门
/// 各自节流、各自跳变（发布门积压 ≥180 跳尾窗、
/// reveal 积压 >10 词 skip、封段整段晋级），屏
/// 幕上的「一坨」是三门跳变的叠加。本队列把
/// 「正文显到哪」收敛为单一裁定：已显恒为目标
/// 全文前缀，推进速率是积压水位的连续函数——
/// 增量无论怎样突发到达，屏幕都匀速吐字，无
/// 跳窗、无 skip、无第二条队列。
///
/// 速率口径：
/// - 基础 50 字/秒（旧双门有效约 31 字/秒且慢于
///   快模型生成、积压成常态，故上调为下限）
/// - rate ＝ min(600, 50 ＋ 0.6 × 积压字数)：
///   生成 g 字/秒时积压收敛 (g−50)/0.6，生成不
///   超基础速率时积压归零、尖端即实况
/// - 封段 drain：rate ＝ min(1500, max(600,
///   积压/0.35))，目标 0.35 秒内排空（App 侧另
///   有 0.8 秒硬截止兜底），排空前不晋级
///
/// 步进口径：预算制——每拍 budget += rate × dt
/// （dt 钳 [0, 0.1] 秒防挂起恢复后暴冲），按词
/// 界消费（CJK 一字、空白一串、拉丁一词含尾随
/// 空白各为一单元，永不切开拉丁词；超长单元
/// 按字消费）。积压为零时预算清零，不许闲置
/// 囤积后暴吐。
///
/// 不变量（§494 平移）：已显恒为目标前缀；快
/// 照序列单调；flush 后与目标逐字相等；非前
/// 缀目标整队自重置后按首拍重发。队列只调速
/// 不调内容：不丢字、不改序、不改字。
public struct StreamingSmoothQueue: Equatable {
    /// 基础出队速率（字/秒）
    public static let baseRatePerSecond: Double = 50
    /// 常规追赶速率上限（字/秒）
    public static let maxRatePerSecond: Double = 600
    /// 积压每多一字、速率多加（字/秒 per 字）
    public static let catchUpPerBacklogChar: Double = 0.6
    /// 封段 drain 速率上限（字/秒）
    public static let drainRateCapPerSecond: Double = 1500
    /// 封段 drain 目标排空时长（秒）
    public static let drainTargetSeconds: Double = 0.35
    /// 单拍时刻差钳顶（秒）：挂起/断流恢复后首
    /// 拍不许按真实间隔暴吐
    public static let maxTickInterval: Double = 0.1
    /// 首拍释放上限（字）：病理长首词不许整段甩出
    public static let firstReleaseCap = 24
    /// 原子单元上限（字）：超此长度的单元（无空
    /// 白长串）按字消费，不许整单元憋住或整吞
    public static let maxAtomicUnit = 32
    /// 预算结转上限（字）：够买最长原子单元即可，
    /// 多余不囤
    public static let budgetCarryCap: Double = 40

    /// 当前已显快照（呈现侧唯一读口）
    public private(set) var publishedText = ""
    /// 已发布拍数（入场计划的批次判读输入）
    public private(set) var publishCount = 0
    /// 是否处于封段 drain（排空即自动退出）
    public private(set) var isDraining = false
    /// 最新累积全文（当前打开段）
    private var targetText = ""
    /// 上一拍时刻（注入时刻系）
    private var lastTickAt: TimeInterval?
    /// 未消费的出队预算（字，可带小数结转）
    private var budget: Double = 0

    private var pauseUntil: TimeInterval?
    private static let pauseBacklogLimit = 48

    private static func pause(after ch: Character) -> TimeInterval? {
        if "。！？.!?…".contains(ch) { return 0.10 }
        if "，；：,;:".contains(ch) { return 0.05 }
        return nil
    }

    public init() {}

    /// 是否还有未显积压
    public var hasUnpublished: Bool {
        publishedText != targetText
    }

    /// 本轮是否已发布过任何快照
    public var hasPublished: Bool { publishCount > 0 }

    /// 喂入最新累积全文并按当前拍裁定推进
    @discardableResult
    public mutating func offer(
        _ fullText: String, now: TimeInterval
    ) -> String? {
        if fullText != targetText {
            targetText = fullText
            if !fullText.hasPrefix(publishedText) {
                pauseUntil = nil
                publishedText = ""
                lastTickAt = nil
                publishCount = 0
                budget = 0
                isDraining = false
            }
        }
        return advance(now: now)
    }

    /// 心跳拍：无新入队时按速率继续排空积压
    @discardableResult
    public mutating func tick(
        now: TimeInterval
    ) -> String? {
        advance(now: now)
    }

    /// 封段收尾：进 drain 模式——速率切到排空
    /// 档，目标在 drainTargetSeconds 内显尽本
    /// 段；排空前调用方不许晋级（App 侧持
    /// pendingSeal 等本口 hasUnpublished 转假）
    public mutating func beginDrain() {
        guard hasUnpublished else { return }
        pauseUntil = nil
        isDraining = true
    }

    /// 终态/落定全量对齐（仅终态拍、断流落盘拍
    /// 与封段硬截止兜底用；活跃流不许走本口）
    @discardableResult
    public mutating func flush() -> String? {
        pauseUntil = nil
        guard publishedText != targetText else {
            return nil
        }
        publishedText = targetText
        isDraining = false
        budget = 0
        publishCount += 1
        return publishedText
    }

    /// 新一轮流开始时归零
    public mutating func reset() {
        self = StreamingSmoothQueue()
    }

    // MARK: - 速率与推进

    /// 当前积压下的出队速率（字/秒）
    public func currentRate(backlog: Int) -> Double {
        if isDraining {
            return min(
                Self.drainRateCapPerSecond,
                max(
                    Self.maxRatePerSecond,
                    Double(backlog) / Self.drainTargetSeconds
                )
            )
        }
        return min(
            Self.maxRatePerSecond,
            Self.baseRatePerSecond
                + Self.catchUpPerBacklogChar * Double(backlog)
        )
    }

    private mutating func advance(
        now: TimeInterval
    ) -> String? {
        let backlog = targetText.count - publishedText.count
        guard backlog > 0 else {
            // 饿死态：预算清零、时刻锚更新——下一
            // 段新文本从基础速率起步，不继承闲置
            budget = 0
            lastTickAt = now
            if isDraining { isDraining = false }
            return nil
        }
        var elapsedFrom = lastTickAt
        if let deadline = pauseUntil {
            if backlog <= Self.pauseBacklogLimit && !isDraining {
                if now < deadline {
                    lastTickAt = now
                    return nil
                }
                elapsedFrom = max(elapsedFrom ?? deadline, deadline)
            }
            pauseUntil = nil
        }
        guard let last = elapsedFrom else {
            // 首拍：只释放第一个词单元，立刻有字、
            // 不整段甩出（§494 旧钉规矩平移）
            lastTickAt = now
            let unitEnd = Self.nextUnitEnd(
                in: targetText, from: 0
            )
            let end = min(
                unitEnd, Self.firstReleaseCap, targetText.count
            )
            guard end > 0 else { return nil }
            notePunctuation(in: targetText.prefix(end), backlog: backlog, now: now)
            return commit(String(targetText.prefix(end)))
        }
        let dt = min(
            max(now - last, 0), Self.maxTickInterval
        )
        lastTickAt = now
        let rate = currentRate(backlog: backlog)
        budget = min(
            budget + rate * dt,
            Self.budgetCarryCap + rate * dt
        )
        let start = publishedText.count
        var end = start
        var remaining = budget
        while end < targetText.count {
            let unitEnd = Self.nextUnitEnd(
                in: targetText, from: end
            )
            let unitLength = unitEnd - end
            if unitLength <= 0 { break }
            if unitLength <= Self.maxAtomicUnit {
                guard Double(unitLength) <= remaining
                else { break }
                let unitStart = end
                end = unitEnd
                remaining -= Double(unitLength)
                if backlog <= Self.pauseBacklogLimit && !isDraining {
                    notePunctuation(in: targetText.dropFirst(unitStart).prefix(unitLength), backlog: backlog, now: now)
                    if pauseUntil != nil { remaining = 0; break }
                }
            } else {
                // 超长单元按字消费：预算够多少走多少
                let take = min(unitLength, Int(remaining))
                guard take > 0 else { break }
                end += take
                remaining -= Double(take)
                break
            }
        }
        guard end > start else { return nil }
        budget = remaining
        return commit(String(targetText.prefix(end)))
    }

    private mutating func notePunctuation(in unit: Substring, backlog: Int, now: TimeInterval) {
        guard backlog <= Self.pauseBacklogLimit, !isDraining,
              let last = unit.last(where: { !$0.isWhitespace && !"”’）)]}".contains($0) }),
              let duration = Self.pause(after: last) else { return }
        pauseUntil = now + duration
    }

    private mutating func commit(
        _ snapshot: String
    ) -> String {
        publishedText = snapshot
        publishCount += 1
        if publishedText == targetText {
            isDraining = false
            budget = 0
        }
        return snapshot
    }

    // MARK: - 分词（平移自退役 StreamWordReveal：
    // CJK 一字一单元、空白一串一单元、拉丁一词
    // 含尾随空白一单元）

    /// 从 `from`（Character 偏移）起下一个单元的
    /// 结尾偏移
    static func nextUnitEnd(
        in text: String, from offset: Int
    ) -> Int {
        guard offset < text.count else { return text.count }
        var idx = text.index(
            text.startIndex, offsetBy: offset
        )
        // 先吞前导空白为一单元（与 OpenBot `\s+` 段同形）
        if idx < text.endIndex, text[idx].isWhitespace {
            while idx < text.endIndex, text[idx].isWhitespace {
                idx = text.index(after: idx)
            }
            return text.distance(
                from: text.startIndex, to: idx
            )
        }
        let first = text[idx]
        idx = text.index(after: idx)
        if isCJK(first) || "，。！？；：".contains(first) {
            return text.distance(
                from: text.startIndex, to: idx
            )
        }
        while idx < text.endIndex {
            let ch = text[idx]
            if ch.isWhitespace || isCJK(ch) || "，。！？；：".contains(ch) { break }
            idx = text.index(after: idx)
        }
        // 拉丁词后随空白并进本单元
        while idx < text.endIndex, text[idx].isWhitespace {
            idx = text.index(after: idx)
        }
        return text.distance(from: text.startIndex, to: idx)
    }

    private static func isCJK(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first else {
            return false
        }
        return scalar.value >= 0x4E00
            && scalar.value <= 0x9FFF
    }
}
