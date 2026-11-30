import OneDayDesign
import OneDayCore
import SwiftUI

/// 安全凭证库（大厂级 iOS 26 标准：顶部 Hero 卡 + 3 列凭证 KPI 统计 + 语义状态胶囊 + 标准空态与加载行）
struct EnvVarsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme

    @State private var entries: [EnvVarEntry] = []
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var showAdd = false
    @State private var searchText = ""

    private var setCount: Int {
        entries.filter(\.isSet).count
    }

    private var unsetCount: Int {
        max(entries.count - setCount, 0)
    }

    var body: some View {
        List {
            SettingsHeroCard(
                symbol: "key.fill",
                tint: Color(hex: 0xFF9F0A),
                title: "安全凭证库",
                subtitle: "统一保管模型 API Key、工具密钥与环境变量，所有明文仅存储在你的 Hermes 宿主机。",
                statusText: entries.isEmpty ? nil : "已配置 \(setCount) 项",
                statusTone: setCount > 0 ? .healthy : .neutral
            )

            if !entries.isEmpty {
                Section {
                    SettingsKPIRow(items: [
                        .init(title: "全部凭证", value: "\(entries.count)"),
                        .init(title: "已配置", value: "\(setCount)", valueColor: Palette.successText),
                        .init(title: "待补充", value: "\(unsetCount)", valueColor: unsetCount > 0 ? Palette.inkSecondary : Palette.inkMuted),
                    ])
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)

                if entryGroups.isEmpty {
                    Section {
                        SettingsEmptyStateCard(
                            symbol: "magnifyingglass",
                            title: "没有找到匹配的凭证",
                            message: "未检索到与「\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))」相关的密钥，可尝试更短的关键词或点右上角 + 新增。",
                            actionTitle: "清除搜索"
                        ) {
                            searchText = ""
                        }
                    }
                    .listRowBackground(Palette.surface)
                } else {
                    ForEach(
                        Array(entryGroups.enumerated()), id: \.element.label
                    ) { _, group in
                        Section {
                            ForEach(group.items) { entry in
                                NavigationLink {
                                    EnvVarDetailView(entry: entry) {
                                        Task { await load() }
                                    }
                                } label: {
                                    entryRow(entry)
                                }
                            }
                        } header: {
                            SettingsSectionHeader("\(group.label)（\(group.items.count)）")
                        }
                        .listRowBackground(Palette.surface)
                        .listRowInsets(OneDayMetrics.settingsRowInsets)
                    }
                }
            } else if let errorMessage {
                Section {
                    InlineError(errorMessage)
                    Button("重新加载") { Task { await load() } }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.primary)
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            } else {
                Section {
                    SettingsInlineLoadingRow(message: "正在读取安全凭证…")
                }
                .listRowBackground(Palette.surface)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .searchable(text: $searchText, prompt: Text("搜索凭证或密钥"))
        .navigationTitle("安全凭证库")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.selection()
                    showAdd = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("新增安全凭证")
            }
        }
        .sheet(isPresented: $showAdd) {
            EnvVarEditorView(existingKey: nil) {
                Task { await load() }
            }
        }
        .refreshable { await load() }
        .task { await load() }
    }

    private var entryGroups: [(label: String, items: [EnvVarEntry])] {
        let needle = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = needle.isEmpty ? entries : entries.filter { entry in
            entry.key.lowercased().contains(needle)
                || (entry.description?.lowercased().contains(needle) ?? false)
                || (entry.category?.lowercased().contains(needle) ?? false)
        }
        let sorted = filtered.sorted { $0.isSet && !$1.isSet }
        return ServerLabels.grouped(sorted) { $0.category }
    }

    private func entryRow(_ entry: EnvVarEntry) -> some View {
        HStack(spacing: OneDayMetrics.spacingSM) {
            SettingsGradientBadge(
                symbol: entry.isSet ? "key.fill" : "key",
                tint: entry.isSet ? Color(hex: 0x34C759) : Color(hex: 0x8E8E93),
                size: 30
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.key)
                    .font(.system(.callout, design: .monospaced).weight(.medium))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                if let description = entry.description,
                   !description.isEmpty,
                   ServerLabels.isChineseText(description) {
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: OneDayMetrics.spacingS)
            if entry.isSet {
                SettingsStatusPill(text: entry.redactedValue ?? "已设置", tone: .healthy)
            } else {
                Text("未设置")
                    .font(.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 3)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            entries = try await appState.performAdmin { client, config in
                try await client.envVars(config: config)
            }
            errorMessage = nil
        } catch {
            errorMessage = (error as? HermesError)?.userMessage ?? "密钥没读出来，可能是网络或服务暂时没响应"
        }
    }
}
