import OneDayCore
import OneDayDesign
import SwiftUI

/// 设置「消息渠道」（大厂级 iOS 26 标准：顶部 Hero 摘要卡 + 32pt 品牌图标 + 语义连接状态胶囊）
struct MessagingChannelsSettingsView: View {
    @Environment(AppState.self) private var appState
    @State private var statusStore = ChannelStatusStore()

    private var connectedCount: Int {
        ChannelRegistry.drawerList.filter { ch in
            if ch.id == ChannelRegistry.hermesChannelID { return true }
            return statusStore.status(for: ch.id)?.state == "connected"
        }.count
    }

    var body: some View {
        List {
            SettingsHeroCard(
                symbol: "bubble.left.and.bubble.right.fill",
                tint: Color(hex: 0x34C759),
                title: L10n.string("消息渠道"),
                subtitle: "将 Telegram、飞书、Discord 等外部消息平台接入同一套 Hermes 记忆与技能。",
                statusText: "已连 \(connectedCount) 个",
                statusTone: connectedCount > 0 ? .healthy : .neutral
            )

            Section {
                ForEach(ChannelRegistry.drawerList) { channel in
                    channelRow(channel)
                }
            } header: {
                SettingsSectionHeader(L10n.string("可用渠道"))
            } footer: {
                Text("配对与连接状态在这里管理。日常聊天仍从抽屉或「全部对话」进入；服务器会话也可在全部对话里打开并续聊。")
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle(L10n.string("消息渠道"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await statusStore.load(appState: appState)
        }
        .refreshable {
            await statusStore.load(appState: appState)
        }
        .accessibilityIdentifier("settings.messagingChannels")
    }

    private func channelRow(_ channel: ChannelDescriptor) -> some View {
        let subtitle = rowSubtitle(for: channel)
        let badge = statusBadge(for: channel)
        return Button {
            Haptics.selection()
            appState.router.pendingOpenChannelID = channel.id
        } label: {
            HStack(spacing: OneDayMetrics.spacingSM) {
                channelIcon(channel)
                VStack(alignment: .leading, spacing: 2) {
                    Text(channel.name)
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: OneDayMetrics.spacingS)
                if let badge {
                    SettingsStatusPill(text: badge.text, tone: badge.tone)
                }
                DisclosureChevron(font: .caption2.weight(.semibold))
            }
            .padding(.vertical, 3)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.channel.\(channel.id)")
        .accessibilityLabel("\(channel.name)，\(subtitle)")
    }

    @ViewBuilder
    private func channelIcon(_ channel: ChannelDescriptor) -> some View {
        if let asset = channel.iconAssetName {
            Image(asset)
                .resizable()
                .scaledToFit()
                .frame(width: 32, height: 32)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5)
                }
                .accessibilityHidden(true)
        } else {
            SettingsGradientBadge(
                symbol: "antenna.radiowaves.left.and.right",
                tint: Color(hex: 0x007AFF),
                size: 32
            )
        }
    }

    private func statusBadge(for channel: ChannelDescriptor) -> (text: String, tone: SettingsStatusTone)? {
        if channel.id == ChannelRegistry.hermesChannelID {
            return (L10n.string("在线"), .healthy)
        }
        guard let status = statusStore.status(for: channel.id) else { return nil }
        switch status.state {
        case "connected": return (L10n.string("已连接"), .healthy)
        case "pending_restart": return (L10n.string("生效中"), .warning)
        case "error": return (L10n.string("异常"), .error)
        default: return nil
        }
    }

    private func rowSubtitle(for channel: ChannelDescriptor) -> String {
        if channel.id == ChannelRegistry.hermesChannelID {
            return L10n.string("网页与接口来的对话")
        }
        switch ChannelRegistry.pairingKind(for: channel.id) {
        case .none:
            return channel.pageSubtitle.isEmpty
                ? L10n.string("查看状态")
                : channel.pageSubtitle
        case .qr:
            return L10n.string("未配对 · 扫码连接")
        case .token:
            guard let status = statusStore.status(for: channel.id)
            else {
                return L10n.string("查看配对与状态")
            }
            switch status.state {
            case "connected":
                return L10n.string("已连接 · 点击管理渠道会话")
            case "pending_restart":
                return L10n.string("正在生效…")
            case "error":
                return status.message?.nilIfBlank
                    ?? L10n.string("连接失败，点按重试")
            default:
                return L10n.string("未配对 · 点按完成设置")
            }
        }
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
