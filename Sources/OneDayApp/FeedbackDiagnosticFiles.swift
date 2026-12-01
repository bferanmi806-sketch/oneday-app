import Foundation

/// 反馈诊断附件（2026-12-02 用户亲点「日志只能复制、提交不全」
/// 的治本件）：Worker 契约 `diagnostic_files: [{filename,
/// base64Data}]`，与截图附件（screenshots）分开——截图是图、
/// 本件是全文文本（崩溃报告全文／聊天诊断留痕全量），邮件侧
/// 以附件形态随工单走，不再被正文摘要截断。
struct FeedbackDiagnosticFile: Codable, Sendable, Equatable {
    let filename: String
    let base64Data: String

    /// 解码后的正文字节数（上限对账用；解码失败按 0 计）
    var decodedByteCount: Int {
        Data(base64Encoded: base64Data)?.count ?? 0
    }

    /// 解码回正文（组装/导出/钉测共用）
    var decodedText: String? {
        guard let data = Data(base64Encoded: base64Data) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
}

/// 诊断附件组装口径（2026-12-02，服务端契约＋主线
/// 组包约束）：至多 5 个文件、单个 ≤512KB；**解码前
/// 总量 ≤1.5MB**——Worker 请求体总闸 2.5MB 不变，
/// base64 有约 4/3 膨胀（1.5MB 正文 ≈ 2MB base64），
/// 余量留给截图与 JSON 骨架。超限不许静默丢字：
/// 单文件截尾必须在文件末尾留一行明示「已截断：
/// 原文共 N 字节」（N 为截断前原文真实字节数）；
/// 总量装不下时按入队顺序（崩溃全文优先、留痕次
/// 之）整份放弃，并把未附文件名交回调用方写进
/// 正文索引明示，不许无声消失。
enum FeedbackDiagnosticPackage {
    static let maxFileCount = 5
    static let maxFileBytes = 512 * 1024
    static let maxTotalBytes = 1_572_864 // 1.5MB（解码前）

    /// 截断明示行（文件末尾独占一行，原文逐字钉测）
    static func truncationMarker(originalBytes: Int) -> String {
        "已截断：原文共 \(originalBytes) 字节"
    }

    /// 把文本截到字节上限内（UTF-8 边界安全）：未超限
    /// 原样返回；超限时保留头部并在末尾追加明示行，
    /// 明示行本身也计入上限。
    static func truncated(_ text: String, byteLimit: Int) -> String {
        let data = Data(text.utf8)
        guard data.count > byteLimit else { return text }
        let marker = "\n" + truncationMarker(originalBytes: data.count)
        let budget = max(0, byteLimit - marker.utf8.count)
        let bytes = [UInt8](data)
        var end = min(budget, bytes.count)
        while end > 0, end < bytes.count, (bytes[end] & 0xC0) == 0x80 {
            end -= 1
        }
        return String(decoding: bytes[0..<end], as: UTF8.self) + marker
    }

    /// 组装结果：装上的附件＋因上限未附的文件名
    /// （调用方须把未附名单写进正文索引明示）
    struct BuildResult: Equatable {
        let files: [FeedbackDiagnosticFile]
        let omittedFilenames: [String]
    }

    /// 按优先级顺序组装附件：逐份先过单文件上限
    /// （截尾明示），再过总量上限——整份装不下就
    /// 整份放弃并记名（不做二次截断，免得明示行
    /// 里的原文 N 被改写、也免半份文件冒充全文）。
    static func build(
        entries: [(filename: String, text: String)]
    ) -> BuildResult {
        var files: [FeedbackDiagnosticFile] = []
        var omitted: [String] = []
        var total = 0
        for entry in entries {
            guard files.count < maxFileCount else {
                omitted.append(entry.filename)
                continue
            }
            let perFile = truncated(entry.text, byteLimit: maxFileBytes)
            let data = Data(perFile.utf8)
            guard total + data.count <= maxTotalBytes else {
                omitted.append(entry.filename)
                continue
            }
            files.append(
                FeedbackDiagnosticFile(
                    filename: entry.filename,
                    base64Data: data.base64EncodedString()
                )
            )
            total += data.count
        }
        return BuildResult(files: files, omittedFilenames: omitted)
    }
}
