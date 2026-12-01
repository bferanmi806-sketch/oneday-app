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
                continue
            }
            if !inFence, line.contains(prefix) {
                let (cleaned, inlineIDs) = extractInlineMarkers(in: line)
                for id in inlineIDs where seen.insert(id).inserted {
                    ids.append(id)
                }
                if !cleaned.isEmpty {
                    kept.append(cleaned)
                }
                continue
            }
            kept.append(line)
        }
        guard !ids.isEmpty else {
            return VaultRequestMarkerSplit(text: text, requestIDs: [])
        }
        return VaultRequestMarkerSplit(
            text: collapseBlankRuns(kept.joined(separator: "\n")),
            requestIDs: ids
        )
    }

    private static func extractInlineMarkers(
        in line: String
    ) -> (String, [String]) {
        var result = ""
        var ids: [String] = []
        var cursor = line.startIndex
        while cursor < line.endIndex {
            guard let start = line.range(
                of: prefix, range: cursor..<line.endIndex
            ),
            let end = line.range(
                of: suffix, range: start.upperBound..<line.endIndex
            ) else {
                result.append(contentsOf: line[cursor...])
                break
            }
            let candidate = String(line[start.upperBound..<end.lowerBound])
            if isValidID(candidate) {
                result.append(contentsOf: line[cursor..<start.lowerBound])
                ids.append(candidate)
                cursor = end.upperBound
            } else {
                result.append(contentsOf: line[cursor..<start.upperBound])
                cursor = start.upperBound
            }
        }
        let cleaned = result.trimmingCharacters(in: .whitespaces)
        return (cleaned, ids)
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
