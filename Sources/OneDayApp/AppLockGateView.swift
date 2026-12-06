import OneDayCore
import SwiftUI

// MARK: - 应用锁门面（盖在 ContentView 根上的全屏遮层）
//
// 流程：出现即自动弹一次面容 → 通过 → 锁梁 one-shot 弹开
// （1.30s 弹开，2.3s 淡出）→ 撤掉门面进主界面。
// 失败/取消留在门面，可点按钮重试；系统已自动提供设备密码退路。
// 减弱动效开启时：验证通过直接进，不播 2.3s 开锁动画。

struct AppLockGateView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var store: AppLockStore { AppLockStore.shared }

    @State private var driver = PadlockUnlockDriver()
    @State private var isVerifying = false
    @State private var gateOpacity = 1.0
    @State private var unlockTask: Task<Void, Never>?

    var body: some View {
        PadlockLockScreen(
            driver: driver,
            isVerifying: isVerifying,
            failureText: store.lastFailureText,
            unlockButtonTitle: unlockButtonTitle,
            onUnlockTap: { Task { await authenticate() } }
        )
        .opacity(gateOpacity)
        .task {
            // 冷启动/回前台出现即验一次，不等用户点按钮。
            await authenticate()
        }
        .onDisappear {
            unlockTask?.cancel()
            driver.reset()
            gateOpacity = 1.0
        }
    }

    private var unlockButtonTitle: String {
        switch store.biometryKind {
        case .faceID: return L10n.string("使用面容解锁")
        case .touchID: return L10n.string("使用触控 ID 解锁")
        default: return L10n.string("使用面容解锁")
        }
    }

    private func authenticate() async {
        guard !isVerifying, store.isLocked else { return }
        isVerifying = true
        defer { isVerifying = false }
        guard await store.evaluate() else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        if reduceMotion {
            store.isLocked = false
            return
        }
        driver.beginUnlock()
        // 锁梁 1.30s 弹开、光扫随后；1.7s 起 0.6s 淡出，2.3s 撤门面。
        unlockTask = Task {
            try? await Task.sleep(for: .seconds(1.7))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.6)) { gateOpacity = 0 }
            try? await Task.sleep(for: .seconds(0.6))
            guard !Task.isCancelled else { return }
            store.isLocked = false
        }
        await unlockTask?.value
    }
}
