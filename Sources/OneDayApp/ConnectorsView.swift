import OneDayCore
import OneDayDesign
import SwiftUI

/// 连接器页（对标 ChatGPT / Claude / Raycast 大厂标准）：
/// - 品牌徽章识别：主流连接器（Notion / Linear / Figma / Atlassian / Stripe / Supabase / Vercel / Sentry / n8n / 飞书等）
///   统一使用品牌色块 + 专属首字/图形徽章，一眼可辨；
/// - 统一二态操作按钮：已连接统一显示「查看」，未连接统一显示「去连接」；
/// - 信息层级置顶：已连接（N）→ 官方连接器目录（服务端 /api/mcp/catalog 与 Hermes 官方主流目录合并，Notion 等置顶）→ 常用协同 → 本机权限。
struct ConnectorsView: View {
    @Environment(AppState.self) private var appState

    @State private var facade = ConnectorsFacade()
    @State private var query = ""
    @State private var category: ConnectorCategory = .all
    @State private var detailTarget: DetailTarget?
    @State private var showAddCustomMCPSheet = false
    @State private var activeEnterprisePreset: EnterpriseEcosystemPreset?

    private enum ConnectorCategory: String, CaseIterable, Identifiable {
        case all
        case services
        case device

        var id: String { rawValue }

        var title: String {
            switch self {
            case .all: return "全部"
            case .services: return "云端服务"
            case .device: return "本机"
            }
        }
    }

    private func categoryShows(_ target: ConnectorCategory) -> Bool {
        !trimmedQuery.isEmpty || category == .all || category == target
    }

    private enum DetailTarget: Identifiable {
        case device(DeviceSourceID)
        case mcpServer(String)
        case catalogEntry(MCPCatalogEntry)

        var id: String {
            switch self {
            case .device(let source): return "device-\(source.rawValue)"
            case .mcpServer(let name): return "mcp-\(name)"
            case .catalogEntry(let entry): return "catalog-\(entry.name)"
            }
        }
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var connectedServerNames: Set<String> {
        Set(facade.servers.map { $0.name.lowercased() })
    }

    /// 合并 Hermes 服务端 `/api/mcp/catalog` 与官方精选连接器目录（服务端条目优先，去重并按热门品牌置顶）
    private var mergedCatalogEntries: [MCPCatalogEntry] {
        var byKey: [String: MCPCatalogEntry] = [:]
        for preset in Self.officialFeaturedPresets {
            byKey[preset.name.lowercased()] = preset
        }
        for entry in facade.catalogEntries {
            byKey[entry.name.lowercased()] = entry
        }
        let available = byKey.values.filter { entry in
            !entry.installed && !connectedServerNames.contains(entry.name.lowercased())
        }
        return available.sorted { lhs, rhs in
            let lRank = Self.featuredOrder[lhs.name.lowercased()] ?? 999
            let rRank = Self.featuredOrder[rhs.name.lowercased()] ?? 999
            if lRank != rRank { return lRank < rRank }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private var filteredDevices: [DeviceSourceDescriptor] {
        let roster = DeviceSourceDirectory.roster
        guard !trimmedQuery.isEmpty else { return roster }
        let needle = trimmedQuery.lowercased()
        return roster.filter { descriptor in
            descriptor.name.lowercased().contains(needle)
                || descriptor.sourceID.rawValue.lowercased().contains(needle)
        }
    }

    private var filteredServers: [MCPServerItem] {
        guard !trimmedQuery.isEmpty else { return facade.servers }
        let needle = trimmedQuery.lowercased()
        return facade.servers.filter { server in
            server.name.lowercased().contains(needle)
                || ConnectorBrandStyle.displayName(for: server.name).lowercased().contains(needle)
                || (server.url?.lowercased().contains(needle) ?? false)
                || (server.command?.lowercased().contains(needle) ?? false)
                || (server.plugin?.lowercased().contains(needle) ?? false)
        }
    }

    private var filteredCatalogEntries: [MCPCatalogEntry] {
        let entries = mergedCatalogEntries
        guard !trimmedQuery.isEmpty else { return entries }
        let needle = trimmedQuery.lowercased()
        return entries.filter { entry in
            entry.name.lowercased().contains(needle)
                || ConnectorBrandStyle.displayName(for: entry.name).lowercased().contains(needle)
                || entry.description.lowercased().contains(needle)
                || (entry.connectorSlug?.lowercased().contains(needle) ?? false)
        }
    }

    private var hasAnySearchMatch: Bool {
        !filteredDevices.isEmpty
            || !filteredServers.isEmpty
            || !filteredCatalogEntries.isEmpty
    }

    private var rowInsets: EdgeInsets {
        OneDayMetrics.settingsRowInsets
    }

    var body: some View {
        List {
            if trimmedQuery.isEmpty {
                Section {
                    Picker("连接器分类", selection: $category) {
                        ForEach(ConnectorCategory.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .sensoryFeedback(.selection, trigger: category)
                    .listRowInsets(
                        EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)
                    )
                }
                .listRowBackground(Color.clear)
            }
            if let notice = facade.catalogNotice ?? facade.notice {
                Section {
                    HStack(spacing: OneDayMetrics.spacingS) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(Palette.primary)
                        Text(notice)
                            .font(.footnote)
                            .foregroundStyle(Palette.ink)
                        Spacer(minLength: 4)
                        Button {
                            facade.catalogNotice = nil
                            facade.notice = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, OneDayMetrics.spacingS)
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(rowInsets)
            }

            if !trimmedQuery.isEmpty && !hasAnySearchMatch {
                ContentUnavailableView.search(text: trimmedQuery)
                    .listRowBackground(Color.clear)
            } else {
                if !filteredServers.isEmpty && categoryShows(.services) {
                    mcpSection
                }
                if (trimmedQuery.isEmpty || !filteredCatalogEntries.isEmpty)
                    && categoryShows(.services) {
                    catalogSection
                }
                if trimmedQuery.isEmpty && categoryShows(.services) {
                    enterpriseEcosystemSection
                }
                if !filteredDevices.isEmpty && categoryShows(.device) {
                    deviceSection
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle("连接器")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $query,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "搜索本机权限或 MCP 服务"
        )
        .refreshable {
            async let base: Void = facade.refresh(appState: appState)
            async let catalog: Void = facade.loadCatalog(appState: appState)
            _ = await (base, catalog)
        }
        .task {
            async let base: Void = facade.refresh(appState: appState)
            async let catalog: Void = facade.loadCatalog(appState: appState)
            _ = await (base, catalog)
        }
        .sheet(item: $detailTarget) { target in
            detailSheet(for: target)
        }
        .sheet(isPresented: $showAddCustomMCPSheet) {
            AddCustomMCPServerSheet(
                existingNames: facade.servers.map(\.name),
                facade: facade,
                appState: appState
            )
        }
        .sheet(item: $activeEnterprisePreset) { preset in
            EnterpriseConnectorWizardSheet(
                preset: preset,
                facade: facade,
                appState: appState
            )
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddCustomMCPSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("添加自定义 MCP 服务")
            }
        }
    }

    // MARK: - 36×36 合规 SF Symbol 语义色块（零 Apple 原生 App 图标）

    private func connectorTile(
        symbol: String,
        tint: Color,
        ink: Color
    ) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .regular))
            .foregroundStyle(Palette.ink.opacity(0.82))
            .frame(width: 34, height: 34)
            .background(
                Palette.fillTertiary,
                in: RoundedRectangle(
                    cornerRadius: 8.5,
                    style: .continuous
                )
            )
            .accessibilityHidden(true)
    }

    private func deviceTileStyle(for sourceID: DeviceSourceID) -> (tint: Color, ink: Color) {
        let index = abs(sourceID.rawValue.hashValue) % 4
        switch index {
        case 0: return (Palette.tintSky, Palette.tintSkyInk)
        case 1: return (Palette.tintGreen, Palette.tintGreenInk)
        case 2: return (Palette.tintLavender, Palette.tintLavenderInk)
        default: return (Palette.tintOrange, Palette.tintOrangeInk)
        }
    }

    // MARK: - 手机应用权限区

    @ViewBuilder
    private var deviceSection: some View {
        Section {
            ForEach(filteredDevices) { descriptor in
                deviceRow(descriptor)
            }
        } header: {
            Text("你的设备")
                .font(.sectionLabel)
                .foregroundStyle(Palette.inkSecondary)
                .textCase(nil)
        } footer: {
            Text("仅在你开启对应开关后，Hermes 才会按需读取本机数据；已拒绝的权限需前往系统设置重新开启。")
                .font(.caption)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(rowInsets)
    }

    private func deviceRow(_ descriptor: DeviceSourceDescriptor) -> some View {
        let permission = appState.deviceSession.permissions[descriptor.sourceID] ?? .notDetermined
        let dataset = DeviceSyncDataset.fromSource(descriptor.sourceID)
        let style = deviceTileStyle(for: descriptor.sourceID)
        let metric = facade.deviceMetrics[descriptor.sourceID]

        return Button {
            detailTarget = .device(descriptor.sourceID)
        } label: {
            HStack(spacing: OneDayMetrics.spacingSM) {
                connectorTile(
                    symbol: descriptor.tileSymbol,
                    tint: style.tint,
                    ink: style.ink
                )

                VStack(alignment: .leading, spacing: OneDayMetrics.spacingMicro) {
                    Text(descriptor.name)
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)

                    HStack(spacing: OneDayMetrics.iconTextGap) {
                        permissionStatusMark(permission)
                        if let metric, !metric.isEmpty {
                            Text("\(permissionStatusText(permission)) · \(metric)")
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                        } else {
                            Text(permissionStatusText(permission))
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: OneDayMetrics.spacingS)

                if dataset != nil,
                   DeviceSyncControl.agentCanQuery(permission: permission) {
                    let syncEnabled = appState.deviceSession.agentCallEnabled[descriptor.sourceID] ?? false
                    Toggle("同步", isOn: Binding(
                        get: { syncEnabled },
                        set: { newValue in
                            appState.deviceSession.setAgentCallEnabled(descriptor.sourceID, newValue)
                        }
                    ))
                    .labelsHidden()
                } else {
                    DisclosureChevron(font: .footnote.weight(.semibold))
                }
            }
            .frame(minHeight: OneDayMetrics.settingsRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.odPressable)
        .alignmentGuide(.listRowSeparatorLeading) { _ in
            36 + OneDayMetrics.spacingSM
        }
    }

    @ViewBuilder
    private func permissionStatusMark(_ permission: DevicePermissionState) -> some View {
        let color: Color = {
            switch permission {
            case .granted, .limited, .writeOnly, .notApplicable:
                return Palette.success
            case .denied, .restricted:
                return Palette.danger
            case .notDetermined:
                return Palette.inkSecondary
            }
        }()

        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .accessibilityHidden(true)
    }

    private func permissionStatusText(_ permission: DevicePermissionState) -> String {
        switch permission {
        case .granted: return "已授权"
        case .limited: return "部分授权"
        case .writeOnly: return "仅写入"
        case .denied: return "已拒绝"
        case .restricted: return "受限"
        case .notDetermined: return "未询问"
        case .notApplicable: return "无需权限"
        }
    }

    // MARK: - 已接 MCP 服务区

    @ViewBuilder
    private var mcpSection: some View {
        Section {
            ForEach(filteredServers) { server in
                mcpServerRow(server)
            }
        } header: {
            SettingsSectionHeader("已连接（\(filteredServers.count)）")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(rowInsets)
    }

    private func mcpServerRow(_ server: MCPServerItem) -> some View {
        let testResult = facade.testResults[server.name]
        let toolCount = facade.cachedToolCounts[server.name]
            ?? testResult?.toolCount
            ?? server.tools
            ?? 0

        return Button {
            Haptics.selection()
            detailTarget = .mcpServer(server.name)
        } label: {
            HStack(spacing: OneDayMetrics.spacingSM) {
                ConnectorBrandBadge(name: server.name)

                VStack(alignment: .leading, spacing: 3) {
                    Text(ConnectorBrandStyle.displayName(for: server.name))
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)

                    HStack(spacing: OneDayMetrics.iconTextGap) {
                        Circle()
                            .fill(server.enabled ? Palette.success : Palette.inkMuted)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)

                        Text(mcpStatusSummary(server: server, toolCount: toolCount))
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: OneDayMetrics.spacingS)

                Text("查看")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(Palette.fillTertiary, in: Capsule())
            }
            .padding(.vertical, 6)
            .frame(minHeight: OneDayMetrics.settingsRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .alignmentGuide(.listRowSeparatorLeading) { _ in
            36 + OneDayMetrics.spacingSM
        }
    }

    private func mcpStatusSummary(server: MCPServerItem, toolCount: Int) -> String {
        var parts = [server.enabled ? "已连接" : "已暂停"]
        if toolCount > 0 {
            parts.append("\(toolCount) 个工具")
        }
        let budget = MCPBudgetStore.shared.budget(for: server.name)
        if budget.isPaidService {
            parts.append(String(format: "$%.2f/次", budget.estimatedPricePerCallUSD))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - 企业协同生态直连向导（飞书 / Microsoft 365 / Discord）

    @ViewBuilder
    private var enterpriseEcosystemSection: some View {
        Section {
            ForEach(EnterpriseEcosystemPreset.all) { preset in
                let installedServer = facade.servers.first { $0.name == preset.serverName }
                Button {
                    Haptics.selection()
                    if let installedServer {
                        detailTarget = .mcpServer(installedServer.name)
                    } else {
                        activeEnterprisePreset = preset
                    }
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        ConnectorBrandBadge(name: preset.serverName, fallbackTitle: preset.title)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(preset.title)
                                .font(.rowTitleL)
                                .foregroundStyle(Palette.ink)
                            Text(preset.subtitle)
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: OneDayMetrics.spacingS)
                        Text(installedServer != nil ? "查看" : "去连接")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(installedServer != nil ? Palette.ink : Palette.primary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 5)
                            .background(
                                installedServer != nil ? Palette.fillTertiary : Palette.primaryTint,
                                in: Capsule()
                            )
                    }
                    .padding(.vertical, 6)
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .alignmentGuide(.listRowSeparatorLeading) { _ in
                    36 + OneDayMetrics.spacingSM
                }
            }
        } header: {
            SettingsSectionHeader("常用协同")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(rowInsets)
    }

    // MARK: - 官方连接器目录（Notion / Linear / Figma / Atlassian / Stripe 等全量目录）

    @ViewBuilder
    private var catalogSection: some View {
        Section {
            if facade.isLoadingCatalog && filteredCatalogEntries.isEmpty {
                HStack(spacing: OneDayMetrics.spacingS) {
                    ProgressView()
                        .controlSize(.small)
                    Text("正在同步官方连接器目录…")
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
            } else if filteredCatalogEntries.isEmpty {
                Text("官方目录里的连接器均已连接")
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(minHeight: 44)
            } else {
                ForEach(filteredCatalogEntries) { entry in
                    catalogRow(entry)
                }
            }
        } header: {
            SettingsSectionHeader("官方连接器（\(filteredCatalogEntries.count)）")
        } footer: {
            Text("支持 Hermes 官方 65+ MCP 目录，点「去连接」即可 OAuth 授权或填写凭据接入。")
                .font(.caption)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(rowInsets)
    }

    private func catalogRow(_ entry: MCPCatalogEntry) -> some View {
        let isInstalling = facade.installingCatalog.contains(entry.name)

        return Button {
            Haptics.selection()
            detailTarget = .catalogEntry(entry)
        } label: {
            HStack(spacing: OneDayMetrics.spacingSM) {
                ConnectorBrandBadge(name: entry.name)

                VStack(alignment: .leading, spacing: 3) {
                    Text(ConnectorBrandStyle.displayName(for: entry.name))
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    let desc = entry.description.isEmpty
                        ? ConnectorBrandStyle.defaultDescription(for: entry.name)
                        : entry.description
                    if !desc.isEmpty {
                        Text(desc)
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: OneDayMetrics.spacingS)

                if isInstalling {
                    ProgressView().controlSize(.small)
                } else {
                    Text("去连接")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Palette.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Palette.primaryTint, in: Capsule())
                }
            }
            .padding(.vertical, 6)
            .frame(minHeight: OneDayMetrics.settingsRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isInstalling)
        .alignmentGuide(.listRowSeparatorLeading) { _ in
            36 + OneDayMetrics.spacingSM
        }
    }

    // MARK: - Hermes 官方精选连接器置顶序与内置目录兜底

    private static let featuredOrder: [String: Int] = [
        "notion": 1, "linear": 2, "figma": 3, "atlassian": 4,
        "stripe": 5, "supabase": 6, "vercel": 7, "sentry": 8,
        "n8n-official": 9, "n8n": 9, "asana": 10, "airtable": 11,
        "todoist": 12, "clickup": 13, "dropbox": 14, "miro": 15,
        "calendly": 16, "intercom": 17, "paypal": 18, "webflow": 19,
    ]

    private static let officialFeaturedPresets: [MCPCatalogEntry] = [
        MCPCatalogEntry(
            name: "notion",
            description: "读写 Notion 页面、数据库与知识库，支持 OAuth 登录",
            source: "official_preset", transport: "http", authType: "oauth",
            url: "https://mcp.notion.com/mcp"
        ),
        MCPCatalogEntry(
            name: "linear",
            description: "创建与追踪 Linear Issue、项目周期与团队状态",
            source: "official_preset", transport: "http", authType: "oauth",
            url: "https://mcp.linear.app/mcp"
        ),
        MCPCatalogEntry(
            name: "figma",
            description: "读取 Figma 设计稿节点、组件样式与标注信息",
            source: "official_preset", transport: "http", authType: "oauth",
            url: "https://mcp.figma.com/mcp"
        ),
        MCPCatalogEntry(
            name: "atlassian",
            description: "连接 Jira 工单与 Confluence 文档知识库",
            source: "official_preset", transport: "http", authType: "oauth",
            url: "https://mcp.atlassian.com/v1/sse"
        ),
        MCPCatalogEntry(
            name: "stripe",
            description: "查询 Stripe 账单、订阅、客户与支付状态",
            source: "official_preset", transport: "http", authType: "oauth",
            url: "https://mcp.stripe.com"
        ),
        MCPCatalogEntry(
            name: "supabase",
            description: "管理 Supabase 数据库表、SQL 查询与 Edge Functions",
            source: "official_preset", transport: "http", authType: "oauth",
            url: "https://mcp.supabase.com/mcp"
        ),
        MCPCatalogEntry(
            name: "vercel",
            description: "查看 Vercel 部署记录、日志与项目域名配置",
            source: "official_preset", transport: "http", authType: "oauth",
            url: "https://mcp.vercel.com"
        ),
        MCPCatalogEntry(
            name: "sentry",
            description: "检索 Sentry 线上报错堆栈、发布版本与异常趋势",
            source: "official_preset", transport: "http", authType: "oauth",
            url: "https://mcp.sentry.dev/mcp"
        ),
        MCPCatalogEntry(
            name: "asana",
            description: "同步 Asana 任务清单、项目进度与负责人分配",
            source: "official_preset", transport: "http", authType: "oauth",
            url: "https://mcp.asana.com/sse"
        ),
        MCPCatalogEntry(
            name: "paypal",
            description: "查询 PayPal 订单、发票与交易流水",
            source: "official_preset", transport: "http", authType: "oauth",
            url: "https://mcp.paypal.com/mcp"
        ),
        MCPCatalogEntry(
            name: "intercom",
            description: "读取 Intercom 客户会话、工单与帮助中心文章",
            source: "official_preset", transport: "http", authType: "oauth",
            url: "https://mcp.intercom.com/sse"
        ),
        MCPCatalogEntry(
            name: "webflow",
            description: "管理 Webflow 站点 CMS 集合、页面与发布状态",
            source: "official_preset", transport: "http", authType: "oauth",
            url: "https://mcp.webflow.com/sse"
        ),
    ]

    // MARK: - 详情页

    @ViewBuilder
    private func detailSheet(for target: DetailTarget) -> some View {
        switch target {
        case .device(let sourceID):
            DeviceDetailDestination(
                source: sourceID,
                inSheet: true
            )
        case .mcpServer(let name):
            if let server = facade.servers.first(where: { $0.name == name }) {
                MCPServerDetailView(
                    server: server,
                    facade: facade,
                    appState: appState
                )
            }
        case .catalogEntry(let entry):
            MCPCatalogInstallSheet(
                entry: entry,
                facade: facade,
                appState: appState
            )
        }
    }
}

// MARK: - MCP 服务详情页（真实测试结果、工具数、协议元数据与开关）

private struct MCPServerDetailView: View {
    let server: MCPServerItem
    let facade: ConnectorsFacade
    let appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showDeleteConfirm = false
    @State private var oauthPollTask: Task<Void, Never>?

    private var currentServer: MCPServerItem {
        facade.servers.first(where: { $0.name == server.name }) ?? server
    }

    private var testResult: MCPTestResult? {
        facade.testResults[server.name]
    }

    private var isTesting: Bool {
        facade.testing.contains(server.name)
    }

    private var toolCount: Int? {
        facade.cachedToolCounts[server.name]
            ?? testResult?.toolCount
            ?? currentServer.tools
    }

    var body: some View {
        NavigationStack {
            List {
                Section("服务概览") {
                    LabeledContent("名称", value: currentServer.name)
                    LabeledContent("来源", value: currentServer.originLabel)
                    if let transport = currentServer.transport, !transport.isEmpty {
                        LabeledContent("传输协议", value: transport.uppercased())
                    }
                    if let endpoint = currentServer.endpointLine {
                        LabeledContent("端点 / 命令") {
                            Text(endpoint)
                                .font(.footnote.monospaced())
                                .foregroundStyle(Palette.inkSecondary)
                                .multilineTextAlignment(.trailing)
                                .textSelection(.enabled)
                        }
                    }
                    if let toolCount {
                        LabeledContent("可用工具数", value: "\(toolCount) 个")
                    }
                    Toggle("启用此连接器", isOn: Binding(
                        get: { currentServer.enabled },
                        set: { newValue in
                            Task {
                                await facade.setEnabled(
                                    currentServer, to: newValue, appState: appState
                                )
                            }
                        }
                    ))
                    .disabled(facade.toggling.contains(currentServer.name))
                }

                Section {
                    let policyStore = ToolApprovalPolicyStore.shared
                    let currentTier = policyStore.tier(for: currentServer.name)
                    Picker("工具调用审批策略", selection: Binding(
                        get: { policyStore.tier(for: currentServer.name) },
                        set: { newTier in
                            Haptics.selection()
                            policyStore.setTier(newTier, for: currentServer.name)
                        }
                    )) {
                        ForEach(ToolApprovalTier.allCases) { tier in
                            Text(tier.title).tag(tier)
                        }
                    }
                    Text(currentTier.subtitle)
                        .font(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                } header: {
                    Text("读写审批策略档位")
                }

                MCPBudgetPolicySection(serverName: currentServer.name)

                Section {
                    let subStore = MCPEventSubscriptionStore.shared
                    let currentSub = subStore.config(for: currentServer.name)
                    Toggle(isOn: Binding(
                        get: { subStore.config(for: currentServer.name).subscribeEvents },
                        set: { enabled in
                            var updated = subStore.config(for: currentServer.name)
                            updated.subscribeEvents = enabled
                            subStore.update(updated, for: currentServer.name)
                            Haptics.selection()
                            Task {
                                try? await appState.applyDashboardConfig([
                                    "mcp_servers": .object([
                                        currentServer.name: .object(["subscribe_events": .bool(enabled)]),
                                    ]),
                                ])
                            }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("订阅服务端实时事件推送")
                                .font(.rowTitleL)
                            Text("接收该 MCP 服务的异步通知与状态变更事件")
                                .font(.caption)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }

                    if currentSub.subscribeEvents {
                        Toggle("事件同步写入通知中心", isOn: Binding(
                            get: { subStore.config(for: currentServer.name).routeToNotifications },
                            set: { val in
                                var updated = subStore.config(for: currentServer.name)
                                updated.routeToNotifications = val
                                subStore.update(updated, for: currentServer.name)
                            }
                        ))
                    }

                    Toggle(isOn: Binding(
                        get: { subStore.config(for: currentServer.name).allowElicitationForms },
                        set: { val in
                            var updated = subStore.config(for: currentServer.name)
                            updated.allowElicitationForms = val
                            subStore.update(updated, for: currentServer.name)
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("允许对话内 Elicitation 交互表单")
                                .font(.rowTitleL)
                            Text("服务请求补充参数时，直接在对话流渲染原生表单卡")
                                .font(.caption)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                } header: {
                    Text("事件订阅与 Elicitation")
                }

                if currentServer.url != nil && !currentServer.isPluginProvided {
                    Section("OAuth 2.1 授权") {
                        let flow = facade.oauthFlows[currentServer.name]
                        let isStarting = facade.startingOAuth.contains(currentServer.name)
                        Button {
                            Task {
                                if let authURL = await facade.startOAuth(for: currentServer, appState: appState) {
                                    openURL(authURL)
                                    if let flowID = facade.oauthFlows[currentServer.name]?.flowID {
                                        oauthPollTask?.cancel()
                                        oauthPollTask = Task {
                                            await facade.pollOAuthUntilSettled(
                                                serverName: currentServer.name,
                                                flowID: flowID,
                                                appState: appState
                                            )
                                        }
                                    }
                                }
                            }
                        } label: {
                            HStack {
                                Label("前往浏览器完成 OAuth 授权", systemImage: "person.badge.key.fill")
                                Spacer()
                                if isStarting {
                                    ProgressView().controlSize(.small)
                                }
                            }
                        }
                        .disabled(isStarting)

                        if let flow {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    if flow.isSuccess {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(Palette.success)
                                        Text("授权已完成")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Palette.successText)
                                    } else if flow.isTerminal {
                                        Image(systemName: "exclamationmark.triangle.fill")
                                            .foregroundStyle(Palette.danger)
                                        Text("授权未完成（\(flow.status)）")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Palette.danger)
                                    } else {
                                        ProgressView().controlSize(.small)
                                        Text("等待浏览器回调确认中…")
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(Palette.ink)
                                    }
                                    Spacer()
                                    if !flow.isTerminal {
                                        Button("取消", role: .destructive) {
                                            oauthPollTask?.cancel()
                                            Task { await facade.cancelOAuth(for: currentServer.name, appState: appState) }
                                        }
                                        .font(.caption.weight(.semibold))
                                    }
                                }
                                if let err = flow.error, !err.isEmpty {
                                    Text(err)
                                        .font(.caption)
                                        .foregroundStyle(Palette.danger)
                                }
                                if let tools = flow.tools, !tools.isEmpty {
                                    Text("已发现 \(tools.count) 个工具：\(tools.prefix(5).joined(separator: "、"))")
                                        .font(.caption)
                                        .foregroundStyle(Palette.inkSecondary)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                    .onDisappear {
                        oauthPollTask?.cancel()
                    }
                }

                Section("连通性测试") {
                    Button {
                        Task {
                            await facade.test(currentServer, appState: appState)
                        }
                    } label: {
                        HStack {
                            Label("立即测试连接", systemImage: "bolt.horizontal.circle")
                            Spacer()
                            if isTesting {
                                ProgressView().controlSize(.small)
                            }
                        }
                    }
                    .disabled(isTesting)

                    if let result = testResult {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: result.succeeded
                                      ? "checkmark.circle.fill"
                                      : "xmark.circle.fill")
                                    .foregroundStyle(result.succeeded ? Palette.success : Palette.danger)
                                Text(result.succeeded ? "连接正常" : "测试未通过")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(result.succeeded ? Palette.successText : Palette.danger)
                                if let count = result.toolCount {
                                    Text("· 发现 \(count) 个工具")
                                        .font(.footnote)
                                        .foregroundStyle(Palette.inkSecondary)
                                }
                            }
                            if let msg = result.displayMessage, !msg.isEmpty {
                                Text(msg)
                                    .font(.footnote)
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                if !currentServer.isPluginProvided {
                    Section {
                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            HStack {
                                Label("移除此 MCP 服务", systemImage: "trash")
                                Spacer()
                                if facade.deletingServers.contains(currentServer.name) {
                                    ProgressView().controlSize(.small)
                                }
                            }
                        }
                        .disabled(facade.deletingServers.contains(currentServer.name))
                    }
                }
            }
            .navigationTitle(currentServer.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .confirmationDialog(
                "移除「\(currentServer.name)」？",
                isPresented: $showDeleteConfirm,
                titleVisibility: .visible
            ) {
                Button("确认移除", role: .destructive) {
                    Task {
                        let removed = await facade.deleteServer(currentServer, appState: appState)
                        if removed { dismiss() }
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("移除后 Hermes 将不再挂载此 MCP 服务的工具，可随时重新添加。")
            }
        }
    }
}

// MARK: - 添加自定义 Remote HTTP/SSE 或 stdio MCP 服务表单

private struct AddCustomMCPServerSheet: View {
    let existingNames: [String]
    let facade: ConnectorsFacade
    let appState: AppState
    @Environment(\.dismiss) private var dismiss

    private enum Mode: String, CaseIterable, Identifiable {
        case remoteHTTP = "远程 HTTP / SSE"
        case localStdio = "本地命令行 (stdio)"
        var id: String { rawValue }
    }

    private enum AuthMode: String, CaseIterable, Identifiable {
        case none = "无需鉴权"
        case header = "Bearer 密钥"
        case oauth = "OAuth 2.1"
        var id: String { rawValue }

        var apiValue: String {
            switch self {
            case .none: return "none"
            case .header: return "header"
            case .oauth: return "oauth"
            }
        }
    }

    @State private var mode: Mode = .remoteHTTP
    @State private var name = ""
    @State private var url = ""
    @State private var authMode: AuthMode = .none
    @State private var bearerToken = ""
    @State private var command = ""
    @State private var argsText = ""
    @State private var envLines = ""

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var nameConflict: Bool {
        !trimmedName.isEmpty && existingNames.contains(trimmedName)
    }

    private var canSubmit: Bool {
        guard !trimmedName.isEmpty, !nameConflict, !facade.isAddingServer else { return false }
        switch mode {
        case .remoteHTTP:
            let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmedURL.hasPrefix("http://") || trimmedURL.hasPrefix("https://")
        case .localStdio:
            return !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基础信息") {
                    TextField("服务名称（如 github / notion）", text: $name)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if nameConflict {
                        Text("已有同名 MCP 服务，请换一个名称。")
                            .font(.caption)
                            .foregroundStyle(Palette.danger)
                    }
                    Picker("接入方式", selection: $mode) {
                        ForEach(Mode.allCases) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if mode == .remoteHTTP {
                    Section("远程 MCP 端点") {
                        TextField("https://example.com/mcp", text: $url)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                        Picker("鉴权方式", selection: $authMode) {
                            ForEach(AuthMode.allCases) { item in
                                Text(item.rawValue).tag(item)
                            }
                        }
                        if authMode == .header {
                            SecureField("Bearer Token / API Key", text: $bearerToken)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        }
                    }
                } else {
                    Section("本地命令（运行在 Hermes 宿主机）") {
                        TextField("命令（如 npx / uvx / python3）", text: $command)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        TextField("参数（空格分隔，如 -y @modelcontextprotocol/server-github）", text: $argsText)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                    Section("环境变量（可选，每行 KEY=VALUE）") {
                        TextEditor(text: $envLines)
                            .font(.footnote.monospaced())
                            .frame(minHeight: 72)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                }
            }
            .navigationTitle("添加自定义 MCP")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(facade.isAddingServer ? "添加中…" : "添加") {
                        Task { await submit() }
                    }
                    .disabled(!canSubmit)
                }
            }
        }
    }

    private func submit() async {
        let trimmedURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCmd = command.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedArgs = argsText
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        var parsedEnv: [String: String] = [:]
        for line in envLines.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard let eq = trimmed.firstIndex(of: "=") else { continue }
            let k = String(trimmed[..<eq]).trimmingCharacters(in: .whitespaces)
            let v = String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            if !k.isEmpty { parsedEnv[k] = v }
        }
        let ok = await facade.addCustomServer(
            name: trimmedName,
            url: mode == .remoteHTTP ? trimmedURL : nil,
            command: mode == .localStdio ? trimmedCmd : nil,
            args: mode == .localStdio ? parsedArgs : [],
            env: mode == .localStdio ? parsedEnv : [:],
            auth: mode == .remoteHTTP ? authMode.apiValue : nil,
            bearerToken: (mode == .remoteHTTP && authMode == .header) ? bearerToken : nil,
            appState: appState
        )
        if ok { dismiss() }
    }
}

// MARK: - MCP 目录安装表（透明展示命令/地址 + 必填环境变量表单）

private struct MCPCatalogInstallSheet: View {
    let entry: MCPCatalogEntry
    let facade: ConnectorsFacade
    let appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var envValues: [String: String] = [:]
    @State private var enableAfterInstall = true

    private var isInstalling: Bool {
        facade.installingCatalog.contains(entry.name)
    }

    private var canInstall: Bool {
        for spec in entry.requiredEnv where spec.required {
            let value = envValues[spec.name]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if value.isEmpty { return false }
        }
        return !isInstalling
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("服务说明") {
                    if !entry.description.isEmpty {
                        Text(entry.description)
                            .font(.subheadline)
                            .foregroundStyle(Palette.ink)
                    }
                    if let transport = entry.transport, !transport.isEmpty {
                        LabeledContent("传输协议", value: transport.uppercased())
                    }
                    if let url = entry.url, !url.isEmpty {
                        LabeledContent("接口地址") {
                            Text(url)
                                .font(.caption.monospaced())
                                .foregroundStyle(Palette.inkSecondary)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    if let cmd = entry.commandLine {
                        LabeledContent("启动命令") {
                            Text(cmd)
                                .font(.caption.monospaced())
                                .foregroundStyle(Palette.inkSecondary)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                }

                if !entry.requiredEnv.isEmpty {
                    Section("所需凭据与环境变量") {
                        ForEach(entry.requiredEnv) { spec in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(spec.name)
                                        .font(.caption.monospaced().weight(.semibold))
                                        .foregroundStyle(Palette.ink)
                                    if spec.required {
                                        Text("必填")
                                            .font(.caption2)
                                            .foregroundStyle(Palette.danger)
                                    }
                                }
                                if !spec.prompt.isEmpty {
                                    Text(spec.prompt)
                                        .font(.caption)
                                        .foregroundStyle(Palette.inkSecondary)
                                }
                                let binding = Binding<String>(
                                    get: { envValues[spec.name] ?? "" },
                                    set: { envValues[spec.name] = $0 }
                                )
                                if spec.looksSecret {
                                    SecureField("输入 \(spec.name)", text: binding)
                                        .autocorrectionDisabled()
                                        .textInputAutocapitalization(.never)
                                } else {
                                    TextField("输入 \(spec.name)", text: binding)
                                        .autocorrectionDisabled()
                                        .textInputAutocapitalization(.never)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section {
                    Toggle("安装后立即启用", isOn: $enableAfterInstall)
                }
            }
            .navigationTitle("安装 \(entry.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isInstalling ? "连接中…" : "去连接") {
                        Task {
                            let cleaned = envValues
                                .mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                                .filter { !$0.value.isEmpty }
                            if entry.source == "official_preset"
                                && !facade.catalogEntries.contains(where: { $0.name.lowercased() == entry.name.lowercased() }) {
                                _ = await facade.addCustomServer(
                                    name: entry.name,
                                    url: entry.url,
                                    command: entry.command,
                                    args: entry.args,
                                    env: cleaned,
                                    auth: entry.authType ?? "oauth",
                                    bearerToken: nil,
                                    appState: appState
                                )
                            } else {
                                await facade.installCatalogEntry(
                                    entry,
                                    env: cleaned,
                                    enable: enableAfterInstall,
                                    appState: appState
                                )
                            }
                            dismiss()
                        }
                    }
                    .disabled(!canInstall)
                }
            }
        }
    }
}

// MARK: - 品牌图标徽章系统（对标 ChatGPT / Claude / Raycast 连接器视觉）

private enum ConnectorBrandStyle {
    struct Spec {
        let displayName: String
        let mark: String
        let isSymbol: Bool
        let bgHex: UInt32
        let fgHex: UInt32
        let defaultDesc: String
    }

    static func spec(for rawName: String, fallbackTitle: String? = nil) -> Spec {
        let key = rawName.lowercased()
        if key.contains("notion") {
            return Spec(displayName: "Notion", mark: "N", isSymbol: false, bgHex: 0x191919, fgHex: 0xFFFFFF, defaultDesc: "文档、数据库与知识库")
        }
        if key.contains("linear") {
            return Spec(displayName: "Linear", mark: "L", isSymbol: false, bgHex: 0x5E6AD2, fgHex: 0xFFFFFF, defaultDesc: "研发项目管理与 Issue 追踪")
        }
        if key.contains("figma") {
            return Spec(displayName: "Figma", mark: "F", isSymbol: false, bgHex: 0x1E1E1E, fgHex: 0xFFFFFF, defaultDesc: "UI 设计稿与组件标注")
        }
        if key.contains("atlassian") || key.contains("jira") || key.contains("confluence") {
            return Spec(displayName: "Atlassian", mark: "A", isSymbol: false, bgHex: 0x0052CC, fgHex: 0xFFFFFF, defaultDesc: "Jira 工单与 Confluence 文档")
        }
        if key.contains("stripe") {
            return Spec(displayName: "Stripe", mark: "S", isSymbol: false, bgHex: 0x635BFF, fgHex: 0xFFFFFF, defaultDesc: "支付、订阅与账单管理")
        }
        if key.contains("supabase") {
            return Spec(displayName: "Supabase", mark: "bolt.fill", isSymbol: true, bgHex: 0x1C1C1C, fgHex: 0x3ECF8E, defaultDesc: "数据库与云端后端服务")
        }
        if key.contains("vercel") {
            return Spec(displayName: "Vercel", mark: "triangle.fill", isSymbol: true, bgHex: 0x111111, fgHex: 0xFFFFFF, defaultDesc: "前端部署与日志查看")
        }
        if key.contains("sentry") {
            return Spec(displayName: "Sentry", mark: "exclamationmark.triangle.fill", isSymbol: true, bgHex: 0x362D59, fgHex: 0xFFFFFF, defaultDesc: "线上异常与崩溃监控")
        }
        if key.contains("n8n") {
            return Spec(displayName: "n8n", mark: "point.3.connected.trianglepath.dotted", isSymbol: true, bgHex: 0xEA4B71, fgHex: 0xFFFFFF, defaultDesc: "自动化工作流编排")
        }
        if key.contains("asana") {
            return Spec(displayName: "Asana", mark: "circle.grid.2x1.fill", isSymbol: true, bgHex: 0xF06A6A, fgHex: 0xFFFFFF, defaultDesc: "团队任务与项目协作")
        }
        if key.contains("airtable") {
            return Spec(displayName: "Airtable", mark: "tablecells.fill", isSymbol: true, bgHex: 0x18BFFF, fgHex: 0xFFFFFF, defaultDesc: "多维表格与结构化数据")
        }
        if key.contains("todoist") {
            return Spec(displayName: "Todoist", mark: "checkmark.circle.fill", isSymbol: true, bgHex: 0xE44332, fgHex: 0xFFFFFF, defaultDesc: "个人与团队待办清单")
        }
        if key.contains("clickup") {
            return Spec(displayName: "ClickUp", mark: "C", isSymbol: false, bgHex: 0x7B68EE, fgHex: 0xFFFFFF, defaultDesc: "一站式项目与任务管理")
        }
        if key.contains("dropbox") {
            return Spec(displayName: "Dropbox", mark: "shippingbox.fill", isSymbol: true, bgHex: 0x0061FF, fgHex: 0xFFFFFF, defaultDesc: "云端网盘与文件同步")
        }
        if key.contains("miro") {
            return Spec(displayName: "Miro", mark: "M", isSymbol: false, bgHex: 0xFFD02F, fgHex: 0x1A1A1A, defaultDesc: "在线白板与脑图协作")
        }
        if key.contains("calendly") {
            return Spec(displayName: "Calendly", mark: "calendar", isSymbol: true, bgHex: 0x006BFF, fgHex: 0xFFFFFF, defaultDesc: "日程预约与会议排期")
        }
        if key.contains("intercom") {
            return Spec(displayName: "Intercom", mark: "bubble.left.and.bubble.right.fill", isSymbol: true, bgHex: 0x1F8DED, fgHex: 0xFFFFFF, defaultDesc: "客户支持与在线会话")
        }
        if key.contains("paypal") {
            return Spec(displayName: "PayPal", mark: "P", isSymbol: false, bgHex: 0x003087, fgHex: 0xFFFFFF, defaultDesc: "跨境支付与账单查询")
        }
        if key.contains("webflow") {
            return Spec(displayName: "Webflow", mark: "W", isSymbol: false, bgHex: 0x146EF5, fgHex: 0xFFFFFF, defaultDesc: "官网建站与 CMS 管理")
        }
        if key.contains("github") {
            return Spec(displayName: "GitHub", mark: "chevron.left.forwardslash.chevron.right", isSymbol: true, bgHex: 0x24292F, fgHex: 0xFFFFFF, defaultDesc: "代码仓库、PR 与 Issue")
        }
        if key.contains("slack") {
            return Spec(displayName: "Slack", mark: "number", isSymbol: true, bgHex: 0x4A154B, fgHex: 0xFFFFFF, defaultDesc: "团队频道与消息协作")
        }
        if key.contains("feishu") || key.contains("lark") {
            return Spec(displayName: "飞书", mark: "paperplane.fill", isSymbol: true, bgHex: 0x00B69B, fgHex: 0xFFFFFF, defaultDesc: "飞书文档、消息与审批")
        }
        if key.contains("microsoft") || key.contains("m365") || key.contains("outlook") {
            return Spec(displayName: "Microsoft 365", mark: "square.grid.2x2.fill", isSymbol: true, bgHex: 0x0078D4, fgHex: 0xFFFFFF, defaultDesc: "Outlook、日历与 OneDrive")
        }
        if key.contains("discord") {
            return Spec(displayName: "Discord", mark: "headphones", isSymbol: true, bgHex: 0x5865F2, fgHex: 0xFFFFFF, defaultDesc: "社区频道与机器人协作")
        }
        if key.contains("box") {
            return Spec(displayName: "Box 云电脑", mark: "macwindow", isSymbol: true, bgHex: 0x1E293B, fgHex: 0xFFFFFF, defaultDesc: "云端桌面与浏览器操作")
        }
        let title = fallbackTitle ?? rawName
        let firstChar = title.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "M"
        let palette: [UInt32] = [0x3B5B8C, 0x3D6B59, 0x5B4F8A, 0x8C5A3B, 0x3A6B7C, 0x4A5568]
        let idx = abs(key.hashValue) % palette.count
        return Spec(displayName: title, mark: firstChar, isSymbol: false, bgHex: palette[idx], fgHex: 0xFFFFFF, defaultDesc: "")
    }

    static func displayName(for rawName: String) -> String {
        spec(for: rawName).displayName
    }

    static func defaultDescription(for rawName: String) -> String {
        spec(for: rawName).defaultDesc
    }
}

private struct ConnectorBrandBadge: View {
    let name: String
    var fallbackTitle: String? = nil

    var body: some View {
        let spec = ConnectorBrandStyle.spec(for: name, fallbackTitle: fallbackTitle)
        Group {
            if spec.isSymbol {
                Image(systemName: spec.mark)
                    .font(.system(size: 16, weight: .semibold))
            } else {
                Text(spec.mark)
                    .font(.system(size: 17, weight: .bold, design: name.lowercased().contains("notion") ? .serif : .rounded))
            }
        }
        .foregroundStyle(Color(hex: spec.fgHex))
        .frame(width: 36, height: 36)
        .background(
            Color(hex: spec.bgHex),
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
        .accessibilityHidden(true)
    }
}
