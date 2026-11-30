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
    /// §名下状态行改造：当前活动短语（工具执行中优先）
    var liveActivityPhrase: String? = nil
    var onOpenHub: () -> Void
    var onFindInConversation: (() -> Void)? = nil
    var onForkSession: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var effectiveActivityText: String? {
        if let liveActivityPhrase, !liveActivityPhrase.isEmpty {
            return liveActivityPhrase
        }
        return nil
    }

    private var avatarMotion: BotAvatarMotionState {
        BotAvatarMotion.state(forActivityPhrase: effectiveActivityText)
    }

    /// P1：蓝＝干活，琥珀＝等你，绿＝完成，红＝失败
    private var activityForeground: Color {
        Self.activityColor(for: effectiveActivityText)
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
        if let onFindInConversation {
            capsuleButton
                .accessibilityAction(named: "在对话中查找") {
                    onFindInConversation()
                }
        } else {
            capsuleButton
        }
    }

    private var capsuleButton: some View {
        VStack(spacing: -OneDayMetrics.spacingXS) {
            if avatar != nil || characterPresetID != nil {
                Button {
                    onOpenHub()
                } label: {
                    Group {
                        // 必须走 AgentLiveAvatarView：一日伴姿帧/
                        // 衣橱资产 + 任务态手脚动效；勿再直连
                        // BotCharacterAvatarView（会丢掉资产与姿帧）
                        if characterPresetID != nil || avatar != nil {
                            AgentLiveAvatarView(
                                presetID: characterPresetID,
                                fallback: avatar ?? Image(systemName: "person.crop.circle.fill"),
                                diameter: OneDayMetrics.avatarChatHero,
                                motion: avatarMotion
                            )
                        }
                    }
                    .glassEffect(.regular, in: Circle())
                    .contentShape(Circle())
                }
                .buttonStyle(.odPressable)
                .accessibilityHidden(true)
            }

            Button {
                onOpenHub()
            } label: {
                VStack(alignment: .center, spacing: 1) {
                    Text(displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    if let activityText = effectiveActivityText {
                        Text(activityText)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(activityForeground)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: 120, alignment: .center)
                            .contentTransition(.opacity)
                            .animation(
                                MotionTokens.resolved(
                                    MotionTokens.swap,
                                    reduceMotion: reduceMotion
                                ),
                                value: activityText
                            )
                    }
                }
                .padding(.horizontal, OneDayMetrics.spacingSM)
                .padding(.vertical, OneDayMetrics.spacingXS)
                .fixedSize(horizontal: false, vertical: true)
                .glassEffect(.regular, in: Capsule())
                .contentShape(Capsule())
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
}
