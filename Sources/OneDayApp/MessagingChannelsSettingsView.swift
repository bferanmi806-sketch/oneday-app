import OneDayCore
import OneDayDesign
import SwiftUI

/// 设置「消息渠道」：承接原抽屉频道区——配对、平台
/// 状态、服务器会话浏览。日常切会话仍走抽屉旁聊与
/// 「全部对话」；本页只做低频配置与渠道面入口。
struct MessagingChannelsSettingsView: View {
    @Environment(AppState.self) private var appState
    @State private var statusStore = ChannelStatusStore()

    var body: some View {
        List {
            Section {
                ForEach(ChannelRegistry.drawerList) { channel in
                    channelRow(channel)
                }
            } header: {
                SettingsSectionHeader(L10n.string("可用渠道"))
            } footer: {
                Text("配对与连接状态在这里管理。日常聊天仍从抽屉或「全部对话」进入；服务器会话也可在全部对话里打开并续聊。")
                    .font(.captionText)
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
        return Button {
            appState.router.pendingOpenChannelID = channel.id
        } label: {
            HStack(spacing: OneDayMetrics.spacingSM) {
                channelIcon(channel)
                VStack(alignment: .leading, spacing: OneDayMetrics.spacingMicro) {
                    Text(channel.name)
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.rowSubtitle)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: OneDayMetrics.spacingS)
                DisclosureChevron(font: .caption2.weight(.semibold))
            }
            .frame(minHeight: OneDayMetrics.settingsRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.channel.\(channel.id)")
        .accessibilityLabel("\(channel.name)，\(subtitle)")
    }

    @ViewBuilder
    private func channelIcon(_ channel: ChannelDescriptor) -> some View {
        Group {
            if let asset = channel.iconAssetName {
                Image(asset)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(
                        cornerRadius: 6, style: .continuous
                    ))
            } else {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 17, weight: .regular))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 28, height: 28)
            }
        }
        .frame(
            width: OneDayMetrics.iconSlot,
            height: OneDayMetrics.iconSlot
        )
        .accessibilityHidden(true)
    }

    /// 行副文案：Hermes 说明来源；平台按配对状态给
    /// 已连接／未配对／连接中／失败原因。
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
                return L10n.string("已连接")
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
