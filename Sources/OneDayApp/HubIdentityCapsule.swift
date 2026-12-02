import OneDayCore
import OneDayDesign
import SwiftUI
import UIKit

/// 中间身份标识：头像上置，姓名胶囊紧贴头像下缘，可选活动单行。
/// 角色预设走 live 矢量头像（眨眼 / working 晃），其余静态图。
struct HubIdentityCapsule: View {
    var displayName: String
    var avatar: Image? = nil
    /// 当前角色预设 id；非角色或相册图时为 nil
    var characterPresetID: String? = nil
    /// 呈现源修订号（AgentProfileStore.revision）：换
    /// 装重建键的入参——live 头像子树（光球／GPU 底
    /// 板／角色视图）自带 @State 相位与局部 .id，只换
    /// presetID/avatar 参数不保证换图（AgentPresence-
    /// Avatar 已以同口径 .id 实证）；修订号一变整棵
    /// 重建，聊天顶簇与内容页头共用本口。默认 0＝未接
    /// 线的测试/预览装配，行为同旧
    var avatarRevision: Int = 0
    /// §名下状态行改造：当前活动短语（工具执行中优先）
    var liveActivityPhrase: String? = nil
    /// 思考阶段起始时间（思考超过 2s 时展示轻量等宽耗时）
    var thinkingStartedAt: Date? = nil
    var onOpenHub: () -> Void
    var onFindInConversation: (() -> Void)? = nil
    var onForkSession: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 350ms 防抖后的展示状态词，避免高频工具切换连闪
    @State private var displayedActivityText: String? = nil
    @State private var debounceTask: Task<Void, Never>? = nil
    @State private var dotPulse = false

    private var rawActivityText: String? {
        if let liveActivityPhrase, !liveActivityPhrase.isEmpty {
            return liveActivityPhrase
        }
        return nil
    }

    private var effectiveActivityText: String? {
        displayedActivityText
    }

    private var avatarMotion: BotAvatarMotionState {
        BotAvatarMotion.state(forActivityPhrase: effectiveActivityText)
    }

    /// P1：蓝＝干活，琥珀＝等你，绿＝完成，红＝失败
    private var activityForeground: Color {
        Self.activityColor(for: effectiveActivityText)
    }

    private static func isUrgentPhrase(_ phrase: String?) -> Bool {
        guard let phrase, !phrase.isEmpty else { return true }
        return phrase.contains("等待")
            || phrase.contains("确认")
            || phrase.contains("选择")
            || phrase.contains("失败")
            || phrase.contains("完成")
            || phrase.contains("回复中")
    }

    static func activityColor(for phrase: String?) -> Color {
        guard let phrase, !phrase.isEmpty else {
            return Palette.inkSecondary
        }
        if phrase.contains("等待")
            || phrase.contains("确认")
            || phrase.contains("选择") {
            return Palette.warningText
        }
        if phrase.contains("失败") {
            return Palette.danger
        }
        if phrase.contains("完成") {
            return Palette.successText
        }
        return Palette.tintSkyInk
    }

    var body: some View {
        Group {
            if let onFindInConversation {
                capsuleButton
                    .accessibilityAction(named: "在对话中查找") {
                        onFindInConversation()
                    }
            } else {
                capsuleButton
            }
        }
        .onAppear {
            displayedActivityText = rawActivityText
            if !reduceMotion {
                dotPulse = true
            }
        }
        .onChange(of: rawActivityText) { _, next in
            debounceTask?.cancel()
            // 空闲收尾、首次出现或关键交互状态（等待确认/回复中/失败）立即响应；
            // 高频工具切换保持 350ms 最小停留防抖
            if displayedActivityText == nil
                || next == nil
                || Self.isUrgentPhrase(next) {
                displayedActivityText = next
            } else {
                debounceTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                    displayedActivityText = next
                }
            }
        }
        .onDisappear {
            debounceTask?.cancel()
        }
    }

    private var capsuleButton: some View {
        VStack(spacing: -OneDayMetrics.spacingXS) {
            if avatar != nil || characterPresetID != nil {
                Button {
                    onOpenHub()
                } label: {
                    Group {
                        if characterPresetID != nil || avatar != nil {
                            AgentLiveAvatarView(
                                presetID: characterPresetID,
                                fallback: avatar ?? Image(systemName: "person.crop.circle.fill"),
                                diameter: OneDayMetrics.avatarChatHero,
                                motion: avatarMotion
                            )
                            // 换装重建键（2026-12-02，治「头
                            // 像换了聊天页不更新」）：呈现源
                            // 修订号或预置一变，整棵 live 子
                            // 树重建——与 AgentPresenceAvatar
                            // 的 .id 口径同一单源纪律
                            .id(
                                "\(avatarRevision)-"
                                    + (characterPresetID ?? "custom")
                            )
                        }
                    }
                    .contentShape(Circle())
                }
                .buttonStyle(.odPressable)
                .accessibilityHidden(true)
            }

            Button {
                onOpenHub()
            } label: {
                // 大厂标准（ChatGPT / Claude / Apple）：短词紧凑贴合，
                // 精准动词 + 短对象上限 168pt，配 6pt 语义呼吸点与思考计时
                AdaptiveCapsuleMaxWidthLayout(maxWidth: 168) {
                    VStack(alignment: .center, spacing: 1) {
                        Text(displayName)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if let activityText = effectiveActivityText {
                            activityStatusLine(activityText)
                        }
                    }
                }
                .padding(.horizontal, 11)
                .padding(.vertical, effectiveActivityText != nil ? 3.5 : 4.5)
                .frame(minWidth: 56)
                .glassEffect(.regular, in: Capsule())
                .contentShape(Capsule())
                .animation(
                    MotionTokens.resolved(
                        MotionTokens.swap,
                        reduceMotion: reduceMotion
                    ),
                    value: effectiveActivityText
                )
            }
            .buttonStyle(.odPressable)
            .accessibilityLabel(
                effectiveActivityText.map { "\(displayName)，\($0)，打开枢纽" }
                    ?? "\(displayName)，打开枢纽"
            )
            .accessibilityIdentifier("topbar.identityCapsule")
        }
        .contextMenu {
            Button {
                onOpenHub()
            } label: {
                Label("打开枢纽", systemImage: "person.crop.circle")
            }
            if let onFindInConversation {
                Button {
                    onFindInConversation()
                } label: {
                    Label("在对话中查找", systemImage: "magnifyingglass")
                }
            }
            if let onForkSession {
                Button {
                    onForkSession()
                } label: {
                    Label("克隆分支会话", systemImage: "arrow.triangle.branch")
                }
            }
        }
    }

    @ViewBuilder
    private func activityStatusLine(_ activityText: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(activityForeground)
                .frame(width: 5.5, height: 5.5)
                .scaleEffect(!reduceMotion && dotPulse ? 1.15 : 0.72)
                .opacity(!reduceMotion && dotPulse ? 1.0 : 0.45)
                .animation(
                    reduceMotion
                        ? nil
                        : .easeInOut(duration: 0.9).repeatForever(autoreverses: true),
                    value: dotPulse
                )
                .accessibilityHidden(true)

            if activityText == "思考中", let start = thinkingStartedAt {
                TimelineView(.periodic(from: .now, by: 1.0)) { context in
                    let elapsed = max(0, Int(context.date.timeIntervalSince(start)))
                    Text(elapsed >= 2 ? "思考中 · \(elapsed)s" : "思考中")
                        .font(.caption2.weight(.medium).monospacedDigit())
                        .foregroundStyle(activityForeground)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .contentTransition(.numericText())
                }
            } else {
                Text(activityText)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(activityForeground)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .contentTransition(.opacity)
            }
        }
    }
}

/// 非贪婪上限宽度布局：内容短时严格按自然宽度贴合（不撑满 maxWidth），
/// 内容超过 maxWidth 时按上限约束并触发子文本单行尾部省略。
private struct AdaptiveCapsuleMaxWidthLayout: Layout {
    var maxWidth: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let cap = min(proposal.width ?? maxWidth, maxWidth)
        let fitted = child.sizeThatFits(ProposedViewSize(width: cap, height: proposal.height))
        return CGSize(width: min(fitted.width, cap), height: fitted.height)
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard let child = subviews.first else { return }
        child.place(
            at: CGPoint(x: bounds.midX, y: bounds.midY),
            anchor: .center,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}
