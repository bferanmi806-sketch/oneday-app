import Foundation
import OneDayCore
import UserNotifications

/// 回复完成通知（先生 2026-12-06 亲点「补上，跟大厂一样」）：
/// run 落定且用户没在看这轮时，本地推一条「天天」通知。
///
/// 定位先说清：App 无后台执行、无 BGTask——进程挂起时
/// 真收不到，靠回前台对账那一刻补推；真·后台推送要等
/// APNs（缺付费开发者账号＋.p8 密钥＋服务端发送侧，见
/// 交卷缺环清单）。本文件只管本地这一半：三档偏好
/// （ReplyNotificationMode）＋落定钩子＋去重＋点按深链
/// （kind=reply_completed，复用 PushNotificationRouteResolver）。
@MainActor
enum ReplyCompletedNotifier {

    static let identifierPrefix = "oneday-reply-"

    /// 已推 run 账（防前台落定路与回前台对账路同轮各推
    /// 一条）：上限 200，超了截旧保新。
    private static let alertedRunIDsKey = "notify.reply.alertedRunIDs"
    private static let alertedRunIDsCap = 200

    /// 当前正在看的线程 id（ChatView onChange
    /// (currentThreadID) 与 scenePhase 切后台／回前台
    /// 维护；对账路无视图在场信息时以此为准判
    /// viewingThisRun）。nil＝没在看任何对话。
    static var viewingThreadID: UUID?

    /// 摘要：正文前 60 字（按字符计），空白折叠成单空格。
    static func preview60(_ text: String) -> String {
        let folded = text
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        return String(folded.prefix(60))
    }

    /// 落定钩子唯一入口。failed 轮／空正文不推；在看这
    /// 轮不推；已推过的 runID 不重推；未授权（含未决
    /// 定）不弹授权窗、不推（铁律：轮询／落定不许弹窗）。
    /// 去重账在权限检查前先落盘（MainActor 串行，防两
    /// 路同轮竞态各推一条）；权限不过时该轮不再补推。
    static func notifyIfNeeded(
        sessionID: String?, threadID: UUID, runID: String?,
        finalText: String?, appIsActive: Bool
    ) async {
        guard let finalText,
              !finalText.trimmingCharacters(
                in: .whitespacesAndNewlines
              ).isEmpty
        else { return }
        // 会话／轮次 id 缺失即无深链身份，不推
        // （调用方传原生类型：thread.id 为 UUID、
        // sessionID／runID 为 String?，见各落定钩子）。
        guard let sessionID, let runID else { return }
        let mode = ReplyNotificationPreferences.mode()
        let viewingThisRun = viewingThreadID == threadID
        guard ReplyNotificationPreferences.shouldNotify(
            mode: mode, appIsActive: appIsActive,
            viewingThisRun: viewingThisRun
        ) else { return }
        let defaults = UserDefaults.standard
        var alerted =
            defaults.stringArray(forKey: alertedRunIDsKey) ?? []
        guard !alerted.contains(runID) else { return }
        alerted.append(runID)
        if alerted.count > alertedRunIDsCap {
            alerted = Array(alerted.suffix(alertedRunIDsCap))
        }
        defaults.set(alerted, forKey: alertedRunIDsKey)
        let state = await NotificationPermissionGate.currentState()
        guard state.isUsable else { return }
        let content = UNMutableNotificationContent()
        content.title = L10n.string("天天")
        content.body = preview60(finalText)
        content.threadIdentifier = "oneday-reply"
        content.interruptionLevel = .timeSensitive
        content.sound = .default
        // 点按深链键与推送 payload 同契约
        // （kind/session_id/ref_id），解析单源在 Core
        // PushNotificationRouteResolver（reply_completed
        // 已接 session 落点，见 fead2817）。
        content.userInfo = [
            "kind": "reply_completed",
            "session_id": sessionID,
            "ref_id": sessionID,
        ]
        let request = UNNotificationRequest(
            identifier: identifierPrefix + runID,
            content: content, trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(request)
    }
}
