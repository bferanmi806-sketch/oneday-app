import OneDayDesign
import OneDayCore
import SwiftUI

struct EnvVarsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme

    @State private var entries: [EnvVarEntry] = []
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var showAdd = false
    @State private var searchText = ""

    var body: some View {
        List {
            if !entries.isEmpty {
                if entryGroups.isEmpty {
                    Section {
                        Text("没有找到匹配「\(searchText.trimmingCharacters(in: .whitespacesAndNewlines))」的凭证")
                            .font(.subheadline)
                            .foregroundStyle(Palette.inkSecondary)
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
                            SettingsSectionHeader(group.label)
                        }
                        .listRowBackground(Palette.surface)
                        .listRowInsets(OneDayMetrics.settingsRowInsets)
                    }
                }
            } else if let errorMessage {
                Section {
                    InlineError(errorMessage)
                    Button("重试") { Task { await load() } }
                        .buttonStyle(.odSecondary)
                }
                .listRowBackground(Palette.surface)
            } else {
                Section {
                    HStack(spacing: OneDayMetrics.spacingS) {
                        ProgressView()
                        Text("正在读取安全凭证…")
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                    }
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

    /// 类别分组（支持关键词搜索，组内已设定在前的排序先行，再按类别归组）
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
            VStack(alignment: .leading, spacing: OneDayMetrics.spacingMicro) {
                Text(entry.key)
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                // 卡 9 点名：服务端 description 无中文不上屏
                if let description = entry.description,
                   !description.isEmpty,
                   ServerLabels.isChineseText(description) {
                    Text(description)
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: OneDayMetrics.spacingS)
            Text(entry.isSet ? (entry.redactedValue ?? "已设置") : "未设置")
                .font(.system(.caption, design: .monospaced))
                // 0.23.0（审计 G1）：未设置也是要读的字，
                // inkMuted（2.75:1）退出文字位，两态同归
                // inkSecondary
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
        }
        .frame(minHeight: OneDayMetrics.settingsRowHeight)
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
