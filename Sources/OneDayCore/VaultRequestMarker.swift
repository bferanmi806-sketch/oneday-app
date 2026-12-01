import Foundation

/// 凭据请求标记的拆分产出：正文（摘除标记行后）＋请求号/自包含载荷（出现序、去重）
public struct VaultRequestMarkerSplit: Equatable, Sendable {
    public let text: String
    public let requestIDs: [String]

    public init(text: String, requestIDs: [String]) {
        self.text = text
        self.requestIDs = requestIDs
    }
}

/// 纯原生自包含凭据请求载荷（JSON 形态：`[[vreq:{"service":"GitHub","domain":"github.com","fields":["username","password"]}]]`）
public struct VaultInlinePayload: Codable, Equatable, Sendable {
    public let id: String?
    public let service: String
    public let domain: String?
    public let reason: String?
    public let fields: [String]?
    public let envPrefix: String?

    enum CodingKeys: String, CodingKey {
        case id, service, domain, reason, fields
        case envPrefix = "env_prefix"
    }
}

/// 助手正文里的凭据请求标记（纯原生 Hermes 密码卡协议）：
/// 支持两种形态：
/// 1. 纯原生自包含 JSON 标记：`[[vreq:{"service":"GitHub","domain":"github.com","fields":["username","password"]}]]`
///    无需任何伴生服务端接口，App 直接解析 JSON 弹出「安全存储」密码卡并直写原生 `PUT /api/env`；
/// 2. 兼容旧版请求号：`[[vreq:vreq_<24 位 URL-safe>]]` 或服务简写 `[[vreq:SERVICE_NAME]]`。
///
/// 可见漏出修复（2026-12-02，审计 L5）改判：形
/// 似标记但非法的残段（坏号/坏 JSON/半截），旧
/// 口径按原文保留——用户直接看到 `[[vreq:…` 原
/// 文。改判为整段摘除、不露原文。「形似」判定
/// 从严：残段须是机器形态（原串无空白，或以
/// `{` 起头的 JSON 载荷形），带空白的人话提及
/// 不是残段、按正文保留；代码围栏内一律字面
/// 保留（同旧口径）。
public enum VaultRequestMarker {
    private static let prefix = "[[vreq:"
    private static let suffix = "]]"

    /// 解析自包含 JSON 载荷（非 JSON 返回 nil）
    public static func parseInlinePayload(_ raw: String) -> VaultInlinePayload? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"), trimmed.hasSuffix("}"),
              let data = trimmed.data(using: .utf8)
        else { return nil }
        return try? JSONDecoder().decode(VaultInlinePayload.self, from: data)
    }

    /// 请求号/载荷形态判定：
    /// - 自包含 JSON 对象 `{...}`（必须能解出 `service`）
    /// - 兼容旧号 `vreq_` + 24 位 URL-safe 字符 `[A-Za-z0-9_-]`
    public static func isValidID(_ id: String) -> Bool {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{"), trimmed.hasSuffix("}") {
            return parseInlinePayload(trimmed) != nil
        }
        guard trimmed.hasPrefix("vreq_") else { return false }
        let token = trimmed.dropFirst(5)
        guard token.count == 24 else { return false }
        let allowed = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-"
        return token.allSatisfy { allowed.contains($0) }
    }

    /// 标记原文（App 层查无此号时按纯文本原样显示用）
    public static func markerText(for id: String) -> String {
        "\(prefix)\(id)\(suffix)"
    }

    public static func split(in text: String) -> VaultRequestMarkerSplit {
        guard text.contains(prefix) else {
            return VaultRequestMarkerSplit(text: text, requestIDs: [])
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
                // 整行是形似标记但非法：整行摘除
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
            return VaultRequestMarkerSplit(text: text, requestIDs: [])
        }
        return VaultRequestMarkerSplit(
            text: collapseBlankRuns(kept.joined(separator: "\n")),
            requestIDs: ids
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

    /// 形似标记残段的判定：协议号/载荷是机器形态
    /// ——原串无空白的串，或以 `{` 起头的 JSON 载
    /// 荷形（JSON 内部可含空白）；带空白的人话提
    /// 及不是残段、按正文保留（不误伤正文）
    private static func isMarkerDebris(_ candidate: String) -> Bool {
        if candidate.trimmingCharacters(in: .whitespaces)
            .hasPrefix("{") {
            return true
        }
        return !candidate.isEmpty
            && !candidate.contains(where: { $0.isWhitespace })
    }

    /// 提取行内嵌入的 `[[vreq:...]]` 标记，并返回摘除标记后的文本；
    /// 形似但非法的残段（坏号/坏 JSON/半截）一并摘除（审计 L5 改判，removedDebris 标记）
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

    private static func markerID(in trimmedLine: String) -> String? {
        guard trimmedLine.hasPrefix(prefix),
              trimmedLine.hasSuffix(suffix)
        else { return nil }
        let id = String(
            trimmedLine.dropFirst(prefix.count).dropLast(suffix.count)
        )
        return isValidID(id) ? id : nil
    }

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
