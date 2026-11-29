import OneDayDesign
import OneDayCore
import SwiftUI

/// 当前服务器详情页（统一原生 iOS 26 List(.insetGrouped) + Hero 摘要卡，
/// 彻底替换旧版手绘 ScrollView + .odGroup() 拼接风格）
struct ServerDetailView: View {
    @Environment(AppState.self) private var appState

    @State private var serverText = ""
    @State private var apiKeyText = ""
    @State private var isSaving = false
    @State private var saveResult: String?
    @State private var saveFailed = false
    @State private var isRetesting = false
    @State private var hasRetested = false
    @State private var retestResult: String?
    @State private var retestFailed = false
    @State private var showDisconnectConfirm = false

    private var heroTone: SettingsStatusTone {
        if retestFailed { return .error }
        if hasRetested { return .healthy }
        return appState.config != nil ? .neutral : .warning
    }

    private var heroStatusText: String {
        if retestFailed { return "连接异常" }
        if hasRetested { return "连接正常" }
        return appState.config != nil ? "已保存凭据" : "未连接"
    }

    var body: some View {
        List {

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
                    label: "密钥",
                    text: $apiKeyText,
                    placeholder: "Hermes 的 Bearer 密钥"
                )
            } header: {
                SettingsSectionHeader("连接凭据")
            } footer: {
                if let saveResult {
                    Text(saveResult)
                        .font(.footnote)
                        .foregroundStyle(saveFailed ? Palette.danger : Palette.successText)
                }
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            Section {
                Button {
                    Task { await save() }
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsRowIcon(
                            symbol: "checkmark.circle",
                            color: isEdited && !isSaving ? Palette.primary : Palette.inkMuted
                        )
                        Text(isSaving ? "正在测试…" : "保存并测试")
                            .font(.rowTitleL.weight(.medium))
                            .foregroundStyle(isEdited && !isSaving ? Palette.primary : Palette.inkMuted)
                        Spacer()
                        if isSaving {
                            ProgressView()
                        }
                    }
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                }
                .disabled(isSaving || !isEdited)
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)

                Button {
                    Task { await retest() }
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsRowIcon(symbol: "antenna.radiowaves.left.and.right")
                        Text("重新测试连接")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Spacer()
                        if isRetesting {
                            ProgressView()
                        }
                    }
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                }
                .disabled(isRetesting)
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            } footer: {
                if let retestResult {
                    Text(retestResult)
                        .font(.footnote)
                        .foregroundStyle(retestFailed ? Palette.danger : Palette.successText)
                }
            }

            Section {
                NavigationLink(value: SettingsRoute.pairingManagement) {
                    serverLinkRow(icon: "person.badge.key", title: "平台用户配对")
                }
                NavigationLink(value: SettingsRoute.envVars) {
                    serverLinkRow(icon: "key", title: "环境变量与密钥")
                }
                NavigationLink(value: SettingsRoute.connectionSelfCheck) {
                    serverLinkRow(icon: "antenna.radiowaves.left.and.right", title: "连接自检")
                }
                NavigationLink(value: SettingsRoute.healthCheck) {
                    serverLinkRow(icon: "stethoscope", title: "体检与存档")
                }
                NavigationLink(value: SettingsRoute.logs) {
                    serverLinkRow(icon: "doc.text", title: "系统日志")
                }
            } header: {
                SettingsSectionHeader("管理与诊断")
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            ServerVersionSection()

            Section {
                Button(role: .destructive) {
                    showDisconnectConfirm = true
                } label: {
                    Text("断开连接")
                        .font(.rowTitleL.weight(.medium))
                        .foregroundStyle(Palette.danger)
                        .frame(maxWidth: .infinity, minHeight: OneDayMetrics.settingsRowHeight, alignment: .center)
                }
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .confirmationDialog(
            "断开连接？",
            isPresented: $showDisconnectConfirm,
            titleVisibility: .visible
        ) {
            Button("断开连接", role: .destructive) {
                appState.disconnect()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清除这台手机上保存的服务器凭据与登录会话。本地聊天记录保留。")
        }
        .navigationTitle("当前服务器")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if serverText.isEmpty {
                serverText = appState.config?.baseString ?? ""
            }
            if apiKeyText.isEmpty {
                apiKeyText = appState.apiKey ?? ""
            }
        }
    }

    private func serverLinkRow(icon: String, title: String) -> some View {
        HStack(spacing: OneDayMetrics.spacingSM) {
            SettingsRowIcon(symbol: icon)
            Text(title)
                .font(.rowTitleL)
                .foregroundStyle(Palette.ink)
            Spacer(minLength: OneDayMetrics.spacingS)
        }
        .frame(minHeight: OneDayMetrics.settingsRowHeight)
    }

    private var isEdited: Bool {
        serverText != (appState.config?.baseString ?? "")
            || apiKeyText != (appState.apiKey ?? "")
    }

    private func save() async {
        saveResult = nil
        guard let config = ServerConfig(rawInput: serverText) else {
            saveFailed = true
            saveResult = HermesError.invalidServerAddress.userMessage
            Haptics.error()
            return
        }
        isSaving = true
        defer { isSaving = false }
        do {
            try await appState.connectDirect(config: config, apiKey: apiKeyText)
            serverText = config.baseString
            apiKeyText = appState.apiKey ?? apiKeyText
            saveFailed = false
            hasRetested = true
            retestFailed = false
            saveResult = "已保存：健康检查与密钥验证全部通过。"
            Haptics.success()
        } catch {
            saveFailed = true
            saveResult = (error as? HermesError)?.userMessage ?? "保存失败，请稍后再试。"
            Haptics.error()
        }
    }

    private func retest() async {
        isRetesting = true
        retestResult = nil
        defer { isRetesting = false }
        do {
            try await appState.retestConnection()
            retestFailed = false
            hasRetested = true
            retestResult = "连接正常：所有校验已通过。"
            Haptics.success()
        } catch {
            retestFailed = true
            hasRetested = true
            retestResult = (error as? HermesError)?.userMessage ?? "连接失败。"
            Haptics.error()
        }
    }
}
