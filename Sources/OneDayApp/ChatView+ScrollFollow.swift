import OneDayCore
import OneDayDesign
import SwiftData
import SwiftUI

// MARK: - ChatView 滚动贴底、落定观察与线程位锚恢复（模块化拆分）

extension ChatView {
    // MARK: 新承载跟随链（旧链的执行双胞胎）

    /// 新承载贴底所有者：与 scrollToBottom 同一协调
    /// 者（BottomStickCoordinator 合并/复贴单
    /// 点）、同一落定观察（BottomSettleMachine＋
    /// 事件化评估＋2 秒有界兜底），只换执行口（句
    /// 柄→容器）。判定与状态机零改——两承载共用
    /// 同一份 stickCoordinator/settleMachine 状态，
    /// 切换承载不重置跟随账
    func scrollToBottom(
        animated: Bool = true
    ) {
        switch stickCoordinator.requestStick(
            at: Date().timeIntervalSince1970
        ) {
        case .coalesced:
            return
        case .perform(let generation):
            performScrollToBottom(animated: animated)
            settleMachine.begin(animated: animated)
            settleGeneration = generation
            settleFallbackTask?.cancel()
            let pinnedThreadID = currentThreadID
            settleFallbackTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled,
                      currentThreadID == pinnedThreadID
                else { return }
                evaluateSettleFallback()
            }
        }
    }

    /// 新承载贴底本体（不带落定观察，与旧承载
    /// performScrollToBottom 对位）
    func performScrollToBottom(
        animated: Bool
    ) {
        surfaceScrollToBottom(animated: animated)
    }

    /// 落定评估的新承载事件口：读数出自句柄引用匣
    /// （已由 carrierCallbacks 同步进 bottomDis-
    /// tanceRecorder），状态机与旧链同一台
    func evaluateSettleOnEvent() {
        guard settleMachine.isWatching,
              let generation = settleGeneration
        else { return }
        let distance = bottomDistanceRecorder.latest
        let step = settleMachine.step(
            distance: distance,
            contentEndVisible: bottomDistanceRecorder
                .contentEndVisible,
            restickArmed: stickCoordinator.isRestickArmed(
                generation: generation
            )
        )
        handleSettleStep(
            step, generation: generation,
            distance: distance, viaFallback: false
        )
    }

    func evaluateSettleFallback() {
        guard settleMachine.isWatching,
              let generation = settleGeneration
        else { return }
        let distance = bottomDistanceRecorder.latest
        let step = settleMachine.stepTimeout(
            distance: distance,
            contentEndVisible: bottomDistanceRecorder
                .contentEndVisible,
            restickArmed: stickCoordinator.isRestickArmed(
                generation: generation
            )
        )
        handleSettleStep(
            step, generation: generation,
            distance: distance, viaFallback: true
        )
    }

    /// 落定一步的执行（新承载版）：与 handleSettle-
    /// Step 逐值同义（打点/收官/校准/复贴），只换
    /// 复贴执行口
    func handleSettleStep(
        _ step: BottomSettleMachine.Step,
        generation: Int,
        distance: CGFloat, viaFallback: Bool
    ) {
        if let started = sendFrameStartedAt,
           !sendFrameRestickLogged {
            sendFrameRestickLogged = true
            ChatDiagTrace.record(
                "发送打点 首评 距底 \(Int(distance))pt"
                    + " 复贴 \(step == .restick)"
                    + (viaFallback ? " 经兜底" : "")
                    + " 距发送 "
                    + "\(Int(Date().timeIntervalSince(started) * 1000))ms"
            )
        }
        switch step {
        case .settled, .exhausted:
            stickCoordinator.disarmRestick(
                generation: generation
            )
            closeSettleWatch()
        case .calibrated:
            applyBottomProximity(distance: distance)
            stickCoordinator.disarmRestick(
                generation: generation
            )
            closeSettleWatch()
        case .restick:
            closeSettleWatch()
            guard stickCoordinator.consumeRestick(
                generation: generation
            ) else { return }
            performScrollToBottom(animated: false)
        case .continue:
            break
        }
    }

    /// 切线程的新承载版（与旧承载 currentThreadID
    /// 的 onChange 逐项对位）：存锚双写（扩展锚＋
    /// 旧锚，回落一致）、贴底在途状态全清、未读清
    /// 零、入线程按锚恢复
    func handleThreadSwitch(
        oldID: UUID?, newID: UUID?
    ) {
        if let oldID, oldID != newID,
           threads.contains(where: { $0.id == oldID }) {
            if let anchor = surfaceCaptureAnchor() {
                ChatListAnchorStore.setAnchor(
                    anchor, for: oldID
                )
            }
            appState.sideChats.setScrollAnchor(
                SideChatScrollAnchor(
                    entryID: isNearBottom
                        ? nil : topVisibleEntryID,
                    atBottom: isNearBottom
                ),
                for: oldID
            )
        }
        stickCoordinator.invalidate()
        settleMachine.cancel()
        settleGeneration = nil
        settleFallbackTask?.cancel()
        settleFallbackTask = nil
        sendFrameStartedAt = nil
        sendFrameRestickLogged = false
        bottomDistanceRecorder.contentEndVisible = false
        awayUnread.resetAll()
        guard let newID else { return }
        restoreThreadPosition(for: newID)
    }

    /// 入线程恢复（新承载）：扩展锚（条目 id＋条内
    /// 偏移）优先、旧锚回落；等一拍布局落定再滚
    /// （与旧承载恢复同拍口径）
    func restoreThreadPosition(for threadID: UUID) {
        if let anchor = ChatListAnchorStore.anchor(
            for: threadID
        ) {
            isNearBottom = anchor.atBottom
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(120))
                guard currentThreadID == threadID else {
                    return
                }
                surfaceRestore(anchor)
            }
            return
        }
        guard let legacy = appState.sideChats.scrollAnchor(
            for: threadID
        ) else { return }
        isNearBottom = legacy.atBottom
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(120))
            guard currentThreadID == threadID else { return }
            if legacy.atBottom {
                surfaceScrollToBottom(animated: false)
            } else if let entryID = legacy.entryID {
                surfaceScrollToEntry(
                    entryID, animated: false
                )
            }
        }
    }

    /// 冷开首屏定版的新承载版（与旧承载 .task 定
    /// 版链同口径）：无任何存量锚的线程出现一拍后
    /// 无动画贴底，以已落定 inset 重新钳制 offset
    func firstFrameSettle(for threadID: UUID) {
        guard ChatListAnchorStore.anchor(for: threadID) == nil,
              appState.sideChats.scrollAnchor(for: threadID) == nil
        else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(80))
            guard currentThreadID == threadID,
                  isNearBottom
            else { return }
            surfaceScrollToBottom(animated: false)
        }
    }

    /// 观察收官清账：代号与兜底任务一并落空（状态
    /// 机已在 step 内自回未观察态）
    func closeSettleWatch() {
        settleGeneration = nil
        settleFallbackTask?.cancel()
        settleFallbackTask = nil
    }
}
