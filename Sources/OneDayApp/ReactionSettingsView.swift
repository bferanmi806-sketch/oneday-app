import OneDayCore
import OneDayDesign
import SwiftUI

/// 互动设置（iOS 26 极简标准：线性无色图标 + 极简标题 + 触感反馈）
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
            Section {
                Toggle(isOn: $floatingBarEnabled) {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsRowIcon(symbol: "hand.thumbsup")
                        Text(L10n.string("反应浮排"))
                            .font(.rowTitleL)
                            .foregroundStyle(DesignTokens.primaryText)
                    }
                }
                .tint(DesignTokens.accent)
                .frame(minHeight: OneDayMetrics.settingsRowHeight)

            } header: {
                SettingsSectionHeader(L10n.string("消息反应"))
            }
            .listRowBackground(DesignTokens.rowBackground)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            if aiSelfRowVisible {
                Section {
                    Toggle(isOn: $aiSelfReactionsEnabled) {
                        HStack(spacing: OneDayMetrics.spacingSM) {
                            SettingsRowIcon(symbol: "sparkles")
                            Text(L10n.string("AI 反应"))
                                .font(.rowTitleL)
                                .foregroundStyle(DesignTokens.primaryText)
                        }
                    }
                    .tint(DesignTokens.accent)
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                } header: { SettingsSectionHeader(L10n.string("智能体")) }
                .listRowBackground(DesignTokens.rowBackground)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            }
        }
        .task {
            await appState.refreshSelfReactionsAvailability()
        }
        .settingsListLayout()
        .navigationTitle("互动")
        .modifier(SettingsDetailTitle())
        .odSensoryFeedback(.selection, trigger: floatingBarEnabled)
        .odSensoryFeedback(.selection, trigger: aiSelfReactionsEnabled)
    }
}
