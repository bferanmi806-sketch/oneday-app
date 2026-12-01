import Foundation

/// 提及指令头（旁聊多体协同的脚手架形态）：发送侧
/// ChatMentionQuery.enrichedOutgoingPrompt（App 层）
/// 在房间有常驻分身、或用户 @ 全员／@ 点名时，把
/// 路由指令拼成方括号头加在用户正文之前发往服务
/// 端——本地气泡存原话，线格式是「头＋原话」。
///
/// 可见漏出审计 L1（2026-12-02）：这三种头此前全
/// 仓无剥离点——服务端行回读时整头露在气泡里，且
/// 落定配对（RunTranscriptSettle）要求规范正文全
/// 等，带头行永不与本地原话配对、被 heal 补成第
/// 二条「自己发的」重复气泡。本枚举是这组头的单
/// 一真源：前缀原文在此定死，发送侧拼头同引此串
/// （改一处两边同改）；剥离函数供 SessionHistory-
/// Import.normalizedUserContent 在规范化时调用——
/// 导入／对账补缺／对账判同三处同过规范化，剥离
/// 点只此一处（与 DeviceContextBlock 同口径）。
///
/// 剥离保守口径：只剥正文最开头的完整头行（命中
/// 已知前缀、且该行以「]」收尾）；可叠两层（房间
/// 头＋协同／定向头，发送侧拼装序即如此）。半头
/// （无「]」收尾）、正文中段的形似行一律不动，
/// 不误伤正文。
public enum MentionDirectiveHeader {
    /// 房间共享上下文协议头前缀（有常驻分身时无
    /// @ 也拼）：「[房间共享上下文协议｜当前常驻
    /// 成员：…」
    public static let sharedRoomPrefix =
        "[房间共享上下文协议｜"

    /// 多体协同指令头前缀（@全员）：「[多体协同
    /// 指令：@全员｜…」
    public static let allMembersPrefix =
        "[多体协同指令：@全员｜"

    /// 分身定向指令头前缀（@点名）：「[分身定向
    /// 指令：用户点名召唤 …」
    public static let directedPrefix =
        "[分身定向指令：用户点名召唤 "

    private static let prefixes = [
        sharedRoomPrefix, allMembersPrefix, directedPrefix,
    ]

    /// 从一段（服务端回读的）user 正文开头剥离全
    /// 部完整的提及指令头行，返回剥离后的正文；
    /// 无头或只有半头时原文逐字返回（byte-identical
    /// 是「无头原样」判据，不做任何顺手修剪）
    public static func stripping(from content: String) -> String {
        var lines = content.components(separatedBy: "\n")
        var stripped = 0
        while let first = lines.first {
            let trimmed = first
                .trimmingCharacters(in: .whitespaces)
            guard trimmed.hasSuffix("]"),
                  prefixes.contains(where: {
                      trimmed.hasPrefix($0)
                  })
            else { break }
            lines.removeFirst()
            stripped += 1
        }
        guard stripped > 0 else { return content }
        return lines.joined(separator: "\n")
    }
}
