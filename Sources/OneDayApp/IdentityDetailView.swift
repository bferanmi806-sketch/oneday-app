import OneDayDesign
import OneDayCore
import SwiftUI

/// 形象与名称（大厂级 iOS 26 身份详情页）：
/// 顶部精致身份 Hero 卡（56pt 呼吸头像 + 连接状态胶囊 + 模型风格胶囊 + 服务器身份说明）
/// + 本机资料管理（30pt 渐变徽标）+ 连接状态与快捷对话入口。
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
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle("形象与名称")
        .navigationBarTitleDisplayMode(.inline)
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
            VStack(alignment: .leading, spacing: OneDayMetrics.spacingSM) {
                HStack(alignment: .center, spacing: 14) {
                    AgentPresenceAvatar(
                        diameter: 56,
                        motion: .idle
                    )
                    .overlay {
                        Circle().stroke(Palette.hairline, lineWidth: 0.75)
                    }
                    .shadow(color: .black.opacity(0.06), radius: 5, y: 2)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .center, spacing: 8) {
                            Text(appState.agentDisplayName)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                            SettingsStatusPill(
                                text: appState.connectionStatus.phaseWord,
                                tone: statusTone
                            )
                        }
                        Text("服务器身份 · \(appState.identityName ?? AgentName.fallback)")
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Palette.primary)
                    Text(detailStyleLabel)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.primary)
                        .lineLimit(1)
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(Palette.primary.opacity(0.10), in: Capsule())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 10)
            .accessibilityElement(children: .combine)
        } footer: {
            Text("这里只修改当前手机上的显示名与头像，不会覆盖服务器人设档案。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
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
            editorRow(
                icon: "person.crop.circle.fill",
                color: Color(hex: 0x007AFF),
                title: "更换形象",
                subtitle: "预置形象或从相册选择"
            ) { editorSheet = .avatar }
            editorRow(
                icon: "pencil",
                color: Color(hex: 0x5856D6),
                title: "编辑名称",
                subtitle: "最多 20 个字，只影响这台手机"
            ) { editorSheet = .name }
        } header: {
            SettingsSectionHeader(L10n.string("本机资料"))
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private func editorRow(
        icon: String, color: Color, title: String, subtitle: String,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: OneDayMetrics.spacingSM) {
                SettingsGradientBadge(symbol: icon, tint: color, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string(title))
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                    Text(L10n.string(subtitle))
                        .font(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: OneDayMetrics.spacingS)
                DisclosureChevron(font: .system(size: FrameworkIcon.composerGlyphSize))
            }
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.odPressable)
    }

    // MARK: - 连接与对话

    private var activitySection: some View {
        Section {
            NavigationLink(value: SettingsRoute.serverDetail) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsGradientBadge(symbol: "server.rack", tint: Color(hex: 0x3A3A3C), size: 30)
                    Text("服务器状态")
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: OneDayMetrics.spacingS)
                    SettingsStatusPill(text: serverStatusText, tone: statusTone)
                }
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
            if let onOpenChat {
                Button {
                    Haptics.selection()
                    onOpenChat()
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsGradientBadge(symbol: "bubble.left.and.bubble.right.fill", tint: Color(hex: 0x34C759), size: 30)
                        Text("回到当前对话")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Spacer(minLength: OneDayMetrics.spacingS)
                        DisclosureChevron(font: .system(size: FrameworkIcon.composerGlyphSize))
                    }
                    .frame(minHeight: 54)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.odPressable)
            }
        } header: {
            SettingsSectionHeader("连接")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }
}
