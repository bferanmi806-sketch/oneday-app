import OneDayCore
import OneDayDesign
import SwiftUI

/// 互动页（大厂级 iOS 26 标准：顶部 Hero 摘要卡 + 渐变徽标开关行 + 清晰交互说明）
struct ReactionSettingsView: View {
    @Environment(AppState.self) private var appState
    @AppStorage(ChatReactionsFloatingBarFeature.defaultsKey)
    private var floatingBarEnabled = true
    @AppStorage(ChatReactionsAISelfFeature.defaultsKey)
    private var aiSelfReactionsEnabled = true

    private var aiSelfRowVisible: Bool {
        SelfReactionsSettingsRowPolicy.isRowVisible(
            availability: appState.selfReactionsAvailability
        )
    }

    var body: some View {
        List {
            SettingsHeroCard(
                symbol: "face.smiling.inverse",
                tint: Color(hex: 0xFF2D55),
                title: "消息互动与反应",
                subtitle: "自定义对话中长按快捷表情与智能体情绪回应的呈现方式。",
                statusText: floatingBarEnabled ? "已开启" : "已关闭",
                statusTone: floatingBarEnabled ? .healthy : .neutral
            )

            Section {
                Toggle(isOn: $floatingBarEnabled) {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsGradientBadge(symbol: "hand.thumbsup.fill", tint: Color(hex: 0xFF9500), size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n.string("反应浮排"))
                                .font(.rowTitleL)
                                .foregroundStyle(Palette.ink)
                            Text("长按消息呼出快捷表情浮排")
                                .font(.caption)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                }
                .padding(.vertical, 4)
                .frame(minHeight: 56)

                if aiSelfRowVisible {
                    Toggle(isOn: $aiSelfReactionsEnabled) {
                        HStack(spacing: OneDayMetrics.spacingSM) {
                            SettingsGradientBadge(symbol: "sparkles", tint: Color(hex: 0xAF52DE), size: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.string("AI 反应"))
                                    .font(.rowTitleL)
                                    .foregroundStyle(Palette.ink)
                                Text("在气泡角落展示智能体的情绪回应")
                                    .font(.caption)
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .frame(minHeight: 56)
                }
            } header: {
                SettingsSectionHeader(L10n.string("消息反应"))
            } footer: {
                Text("关闭后仅隐藏本机展示，历史反应数据不会被删除，随时可重新开启。")
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)
        }
        .task {
            await appState.refreshSelfReactionsAvailability()
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle("互动")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: floatingBarEnabled)
        .sensoryFeedback(.selection, trigger: aiSelfReactionsEnabled)
    }
}
