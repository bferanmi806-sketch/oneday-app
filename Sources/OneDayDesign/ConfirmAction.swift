import SwiftUI

/// 二次确认统一封装（287 件六，2026-11-30 定版）：
/// 全 App 的二次确认一律走系统 .alert——居中卡
/// 片、标题问句点名对象、正文 1–2 句写明作用范
/// 围与可逆性（不可逆才许写「无法撤销」，可恢
/// 复/可重装必须明说）、左「取消」右光杆动词、
/// 破坏性才挂 .destructive 红色。底部
/// confirmationDialog 就此退役：同一件事在不同
/// 页曾有多套问法与文案分叉，归一到这一处。
/// 例外（不在本封装范围）：带输入框的 .alert；
/// 两张长内容同意 sheet（技能安装同意、主动设
/// 置同意——系统 alert 装不下长内容，保留 sheet
/// 并在各自定义处注明理由）。
/// 2026-12-06 撤销：同日 blur-scale 定版（系统 .alert 退役、改走居中磨砂卡）
/// 在 314 实测中误用——确认框被拉成巨卡（上下大片空白、背后页面被顶走），
/// 故确认类一律回系统 .alert；居中缩放模糊弹窗只留页面级 sheet 用。

public struct ConfirmAlertModifier: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    let message: String?
    let actionTitle: String
    let isDestructive: Bool
    let onConfirm: () -> Void

    public func body(content: Content) -> some View {
        content.alert(title, isPresented: $isPresented) {
            Button("取消", role: .cancel) {}
            Button(
                actionTitle,
                role: isDestructive ? .destructive : nil
            ) {
                onConfirm()
            }
        } message: {
            if let message {
                Text(message)
            }
        }
    }
}

public extension View {
    /// 统一二次确认（系统 .alert）：标题问句点名对
    /// 象、正文写明范围与可逆性、动作词用光杆动
    /// 词；破坏性才红色（isDestructive）
    func confirmAlert(
        isPresented: Binding<Bool>,
        title: String,
        message: String? = nil,
        actionTitle: String,
        isDestructive: Bool = true,
        onConfirm: @escaping () -> Void
    ) -> some View {
        modifier(
            ConfirmAlertModifier(
                isPresented: isPresented,
                title: title,
                message: message,
                actionTitle: actionTitle,
                isDestructive: isDestructive,
                onConfirm: onConfirm
            )
        )
    }
}
