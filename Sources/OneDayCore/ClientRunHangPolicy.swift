import Foundation

/// 客户端等待提示策略（287 件四收回看门狗处决权
/// 后的口径）：生成归服务端持有，客户端只是窗口
/// ——断开/退后台都不取消生成，只有用户显式点停
/// 止才发 /stop（requestBestEffortStopRun，用户动
/// 作专属，不在本策略内）。本地阈值只剩两个用途：
/// ①前台长时间无进度时出一次软提示；②SSE 订阅的
/// 重订阅窗口。永不判死、永不标失败、永不摘账本。
/// 旧「App 本地判死＋/stop 尽力通知」口径就此作
/// 废：它与对账「回前台先对账」自家注释直接打架，
/// 退后台墙钟照走、回来先判死，误杀的全是服务端
/// 好端端在跑的轮次。
public enum ClientRunHangPolicy: Sendable {
    /// 受理后一直无任何进度（正文/思考/工具/审批）多久出软提示
    public static let firstProgressSeconds: TimeInterval = 60
    /// 曾有进度后，静默多久出软提示
    public static let silenceSeconds: TimeInterval = 90
    /// SSE 订阅的重订阅窗口：到点收起重挂，不带任何判死语义
    public static let followWindowSeconds: TimeInterval = 90
    /// 停止接口后台重试次数（仅用户显式停止路径用）
    public static let stopRetryCount = 3
    public static let stopRetryDelaySeconds: TimeInterval = 1.2

    /// 软提示到点判定：watch 自对账进入时起算——退
    /// 后台挂起不进对账、回来重新起 watch，后台时
    /// 长天然不计入；即便挂起中途墙钟走过阈值，回
    /// 前台也至多出一次「还在生成」的软提示（属
    /// 实），不产生任何终局动作
    public static func hintDue(
        watchStartedAt: Date,
        lastProgressAt: Date?,
        now: Date = Date()
    ) -> Bool {
        if let lastProgressAt {
            return now.timeIntervalSince(lastProgressAt) >= silenceSeconds
        }
        return now.timeIntervalSince(watchStartedAt) >= firstProgressSeconds
    }
}
