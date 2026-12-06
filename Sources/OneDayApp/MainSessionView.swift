import OneDayDesign
import OneDayCore
import SwiftUI

/// 主线会话详情页：状态、智能体、可复制会话 ID、认领记录与直达续聊
struct MainSessionView: View {
    @Environment(AppState.self) private var appState
    var onRequestChat: (() -> Void)?
    var onClose: (() -> Void)?

    private var isLinked: Bool {
        if case .ready = appState.sessionLedger.mainSendGate() {
            return true
        }
        return false
    }

    var body: some View {
        List {
            SettingsHeroCard(
                symbol: "link.circle.fill",
                tint: DesignTokens.systemTeal,
                title: appState.agentDisplayName,
                subtitle: "主线对话，跨设备延续。",
                statusText: isLinked ? "已链接" : "未链接",
                statusTone: isLinked ? .healthy : .warning
            )

            Section {
                Button {
                    Task {
                        await appState.sessionLedger.rediscoverMainline(appState: appState)
                    }
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsRowIcon(symbol: "arrow.clockwise", color: DesignTokens.accent)
                        Text("重新发现主线")
                            .font(.rowTitleL)
                            .foregroundStyle(DesignTokens.accent)
                        Spacer()
                    }
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                }
                .listRowBackground(DesignTokens.rowBackground)
                .listRowInsets(OneDayMetrics.settingsRowInsets)

                Button {
                    onClose?()
                    onRequestChat?()
                } label: {
                    HStack {
                        Spacer()
                        Label("继续主线对话", systemImage: "bubble.left.and.text.bubble.right.fill")
                            .font(.rowTitleL.weight(.semibold))
                            .foregroundStyle(DesignTokens.onAccent)
                        Spacer()
                    }
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                }
                .listRowBackground(DesignTokens.cardSurface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            }
            Section {
                SettingsValueRow(
                    symbol: "person.crop.circle",
                    tint: DesignTokens.accent,
                    title: "智能体",
                    value: appState.agentDisplayName
                )
                if let sessionID = appState.sessionLedger.mainServerSessionID {
                    SettingsValueRow(
                        symbol: "number",
                        tint: DesignTokens.systemIndigo,
                        title: "会话 ID",
                        value: sessionID,
                        monospaced: true,
                        copyable: true
                    )
                }
                if let sync = appState.sessionLedger.mainSyncStatus {
                    SettingsValueRow(
                        symbol: "arrow.triangle.2.circlepath",
                        tint: DesignTokens.systemTeal,
                        title: "历史同步",
                        value: syncStatusText(sync)
                    )
                }
                if let note = appState.sessionLedger.localStateReadFailureNote {
                    SettingsValueRow(
                        symbol: "exclamationmark.triangle",
                        tint: DesignTokens.warning,
                        title: "本地状态",
                        value: note
                    )
                }
            } header: {
                SettingsSectionHeader("会话信息")
            } footer: {
                if !isLinked, let error = appState.sessionLedger.mainLinkLastError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(DesignTokens.secondaryText)
                }
            }
            .listRowBackground(DesignTokens.rowBackground)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            if let record = appState.sessionLedger.mainClaimRecord {
                Section {
                    SettingsValueRow(
                        symbol: "doc.text",
                        tint: DesignTokens.tertiaryText,
                        title: "认领会话",
                        value: record.sessionID,
                        monospaced: true,
                        copyable: true
                    )
                    SettingsValueRow(
                        symbol: "bubble.left.and.bubble.right",
                        tint: DesignTokens.accent,
                        title: "消息数",
                        value: record.messageCount.map { "\($0) 条" } ?? "未知"
                    )
                    if let activity = record.lastActivityAt {
                        SettingsValueRow(
                            symbol: "clock",
                            tint: DesignTokens.systemIndigo,
                            title: "最近活动",
                            value: Self.activityText(activity)
                        )
                    }
                    if record.candidateCount > 1 {
                        SettingsValueRow(
                            symbol: "list.number",
                            tint: DesignTokens.warning,
                            title: "同名候选",
                            value: "\(record.candidateCount) 条（已自动选定）"
                        )
                    }
                    if record.isArchived {
                        SettingsValueRow(
                            symbol: "archivebox",
                            tint: .secondary,
                            title: "归档态",
                            value: "已归档（打开时自动解档）"
                        )
                    }
                    SettingsValueRow(
                        symbol: "checkmark.seal",
                        tint: DesignTokens.success,
                        title: "认领时间",
                        value: Self.activityText(record.claimedAt)
                    )
                } header: {
                    SettingsSectionHeader("认领记录")
                }
                .listRowBackground(DesignTokens.rowBackground)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            }

        }
        .settingsListLayout()
        .navigationTitle("主会话")
        .modifier(SettingsDetailTitle())
    }

    private func syncStatusText(_ sync: MainSyncStatus) -> String {
        if sync.historyUnsynced {
            return "补齐中 · "
                + SessionHistorySync.progressText(
                    loaded: sync.historyLoaded,
                    serverTotal: sync.historyTotal
                )
        }
        switch sync.seedState {
        case .syncedTextOnly:
            return "已同步（本地仅文本）"
        case .localOnly:
            return "部分仅保存在本机"
        case .failed:
            return "同步失败，稍后重试"
        case .pending, .importing:
            return "正在同步…"
        case .notOwed, .serverHeld:
            return "已同步"
        }
    }

    private static func activityText(_ epoch: TimeInterval) -> String {
        Date(timeIntervalSince1970: epoch)
            .formatted(date: .abbreviated, time: .shortened)
    }
}
