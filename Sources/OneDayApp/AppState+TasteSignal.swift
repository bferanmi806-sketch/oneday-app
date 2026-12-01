import Foundation

extension AppState {
    /// 口味信号待发箱补投（2026-12-02，审计 7c 治理）：
    /// 回前台/冷启时把断网期间积压的点赞口味信号补投
    /// 落账 taste/signals.md，与 run 对账同拍挂在 RootView
    /// 既有触发点；无配置/演示态/箱空即 no-op，投递失败
    /// 留箱等下个触发点，不打扰用户（口径见
    /// TasteSignalOutbox.swift 与桥客户端投递环）
    func flushTasteSignalOutboxIfNeeded() async {
        guard !isDemo, let config else { return }
        await NativeWorkspaceBridgeClient()
            .flushTasteSignalOutbox(config: config)
    }
}
