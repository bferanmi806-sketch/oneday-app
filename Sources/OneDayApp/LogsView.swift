import OneDayDesign
import OneDayCore
import SwiftUI

/// 系统日志页（大厂级 iOS 26 标准：原生 List(.insetGrouped) + Hero 摘要卡 + 分段级别筛选 + 语义状态日志卡片）
struct LogsView: View {
    @Environment(AppState.self) private var appState

    @State private var lines: [String] = []
    @State private var level: String = ""
    @State private var search: String = ""
    @State private var errorMessage: String?
    @State private var isLoading = false

    private let levels: [(value: String, label: String)] = [
        ("", "全部"), ("error", "错误"), ("warning", "警告"),
        ("info", "信息"), ("debug", "调试"),
    ]

    private var errorCount: Int {
        lines.filter { $0.contains("ERROR") }.count
    }

    var body: some View {
        List {
            SettingsHeroCard(
                symbol: "doc.text.fill",
                tint: Color(hex: 0x636366),
                title: "系统日志",
                subtitle: "实时只读查看 Hermes 服务端运行日志，支持按级别与关键词筛选。",
                statusText: lines.isEmpty ? nil : "共 \(lines.count) 条",
                statusTone: errorCount > 0 ? .warning : .healthy
            )

            Section {
                Picker("级别", selection: $level) {
                    ForEach(levels, id: \.value) { item in
                        Text(item.label).tag(item.value)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: level) { _, _ in
                    Haptics.selection()
                    Task { await load() }
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

            if let errorMessage {
                Section {
                    InlineError(errorMessage)
                    Button("重新加载") { Task { await load() } }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.primary)
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            } else if isLoading && lines.isEmpty {
                Section {
                    SettingsInlineLoadingRow(message: "正在读取系统日志…")
                }
                .listRowBackground(Palette.surface)
            } else if lines.isEmpty {
                Section {
                    SettingsEmptyStateCard(
                        symbol: "doc.text.magnifyingglass",
                        title: "没有匹配的日志行",
                        message: "可切换上方日志级别或清除搜索关键词后下拉刷新。",
                        actionTitle: (level.isEmpty && search.isEmpty) ? nil : "重置筛选"
                    ) {
                        level = ""
                        search = ""
                        Task { await load() }
                    }
                }
                .listRowBackground(Palette.surface)
            } else {
                Section {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        let entry = LogDisplay.parse(line)
                        let isErr = line.contains("ERROR")
                        let isWarn = !isErr && line.contains("WARN")
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .top, spacing: 8) {
                                Circle()
                                    .fill(isErr ? Palette.danger : (isWarn ? Palette.warning : Palette.primary))
                                    .frame(width: 7, height: 7)
                                    .padding(.top, 6)
                                    .accessibilityHidden(true)
                                Text(entry.headline)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(isErr ? Palette.danger : Palette.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            if let detail = entry.detail {
                                Text(detail)
                                    .font(.footnote)
                                    .foregroundStyle(Palette.inkSecondary)
                                    .lineLimit(3)
                                    .padding(.leading, 15)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            Text(entry.meta)
                                .font(.caption2.monospaced())
                                .foregroundStyle(Palette.inkMuted)
                                .padding(.leading, 15)
                        }
                        .padding(.vertical, 6)
                    }
                } header: {
                    SettingsSectionHeader("最新日志（最近 \(lines.count) 条）")
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle("系统日志")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $search,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "搜索日志"
        )
        .onSubmit(of: .search) {
            Task { await load() }
        }
        .onChange(of: search) { _, newValue in
            if newValue.isEmpty {
                Task { await load() }
            }
        }
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let response = try await appState.performAdmin { client, config in
                try await client.logs(
                    config: config,
                    level: level.isEmpty ? nil : level,
                    search: search.isEmpty ? nil : search,
                    lines: 200
                )
            }
            lines = Array(response.lines.reversed())
            errorMessage = nil
        } catch {
            errorMessage = (error as? HermesError)?.userMessage ?? "日志没读出来，可能是网络或服务暂时没响应"
        }
    }
}
