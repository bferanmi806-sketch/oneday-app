import Foundation

/// 一轮一组（2026-12-02 同轮去重＋组间距包，用户
/// 亲点）：同一轮里 AI 的多条气泡是一个整体——内
/// 容不许累积重复、间距不许按轮与轮的大间距摆。
/// 本文件收两件纯判定（呈现/量测/对账只许读这里、
/// 不许各写一份）：
/// ①相邻行距判定 ChatRowGrouping：同组小距、跨轮
/// 大距；②存量累积重复收敛判定 CumulativeEntry-
/// Converger：已落盘的「前条全文＋续写」快照链在
/// 对账时收敛——判定只认身份与逐字前缀链，不认
/// 模糊相似。

// MARK: - 相邻行距判定

/// 行距两档：group＝同轮同组（iMessage/微信同组
/// 气泡量级），turn＝轮与轮之间（用户↔AI、跨
/// run、组被打断）
public enum ChatRowGapKind: Equatable, Sendable {
    case group
    case turn
}

/// 行距判定输入（一行的分组相关事实，值快照）：
/// 只有普通发言气泡（user/assistant 正文条目）能
/// 成组；工具卡/锚定行（回响/审批/留痕）/空正文
/// 都不是气泡、不成组；带时间分界的行自成一段、
/// 不与前行成组
public struct ChatRowGapInput: Equatable, Sendable {
    public let role: String
    public let isPlainBubble: Bool
    public let hasDivider: Bool

    public init(
        role: String, isPlainBubble: Bool,
        hasDivider: Bool
    ) {
        self.role = role
        self.isPlainBubble = isPlainBubble
        self.hasDivider = hasDivider
    }
}

public enum ChatRowGrouping {
    /// 本行与其**紧邻上一行**的间距档：两行都是
    /// 同角色普通气泡、本行无分界 → 同组小距；其
    /// 余一切情形（首行、角色交替、上一行不是气
    /// 泡、本行带分界）→ 跨轮大距。用户连发多条
    /// 同理成组（用户侧同病同修口径）
    public static func gapKind(
        previous: ChatRowGapInput?,
        current: ChatRowGapInput
    ) -> ChatRowGapKind {
        guard let previous,
              current.isPlainBubble,
              previous.isPlainBubble,
              !current.hasDivider,
              current.role == previous.role,
              current.role == "assistant"
                || current.role == "user"
        else { return .turn }
        return .group
    }
}

// MARK: - 存量累积重复收敛判定

/// 条目事实（收敛判定输入，值快照）：pinned＝已
/// 钉服务端行 id（服务端真源在位、身份确凿）；锚
/// 定行与工具卡不进收敛面
public struct ConvergeEntryFact: Equatable, Sendable {
    public let role: String
    public let content: String
    public let isPinned: Bool
    public let isAnchored: Bool
    public let hasToolCard: Bool

    public init(
        role: String, content: String, isPinned: Bool,
        isAnchored: Bool, hasToolCard: Bool
    ) {
        self.role = role
        self.content = content
        self.isPinned = isPinned
        self.isAnchored = isAnchored
        self.hasToolCard = hasToolCard
    }

    /// 可收敛面：assistant 正文条目（非锚定、无卡、
    /// 正文非空）——user 条目与一切结构行永不收敛
    var isConvergeableAssistant: Bool {
        role == "assistant" && !isAnchored && !hasToolCard
            && !content.trimmingCharacters(
                in: .whitespacesAndNewlines
            ).isEmpty
    }
}

public enum CumulativeEntryConverger {
    /// 存量累积重复的删除集（下标对输入序）：产生
    /// 环是流式期累积快照被逐拍晋级成条——同一分
    /// 段的快照链只许留最终版。两条规则，身份优先、
    /// 前缀链兜底（简报口径：判定靠身份；身份缺失
    /// 时前缀链＋同轮＋相邻三条件同立才许动）：
    ///
    /// R2 快照取代：同轮内相邻的两条可收敛助手条
    /// 目 A（前）→B（后），A 未钉桩且 A 正文是 B
    /// 正文的逐字前缀（含全等——同文重晋级）→ 删
    /// A、留 B（后到快照更完整）。A 已钉桩＝服务
    /// 端真行在位，永不删（B 若是累积赝品归 R1）。
    /// 链式生效：A 删后其前一条与 B 继续按此判定，
    /// 整链收敛到最长一条。
    ///
    /// R1 拼接覆盖：B 未钉桩，且 B 正文恰等于其紧
    /// 邻在前的 ≥2 条可收敛助手条目正文的顺序拼接
    /// （分隔 "" 或 "\n\n" 两口径任一成立）→ B 是
    /// 已有兄弟行的累积重述，删 B、兄弟行留存。
    ///
    /// 轮界＝user 条目：跨 user 的前缀关系一律不
    /// 认（那是两轮、可能是真实复述）。两条真实的
    /// 连续不同消息（正文互不为前缀、拼接也不等）
    /// 永不命中——钉测在案。
    public static func indicesToDelete(
        _ entries: [ConvergeEntryFact]
    ) -> Set<Int> {
        var deleted: Set<Int> = []
        // 轮段切分：user 条目为界（界本身不参与）
        var spans: [[Int]] = []
        var span: [Int] = []
        for (index, entry) in entries.enumerated() {
            if entry.role == "user" {
                spans.append(span)
                span = []
            } else {
                span.append(index)
            }
        }
        spans.append(span)

        for span in spans {
            // 段内可收敛助手条目的下标序（工具卡/
            // 锚定行夹在中间不打断文本链关系——链
            // 认的是正文流，不是行位紧贴）
            let chain = span.filter {
                entries[$0].isConvergeableAssistant
            }
            guard chain.count > 1 else { continue }
            let texts = chain.map {
                entries[$0].content.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
            }
            // R2：左→右扫，维护「当前留存的前一条」
            // ——前一条未钉桩且是后一条的前缀（含全
            // 等）即删前一条、后一条顶上继续比
            var survivorPos = 0
            for pos in 1..<chain.count {
                let prev = survivorPos
                if deleted.contains(chain[pos]) {
                    continue
                }
                if !entries[chain[prev]].isPinned,
                   texts[pos].hasPrefix(texts[prev]) {
                    deleted.insert(chain[prev])
                    survivorPos = pos
                } else {
                    survivorPos = pos
                }
            }
            // R1：未钉桩条目恰等于紧邻在前 ≥2 条
            // （未被删者）正文拼接 → 删之
            for pos in chain.indices {
                let index = chain[pos]
                if deleted.contains(index)
                    || entries[index].isPinned {
                    continue
                }
                let target = texts[pos]
                for separator in ["", "\n\n"] {
                    var combined = ""
                    var covered = false
                    var back = pos - 1
                    var count = 0
                    while back >= 0 {
                        if deleted.contains(chain[back]) {
                            back -= 1
                            continue
                        }
                        combined = texts[back]
                            + (combined.isEmpty
                                ? "" : separator + combined)
                        count += 1
                        if count >= 2, combined == target {
                            covered = true
                            break
                        }
                        if combined.count >= target.count {
                            break
                        }
                        back -= 1
                    }
                    if covered {
                        deleted.insert(index)
                        break
                    }
                }
            }
        }
        return deleted
    }
}
