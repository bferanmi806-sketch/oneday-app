import OneDayDesign
import OneDayCore
import SwiftUI

/// 形象与名称（iOS 26 极简标准：居中头像头卡 + 无色线性图标行 + 触感反馈）
struct IdentityDetailView: View {
    @Environment(AppState.self) private var appState
    let serverStatusText: String
    var onOpenChat: (() -> Void)? = nil

    @State private var editorSheet: EditorSheet?

    private enum EditorSheet: String, Identifiable {
        case avatar, name
        var id: String { rawValue }
    }

    private var statusTone: SettingsStatusTone {
        if appState.config == nil { return .neutral }
        if serverStatusText == L10n.string("异常") { return .error }
        if serverStatusText == L10n.string("已连接") { return .healthy }
        return .neutral
    }

    var body: some View {
        List {
            heroSection
            localProfileSection
            activitySection
        }
        .settingsListLayout()
        .navigationTitle("形象与名称")
        .modifier(SettingsDetailTitle())
        .sheet(item: $editorSheet) { item in
            switch item {
            case .avatar:
                AgentAvatarEditorView()
            case .name:
                AgentNameEditorView(
                    initialName: appState.identityName ?? ""
                )
            }
        }
    }

    // MARK: - 身份头卡

    private var heroSection: some View {
        Section {
            HStack(spacing: 16) {
                AgentPresenceAvatar(diameter: 52, motion: .idle).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(appState.agentDisplayName).font(.headline)
                    Text(detailStyleLabel).font(.subheadline).foregroundStyle(DesignTokens.secondaryText)
                }
                Spacer()
                SettingsStatusPill(text: appState.connectionStatus.phaseWord, tone: statusTone)
            }
            .padding(.vertical, 12)
            .accessibilityElement(children: .combine)
        }
        .listRowBackground(DesignTokens.rowBackground)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var detailStyleLabel: String {
        guard let model = appState.defaultModel, !model.isEmpty
        else { return L10n.string("未选模型") }
        return ModelDisplayNames.triggerLabel(for: model)
    }

    // MARK: - 本机资料

    private var localProfileSection: some View {
        Section {
            editorRow(icon: "person.crop.circle", title: "更换形象") {
                editorSheet = .avatar
            }
            editorRow(icon: "pencil", title: "编辑名称") {
                editorSheet = .name
            }
        } header: {
            SettingsSectionHeader(L10n.string("资料"))
        }
        .listRowBackground(DesignTokens.rowBackground)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private func editorRow(
        icon: String,
        title: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: OneDayMetrics.spacingSM) {
                SettingsRowIcon(symbol: icon)
                Text(L10n.string(title))
                    .font(.rowTitleL)
                    .foregroundStyle(DesignTokens.primaryText)
                Spacer(minLength: OneDayMetrics.spacingS)
                DisclosureChevron(font: .system(size: FrameworkIcon.composerGlyphSize))
            }
            .frame(minHeight: OneDayMetrics.settingsRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.odPressable)
    }

    // MARK: - 连接与对话

    private var activitySection: some View {
        Section {
            NavigationLink(value: SettingsRoute.serverDetail) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "server.rack")
                    Text("服务器")
                        .font(.rowTitleL)
                        .foregroundStyle(DesignTokens.primaryText)
                    Spacer(minLength: OneDayMetrics.spacingS)
                    SettingsStatusPill(text: serverStatusText, tone: statusTone)
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
                .contentShape(Rectangle())
            }
            if let onOpenChat {
                Button {
                    Haptics.selection()
                    onOpenChat()
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsRowIcon(symbol: "bubble.left.and.bubble.right")
                        Text("回到对话")
                            .font(.rowTitleL)
                            .foregroundStyle(DesignTokens.primaryText)
                        Spacer(minLength: OneDayMetrics.spacingS)
                        DisclosureChevron(font: .system(size: FrameworkIcon.composerGlyphSize))
                    }
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.odPressable)
            }
        } header: {
            SettingsSectionHeader("连接")
        }
        .listRowBackground(DesignTokens.rowBackground)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }
}
