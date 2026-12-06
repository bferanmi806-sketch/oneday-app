import Foundation
import OneDayCore
import OneDayDesign
import SwiftUI

/// 自定义模型供应商端点与多 Key 凭据池管理（Hermes v0.23.0）：
/// 统一收口 `/api/providers/custom-endpoints*` 与 `/api/credentials/pool*`，
/// 支持 OpenAI 兼容端点的一键连通性探测、设为默认、增删编辑，以及多 Key 轮询池管理。
struct CustomEndpointsAndPoolView: View {
    @Environment(AppState.self) private var appState

    @State private var selectedSegment = 0
    @State private var loadedEndpoints: [CustomModelEndpoint]?
    private var endpoints: [CustomModelEndpoint] { loadedEndpoints ?? [] }
    @State private var currentProvider: String?
    @State private var loadedPool: [CredentialPoolProviderGroup]?
    private var poolGroups: [CredentialPoolProviderGroup] { loadedPool ?? [] }
    @State private var loadID: UUID?
    @State private var errorText: String?
    @State private var showAddEndpointSheet = false
    @State private var showAddPoolKeySheet = false

    var body: some View {
        List {
            SettingsHeroCard(
                symbol: "point.3.connected.trianglepath.dotted",
                tint: DesignTokens.accent,
                title: "地址",
                subtitle: "自建接口和多把密钥。",
                statusText: selectedSegment == 0 ? "\(endpoints.count) 个端点" : "\(totalPoolKeys) 把密钥",
                statusTone: .healthy
            )

            Section {
                Picker("管理视图", selection: $selectedSegment) {
                    Text("自定义地址").tag(0)
                    Text("多 Key 凭据池").tag(1)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            }

            if selectedSegment == 0 {
                endpointsContent
            } else {
                credentialPoolContent
            }
            if let errorText {
                Section {
                    Label(errorText, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(DesignTokens.danger)
                }
                .listRowBackground(DesignTokens.rowBackground)
            }
        }
        .pageSelectionMotion(selectedSegment)
        .settingsListLayout()
        .navigationTitle("地址")
        .modifier(SettingsDetailTitle())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.selection()
                    if selectedSegment == 0 {
                        showAddEndpointSheet = true
                    } else {
                        showAddPoolKeySheet = true
                    }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(selectedSegment == 0 ? "新增自定义地址" : "新增凭据池密钥")
            }
        }
        .refreshable {
            await loadAll()
        }
        .task {
            await loadAll()
        }
        .blurScaleSheet(isPresented: $showAddEndpointSheet) {
            AddCustomEndpointSheet {
                await loadAll()
            }
        }
        .blurScaleSheet(isPresented: $showAddPoolKeySheet) {
            AddCredentialPoolKeySheet {
                await loadAll()
            }
        }
    }

    private var totalPoolKeys: Int {
        poolGroups.reduce(0) { $0 + $1.entries.count }
    }

    @ViewBuilder
    private var endpointsContent: some View {
        Section {
            if loadedEndpoints == nil && errorText == nil {
                HStack {
                    ProgressView()
                    Text("正在加载自定义地址…")
                        .font(.rowSubtitle)
                        .foregroundStyle(DesignTokens.secondaryText)
                }
            } else if loadedEndpoints?.isEmpty == true {
                VStack(alignment: .leading, spacing: 6) {
                    Text("暂未配置自定义模型地址")
                        .font(.rowTitleL)
                        .foregroundStyle(DesignTokens.primaryText)
                    Text("点击右上角 + 添加 OpenAI 兼容接口地址，并一键测试 /models 连通性。")
                        .font(.footnote)
                        .foregroundStyle(DesignTokens.secondaryText)
                }
                .padding(.vertical, 6)
            } else {
                ForEach(endpoints) { endpoint in
                    endpointRow(endpoint)
                }
            }
        } header: {
            SettingsSectionHeader("已配置端点")
        }
        .listRowBackground(DesignTokens.rowBackground)
    }

    private func endpointRow(_ endpoint: CustomModelEndpoint) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: OneDayMetrics.spacingS) {
                SettingsRowIcon(
                    symbol: endpoint.isCurrent ? "checkmark.seal.fill" : "server.rack",
                    color: endpoint.isCurrent ? DesignTokens.success : DesignTokens.accent
                )
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(endpoint.name)
                            .font(.rowTitleL)
                            .foregroundStyle(DesignTokens.primaryText)
                        if endpoint.isCurrent {
                            SettingsStatusPill(text: "当前默认", tone: .healthy)
                        }
                    }
                    Text(endpoint.baseURL)
                        .font(.caption.monospaced())
                        .foregroundStyle(DesignTokens.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
            }

            HStack(spacing: 12) {
                if !endpoint.model.isEmpty {
                    Label(endpoint.model, systemImage: "cpu")
                        .font(.caption)
                        .foregroundStyle(DesignTokens.secondaryText)
                }
                Label(endpoint.hasAPIKey ? "已设密钥" : "无密钥", systemImage: endpoint.hasAPIKey ? "key.fill" : "key")
                    .font(.caption)
                    .foregroundStyle(endpoint.hasAPIKey ? DesignTokens.successText : DesignTokens.tertiaryText)
                Spacer()
                if !endpoint.isCurrent {
                    Button("设为默认") {
                        Task { await activate(endpoint) }
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(.vertical, 4)
        .springSwipeActions(trailing: [
            .destructive(doneTitle: "已删除") {
                Task { await deleteEndpoint(endpoint) }
            },
        ])
    }

    @ViewBuilder
    private var credentialPoolContent: some View {
        if loadedPool == nil && errorText == nil {
            Section {
                HStack {
                    ProgressView()
                    Text("正在加载凭据池…")
                        .font(.rowSubtitle)
                        .foregroundStyle(DesignTokens.secondaryText)
                }
            }
            .listRowBackground(DesignTokens.rowBackground)
        } else if loadedPool?.isEmpty == true {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("凭据池为空")
                        .font(.rowTitleL)
                        .foregroundStyle(DesignTokens.primaryText)
                    Text("为同一模型供应商添加多把 API Key，Hermes 将自动切换与故障转移，降低限流风险。")
                        .font(.footnote)
                        .foregroundStyle(DesignTokens.secondaryText)
                }
                .padding(.vertical, 6)
            }
            .listRowBackground(DesignTokens.rowBackground)
        } else {
            ForEach(poolGroups) { group in
                Section {
                    ForEach(group.entries) { entry in
                        HStack(spacing: OneDayMetrics.spacingSM) {
                            SettingsRowIcon(symbol: "key.radiowaves.forward.fill", color: DesignTokens.systemPurple)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(entry.label)
                                        .font(.rowTitleL)
                                        .foregroundStyle(DesignTokens.primaryText)
                                    Text("#\(entry.index)")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(DesignTokens.secondaryText)
                                }
                                Text(entry.tokenPreview.isEmpty ? entry.authType : entry.tokenPreview)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(DesignTokens.secondaryText)
                                Text("已调用 \(entry.requestCount) 次 · 来源 \(entry.source)")
                                    .font(.caption2)
                                    .foregroundStyle(DesignTokens.secondaryText)
                            }
                            Spacer()
                            if let status = entry.lastStatus, !status.isEmpty {
                                SettingsStatusPill(
                                    text: status,
                                    tone: status.lowercased().contains("ok") ? .healthy : .warning
                                )
                            }
                        }
                        .springSwipeActions(trailing: [
                            .destructive("移除", doneTitle: "已移除") {
                                Task { await deletePoolEntry(provider: group.provider, index: entry.index) }
                            },
                        ])
                    }
                } header: {
                    SettingsSectionHeader(group.provider.uppercased())
                }
                .listRowBackground(DesignTokens.rowBackground)
            }
        }
    }

    private func loadAll() async {
        let id = UUID()
        loadID = id

        do {
            let epResp = try await appState.performAdmin { client, config in
                try await client.customEndpoints(config: config)
            }
            guard !Task.isCancelled, loadID == id else { return }
            loadedEndpoints = epResp.endpoints
            currentProvider = epResp.currentProvider

            let pool = try await appState.performAdmin { client, config in
                try await client.credentialPool(config: config)
            }
            guard !Task.isCancelled, loadID == id else { return }
            loadedPool = pool
            errorText = nil
        } catch {
            guard !Task.isCancelled, loadID == id else { return }
            errorText = error.localizedDescription
        }
    }

    private func activate(_ endpoint: CustomModelEndpoint) async {
        do {
            try await appState.performAdmin { client, config in
                try await client.activateCustomEndpoint(config: config, endpointID: endpoint.id)
            }
            await appState.refreshModelCatalogForced()
            Haptics.success()
            await loadAll()
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func deleteEndpoint(_ endpoint: CustomModelEndpoint) async {
        do {
            try await appState.performAdmin { client, config in
                try await client.deleteCustomEndpoint(config: config, endpointID: endpoint.id)
            }
            await appState.refreshModelCatalogForced()
            Haptics.success()
            await loadAll()
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func deletePoolEntry(provider: String, index: Int) async {
        do {
            try await appState.performAdmin { client, config in
                try await client.deleteCredentialPoolEntry(config: config, provider: provider, index: index)
            }
            Haptics.success()
            await loadAll()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct AddCustomEndpointSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let onSaved: () async -> Void

    @State private var name = ""
    @State private var baseURL = ""
    @State private var apiKey = ""
    @State private var model = ""
    @State private var makeDefault = false
    @State private var validating = false
    @State private var saving = false
    @State private var validationResult: CustomEndpointValidationResult?
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("地址信息") {
                    TextField("名称（如 My vLLM / OneAPI）", text: $name)
                        .settingsFieldLabel("名称")
                    TextField("Base URL（如 https://api.example.com/v1）", text: $baseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .settingsFieldLabel("Base URL")
                }
                Section("凭据与模型") {
                    SecureField("API Key（可选）", text: $apiKey)
                        .settingsFieldLabel("API Key")
                    TextField("默认模型 ID（可点下方校验自动拉取）", text: $model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .settingsFieldLabel("默认模型 ID")
                    Toggle("保存后设为全局默认地址", isOn: $makeDefault)
                }

                Section {
                    Button {
                        Task { await validate() }
                    } label: {
                        HStack {
                            if validating {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "checkmark.shield")
                            }
                            Text(validating ? "正在探测 /models…" : "测试连通性并发现模型")
                        }
                    }
                    .disabled(baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || validating)

                    if let result = validationResult {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                SettingsStatusPill(
                                    text: result.ok ? "连通正常" : (result.reachable ? "已触达但有告警" : "无法连接"),
                                    tone: result.ok ? .healthy : (result.reachable ? .warning : .error)
                                )
                                if !result.models.isEmpty {
                                    Text("发现 \(result.models.count) 个模型")
                                        .font(.caption)
                                        .foregroundStyle(DesignTokens.secondaryText)
                                }
                            }
                            if !result.message.isEmpty {
                                Text(result.message)
                                    .font(.caption)
                                    .foregroundStyle(DesignTokens.secondaryText)
                            }
                            if !result.models.isEmpty {
                                DisclosureGroup("可选模型（\(result.models.count)）") {
                                    ForEach(result.models, id: \.self) { candidate in
                                        Button(candidate) {
                                            model = candidate
                                            Haptics.selection()
                                        }
                                        .font(.callout.monospaced())
                                        .buttonStyle(.borderless)
                                    }
                                }
                            }
                        }
                    }
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(DesignTokens.danger)
                    }
                }
            }
            .disabled(saving)
            .interactiveDismissDisabled(saving)
            .settingsFormLayout()
            .navigationTitle("新增自定义地址")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "保存中…" : "保存") {
                        Task { await save() }
                    }
                    .disabled(
                        name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || saving
                    )
                }
            }
        }
    }

    private func validate() async {
        validating = true
        errorText = nil
        defer { validating = false }

        do {
            let result = try await appState.performAdmin { client, config in
                try await client.validateCustomEndpoint(
                    config: config,
                    baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
                    apiKey: apiKey.isEmpty ? nil : apiKey,
                    model: model.isEmpty ? nil : model
                )
            }
            validationResult = result
            if model.isEmpty, let first = result.models.first {
                model = first
            }
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func save() async {
        guard !saving else { return }
        saving = true
        errorText = nil
        defer { saving = false }

        do {
            try await appState.performAdmin { client, config in
                try await client.upsertCustomEndpoint(
                    config: config,
                    id: nil,
                    name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                    baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
                    apiKey: apiKey.isEmpty ? nil : apiKey,
                    model: model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : model.trimmingCharacters(in: .whitespacesAndNewlines),
                    makeDefault: makeDefault
                )
            }
            await appState.refreshModelCatalogForced()
            Haptics.success()
            await onSaved()
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

private struct AddCredentialPoolKeySheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let onSaved: () async -> Void

    @State private var provider = "openai"
    @State private var label = ""
    @State private var apiKey = ""
    @State private var saving = false
    @State private var errorText: String?

    private let commonProviders = ["openai", "anthropic", "openrouter", "deepseek", "google", "xai"]

    var body: some View {
        NavigationStack {
            Form {
                Section("供应商") {
                    TextField("供应商标识（如 openai / openrouter）", text: $provider)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .settingsFieldLabel("供应商标识")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(commonProviders, id: \.self) { slug in
                                Button(slug) {
                                    provider = slug
                                    Haptics.selection()
                                }
                                .font(.caption)
                                .buttonStyle(.bordered)
                            }
                        }
                    }
                }

                Section("密钥详情") {
                    TextField("备注名（如 主账号 Key 2，可选）", text: $label)
                        .settingsFieldLabel("备注名")
                    SecureField("API Key", text: $apiKey)
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(DesignTokens.danger)
                    }
                }
            }
            .disabled(saving)
            .interactiveDismissDisabled(saving)
            .settingsFormLayout()
            .navigationTitle("添加凭据池密钥")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "添加中…" : "添加") {
                        Task { await save() }
                    }
                    .disabled(
                        provider.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || saving
                    )
                }
            }
        }
    }

    private func save() async {
        guard !saving else { return }
        saving = true
        errorText = nil
        defer { saving = false }

        do {
            try await appState.performAdmin { client, config in
                try await client.addCredentialPoolEntry(
                    config: config,
                    provider: provider.trimmingCharacters(in: .whitespacesAndNewlines),
                    apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                    label: label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : label.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            }
            Haptics.success()
            await onSaved()
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
