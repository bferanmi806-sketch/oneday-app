import SwiftUI

/// 二次确认统一封装（2026-12-06 定版：系统 .alert 退役，改走居中缩放模糊弹窗）：
/// 全 App 的二次确认一律走 BlurScaleModal——居中磨砂卡片、标题问句点名对象、
/// 正文 1–2 句写明作用范围与可逆性（不可逆才许写「无法撤销」，可恢复/可重装
/// 必须明说）、左「取消」右光杆动词、破坏性才挂红色（isDestructive）。
/// 动效参数照抄 stringers.io E16（present spring 0.52/0.68、depthIn smooth 0.60、
/// dismiss smooth 0.42、settle spring 0.42/0.78、press snappy 0.16；卡片 0.92→1.0、
/// 模糊 2.5→0、背景模糊 16、遮罩 0.36），见 BlurScaleModal.swift。
/// 旧口径作废：2026-11-30「一律走系统 .alert」自本版起废止。
/// 例外（不在本封装范围）：带输入框的确认（走 blurScaleTextFieldAlert）；
/// 两张长内容同意 sheet（技能安装同意、主动设置同意——长内容，保留 sheet
/// 并在各自定义处注明理由）。
public struct ConfirmAlertModifier: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    let message: String?
    let actionTitle: String
    let isDestructive: Bool
    let onConfirm: () -> Void

    public func body(content: Content) -> some View {
        content.blurScaleModal(isPresented: $isPresented) {
            BlurScaleAlertContent(
                title: title,
                message: message,
                actions: [
                    BlurScaleAlertAction(title: "取消", role: .cancel) {
                        isPresented = false
                    },
                    BlurScaleAlertAction(title: actionTitle, role: isDestructive ? .destructive : .normal) {
                        onConfirm()
                        isPresented = false
                    }
                ]
            )
        }
    }
}

public extension View {
    /// 统一二次确认（居中缩放模糊弹窗）：标题问句点名对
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
