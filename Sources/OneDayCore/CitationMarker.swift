import Foundation

/// 模型引用标注剥离（2026-12-02，用户真机截图
/// 报障）：带搜索的中转模型在正文里夹引用标注，
/// 以 Unicode 私有区字符定界——
/// `〈E200〉cite〈E202〉turn2search0〈E202〉turn2search4〈E201〉`
/// （E200 起、E202 分隔引用名、E201 止）。手机
/// 字体无私有区字形，原文上屏成方框 □＋「cite
/// turn2search0」乱码字（NAS state.db 原始字节
/// 已坐实：服务端存的原文就是这样）。病在客户
/// 端文本管线不认识这族标注——本件在呈现层收
/// 口，与 §146 DeliveryMarker／§136 MediaMarker
/// 同层同纪律：
///
/// - 完整跨度（E200…E201）整段删除：引用名对
///   用户无意义、无来源列表可指，不做芯片、不
///   留痕；
/// - 落单的 E200/E201/E202 残字一并清除；
/// - 未闭合跨度（流式直播中 E201 还没到）从
///   E200 起扣到文末：直播发布单点过本函数即
///   天然暂扣，闭合到达后整段剥离，终局仍未
///   闭合则整段丢弃；
/// - 代码围栏（```）内是原文呈现、不剥离（与
///   §146/§136 围栏口径一致）；行内代码不另设
///   保护——先例两件都只认围栏，本件同口径；
/// - 删除只收拾残留：被剥行内双空格压单空格、
///   中文标点前的残留空格摘除、纯标注行整行
///   摘除、空行按 collapseBlankRuns 同法收拾；
///   无标注时原文逐字返回，不动存量消息分毫。
public enum CitationMarker {
    private static let spanOpen: Unicode.Scalar = Unicode.Scalar(0xE200)!
    private static let spanClose: Unicode.Scalar = Unicode.Scalar(0xE201)!
    private static let separator: Unicode.Scalar = Unicode.Scalar(0xE202)!

    private static func isMarkerScalar(
        _ scalar: Unicode.Scalar
    ) -> Bool {
        scalar == spanOpen || scalar == spanClose
            || scalar == separator
    }

    /// 剥离正文中的引用标注跨度与残字；无标注时
    /// 原文逐字返回（快速路径先判，全量正常文本
    /// 零成本零改动）
    public static func strip(in text: String) -> String {
        guard text.unicodeScalars.contains(
            where: isMarkerScalar
        ) else {
            return text
        }
        var kept: [String] = []
        var inFence = false
        var inSpan = false
        var changed = false
        for rawLine in text.components(separatedBy: "\n") {
            let trimmed = rawLine.trimmingCharacters(
                in: .whitespaces
            )
            if trimmed.hasPrefix("```") {
                // 围栏界线：跨度不跨围栏——未闭合
                // 跨度在此截断丢弃，围栏行原样
                inSpan = false
                inFence.toggle()
                kept.append(rawLine)
                continue
            }
            if inFence {
                kept.append(rawLine)
                continue
            }
            let (cleaned, lineChanged, stillInSpan) =
                stripLine(rawLine, inSpan: inSpan)
            inSpan = stillInSpan
            if lineChanged {
                changed = true
                if cleaned.trimmingCharacters(
                    in: .whitespaces
                ).isEmpty,
                   !trimmed.isEmpty {
                    // 纯标注行：整行摘除，空行增生
                    // 由末尾 collapseBlankRuns 收拾
                    continue
                }
            }
            kept.append(cleaned)
        }
        guard changed else { return text }
        return collapseBlankRuns(
            kept.joined(separator: "\n")
        )
    }

    /// 单行标量扫描：跨度内全丢（E201 闭合），跨
    /// 度外 E201/E202 落单残字丢、余字原样；行尾
    /// 仍未闭合经 inSpan 带回（下一行续丢或直播
    /// 文末整段丢弃）。被剥过的行再走残留收拾
    private static func stripLine(
        _ line: String, inSpan: Bool
    ) -> (text: String, changed: Bool, inSpan: Bool) {
        var out = String.UnicodeScalarView()
        var inSpan = inSpan
        var changed = false
        for scalar in line.unicodeScalars {
            if inSpan {
                changed = true
                if scalar == spanClose {
                    inSpan = false
                }
                continue
            }
            if scalar == spanOpen {
                inSpan = true
                changed = true
            } else if scalar == spanClose
                        || scalar == separator {
                // 落单残字：清除
                changed = true
            } else {
                out.append(scalar)
            }
        }
        guard changed else { return (line, false, inSpan) }
        return (
            tidyStrippedLine(String(out)), true, inSpan
        )
    }

    /// 剥离残留收拾（只对被剥过的行）：行内连续
    /// 空格/制表符压成单个空格（行首缩进原样不
    /// 动）、中文标点前的残留空格摘除、行尾空白
    /// 修剪。不新造排版，只清删除留下的痕
    private static func tidyStrippedLine(
        _ line: String
    ) -> String {
        let chars = Array(line)
        var out: [Character] = []
        var index = 0
        while index < chars.count,
              chars[index] == " " || chars[index] == "\t" {
            out.append(chars[index])
            index += 1
        }
        var pendingSpace = false
        while index < chars.count {
            let ch = chars[index]
            if ch == " " || ch == "\t" {
                pendingSpace = true
                index += 1
                continue
            }
            if pendingSpace {
                if !"，。；：！？、）】」』".contains(ch) {
                    out.append(" ")
                }
                pendingSpace = false
            }
            out.append(ch)
            index += 1
        }
        return String(out)
    }

    /// 摘行后的空行收拾（与 DeliveryMarker／
    /// MediaMarker 同法）：三连以上换行压成一个
    /// 空行，首尾空白与换行修剪
    private static func collapseBlankRuns(
        _ text: String
    ) -> String {
        var result = text
        while result.contains("\n\n\n") {
            result = result.replacingOccurrences(
                of: "\n\n\n", with: "\n\n"
            )
        }
        return result.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
    }
}
