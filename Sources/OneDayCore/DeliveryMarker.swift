import Foundation

/// 登记交付标记的拆分产出（§146）：正文（摘除
/// 标记行后）＋登记号（出现序、去重）
public struct DeliveryMarkerSplit: Equatable, Sendable {
    public let text: String
    public let deliveryIDs: [String]

    public init(text: String, deliveryIDs: [String]) {
        self.text = text
        self.deliveryIDs = deliveryIDs
    }
}

/// 助手正文里的登记交付标记（§146，登记制 App
/// 半边；规格 delivery-registry-spec-20261111.md
/// §4 消息面契约＋§7 消费契约，用户 2026-11-11
/// 17:14 定调「不要位置，要的是真实的文件」）：
/// 智能体交付文件先经伴生登记端点登记，回执里
/// 的标记 `[[deliver:dlv_<20 位小写十六进制>]]`
/// 独立成行放进回复；App 只认标记、按号向登记
/// 端点取元数据渲染——正文里的裸路径从此只是
/// 文字、永不升格（§129/§136 兜底只管没有标记
/// 的历史消息，与本层不打架：有标记走登记）。
/// 本解析是呈现层的收口（与 §136 MediaMarker
/// 同层、同纪律）：
/// - 形态：整行（允许行首尾空白）恰好是一个标
///   记、号形态合 §4.1 定版正则
///   `\[\[deliver:(dlv_[0-9a-f]{20})\]\]`；
///   号形态合但查无此号的，仍在 App 层落纯文本
///   （规格 §4.2/§7.3：解析权在端点）；
/// - 行内的有效标记同样摘除，保留周围正文。
///   代码围栏内的行按字面保留；
/// - 同号重复出现只取一次（呈现位取首现），与
///   §136 去重口径一致；
/// - 摘行后的正文收拾与 MediaMarker 同法（三连
///   换行压一空行、首尾修剪）；无标记时原文逐
///   字返回，不动存量消息分毫。
///
/// 可见漏出修复（2026-12-02，审计 L5）改判：
/// 号形态不对（位数错/大写/非十六进制/缺括号/
/// 半截）的形似残段，旧口径一律不是标记、按原
/// 文保留——用户直接看到 `[[deliver:dlv_…` 原文
/// （含内部登记号）。改判为整段摘除、不露原文
/// （模型写坏的号本就查无此件，留行只有漏出价
/// 值）。「形似」的判定从严：残段须是机器形态
/// （无空白的串），带空白的人话提及不是残段、
/// 按正文保留；围栏内一律字面保留（同旧口径）。
public enum DeliveryMarker {
    private static let prefix = "[[deliver:"
    private static let suffix = "]]"

    /// 登记号形态判定（规格 §4.1）：`dlv_`＋20
    /// 位小写十六进制；端点签发的号只此一形
    public static func isValidID(_ id: String) -> Bool {
        guard id.hasPrefix("dlv_") else { return false }
        let hex = id.dropFirst(4)
        guard hex.count == 20 else { return false }
        return hex.allSatisfy { "0123456789abcdef".contains($0) }
    }

    /// 标记原文（App 层查无此号时按纯文本原样
    /// 显示用，规格 §7.3——不拼路径、不加工）
    public static func markerText(for id: String) -> String {
        "\(prefix)\(id)\(suffix)"
    }

    public static func split(in text: String) -> DeliveryMarkerSplit {
        guard text.contains(prefix) else {
            return DeliveryMarkerSplit(text: text, deliveryIDs: [])
        }
        var kept: [String] = []
        var ids: [String] = []
        var seen: Set<String> = []
        var inFence = false
        var changed = false
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                inFence.toggle()
                kept.append(line)
                continue
            }
            if !inFence, let id = markerID(in: trimmed) {
                if seen.insert(id).inserted {
                    ids.append(id)
                }
                changed = true
                continue
            }
            if !inFence, isMarkerAttemptLine(trimmed) {
                // 整行是形似标记但号非法：整行摘除
                // （审计 L5 改判）
                changed = true
                continue
            }
            if !inFence, line.contains(prefix) {
                let (cleaned, inlineIDs, removedDebris) =
                    extractInlineMarkers(in: line)
                for id in inlineIDs where seen.insert(id).inserted {
                    ids.append(id)
                }
                if !inlineIDs.isEmpty || removedDebris {
                    changed = true
                }
                if !cleaned.isEmpty {
                    kept.append(cleaned)
                }
                continue
            }
            kept.append(line)
        }
        guard changed else {
            return DeliveryMarkerSplit(text: text, deliveryIDs: [])
        }
        return DeliveryMarkerSplit(
            text: collapseBlankRuns(kept.joined(separator: "\n")),
            deliveryIDs: ids
        )
    }

    /// 整行（已修剪）是否形似标记：以标记前缀起
    /// 头、其后是机器形态残段（见 isMarkerDebris）
    private static func isMarkerAttemptLine(
        _ trimmedLine: String
    ) -> Bool {
        guard trimmedLine.hasPrefix(prefix) else { return false }
        return isMarkerDebris(
            String(trimmedLine.dropFirst(prefix.count))
        )
    }

    /// 形似标记残段的判定：协议号是机器形态——原
    /// 串无空白的串才算残段；带空白的人话提及不
    /// 是残段、按正文保留（不误伤正文）
    private static func isMarkerDebris(_ candidate: String) -> Bool {
        !candidate.isEmpty
            && !candidate.contains(where: { $0.isWhitespace })
    }

    /// 提取行内嵌入的 `[[deliver:dlv_...]]` 标记，并返回摘除标记后的文本；
    /// 形似但非法的残段（坏号/半截）一并摘除（审计 L5 改判，removedDebris 标记）
    private static func extractInlineMarkers(
        in line: String
    ) -> (String, [String], Bool) {
        var result = ""
        var ids: [String] = []
        var removedDebris = false
        var cursor = line.startIndex
        while cursor < line.endIndex {
            guard let start = line.range(
                of: prefix, range: cursor..<line.endIndex
            ) else {
                result.append(contentsOf: line[cursor...])
                break
            }
            guard let end = line.range(
                of: suffix, range: start.upperBound..<line.endIndex
            ) else {
                // 无收尾：半截标记——残段形似才摘到
                // 行尾，人话提及按正文保留
                let rest = String(line[start.upperBound...])
                if isMarkerDebris(rest) {
                    result.append(
                        contentsOf: line[cursor..<start.lowerBound]
                    )
                    removedDebris = true
                } else {
                    result.append(contentsOf: line[cursor...])
                }
                break
            }
            let candidate = String(line[start.upperBound..<end.lowerBound])
            if isValidID(candidate) {
                result.append(contentsOf: line[cursor..<start.lowerBound])
                ids.append(candidate)
                cursor = end.upperBound
            } else if isMarkerDebris(candidate) {
                result.append(contentsOf: line[cursor..<start.lowerBound])
                removedDebris = true
                cursor = end.upperBound
            } else {
                result.append(contentsOf: line[cursor..<start.upperBound])
                cursor = start.upperBound
            }
        }
        let cleaned = result.trimmingCharacters(in: .whitespaces)
        return (cleaned, ids, removedDebris)
    }

    /// 一行（已修剪）是否为可摘的登记标记行：整
    /// 行恰好是 `[[deliver:`＋合形态登记号＋`]]`；
    /// 任一不过回 nil（整行按原文保留）
    private static func markerID(in trimmedLine: String) -> String? {
        guard trimmedLine.hasPrefix(prefix),
              trimmedLine.hasSuffix(suffix)
        else { return nil }
        let id = String(
            trimmedLine.dropFirst(prefix.count).dropLast(suffix.count)
        )
        return isValidID(id) ? id : nil
    }

    /// 摘行后的空行收拾（与 MediaMarker 同法）：
    /// 三连以上换行压成一个空行，首尾空白与换行
    /// 修剪——正文段落结构不因摘行变样
    private static func collapseBlankRuns(_ text: String) -> String {
        var result = text
        while result.contains("\n\n\n") {
            result = result.replacingOccurrences(
                of: "\n\n\n", with: "\n\n"
            )
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
