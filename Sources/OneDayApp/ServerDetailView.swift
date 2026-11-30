import OneDayDesign
import OneDayCore
import SwiftUI

/// 当前服务器详情页（大厂级 iOS 26 标准：顶部 Hero 状态卡 + 多网关切换 + 凭据表单 + 蓝渐变主操作按钮）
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
        return appState.config != nil ? .healthy : .warning
    }

    private var heroStatusText: String {
        if retestFailed { return "连接异常" }
        if hasRetested { return "连接正常" }
        return appState.config != nil ? "已配置" : "未连接"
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
                subtitle: currentHostSummary,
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
                SettingsPrimaryCapsuleButton(
                    title: isSaving ? "正在测试并保存…" : "保存并测试连接",
                    symbol: "checkmark.shield.fill",
                    isLoading: isSaving,
                    isDisabled: !isEdited
                ) {
                    Task { await save() }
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
                        Text(isRetesting ? "正在重新测试…" : "重新测试当前连接")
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
            if apiKeyText.isEmpty {
                apiKeyText = appState.apiKey ?? ""
            }
        }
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
