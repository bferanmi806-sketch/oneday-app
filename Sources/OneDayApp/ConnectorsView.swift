import OneDayCore
import OneDayDesign
import SwiftUI
import UIKit

/// 连接器页（像素级对标大厂标准）：
/// - 顶部白色圆角搜索栏 + 两段式大药丸切换「可连接 ｜ 已连接」；
/// - 「可连接」：精选大卡（左文案 + 右 52×52 真实品牌图标）→ 场景分类分组（效率提升 / 开发与云服务 / 商业与协作，带「查看全部 >」，纯蓝字「查看 / 连接」）→ 自定义连接器卡 → 你的设备；
/// - 「已连接」：极简纯白大圆角列表（32×32 真实品牌图标 + 名称 + 原生 `>` 箭头），零多余开关与红绿点；
/// - 真实品牌图标：内置官方品牌域名映射，经内存+磁盘缓存异步加载 128px 高清官方品牌 Logo，离线时优雅回落。
struct ConnectorsView: View {
    @Environment(AppState.self) private var appState

    @State private var facade = ConnectorsFacade()
    @State private var query = ""
    @State private var activeTab: MainTab = .available
    @State private var expandedGroups: Set<String> = []
    @State private var detailTarget: DetailTarget?
    @State private var showAddCustomMCPSheet = false
    @State private var activeEnterprisePreset: EnterpriseEcosystemPreset?

    private enum MainTab: String, CaseIterable, Identifiable {
        case available = "可连接"
        case connected = "已连接"
        var id: String { rawValue }
    }

    private enum ServiceGroup: String, CaseIterable, Identifiable {
        case productivity = "效率提升"
        case developer = "开发与云服务"
        case business = "商业与协作"
        var id: String { rawValue }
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

    /// 合并 Hermes 服务端 `/api/mcp/catalog` 与官方精选目录（服务端优先，按名称去重）
    private var allCatalogEntries: [MCPCatalogEntry] {
        var byKey: [String: MCPCatalogEntry] = [:]
        for preset in Self.officialFeaturedPresets {
            byKey[preset.name.lowercased()] = preset
        }
        for entry in facade.catalogEntries {
            byKey[entry.name.lowercased()] = entry
        }
        return byKey.values.sorted { lhs, rhs in
            let lRank = Self.featuredOrder[lhs.name.lowercased()] ?? 999
            let rRank = Self.featuredOrder[rhs.name.lowercased()] ?? 999
            if lRank != rRank { return lRank < rRank }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private func connectedServer(for rawName: String) -> MCPServerItem? {
        let lower = rawName.lowercased()
        return facade.servers.first { $0.name.lowercased() == lower }
    }

    private var featuredEntries: [MCPCatalogEntry] {
        let picks = ["notion", "figma", "linear"]
        let matched = picks.compactMap { key in
            allCatalogEntries.first { $0.name.lowercased() == key }
        }
        return matched.isEmpty ? Array(allCatalogEntries.prefix(3)) : matched
    }

    private func entries(in group: ServiceGroup) -> [MCPCatalogEntry] {
        let base = allCatalogEntries.filter { Self.group(for: $0.name) == group }
        guard !trimmedQuery.isEmpty else { return base }
        let needle = trimmedQuery.lowercased()
        return base.filter { entry in
            entry.name.lowercased().contains(needle)
                || ConnectorBrandStyle.displayName(for: entry.name).lowercased().contains(needle)
                || entry.description.lowercased().contains(needle)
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

    private var connectedDevices: [DeviceSourceDescriptor] {
        filteredDevices.filter { descriptor in
            let perm = appState.deviceSession.permissions[descriptor.sourceID] ?? .notDetermined
            return perm == .granted || perm == .limited || perm == .writeOnly
        }
    }

    private var filteredConnectedServers: [MCPServerItem] {
        guard !trimmedQuery.isEmpty else { return facade.servers }
        let needle = trimmedQuery.lowercased()
        return facade.servers.filter { server in
            server.name.lowercased().contains(needle)
                || ConnectorBrandStyle.displayName(for: server.name).lowercased().contains(needle)
        }
    }

    private var customServerCount: Int {
        let known = Set(allCatalogEntries.map { $0.name.lowercased() })
        return facade.servers.filter { !$0.isPluginProvided && !known.contains($0.name.lowercased()) }.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                searchBar
                tabSwitcher

                if let notice = facade.catalogNotice ?? facade.notice {
                    noticeBanner(notice)
                }

                if activeTab == .available {
                    availableContent
                } else {
                    connectedContent
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Palette.settingsBG.ignoresSafeArea())
        .navigationTitle("连接器")
        .navigationBarTitleDisplayMode(.inline)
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
    }

    // MARK: - 顶部白色搜索栏 + 大药丸分段控件

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(Palette.inkMuted)
            TextField("搜索连接器", text: $query)
                .font(.body)
                .foregroundStyle(Palette.ink)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Palette.inkMuted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 44)
        .background(Palette.surface, in: Capsule())
    }

    private var tabSwitcher: some View {
        HStack(spacing: 4) {
            ForEach(MainTab.allCases) { tab in
                let selected = activeTab == tab
                Button {
                    Haptics.selection()
                    withAnimation(.snappy(duration: 0.22)) {
                        activeTab = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background(
                            selected ? Palette.fillTertiary : Color.clear,
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Palette.surface, in: Capsule())
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(Palette.primary)
            Text(text)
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
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - 「可连接」Tab（精选大卡 + 分类列表 + 自定义 + 你的设备）

    @ViewBuilder
    private var availableContent: some View {
        if trimmedQuery.isEmpty {
            featuredSection
        }

        ForEach(ServiceGroup.allCases) { group in
            let items = entries(in: group)
            if !items.isEmpty {
                categoryGroupSection(group: group, items: items)
            }
        }

        if trimmedQuery.isEmpty {
            customConnectorSection
        }

        if !filteredDevices.isEmpty {
            devicesSection
        }
    }

    private var featuredSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("精选")
                .font(.headline.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(featuredEntries.enumerated()), id: \.element.id) { index, entry in
                    let connected = connectedServer(for: entry.name)
                    Button {
                        Haptics.selection()
                        if let connected {
                            detailTarget = .mcpServer(connected.name)
                        } else {
                            detailTarget = .catalogEntry(entry)
                        }
                    } label: {
                        HStack(alignment: .center, spacing: 14) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(ConnectorBrandStyle.displayName(for: entry.name))
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(Palette.ink)
                                let desc = entry.description.isEmpty
                                    ? ConnectorBrandStyle.defaultDescription(for: entry.name)
                                    : entry.description
                                Text(desc)
                                    .font(.subheadline)
                                    .foregroundStyle(Palette.inkSecondary)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 8)
                            ConnectorBrandBadge(name: entry.name, size: 52)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if index < featuredEntries.count - 1 {
                        Divider().padding(.leading, 16)
                    }
                }
            }
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func categoryGroupSection(group: ServiceGroup, items: [MCPCatalogEntry]) -> some View {
        let isExpanded = expandedGroups.contains(group.rawValue) || !trimmedQuery.isEmpty
        let visibleItems = isExpanded ? items : Array(items.prefix(5))

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(group.rawValue)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                if items.count > 5 && trimmedQuery.isEmpty {
                    Button {
                        Haptics.selection()
                        withAnimation(.snappy(duration: 0.22)) {
                            if isExpanded {
                                expandedGroups.remove(group.rawValue)
                            } else {
                                expandedGroups.insert(group.rawValue)
                            }
                        }
                    } label: {
                        HStack(spacing: 2) {
                            Text(isExpanded ? "收起" : "查看全部")
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                        }
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, entry in
                    let connected = connectedServer(for: entry.name)
                    let isInstalling = facade.installingCatalog.contains(entry.name)
                    Button {
                        Haptics.selection()
                        if let connected {
                            detailTarget = .mcpServer(connected.name)
                        } else if let enterprise = EnterpriseEcosystemPreset.all.first(where: { $0.serverName.lowercased() == entry.name.lowercased() }) {
                            activeEnterprisePreset = enterprise
                        } else {
                            detailTarget = .catalogEntry(entry)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            ConnectorBrandBadge(name: entry.name, size: 32)
                            Text(ConnectorBrandStyle.displayName(for: entry.name))
                                .font(.body)
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            if isInstalling {
                                ProgressView().controlSize(.small)
                            } else {
                                Text(connected != nil ? "查看" : "连接")
                                    .font(.body)
                                    .foregroundStyle(Palette.primary)
                            }
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 54)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isInstalling)

                    if index < visibleItems.count - 1 {
                        Divider().padding(.leading, 60)
                    }
                }
            }
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var customConnectorSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("自定义")
                .font(.headline.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 4)

            Button {
                Haptics.selection()
                showAddCustomMCPSheet = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 17, weight: .regular))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 32, height: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("自定义连接器")
                            .font(.body)
                            .foregroundStyle(Palette.ink)
                        Text(customServerCount > 0 ? "\(customServerCount) 个连接器" : "添加远程 HTTP / 本地 stdio MCP")
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.inkMuted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(minHeight: 58)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var devicesSection: some View {
        let isExpanded = expandedGroups.contains("devices") || !trimmedQuery.isEmpty
        let visibleDevices = isExpanded ? filteredDevices : Array(filteredDevices.prefix(5))

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("你的设备")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                if filteredDevices.count > 5 && trimmedQuery.isEmpty {
                    Button {
                        Haptics.selection()
                        withAnimation(.snappy(duration: 0.22)) {
                            if isExpanded {
                                expandedGroups.remove("devices")
                            } else {
                                expandedGroups.insert("devices")
                            }
                        }
                    } label: {
                        HStack(spacing: 2) {
                            Text(isExpanded ? "收起" : "查看全部")
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                        }
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(visibleDevices.enumerated()), id: \.element.id) { index, descriptor in
                    let perm = appState.deviceSession.permissions[descriptor.sourceID] ?? .notDetermined
                    let isGranted = perm == .granted || perm == .limited || perm == .writeOnly
                    Button {
                        Haptics.selection()
                        detailTarget = .device(descriptor.sourceID)
                    } label: {
                        HStack(spacing: 12) {
                            deviceIcon(for: descriptor)
                            Text(descriptor.name)
                                .font(.body)
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text(isGranted ? "查看" : "连接")
                                .font(.body)
                                .foregroundStyle(Palette.primary)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 54)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if index < visibleDevices.count - 1 {
                        Divider().padding(.leading, 60)
                    }
                }
            }
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    // MARK: - 「已连接」Tab（大厂极简白卡列表：真实图标 + 名称 + 原生 `>`）

    @ViewBuilder
    private var connectedContent: some View {
        if connectedDevices.isEmpty && filteredConnectedServers.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "cable.connector")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(Palette.inkMuted)
                Text("暂无已连接的连接器")
                    .font(.body.weight(.medium))
                    .foregroundStyle(Palette.ink)
                Text("切到「可连接」即可接入 Notion、GitHub、Figma 或本机日历与提醒。")
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
            .padding(.horizontal, 20)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else {
            let knownNames = Set(allCatalogEntries.map { $0.name.lowercased() })
            let totalCount = connectedDevices.count + filteredConnectedServers.count
            VStack(spacing: 0) {
                ForEach(Array(connectedDevices.enumerated()), id: \.element.id) { index, descriptor in
                    Button {
                        Haptics.selection()
                        detailTarget = .device(descriptor.sourceID)
                    } label: {
                        HStack(spacing: 12) {
                            deviceIcon(for: descriptor)
                            Text(descriptor.name)
                                .font(.body)
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Palette.inkMuted)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 54)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if index < totalCount - 1 {
                        Divider().padding(.leading, 60)
                    }
                }

                ForEach(Array(filteredConnectedServers.enumerated()), id: \.element.id) { offset, server in
                    let isCustom = !server.isPluginProvided && !knownNames.contains(server.name.lowercased())
                    Button {
                        Haptics.selection()
                        detailTarget = .mcpServer(server.name)
                    } label: {
                        HStack(spacing: 12) {
                            if isCustom {
                                Image(systemName: "square.grid.2x2")
                                    .font(.system(size: 16, weight: .regular))
                                    .foregroundStyle(Palette.ink)
                                    .frame(width: 32, height: 32)
                            } else {
                                ConnectorBrandBadge(name: server.name, size: 32)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ConnectorBrandStyle.displayName(for: server.name))
                                    .font(.body)
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(1)
                                if isCustom {
                                    Text("自定义")
                                        .font(.caption)
                                        .foregroundStyle(Palette.inkSecondary)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Palette.inkMuted)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 54)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if connectedDevices.count + offset < totalCount - 1 {
                        Divider().padding(.leading, 60)
                    }
                }
            }
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func deviceIcon(for descriptor: DeviceSourceDescriptor) -> some View {
        Image(systemName: descriptor.tileSymbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Palette.ink)
            .frame(width: 32, height: 32)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.05), radius: 2, y: 1)
            .accessibilityHidden(true)
    }

    // MARK: - 分类映射与 Hermes 官方精选目录

    private static func group(for rawName: String) -> ServiceGroup {
        let key = rawName.lowercased()
        if ["notion", "linear", "atlassian", "jira", "confluence", "asana", "airtable", "todoist", "clickup", "feishu", "lark", "microsoft", "m365", "outlook"].contains(where: { key.contains($0) }) {
            return .productivity
        }
        if ["github", "figma", "supabase", "vercel", "sentry", "n8n", "box", "cloudflare", "postgres", "sqlite"].contains(where: { key.contains($0) }) {
            return .developer
        }
        return .business
    }

    private static let featuredOrder: [String: Int] = [
        "notion": 1, "linear": 2, "figma": 3, "github": 4,
        "atlassian": 5, "feishu": 6, "microsoft-365": 7, "stripe": 8,
        "supabase": 9, "vercel": 10, "sentry": 11, "dropbox": 12,
        "n8n-official": 13, "n8n": 13, "asana": 14, "airtable": 15,
        "todoist": 16, "clickup": 17, "miro": 18, "slack": 19,
        "discord": 20, "calendly": 21, "intercom": 22, "paypal": 23, "webflow": 24,
    ]

    private static let officialFeaturedPresets: [MCPCatalogEntry] = [
        MCPCatalogEntry(name: "notion", description: "读写 Notion 页面、数据库与知识库", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.notion.com/mcp"),
        MCPCatalogEntry(name: "figma", description: "读取 Figma 设计稿节点、组件样式与标注", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.figma.com/mcp"),
        MCPCatalogEntry(name: "linear", description: "创建与追踪 Linear Issue、周期与项目状态", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.linear.app/mcp"),
        MCPCatalogEntry(name: "atlassian", description: "连接 Jira 工单与 Confluence 文档知识库", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.atlassian.com/v1/sse"),
        MCPCatalogEntry(name: "asana", description: "同步 Asana 任务清单与项目进度", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.asana.com/sse"),
        MCPCatalogEntry(name: "airtable", description: "查询与更新 Airtable 多维表格", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.airtable.com/mcp"),
        MCPCatalogEntry(name: "todoist", description: "管理 Todoist 待办事项与日程清单", source: "official_preset", transport: "http", authType: "oauth", url: "https://ai.todoist.net/mcp"),
        MCPCatalogEntry(name: "clickup", description: "管理 ClickUp 空间、任务与文档", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.clickup.com/mcp"),
        MCPCatalogEntry(name: "feishu", description: "连接飞书文档、群消息与审批流", source: "official_preset", transport: "http", authType: "header", url: "https://open.feishu.cn"),
        MCPCatalogEntry(name: "microsoft-365", description: "连接 Outlook 邮件、日历与 OneDrive", source: "official_preset", transport: "http", authType: "oauth", url: "https://graph.microsoft.com"),
        MCPCatalogEntry(name: "github", description: "访问代码仓库、Pull Request 与 Issue", source: "official_preset", transport: "http", authType: "oauth", url: "https://api.githubcopilot.com/mcp/"),
        MCPCatalogEntry(name: "supabase", description: "管理 Supabase 数据库表与 SQL 查询", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.supabase.com/mcp"),
        MCPCatalogEntry(name: "vercel", description: "查看 Vercel 部署记录与日志", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.vercel.com"),
        MCPCatalogEntry(name: "sentry", description: "检索 Sentry 线上报错堆栈与异常趋势", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.sentry.dev/mcp"),
        MCPCatalogEntry(name: "stripe", description: "查询 Stripe 账单、订阅与支付状态", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.stripe.com"),
        MCPCatalogEntry(name: "dropbox", description: "访问 Dropbox 云端文件与共享目录", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.dropbox.com/mcp"),
        MCPCatalogEntry(name: "miro", description: "读取与协作编辑 Miro 在线白板", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.miro.com/mcp"),
        MCPCatalogEntry(name: "discord", description: "连接 Discord 频道与社区消息", source: "official_preset", transport: "http", authType: "header", url: "https://discord.com"),
        MCPCatalogEntry(name: "intercom", description: "读取 Intercom 客户会话与工单", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.intercom.com/sse"),
        MCPCatalogEntry(name: "paypal", description: "查询 PayPal 订单、发票与交易流水", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.paypal.com/mcp"),
        MCPCatalogEntry(name: "webflow", description: "管理 Webflow 站点 CMS 与发布状态", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.webflow.com/sse"),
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

// MARK: - 真实官方品牌图标加载器（内存缓存 + 128px 高清官方 Favicon + 白底微阴影容器）

@MainActor
private final class ConnectorBrandIconCache {
    static let shared = ConnectorBrandIconCache()
    private let cache = NSCache<NSString, UIImage>()

    func image(for domain: String) -> UIImage? {
        cache.object(forKey: domain as NSString)
    }

    func store(_ image: UIImage, for domain: String) {
        cache.setObject(image, forKey: domain as NSString)
    }
}

private enum ConnectorBrandStyle {
    struct Spec {
        let displayName: String
        let domain: String?
        let fallbackMark: String
        let bgHex: UInt32
        let defaultDesc: String
    }

    static func spec(for rawName: String, fallbackTitle: String? = nil) -> Spec {
        let key = rawName.lowercased()
        if key.contains("notion") {
            return Spec(displayName: "Notion", domain: "notion.so", fallbackMark: "N", bgHex: 0x191919, defaultDesc: "读写 Notion 页面、数据库与知识库")
        }
        if key.contains("linear") {
            return Spec(displayName: "Linear", domain: "linear.app", fallbackMark: "L", bgHex: 0x5E6AD2, defaultDesc: "创建与追踪 Linear Issue 与项目周期")
        }
        if key.contains("figma") {
            return Spec(displayName: "Figma", domain: "figma.com", fallbackMark: "F", bgHex: 0x1E1E1E, defaultDesc: "读取 Figma 设计稿节点与组件标注")
        }
        if key.contains("atlassian") || key.contains("jira") || key.contains("confluence") {
            return Spec(displayName: "Atlassian", domain: "atlassian.com", fallbackMark: "A", bgHex: 0x0052CC, defaultDesc: "连接 Jira 工单与 Confluence 文档")
        }
        if key.contains("stripe") {
            return Spec(displayName: "Stripe", domain: "stripe.com", fallbackMark: "S", bgHex: 0x635BFF, defaultDesc: "查询 Stripe 账单、订阅与支付状态")
        }
        if key.contains("supabase") {
            return Spec(displayName: "Supabase", domain: "supabase.com", fallbackMark: "S", bgHex: 0x1C1C1C, defaultDesc: "管理 Supabase 数据库表与 SQL 查询")
        }
        if key.contains("vercel") {
            return Spec(displayName: "Vercel", domain: "vercel.com", fallbackMark: "V", bgHex: 0x111111, defaultDesc: "查看 Vercel 部署记录与日志")
        }
        if key.contains("sentry") {
            return Spec(displayName: "Sentry", domain: "sentry.io", fallbackMark: "S", bgHex: 0x362D59, defaultDesc: "检索 Sentry 线上报错堆栈与异常")
        }
        if key.contains("n8n") {
            return Spec(displayName: "n8n", domain: "n8n.io", fallbackMark: "n", bgHex: 0xEA4B71, defaultDesc: "自动化工作流编排")
        }
        if key.contains("asana") {
            return Spec(displayName: "Asana", domain: "asana.com", fallbackMark: "A", bgHex: 0xF06A6A, defaultDesc: "同步 Asana 任务清单与项目进度")
        }
        if key.contains("airtable") {
            return Spec(displayName: "Airtable", domain: "airtable.com", fallbackMark: "A", bgHex: 0x18BFFF, defaultDesc: "查询与更新 Airtable 多维表格")
        }
        if key.contains("todoist") {
            return Spec(displayName: "Todoist", domain: "todoist.com", fallbackMark: "T", bgHex: 0xE44332, defaultDesc: "管理 Todoist 待办事项与清单")
        }
        if key.contains("clickup") {
            return Spec(displayName: "ClickUp", domain: "clickup.com", fallbackMark: "C", bgHex: 0x7B68EE, defaultDesc: "管理 ClickUp 空间与任务")
        }
        if key.contains("dropbox") {
            return Spec(displayName: "Dropbox", domain: "dropbox.com", fallbackMark: "D", bgHex: 0x0061FF, defaultDesc: "访问 Dropbox 云端文件与目录")
        }
        if key.contains("miro") {
            return Spec(displayName: "Miro", domain: "miro.com", fallbackMark: "M", bgHex: 0xFFD02F, defaultDesc: "读取与协作编辑 Miro 白板")
        }
        if key.contains("calendly") {
            return Spec(displayName: "Calendly", domain: "calendly.com", fallbackMark: "C", bgHex: 0x006BFF, defaultDesc: "日程预约与会议排期")
        }
        if key.contains("intercom") {
            return Spec(displayName: "Intercom", domain: "intercom.com", fallbackMark: "I", bgHex: 0x1F8DED, defaultDesc: "读取 Intercom 客户会话与工单")
        }
        if key.contains("paypal") {
            return Spec(displayName: "PayPal", domain: "paypal.com", fallbackMark: "P", bgHex: 0x003087, defaultDesc: "查询 PayPal 订单、发票与流水")
        }
        if key.contains("webflow") {
            return Spec(displayName: "Webflow", domain: "webflow.com", fallbackMark: "W", bgHex: 0x146EF5, defaultDesc: "管理 Webflow 站点 CMS 与发布")
        }
        if key.contains("github") {
            return Spec(displayName: "GitHub", domain: "github.com", fallbackMark: "G", bgHex: 0x24292F, defaultDesc: "访问代码仓库、PR 与 Issue")
        }
        if key.contains("slack") {
            return Spec(displayName: "Slack", domain: "slack.com", fallbackMark: "S", bgHex: 0x4A154B, defaultDesc: "团队频道与消息协作")
        }
        if key.contains("feishu") || key.contains("lark") {
            return Spec(displayName: "飞书", domain: "feishu.cn", fallbackMark: "飞", bgHex: 0x00B69B, defaultDesc: "连接飞书文档、群消息与审批流")
        }
        if key.contains("microsoft") || key.contains("m365") || key.contains("outlook") {
            return Spec(displayName: "Microsoft 365", domain: "microsoft.com", fallbackMark: "M", bgHex: 0x0078D4, defaultDesc: "连接 Outlook 邮件、日历与 OneDrive")
        }
        if key.contains("discord") {
            return Spec(displayName: "Discord", domain: "discord.com", fallbackMark: "D", bgHex: 0x5865F2, defaultDesc: "连接 Discord 频道与社区消息")
        }
        if key.contains("cloudflare") {
            return Spec(displayName: "Cloudflare", domain: "cloudflare.com", fallbackMark: "C", bgHex: 0xF38020, defaultDesc: "管理域名 DNS 与边缘服务")
        }
        if key.contains("spotify") {
            return Spec(displayName: "Spotify", domain: "spotify.com", fallbackMark: "S", bgHex: 0x1DB954, defaultDesc: "音乐播放与歌单管理")
        }
        if key.contains("zoom") {
            return Spec(displayName: "Zoom", domain: "zoom.us", fallbackMark: "Z", bgHex: 0x0B5CFF, defaultDesc: "视频会议与日程管理")
        }
        if key.contains("canva") {
            return Spec(displayName: "Canva", domain: "canva.com", fallbackMark: "C", bgHex: 0x00C4CC, defaultDesc: "在线平面设计与素材模板")
        }
        if key.contains("box") {
            return Spec(displayName: "Box 云电脑", domain: "simular.ai", fallbackMark: "B", bgHex: 0x1E293B, defaultDesc: "云端桌面与浏览器操作")
        }
        let title = fallbackTitle ?? rawName
        let firstChar = title.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "M"
        let guessedDomain = key.contains(".") ? key : nil
        return Spec(displayName: title, domain: guessedDomain, fallbackMark: firstChar, bgHex: 0x4A5568, defaultDesc: "")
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
    var size: CGFloat = 32
    var fallbackTitle: String? = nil

    @State private var loadedImage: UIImage?

    private var spec: ConnectorBrandStyle.Spec {
        ConnectorBrandStyle.spec(for: name, fallbackTitle: fallbackTitle)
    }

    private var cornerRadius: CGFloat {
        size >= 48 ? 13 : 8
    }

    var body: some View {
        ZStack {
            Color.white
            if let image = loadedImage {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(size >= 48 ? 6 : 4)
            } else {
                Text(spec.fallbackMark)
                    .font(.system(size: size * 0.48, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(hex: spec.bgHex))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.black.opacity(0.07), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.05), radius: size >= 48 ? 4 : 2, y: 1)
        .accessibilityHidden(true)
        .task(id: spec.domain ?? name) {
            await loadRealBrandLogo()
        }
    }

    private func loadRealBrandLogo() async {
        guard let domain = spec.domain else { return }
        if let cached = ConnectorBrandIconCache.shared.image(for: domain) {
            loadedImage = cached
            return
        }
        let candidates = [
            "https://www.google.com/s2/favicons?domain=\(domain)&sz=128",
            "https://icons.duckduckgo.com/ip3/\(domain).ico",
        ]
        for raw in candidates {
            guard let url = URL(string: raw) else { continue }
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard let http = response as? HTTPURLResponse,
                      (200...299).contains(http.statusCode),
                      let image = UIImage(data: data),
                      image.size.width >= 16 else { continue }
                ConnectorBrandIconCache.shared.store(image, for: domain)
                loadedImage = image
                return
            } catch {
                continue
            }
        }
    }
}
