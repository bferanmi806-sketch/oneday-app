import OneDayDesign
import OneDayCore
import SwiftUI

/// 当前服务器详情页（大厂级单密码标准：主表单只认「服务器地址 + 登录密码」，
/// 内部自动换取并轮换对话网关 API_SERVER_KEY；「仅使用 API 密钥」折叠进高级开发者选项）
struct ServerDetailView: View {
    @Environment(AppState.self) private var appState

    @State private var serverText = ""
    @State private var usernameText = ""
    @State private var passwordText = ""
    @State private var apiKeyText = ""
    @State private var showAdvancedKeySection = false
    @State private var isSaving = false
    @State private var saveResult: String?
    @State private var saveFailed = false
    @State private var isSavingKey = false
    @State private var keySaveResult: String?
    @State private var keySaveFailed = false
    @State private var isRetesting = false
    @State private var hasRetested = false
    @State private var retestResult: String?
    @State private var retestFailed = false
    @State private var showDisconnectConfirm = false

    private var heroTone: SettingsStatusTone {
        if appState.gatewayAuthIssueMessage != nil || retestFailed { return .error }
        if hasRetested { return .healthy }
        return appState.config != nil ? .healthy : .warning
    }

    private var heroStatusText: String {
        if appState.gatewayAuthIssueMessage != nil { return "对话通道异常" }
        if retestFailed { return "连接异常" }
        if hasRetested { return "连接正常" }
        return appState.config != nil ? "已连接" : "未连接"
    }

    private var currentHostSummary: String {
        let raw = appState.config?.baseString ?? ""
        return raw.isEmpty ? "尚未配置 Hermes 服务器地址" : raw
    }

    var body: some View {
        List {
            SettingsHeroCard(
                symbol: "server.rack",
                tint: Color(hex: 0x3A3A3C),
                title: "Hermes 服务器",
                subtitle: appState.gatewayAuthIssueMessage ?? currentHostSummary,
                statusText: heroStatusText,
                statusTone: heroTone
            )

            MultiGatewaySection { newAddress, newKey in
                serverText = newAddress
                apiKeyText = newKey
                hasRetested = true
                retestFailed = false
                saveFailed = false
                saveResult = "已热切换至 \(newAddress)"
            }

            Section {
                ServerAddressFieldRow(text: $serverText)
                ServerSecretFieldRow(
                    label: "登录密码",
                    text: $passwordText,
                    placeholder: appState.hasSavedPassword
                        ? "已保存（如需修改或换服请重输）"
                        : "输入 Hermes 面板密码"
                )
            } header: {
                SettingsSectionHeader("服务器与登录密码")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text("只需要一个面板密码即可完成连接，App 会自动向服务器同步并维护内部对话密钥，无需手动复制粘贴。")
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                    if let saveResult {
                        Text(saveResult)
                            .font(.footnote)
                            .foregroundStyle(saveFailed ? Palette.danger : Palette.successText)
                    }
                }
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            Section {
                SettingsPrimaryCapsuleButton(
                    title: isSaving ? "正在验证并同步凭据…" : "验证密码并同步连接",
                    symbol: "checkmark.shield.fill",
                    isLoading: isSaving,
                    isDisabled: !canSaveWithPassword
                ) {
                    Task { await saveWithPassword() }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }

            Section {
                Button {
                    Haptics.selection()
                    Task { await retest() }
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsGradientBadge(symbol: "bolt.horizontal.circle.fill", tint: Color(hex: 0x007AFF), size: 30)
                        Text(isRetesting ? "正在校验控制面与对话面…" : "重新测试并自动同步")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Spacer()
                        if isRetesting {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("测试")
                                .font(.body)
                                .foregroundStyle(Palette.primary)
                        }
                    }
                    .frame(minHeight: 52)
                }
                .disabled(isRetesting)
            } footer: {
                if let retestResult {
                    Text(retestResult)
                        .font(.footnote)
                        .foregroundStyle(retestFailed ? Palette.danger : Palette.successText)
                }
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            Section {
                DisclosureGroup(isExpanded: $showAdvancedKeySection) {
                    ServerSecretFieldRow(
                        label: "API 密钥",
                        text: $apiKeyText,
                        placeholder: "仅开发者 / 无面板密码场景使用"
                    )
                    Button {
                        Haptics.selection()
                        Task { await saveDirectKey() }
                    } label: {
                        HStack {
                            Text(isSavingKey ? "正在验证密钥…" : "仅使用此密钥保存")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(canSaveDirectKey ? Palette.primary : Palette.inkMuted)
                            Spacer()
                            if isSavingKey {
                                ProgressView().controlSize(.small)
                            }
                        }
                        .frame(minHeight: 44)
                    }
                    .disabled(!canSaveDirectKey || isSavingKey)
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsRowIcon(symbol: "key.horizontal")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("高级：手动覆盖 API 密钥")
                                .font(.rowTitleL)
                                .foregroundStyle(Palette.ink)
                            Text("仅当服务器未在 .env 暴露密钥或无面板密码时使用")
                                .font(.rowSubtitle)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                }
            } footer: {
                if let keySaveResult {
                    Text(keySaveResult)
                        .font(.footnote)
                        .foregroundStyle(keySaveFailed ? Palette.danger : Palette.successText)
                }
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            ServerVersionSection()

            Section {
                Button(role: .destructive) {
                    Haptics.selection()
                    showDisconnectConfirm = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "rectangle.portrait.and.arrow.right")
                            .font(.system(size: 16, weight: .semibold))
                        Text("断开连接")
                            .font(.rowTitleL.weight(.semibold))
                    }
                    .foregroundStyle(Palette.danger)
                    .frame(maxWidth: .infinity, minHeight: 50, alignment: .center)
                }
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .confirmAlert(
            isPresented: $showDisconnectConfirm,
            title: "断开连接？",
            message: "将清除这台手机上保存的服务器凭据与登录会话。本地聊天记录保留。",
            actionTitle: "断开"
        ) {
            appState.disconnect()
        }
        .navigationTitle("当前服务器")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if serverText.isEmpty {
                serverText = appState.config?.baseString ?? ""
            }
            if usernameText.isEmpty {
                usernameText = appState.config?.username ?? ""
            }
            if apiKeyText.isEmpty {
                apiKeyText = appState.apiKey ?? ""
            }
        }
    }

    private var canSaveWithPassword: Bool {
        let trimmedServer = serverText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPassword = passwordText.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmedServer.isEmpty && !trimmedPassword.isEmpty && !isSaving
    }

    private var canSaveDirectKey: Bool {
        let trimmedServer = serverText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = apiKeyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedServer.isEmpty, !trimmedKey.isEmpty else { return false }
        return trimmedServer != (appState.config?.baseString ?? "")
            || trimmedKey != (appState.apiKey ?? "")
    }

    private func saveWithPassword() async {
        saveResult = nil
        guard let config = ServerConfig(rawInput: serverText) else {
            saveFailed = true
            saveResult = HermesError.invalidServerAddress.userMessage
            Haptics.error()
            return
        }
        let pwd = passwordText.trimmingCharacters(in: .whitespacesAndNewlines)
        isSaving = true
        defer { isSaving = false }
        do {
            _ = try await appState.connectWithPassword(
                config: config,
                username: usernameText.trimmingCharacters(in: .whitespacesAndNewlines),
                password: pwd
            )
            appState.activatePreparedConnection()
            serverText = config.baseString
            passwordText = ""
            apiKeyText = appState.apiKey ?? apiKeyText
            saveFailed = false
            hasRetested = true
            retestFailed = false
            saveResult = "已通过密码验证并自动同步最新服务器对话密钥。"
            Haptics.success()
        } catch {
            saveFailed = true
            if let failure = error as? OnboardingFailure {
                saveResult = failure.message
            } else {
                saveResult = (error as? HermesError)?.userMessage ?? "验证失败，请确认服务器地址与密码是否正确。"
            }
            Haptics.error()
        }
    }

    private func saveDirectKey() async {
        keySaveResult = nil
        guard let config = ServerConfig(rawInput: serverText) else {
            keySaveFailed = true
            keySaveResult = HermesError.invalidServerAddress.userMessage
            Haptics.error()
            return
        }
        let key = apiKeyText.trimmingCharacters(in: .whitespacesAndNewlines)
        isSavingKey = true
        defer { isSavingKey = false }
        do {
            try await appState.connectDirect(config: config, apiKey: key)
            serverText = config.baseString
            apiKeyText = appState.apiKey ?? key
            keySaveFailed = false
            hasRetested = true
            retestFailed = false
            keySaveResult = "已保存并校验通过，待发消息将自动重发。"
            Haptics.success()
        } catch {
            keySaveFailed = true
            keySaveResult = (error as? HermesError)?.userMessage ?? "保存失败，请确认密钥有效。"
            Haptics.error()
        }
    }

    private func retest() async {
        isRetesting = true
        retestResult = nil
        defer { isRetesting = false }
        let ready = await appState.verifyGatewayReadinessIfNeeded(force: true)
        if ready {
            do {
                try await appState.retestConnection()
                retestFailed = false
                hasRetested = true
                retestResult = "控制面与对话通道全部正常。"
                Haptics.success()
                return
            } catch {
                retestFailed = true
                hasRetested = true
                retestResult = (error as? HermesError)?.userMessage ?? "连接校验失败。"
                Haptics.error()
                return
            }
        }
        retestFailed = true
        hasRetested = true
        retestResult = appState.gatewayAuthIssueMessage ?? "对话通道校验失败，请重新验证密码或展开下方高级选项更新密钥。"
        Haptics.error()
    }
}
