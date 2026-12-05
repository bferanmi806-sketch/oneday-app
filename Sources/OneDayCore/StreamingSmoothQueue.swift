import Foundation

/// 流式单一匀速平滑队列（2026-12-04 阶段一换代：去
/// 固定限速，改滞后预算制）。
///
/// 旧制的问题：rate ＝ min(600, 50 ＋ 0.6×积压)——生成
/// 慢于 50 字/秒时积压归零、尖端实时；生成快于 50
/// 字/秒时积压收敛到 (g−50)/0.6，千字回复积压可达
/// 数百字，屏幕永远慢半拍；服务端一次倾倒大段时要
/// 按 600 字/秒爬完，观感就是「回复很慢」。
///
/// 新制只答一个问题：屏幕上的字比已收到的字**晚多
/// 久**。队列记住积压里最早那一字的到达时刻 T0，
/// 允许的滞后 L ＝ targetLagSeconds（0.3 秒）就是那
/// 一字的显示截止。任一时刻的速率取
///
///   rate ＝ max(smoothRatePerSecond,
///               backlog / (T0 ＋ L − now))
///
/// 积压小、且尚未逼近截止 → 平滑档 60 字/秒的匀速
/// 逐字；积压大 → 分母变小、速率自动抬升，把积压
/// 按剩余窗口均摊排空（B(t) 随剩余时间线性收敛，
/// 恰在截止时刻归零，不是永远追不上的指数衰减）。
/// 连续生成 g 字/秒时稳态积压 ≈ 0.15×g、滞后 ≈ L/2；
/// 服务端一次倾倒 N 字时 N 字恰在 L 内显完；回复结
/// 束（不再来新字）时最后一字必在到达后 L 内显完。
///
/// 封段 drain 另立截止（beginDrain 后 L 内排空），排
/// 空前调用方不许晋级（App 侧 pendingSeal 等本口
/// hasUnpublished 转假）。
///
/// 步进口径：预算制——每拍 budget += rate × dt（dt 钳
/// [0, 0.1] 秒防挂起恢复后暴冲），按词界消费（CJK 一
/// 字、空白一串、拉丁一词含尾随空白各为一单元，永
/// 不切开拉丁词；超长单元按字消费）。积压为零时预
/// 算清零，不许闲置囤积后暴吐。
///
/// 不变量（§494 平移，全部保留）：已显恒为目标前
/// 缀；快照序列单调；flush 后与目标逐字相等；非前
/// 缀目标整队自重置后按首拍重发。队列只调速不调
/// 内容：不丢字、不改序、不改字。
public struct StreamingSmoothQueue: Equatable {
    /// 平滑档速率（字/秒）：积压不逼近截止时的匀
    /// 速，≈ 每 32ms 两字，肉眼为逐字
    public static let smoothRatePerSecond: Double = 60
    /// 允许的显示滞后（秒）：积压里最早那一字的
    /// 显示截止 ＝ 到达时刻 ＋ 本值。
    /// 2026-12-04 二修：由 0.3 抬到 0.9——0.3 秒的
    /// 预算会把服务端每一批增量都压成一瞬之内甩完，
    /// 观感是「一坨一坨」而不是流。滞后预算只负责
    /// 「不许无限拖」，不负责「必须立刻追平」
    public static let targetLagSeconds: Double = 0.9
    /// 流式期追赶速率上限（字/秒）：真正的观感阀门。
    /// 旧值 6000 ＝ 不设限，而滞后预算在 0.3 秒后永久
    /// 处于「已过期」状态，rate 恒触顶——那才是「一坨」
    /// 的定因。现在即使预算过期，也只按人眼可读的
    /// 240 字/秒摊开出字；只有终态 drain 才放开
    /// 2026-12-06：240 → 1500。旧上限低于常见模型生成
    /// 速率，积压只增不减、越到后面越慢；摊开出字的观
    /// 感改由 targetLagSeconds 的滞后窗口负责
    public static let maxRatePerSecond: Double = 1500
    /// 封段 drain 速率上限（字/秒）
    public static let drainRateCapPerSecond: Double = 6000
    /// 封段 drain 目标排空时长（秒）
    public static let drainTargetSeconds: Double = 0.3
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
    /// 积压里最早那一字的到达时刻（滞后预算的起
    /// 点）；积压排空即清，下一段新文本从当前时刻
    /// 重新起算
    private var oldestUnpublishedAt: TimeInterval?
    /// 封段 drain 的排空截止时刻；beginDrain 后首拍
    /// 落地
    private var drainDeadline: TimeInterval?
    /// 句读微停顿的解除时刻
    private var pauseUntil: TimeInterval?

    /// 句读微停顿只在「几乎追平」时生效：积压超过
    /// 本值一律不停（停顿会把只剩几十字的窗口吃
    /// 掉，反而制造新的滞后）
    private static let pauseBacklogLimit = 8

    private static func pause(after ch: Character) -> TimeInterval? {
        if "。！？.!?…".contains(ch) { return 0.10 }
        if "，；：,;:" .contains(ch) { return 0.05 }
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
            if fullText.hasPrefix(publishedText) {
                targetText = fullText
            } else {
                // 非前缀（重试/纠偏/换段）：整队自重置，
                // 从空重发——旧已显一字不留在屏上
                targetText = fullText
                publishedText = ""
                lastTickAt = nil
                publishCount = 0
                budget = 0
                isDraining = false
                drainDeadline = nil
                pauseUntil = nil
                oldestUnpublishedAt = nil
            }
            // 积压从零起算：这一字就是滞后预算的起点
            if publishedText.count < targetText.count,
               oldestUnpublishedAt == nil {
                oldestUnpublishedAt = now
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

    /// 封段收尾：进 drain 模式——截止时刻按首拍
    /// now ＋ drainTargetSeconds 落地，余量在窗口内
    /// 均摊显尽；排空前调用方不许晋级
    public mutating func beginDrain() {
        guard hasUnpublished else { return }
        pauseUntil = nil
        isDraining = true
        drainDeadline = nil
    }

    /// 终态/落定全量对齐（仅终态拍、断流落盘拍
    /// 与封段硬截止兜底用；活跃流不许走本口）
    @discardableResult
    public mutating func flush() -> String? {
        pauseUntil = nil
        oldestUnpublishedAt = nil
        drainDeadline = nil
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

    // MARK: - 速率

    /// 当前积压、当前时刻下的出队速率（字/秒）。
    /// 平滑档与滞后截止取大：没逼近截止就匀速，逼近
    /// 就按剩余窗口均摊——B(t) 线性收敛，恰在截止
    /// 时刻归零。
    public func publishRate(
        backlog: Int, now: TimeInterval
    ) -> Double {
        let deadline: TimeInterval?
        let cap: Double
        if isDraining {
            deadline = drainDeadline
                ?? (now + Self.drainTargetSeconds)
            cap = Self.drainRateCapPerSecond
        } else {
            deadline = oldestUnpublishedAt
                .map { $0 + Self.targetLagSeconds }
            cap = Self.maxRatePerSecond
        }
        guard let deadline else {
            return Self.smoothRatePerSecond
        }
        // 已过截止：按一帧窗口全速追赶，绝不返回负速率
        let remaining = max(
            deadline - now, 1.0 / 60.0
        )
        let needed = Double(max(backlog, 0)) / remaining
        return min(cap, max(Self.smoothRatePerSecond, needed))
    }

    private mutating func advance(
        now: TimeInterval
    ) -> String? {
        let backlog = targetText.count - publishedText.count
        guard backlog > 0 else {
            // 饿死态：预算清零、时刻锚更新、滞后起
            // 点清空——下一段新文本从到达时刻重新起
            // 算，不继承闲置时长
            budget = 0
            lastTickAt = now
            oldestUnpublishedAt = nil
            isDraining = false
            drainDeadline = nil
            return nil
        }
        if isDraining, drainDeadline == nil {
            drainDeadline = now + Self.drainTargetSeconds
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
            notePunctuation(
                in: targetText.prefix(end),
                backlog: backlog, now: now
            )
            return commit(String(targetText.prefix(end)))
        }
        let dt = min(
            max(now - last, 0), Self.maxTickInterval
        )
        lastTickAt = now
        let rate = publishRate(backlog: backlog, now: now)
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
                    notePunctuation(
                        in: targetText
                            .dropFirst(unitStart)
                            .prefix(unitLength),
                        backlog: backlog, now: now
                    )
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

    private mutating func notePunctuation(
        in unit: Substring, backlog: Int, now: TimeInterval
    ) {
        guard backlog <= Self.pauseBacklogLimit, !isDraining,
              let last = unit.last(where: {
                  !$0.isWhitespace && !"”’）)]}".contains($0)
              }),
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
            drainDeadline = nil
            oldestUnpublishedAt = nil
            budget = 0
        }
        return snapshot
    }

    // MARK: - 分词（平移自退役 StreamWordReveal：
    // CJK 一字一单元、空白一串一单元、拉丁一词
    // 含尾随空白各为一单元）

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
