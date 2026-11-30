import OneDayCore
import OneDayDesign
import SwiftUI

/// 设置「消息渠道」（服务端 Schema 驱动 + 统一动态模板）：
/// 1. 顶部固定展示内置 Hermes 网页/接口会话入口；
/// 2. 下方直接遍历 Hermes 官方 GET /api/messaging/platforms 返回的全部平台，
///    服务端升级新增任何频道 App 零发版自动出现；
/// 3. 本地 ChannelRegistry 仅作轻量品牌增强（图标/中文名/专属会话入口），
///    所有平台统一套用 DynamicMessagingChannelConfigView 动态表单模板。
struct MessagingChannelsSettingsView: View {
    @Environment(AppState.self) private var appState
    @State private var statusStore = ChannelStatusStore()

    private static let excludedInternalIDs: Set<String> = [
        "api_server", "web", "cli", "local",
    ]

    /// 服务端返回的官方平台列表（已连接/已配置优先，其余保持服务端原序）
    private var visibleOfficialPlatforms: [MessagingPlatformEntry] {
        let filtered = statusStore.officialPlatforms.filter {
            !Self.excludedInternalIDs.contains($0.id.lowercased())
        }
        return filtered.sorted { lhs, rhs in
            let lScore = sortScore(for: lhs)
            let rScore = sortScore(for: rhs)
            if lScore != rScore { return lScore < rScore }
            return false
        }
    }

    private func sortScore(for entry: MessagingPlatformEntry) -> Int {
        if entry.gatewayRunning && entry.state == "connected" { return 0 }
        if entry.enabled && entry.configured { return 1 }
        if entry.configured { return 2 }
        return 3
    }

    private var connectedCount: Int {
        let serverConnected = visibleOfficialPlatforms.filter {
            $0.gatewayRunning && $0.state == "connected"
        }.count
        // 内置 Hermes 网页与接口通道始终在线
        return 1 + serverConnected
    }

    var body: some View {
        List {
            SettingsHeroCard(
                symbol: "bubble.left.and.bubble.right.fill",
                tint: Color(hex: 0x34C759),
                title: L10n.string("消息渠道"),
                subtitle: "自动同步 Hermes 官方支持的全部消息平台，统一配置凭据并接入同一套记忆与技能。",
                statusText: "已连 \(connectedCount) 个",
                statusTone: connectedCount > 0 ? .healthy : .neutral
            )

            Section {
                hermesBuiltInRow
            } header: {
                SettingsSectionHeader(L10n.string("内置通道"))
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            Section {
                if statusStore.isLoading && visibleOfficialPlatforms.isEmpty {
                    HStack(spacing: OneDayMetrics.spacingS) {
                        ProgressView()
                        Text("正在同步服务器支持的渠道…")
                            .font(.subheadline)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    .padding(.vertical, 8)
                } else if !visibleOfficialPlatforms.isEmpty {
                    ForEach(visibleOfficialPlatforms) { platform in
                        NavigationLink {
                            DynamicMessagingChannelConfigView(
                                platform: platform,
                                statusStore: statusStore
                            )
                        } label: {
                            officialPlatformRow(platform)
                        }
                        .accessibilityIdentifier("settings.channel.\(platform.id)")
                    }
                } else {
                    // 离线或旧接口未返回时，回落本地注册表保证页面不空
                    ForEach(
                        ChannelRegistry.drawerList.filter {
                            $0.id != ChannelRegistry.hermesChannelID
                        }
                    ) { channel in
                        fallbackChannelRow(channel)
                    }
                }
            } header: {
                SettingsSectionHeader(
                    visibleOfficialPlatforms.isEmpty
                        ? L10n.string("可用渠道")
                        : "官方支持渠道（\(visibleOfficialPlatforms.count)）"
                )
            } footer: {
                if let err = statusStore.loadError, !err.isEmpty {
                    Text(err)
                        .font(.footnote)
                        .foregroundStyle(Palette.danger)
                } else {
                    Text("渠道清单与配置项直接读取自 Hermes 官方接口；保存后会自动触发网关生效。")
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                }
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

    private var hermesBuiltInRow: some View {
        let descriptor = ChannelRegistry.descriptor(
            for: ChannelRegistry.hermesChannelID
        )
        return Button {
            Haptics.selection()
            appState.router.pendingOpenChannelID = ChannelRegistry.hermesChannelID
        } label: {
            HStack(spacing: OneDayMetrics.spacingSM) {
                channelIcon(id: ChannelRegistry.hermesChannelID, descriptor: descriptor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(descriptor?.name ?? "Hermes")
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Text(L10n.string("网页与接口来的对话"))
                        .font(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: OneDayMetrics.spacingS)
                SettingsStatusPill(text: L10n.string("在线"), tone: .healthy)
                DisclosureChevron(font: .caption2.weight(.semibold))
            }
            .padding(.vertical, 3)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.channel.\(ChannelRegistry.hermesChannelID)")
    }

    private func officialPlatformRow(_ platform: MessagingPlatformEntry) -> some View {
        let descriptor = ChannelRegistry.descriptor(for: platform.id)
        let title = Self.displayName(for: platform, descriptor: descriptor)
        let subtitle = Self.rowSubtitle(for: platform, descriptor: descriptor)
        let badge = Self.statusBadge(for: platform)
        return HStack(spacing: OneDayMetrics.spacingSM) {
            channelIcon(id: platform.id, descriptor: descriptor)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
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
        }
        .padding(.vertical, 3)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
        .accessibilityLabel("\(title)，\(subtitle)")
    }

    private func fallbackChannelRow(_ channel: ChannelDescriptor) -> some View {
        Button {
            Haptics.selection()
            appState.router.pendingOpenChannelID = channel.id
        } label: {
            HStack(spacing: OneDayMetrics.spacingSM) {
                channelIcon(id: channel.id, descriptor: channel)
                VStack(alignment: .leading, spacing: 2) {
                    Text(channel.name)
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Text(L10n.string("查看配对与状态"))
                        .font(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
                Spacer(minLength: OneDayMetrics.spacingS)
                DisclosureChevron(font: .caption2.weight(.semibold))
            }
            .padding(.vertical, 3)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settings.channel.\(channel.id)")
    }

    @ViewBuilder
    private func channelIcon(id: String, descriptor: ChannelDescriptor?) -> some View {
        if let asset = descriptor?.iconAssetName {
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
                symbol: Self.fallbackSymbol(for: id),
                tint: Self.fallbackTint(for: id),
                size: 32
            )
        }
    }

    static func displayName(
        for platform: MessagingPlatformEntry,
        descriptor: ChannelDescriptor?
    ) -> String {
        if let localName = descriptor?.name, !localName.isEmpty {
            return localName
        }
        if let serverName = platform.name?.trimmingCharacters(in: .whitespacesAndNewlines),
           !serverName.isEmpty {
            return serverName
        }
        return platform.id
            .replacingOccurrences(of: "_", with: " ")
            .capitalized
    }

    static func statusBadge(
        for platform: MessagingPlatformEntry
    ) -> (text: String, tone: SettingsStatusTone)? {
        if platform.gatewayRunning && platform.state == "connected" {
            return (L10n.string("已连接"), .healthy)
        }
        if ["error", "fatal", "startup_failed"].contains(platform.state) {
            return (L10n.string("异常"), .error)
        }
        if platform.enabled && platform.configured {
            return (L10n.string("生效中"), .warning)
        }
        if platform.configured && !platform.enabled {
            return (L10n.string("已停用"), .neutral)
        }
        return nil
    }

    static func rowSubtitle(
        for platform: MessagingPlatformEntry,
        descriptor: ChannelDescriptor?
    ) -> String {
        if let err = platform.errorMessage?.nilIfBlank,
           ["error", "fatal", "startup_failed"].contains(platform.state) {
            return err
        }
        if platform.gatewayRunning && platform.state == "connected" {
            return L10n.string("已连接 · 点击管理配置")
        }
        if platform.enabled && platform.configured {
            return L10n.string("正在等待网关生效…")
        }
        if let desc = platform.description?.nilIfBlank {
            return desc
        }
        if let sub = descriptor?.pageSubtitle.nilIfBlank {
            return sub
        }
        let reqCount = platform.envVars.filter(\.required).count
        return reqCount > 0
            ? "未配置 · 需填写 \(reqCount) 项必填参数"
            : L10n.string("未配置 · 点击设置")
    }

    static func fallbackSymbol(for id: String) -> String {
        switch id.lowercased() {
        case "email", "mail": return "envelope.fill"
        case "sms": return "message.fill"
        case "matrix": return "square.grid.2x2.fill"
        case "line": return "bubble.left.fill"
        case "signal": return "lock.shield.fill"
        case "wecom", "weixin", "wechat": return "message.badge.filled.fill"
        case "mattermost", "teams", "rocketchat": return "person.3.fill"
        default: return "antenna.radiowaves.left.and.right"
        }
    }

    static func fallbackTint(for id: String) -> Color {
        switch id.lowercased() {
        case "email", "mail": return Color(hex: 0x007AFF)
        case "sms", "line", "wecom", "weixin": return Color(hex: 0x34C759)
        case "matrix", "signal": return Color(hex: 0x5856D6)
        case "mattermost", "teams": return Color(hex: 0xFF9500)
        default: return Color(hex: 0x0A84FF)
        }
    }
}

/// 统一动态频道配置模板：根据官方 GET /api/messaging/platforms 返回的 env_vars
/// 自动渲染开关、必填/选填字段、已配置态与清除操作，零硬编码适配全部官方平台。
struct DynamicMessagingChannelConfigView: View {
    @Environment(AppState.self) private var appState
    let platform: MessagingPlatformEntry
    let statusStore: ChannelStatusStore

    @State private var enabled: Bool
    @State private var fieldValues: [String: String] = [:]
    @State private var clearedKeys: Set<String> = []
    @State private var isSaving = false
    @State private var noticeMessage: String?
    @State private var errorMessage: String?

    init(platform: MessagingPlatformEntry, statusStore: ChannelStatusStore) {
        self.platform = platform
        self.statusStore = statusStore
        _enabled = State(initialValue: platform.enabled || !platform.configured)
    }

    private var livePlatform: MessagingPlatformEntry {
        statusStore.officialPlatform(for: platform.id) ?? platform
    }

    private var descriptor: ChannelDescriptor? {
        ChannelRegistry.descriptor(for: platform.id)
    }

    private var displayTitle: String {
        MessagingChannelsSettingsView.displayName(
            for: livePlatform, descriptor: descriptor
        )
    }

    private var heroBadge: (text: String, tone: SettingsStatusTone) {
        if let badge = MessagingChannelsSettingsView.statusBadge(for: livePlatform) {
            return badge
        }
        return (L10n.string("未配置"), .neutral)
    }

    var body: some View {
        List {
            SettingsHeroCard(
                symbol: MessagingChannelsSettingsView.fallbackSymbol(for: livePlatform.id),
                tint: MessagingChannelsSettingsView.fallbackTint(for: livePlatform.id),
                title: displayTitle,
                subtitle: livePlatform.description?.nilIfBlank
                    ?? "配置 \(displayTitle) 的官方环境变量，保存后将自动同步到 Hermes 网关。",
                statusText: heroBadge.text,
                statusTone: heroBadge.tone
            )

            if let err = livePlatform.errorMessage?.nilIfBlank,
               ["error", "fatal", "startup_failed"].contains(livePlatform.state) {
                Section {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(Palette.danger)
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            }

            Section {
                Toggle("启用此渠道", isOn: $enabled)
                    .tint(Palette.primary)
            } header: {
                SettingsSectionHeader("状态开关")
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            if !livePlatform.envVars.isEmpty {
                Section {
                    ForEach(livePlatform.envVars) { envVar in
                        envVarField(envVar)
                    }
                } header: {
                    SettingsSectionHeader("连接参数")
                } footer: {
                    Text("已配置的参数留空表示保持原值不变；如需清空请点右侧「清除」。")
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            }

            Section {
                Button {
                    Task { await save() }
                } label: {
                    HStack {
                        Spacer()
                        if isSaving {
                            ProgressView()
                                .padding(.trailing, 6)
                        }
                        Text(isSaving ? "正在保存并生效…" : "保存并重启网关")
                            .font(.body.weight(.semibold))
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .disabled(isSaving)
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            if descriptor != nil || livePlatform.docsURL?.nilIfBlank != nil {
                Section {
                    if descriptor != nil {
                        Button {
                            Haptics.selection()
                            appState.router.pendingOpenChannelID = livePlatform.id
                        } label: {
                            HStack {
                                Label("打开专属向导与渠道会话", systemImage: "bubble.left.and.text.bubble.right")
                                    .foregroundStyle(Palette.ink)
                                Spacer()
                                DisclosureChevron(font: .caption2.weight(.semibold))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    if let docsRaw = livePlatform.docsURL?.nilIfBlank,
                       let url = URL(string: docsRaw) {
                        Link(destination: url) {
                            HStack {
                                Label("查看官方配置文档", systemImage: "book")
                                    .foregroundStyle(Palette.primary)
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Palette.inkMuted)
                            }
                        }
                    }
                } header: {
                    SettingsSectionHeader("更多")
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            }

            if let noticeMessage {
                Section {
                    Label(noticeMessage, systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(Palette.success)
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "xmark.octagon.fill")
                        .font(.footnote)
                        .foregroundStyle(Palette.danger)
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle(displayTitle)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func envVarField(_ envVar: MessagingEnvVar) -> some View {
        let isCleared = clearedKeys.contains(envVar.key)
        let binding = Binding<String>(
            get: { fieldValues[envVar.key] ?? "" },
            set: { newValue in
                fieldValues[envVar.key] = newValue
                if !newValue.isEmpty {
                    clearedKeys.remove(envVar.key)
                }
            }
        )
        let isSecret = Self.isSecretKey(envVar)
        let placeholder: String = {
            if isCleared { return "保存后将清除" }
            if envVar.isSet { return "已配置（留空保持不变）" }
            return envVar.required ? "必填" : "选填"
        }()

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(envVar.label?.nilIfBlank ?? Self.humanizeEnvKey(envVar.key))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.ink)
                if envVar.required {
                    Text("必填")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Palette.primary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Palette.primaryTint, in: Capsule())
                }
                Spacer(minLength: 4)
                if envVar.isSet && !isCleared {
                    Text("已配置")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Palette.success)
                    Button("清除") {
                        clearedKeys.insert(envVar.key)
                        fieldValues[envVar.key] = ""
                    }
                    .font(.caption2)
                    .foregroundStyle(Palette.danger)
                    .buttonStyle(.plain)
                } else if isCleared {
                    Button("撤销清除") {
                        clearedKeys.remove(envVar.key)
                    }
                    .font(.caption2)
                    .foregroundStyle(Palette.primary)
                    .buttonStyle(.plain)
                }
            }

            Group {
                if isSecret {
                    SecureField(placeholder, text: binding)
                } else {
                    TextField(placeholder, text: binding)
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .font(.callout)
            .foregroundStyle(Palette.ink)

            Text(envVar.description?.nilIfBlank ?? envVar.key)
                .font(.caption2)
                .foregroundStyle(Palette.inkMuted)
                .lineLimit(2)
        }
        .padding(.vertical, 4)
    }

    private func save() async {
        errorMessage = nil
        noticeMessage = nil

        var envPayload: [String: String] = [:]
        for envVar in livePlatform.envVars {
            let trimmed = (fieldValues[envVar.key] ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                envPayload[envVar.key] = trimmed
            }
        }
        let clearList = Array(clearedKeys)

        if enabled {
            let missingRequired = livePlatform.envVars.filter { envVar in
                guard envVar.required else { return false }
                let hasNew = envPayload[envVar.key] != nil
                let keptExisting = envVar.isSet && !clearedKeys.contains(envVar.key)
                return !hasNew && !keptExisting
            }
            if !missingRequired.isEmpty {
                let names = missingRequired
                    .map { $0.label?.nilIfBlank ?? Self.humanizeEnvKey($0.key) }
                    .joined(separator: "、")
                errorMessage = "还差必填参数：\(names)"
                Haptics.error()
                return
            }
        }

        isSaving = true
        defer { isSaving = false }
        do {
            let receipt = try await statusStore.submitDynamicConfig(
                appState: appState,
                platform: livePlatform.id,
                enabled: enabled,
                env: envPayload,
                clearEnv: clearList
            )
            fieldValues.removeAll()
            clearedKeys.removeAll()
            noticeMessage = receipt.applyError ?? receipt.message ?? "配置已保存"
            Haptics.success()
        } catch let err as ChannelsBridgeError {
            errorMessage = ChannelStatusStore.message(for: err)
            Haptics.error()
        } catch {
            errorMessage = "保存失败，请稍后再试"
            Haptics.error()
        }
    }

    private static func isSecretKey(_ envVar: MessagingEnvVar) -> Bool {
        if let secret = envVar.secret { return secret }
        let upper = envVar.key.uppercased()
        return upper.contains("TOKEN")
            || upper.contains("SECRET")
            || upper.contains("PASSWORD")
            || upper.contains("PASSWD")
            || upper.contains("API_KEY")
            || upper.contains("PRIVATE_KEY")
    }

    private static func humanizeEnvKey(_ key: String) -> String {
        key.replacingOccurrences(of: "_", with: " ")
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
