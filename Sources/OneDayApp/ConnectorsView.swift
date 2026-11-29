import AuthenticationServices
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
        case social = "社交与生活"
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
        return facade.servers.first { $0.name.lowercased() == lower && facade.isTrulyConnected($0) }
    }

    private var featuredEntries: [MCPCatalogEntry] {
        let picks = ["notion", "github", "figma"]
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

    private func isDeviceConnected(_ descriptor: DeviceSourceDescriptor) -> Bool {
        let perm = appState.deviceSession.permissions[descriptor.sourceID] ?? .notDetermined
        if perm == .notApplicable {
            return appState.deviceSession.agentCallEnabled[descriptor.sourceID] ?? false
        }
        return perm == .granted || perm == .limited || perm == .writeOnly
    }

    private var connectedDevices: [DeviceSourceDescriptor] {
        filteredDevices.filter { isDeviceConnected($0) }
    }

    private var filteredConnectedServers: [MCPServerItem] {
        let active = facade.servers.filter { facade.isTrulyConnected($0) }
        guard !trimmedQuery.isEmpty else { return active }
        let needle = trimmedQuery.lowercased()
        return active.filter { server in
            server.name.lowercased().contains(needle)
                || ConnectorBrandStyle.displayName(for: server.name).lowercased().contains(needle)
        }
    }

    private var customServerCount: Int {
        let known = Set(allCatalogEntries.map { $0.name.lowercased() })
        return facade.servers.filter { !$0.isPluginProvided && !known.contains($0.name.lowercased()) }.count
    }

    private var activeToastText: String? {
        facade.catalogNotice ?? facade.notice
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                searchBar
                tabSwitcher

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
        .overlay(alignment: .top) {
            if let toast = activeToastText {
                floatingToastPill(toast)
                    .padding(.top, 8)
                    .padding(.horizontal, 20)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.82), value: activeToastText)
        .task(id: activeToastText) {
            guard activeToastText != nil else { return }
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.22)) {
                facade.catalogNotice = nil
                facade.notice = nil
            }
        }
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

    /// 大厂原生顶部悬浮胶囊 Toast：不撑开页面布局、2.2 秒后自动滑出消失，点击可立即收起
    private func floatingToastPill(_ text: String) -> some View {
        let isError = text.contains("失败") || text.contains("异常") || text.contains("无法")
        return Button {
            withAnimation(.easeOut(duration: 0.2)) {
                facade.catalogNotice = nil
                facade.notice = nil
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isError ? Color(hex: 0xFF453A) : Color(hex: 0x30D158))
                Text(text)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(hex: 0x1C1C1E).opacity(0.92), in: Capsule())
            .shadow(color: .black.opacity(0.16), radius: 12, y: 4)
        }
        .buttonStyle(.plain)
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
        let visibleItems = trimmedQuery.isEmpty ? Array(items.prefix(5)) : items

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(group.rawValue)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                if trimmedQuery.isEmpty {
                    NavigationLink {
                        ConnectorCategoryDetailView(
                            title: group.rawValue,
                            entries: items,
                            facade: facade
                        )
                    } label: {
                        HStack(spacing: 2) {
                            Text("查看全部")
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
                    let isBusy = facade.installingCatalog.contains(entry.name) || facade.startingOAuth.contains(entry.name)
                    Button {
                        Haptics.selection()
                        if let connected {
                            detailTarget = .mcpServer(connected.name)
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
                            if isBusy {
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
                    .disabled(isBusy)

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
        let visibleDevices = trimmedQuery.isEmpty ? Array(filteredDevices.prefix(5)) : filteredDevices

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("你的设备")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                if filteredDevices.count > 5 && trimmedQuery.isEmpty {
                    NavigationLink {
                        ConnectorDevicesDetailView(devices: filteredDevices)
                    } label: {
                        HStack(spacing: 2) {
                            Text("查看全部")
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
                    let isGranted = isDeviceConnected(descriptor)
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
        NativeDeviceAppIcon(descriptor: descriptor, size: 32)
    }

    // MARK: - 分类映射与 Hermes 官方精选目录

    private static func group(for rawName: String) -> ServiceGroup {
        let key = rawName.lowercased()
        if ["gmail", "google-calendar", "google-drive", "google-sheets", "notion", "linear", "atlassian", "jira", "confluence", "asana", "airtable", "todoist", "clickup", "feishu", "lark", "microsoft", "m365", "outlook"].contains(where: { key.contains($0) }) {
            return .productivity
        }
        if ["github", "figma", "supabase", "vercel", "sentry", "n8n", "box", "cloudflare", "postgres", "sqlite"].contains(where: { key.contains($0) }) {
            return .developer
        }
        if ["spotify", "instagram", "discord", "telegram", "whatsapp", "line", "qq", "signal"].contains(where: { key.contains($0) }) {
            return .social
        }
        return .business
    }

    private static let featuredOrder: [String: Int] = [
        "notion": 1, "linear": 2, "atlassian": 3, "asana": 4, "todoist": 5, "airtable": 6, "clickup": 7,
        "github": 8, "figma": 9, "supabase": 10, "vercel": 11, "sentry": 12, "cloudflare": 13,
        "canva": 14, "stripe": 15, "miro": 16, "intercom": 17, "paypal": 18, "webflow": 19,
    ]

    /// 仅保留 100% 真实支持官方 Remote MCP OAuth 2.1 动态注册的服务端点（绝不放无法 OAuth 授权的假链接）
    private static let officialFeaturedPresets: [MCPCatalogEntry] = [
        MCPCatalogEntry(name: "notion", description: "读写 Notion 页面、数据库与知识库", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.notion.com/mcp"),
        MCPCatalogEntry(name: "linear", description: "创建与追踪 Linear Issue、周期与项目状态", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.linear.app/mcp"),
        MCPCatalogEntry(name: "atlassian", description: "连接 Jira 工单与 Confluence 文档知识库", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.atlassian.com/v1/sse"),
        MCPCatalogEntry(name: "asana", description: "同步 Asana 任务清单与项目进度", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.asana.com/sse"),
        MCPCatalogEntry(name: "todoist", description: "管理 Todoist 待办事项与日程清单", source: "official_preset", transport: "http", authType: "oauth", url: "https://ai.todoist.net/mcp"),
        MCPCatalogEntry(name: "airtable", description: "查询与更新 Airtable 多维表格", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.airtable.com/mcp"),
        MCPCatalogEntry(name: "clickup", description: "管理 ClickUp 空间、任务与文档", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.clickup.com/mcp"),
        MCPCatalogEntry(name: "github", description: "访问代码仓库、Pull Request 与 Issue", source: "official_preset", transport: "http", authType: "oauth", url: "https://api.githubcopilot.com/mcp/"),
        MCPCatalogEntry(name: "figma", description: "读取 Figma 设计稿节点、组件样式与标注", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.figma.com/mcp"),
        MCPCatalogEntry(name: "supabase", description: "管理 Supabase 数据库表与 SQL 查询", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.supabase.com/mcp"),
        MCPCatalogEntry(name: "vercel", description: "查看 Vercel 部署记录与日志", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.vercel.com"),
        MCPCatalogEntry(name: "sentry", description: "检索 Sentry 线上报错堆栈与异常趋势", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.sentry.dev/mcp"),
        MCPCatalogEntry(name: "cloudflare", description: "管理 Cloudflare 域名 DNS、Workers 与 Pages", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.cloudflare.com/mcp"),
        MCPCatalogEntry(name: "canva", description: "创建和检索 Canva 设计稿与素材模板", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.canva.com/mcp"),
        MCPCatalogEntry(name: "stripe", description: "查询 Stripe 账单、订阅与支付状态", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.stripe.com"),
        MCPCatalogEntry(name: "miro", description: "读取与协作编辑 Miro 在线白板", source: "official_preset", transport: "http", authType: "oauth", url: "https://mcp.miro.com/mcp"),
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

// MARK: - 连接器一键授权底弹页（对标大厂授权确认卡：品牌大图标 + 3条权益说明 + 蓝渐变「连接」一键拉起网页 OAuth）

private struct MCPCatalogInstallSheet: View {
    let entry: MCPCatalogEntry
    let facade: ConnectorsFacade
    let appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var envValues: [String: String] = [:]
    @State private var isConnecting = false
    @State private var statusMessage: String?
    @State private var alertMessage: String?
    @State private var showErrorAlert = false
    @State private var oauthPollTask: Task<Void, Never>?

    private var displayName: String {
        ConnectorBrandStyle.displayName(for: entry.name)
    }

    private var subtitleText: String {
        let desc = entry.description.trimmingCharacters(in: .whitespacesAndNewlines)
        return desc.isEmpty ? ConnectorBrandStyle.defaultDescription(for: entry.name) : desc
    }

    private var canConnect: Bool {
        guard !isConnecting, !facade.installingCatalog.contains(entry.name) else { return false }
        for spec in entry.requiredEnv where spec.required {
            let value = envValues[spec.name]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if value.isEmpty { return false }
        }
        return true
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 22) {
                    // 顶部品牌图标 + 标题 + 一句话说明
                    VStack(spacing: 10) {
                        ConnectorBrandBadge(name: entry.name, size: 56)
                            .padding(.top, 26)

                        Text(displayName)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.center)

                        if !subtitleText.isEmpty {
                            Text(subtitleText)
                                .font(.subheadline)
                                .foregroundStyle(Palette.inkSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 12)
                        }
                    }

                    // 三条大厂标准权限与安全说明
                    VStack(alignment: .leading, spacing: 18) {
                        consentFeatureRow(
                            symbol: "sparkles",
                            title: "随时获取最新内容",
                            detail: "OneDay 会按你的指令读取 \(displayName) 中的最新信息，帮助你高效处理日常工作。"
                        )
                        consentFeatureRow(
                            symbol: "slider.horizontal.3",
                            title: "你可以选择 OneDay 能执行的操作",
                            detail: "默认情况下，OneDay 会先询问确认，再执行涉及写入或修改的操作。你随时可以在设置中管理权限或断开连接。"
                        )
                        consentFeatureRow(
                            symbol: "eye",
                            title: "时刻保持关注",
                            detail: "OneDay 可能会按流程自动执行操作，请留意审批提示。所有数据仅在你的 Hermes 服务器与 \(displayName) 之间流转。"
                        )
                    }
                    .padding(.top, 4)

                    // 仅当该服务明确需要 API Key / 凭据时才展示极简输入框
                    if !entry.requiredEnv.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(entry.requiredEnv) { spec in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        Text(spec.prompt.isEmpty ? spec.name : spec.prompt)
                                            .font(.footnote.weight(.medium))
                                            .foregroundStyle(Palette.ink)
                                        if spec.required {
                                            Text("必填")
                                                .font(.caption2)
                                                .foregroundStyle(Palette.danger)
                                        }
                                    }
                                    let binding = Binding<String>(
                                        get: { envValues[spec.name] ?? "" },
                                        set: { envValues[spec.name] = $0 }
                                    )
                                    Group {
                                        if spec.looksSecret {
                                            SecureField("输入 \(spec.name)", text: binding)
                                        } else {
                                            TextField("输入 \(spec.name)", text: binding)
                                        }
                                    }
                                    .font(.subheadline)
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                                    .padding(.horizontal, 14)
                                    .frame(height: 44)
                                    .background(Palette.settingsBG, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                }
                            }
                        }
                    }

                    // 实时授权进度条（仅授权进行中显示）
                    if let statusMessage {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(statusMessage)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Palette.ink)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Palette.settingsBG, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    // 底部细分隔线 + 隐私说明
                    VStack(alignment: .leading, spacing: 10) {
                        Divider()
                        Text("连接后，OneDay 会通过你的 Hermes 服务器与 \(displayName) 交换授权信息。你可以随时在「已连接」列表中查看权限、测试连通性或断开连接。")
                            .font(.caption)
                            .foregroundStyle(Palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 2)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }

            // 底部固定双按钮：大厂蓝渐变胶囊「连接」+「取消」
            VStack(spacing: 10) {
                Button {
                    Haptics.selection()
                    Task { await performOneTapConnect() }
                } label: {
                    HStack(spacing: 8) {
                        if isConnecting {
                            ProgressView()
                                .tint(.white)
                                .controlSize(.small)
                        }
                        Text(isConnecting ? "正在跳转授权…" : "连接")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(
                        LinearGradient(
                            colors: canConnect
                                ? [Color(hex: 0x007AFF), Color(hex: 0x3B5BFF)]
                                : [Color(hex: 0x8E8E93), Color(hex: 0x8E8E93)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .disabled(!canConnect)

                Button {
                    Haptics.selection()
                    oauthPollTask?.cancel()
                    dismiss()
                } label: {
                    Text("取消")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .background(Palette.surface.ignoresSafeArea())
        .presentationDetents([.fraction(0.84), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .alert("无法连接 \(displayName)", isPresented: $showErrorAlert) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "授权未完成，请稍后重试。")
        }
        .onDisappear {
            oauthPollTask?.cancel()
        }
    }

    private func consentFeatureRow(symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(Palette.ink)
                .frame(width: 24, height: 24)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func presentError(_ raw: String?) {
        alertMessage = Self.humanizedOAuthError(raw, displayName: displayName)
        showErrorAlert = true
    }

    /// 把后端 OAuth 2.1 原始英文 JSON 翻译成清晰易懂的中文引导（绝不向用户吐原始 JSON）
    private static func humanizedOAuthError(_ raw: String?, displayName: String) -> String {
        let text = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        if lower.contains("invalid_redirect_uri") || lower.contains("plaintext http") || lower.contains("loopback") {
            return "当前 Hermes 服务器通过 HTTP 地址访问，\(displayName) 官方 OAuth 2.1 强制要求回调地址使用 HTTPS。\n\n请为 Hermes 配置 HTTPS 公网域名（如 Cloudflare Tunnel 或反向代理）并设置 HERMES_DASHBOARD_PUBLIC_URL 后重试。"
        }
        if lower.contains("already in progress") || lower.contains("409") {
            return "\(displayName) 的授权流程正在进行中，请稍等片刻后重试。"
        }
        if lower.contains("pre-approved") || lower.contains("403") || lower.contains("registration failed") {
            return "\(displayName) 暂未开放动态 OAuth 注册，建议前往「自定义连接器」使用 API 密钥方式接入。"
        }
        if lower.contains("timeout") || lower.contains("timed out") {
            return "连接 \(displayName) 授权服务超时，请检查 Hermes 服务器网络后重试。"
        }
        if lower.contains("cancel") {
            return "你已取消 \(displayName) 授权，连接未生效。"
        }
        if text.isEmpty || text.contains("{\"error\"") || text.contains("Registration failed") {
            return "未能完成 \(displayName) 授权，请检查 Hermes 服务端网络与 HTTPS 配置后重试。"
        }
        return text
    }

    /// 一键连接（对标大厂真实链路）：
    /// 1. 自动静默登记服务并向 Hermes 申请真实 OAuth 2.1 授权链接；
    /// 2. 通过苹果原生 `ASWebAuthenticationSession` 拉起系统级应用内授权页；
    /// 3. 只有真正授权成功才保留连接并变为「查看」，取消或失败时自动回滚，绝不假显示「查看」。
    private func performOneTapConnect() async {
        isConnecting = true
        statusMessage = "正在向 \(displayName) 发起官方授权…"

        let cleaned = envValues
            .mapValues { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.value.isEmpty }

        // 1. 若服务端尚未登记该连接器，静默后台登记，并记录是否需在失败时清理
        let existingServer = facade.servers.first { $0.name.lowercased() == entry.name.lowercased() }
        let shouldRollbackOnFailure = (existingServer == nil) || (existingServer.map { !facade.isTrulyConnected($0) } ?? false)
        let targetName = existingServer?.name ?? entry.name
        var registeredOK = (existingServer != nil)

        if !registeredOK {
            if entry.source == "official_preset"
                && !facade.catalogEntries.contains(where: { $0.name.lowercased() == entry.name.lowercased() }) {
                registeredOK = await facade.addCustomServer(
                    name: entry.name,
                    url: entry.url,
                    command: entry.command,
                    args: entry.args,
                    env: cleaned,
                    auth: entry.authType ?? "oauth",
                    bearerToken: nil,
                    appState: appState,
                    silent: true
                )
            } else {
                registeredOK = await facade.installCatalogEntry(
                    entry,
                    env: cleaned,
                    enable: true,
                    appState: appState,
                    silent: true
                )
            }
        }

        guard registeredOK else {
            isConnecting = false
            statusMessage = nil
            presentError(facade.lastOAuthError ?? "无法在 Hermes 服务端登记 \(displayName)，请检查服务器连接。")
            return
        }

        // 2. 若支持 OAuth / 远程 HTTP，直接按服务名向 Hermes 申请真实 OAuth 2.1 授权链接
        let supportsOAuth = (entry.authType == "oauth")
            || (entry.url?.isEmpty == false)
            || (existingServer?.url?.isEmpty == false)

        if supportsOAuth {
            if let authURL = await facade.startOAuth(serverName: targetName, appState: appState, silent: true) {
                statusMessage = "请在弹出的 \(displayName) 官方页面完成登录授权…"
                let flowID = facade.oauthFlows[targetName]?.flowID

                if let flowID {
                    oauthPollTask?.cancel()
                    oauthPollTask = Task {
                        await facade.pollOAuthUntilSettled(
                            serverName: targetName,
                            flowID: flowID,
                            appState: appState,
                            silent: true
                        )
                        await MainActor.run {
                            if facade.oauthFlows[targetName]?.isSuccess == true {
                                ConnectorWebAuthSession.shared.cancelActive()
                            }
                        }
                    }
                }

                // 拉起苹果原生应用内授权弹窗（与 Muse 同款 "OneDay"想要使用"..."登录）
                await ConnectorWebAuthSession.shared.present(url: authURL)

                if let flowID, facade.oauthFlows[targetName]?.isTerminal != true {
                    try? await Task.sleep(for: .milliseconds(900))
                    await facade.loadServers(appState: appState)
                }
                oauthPollTask?.cancel()

                let succeeded = facade.oauthFlows[targetName]?.isSuccess == true
                isConnecting = false
                statusMessage = nil
                if succeeded {
                    await facade.loadServers(appState: appState)
                    Haptics.success()
                    dismiss()
                } else {
                    let rawErr = facade.oauthFlows[targetName]?.error
                    await facade.cancelOAuth(for: targetName, appState: appState)
                    if shouldRollbackOnFailure {
                        _ = await facade.deleteServer(name: targetName, appState: appState, silent: true)
                    }
                    presentError(rawErr ?? "尚未完成 \(displayName) 网页授权，连接已取消。")
                }
                return
            } else if facade.oauthFlows[targetName]?.isSuccess == true {
                await facade.loadServers(appState: appState)
                isConnecting = false
                statusMessage = nil
                Haptics.success()
                dismiss()
                return
            } else {
                let rawErr = facade.oauthFlows[targetName]?.error ?? facade.lastOAuthError
                if shouldRollbackOnFailure {
                    _ = await facade.deleteServer(name: targetName, appState: appState, silent: true)
                }
                isConnecting = false
                statusMessage = nil
                presentError(rawErr)
                return
            }
        }

        await facade.loadServers(appState: appState)
        isConnecting = false
        statusMessage = nil
        Haptics.success()
        dismiss()
    }
}

// MARK: - 苹果原生应用内 OAuth 授权会话（ASWebAuthenticationSession）

@MainActor
private final class ConnectorWebAuthSession: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = ConnectorWebAuthSession()
    private var activeSession: ASWebAuthenticationSession?

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let key = scenes.flatMap(\.windows).first(where: { $0.isKeyWindow }) {
            return key
        }
        if let first = scenes.first?.windows.first {
            return first
        }
        return ASPresentationAnchor()
    }

    func cancelActive() {
        activeSession?.cancel()
        activeSession = nil
    }

    func present(url: URL) async {
        await withCheckedContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: nil) { [weak self] _, _ in
                Task { @MainActor in
                    self?.activeSession = nil
                    continuation.resume()
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.activeSession = session
            if !session.start() {
                self.activeSession = nil
                continuation.resume()
            }
        }
    }
}

// MARK: - 分类「查看全部」独立子页面（搜索栏 + 精选大卡 + 完整列表，像素对齐大厂二层页）

private struct ConnectorCategoryDetailView: View {
    @Environment(AppState.self) private var appState
    let title: String
    let entries: [MCPCatalogEntry]
    let facade: ConnectorsFacade

    @State private var query = ""
    @State private var detailTarget: Target?

    private enum Target: Identifiable {
        case mcpServer(String)
        case catalogEntry(MCPCatalogEntry)
        var id: String {
            switch self {
            case .mcpServer(let name): return "mcp-\(name)"
            case .catalogEntry(let entry): return "catalog-\(entry.name)"
            }
        }
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredEntries: [MCPCatalogEntry] {
        guard !trimmedQuery.isEmpty else { return entries }
        let needle = trimmedQuery.lowercased()
        return entries.filter { entry in
            entry.name.lowercased().contains(needle)
                || ConnectorBrandStyle.displayName(for: entry.name).lowercased().contains(needle)
                || entry.description.lowercased().contains(needle)
        }
    }

    private var featured: [MCPCatalogEntry] {
        Array(entries.prefix(3))
    }

    private func connectedServer(for rawName: String) -> MCPServerItem? {
        let lower = rawName.lowercased()
        return facade.servers.first { $0.name.lowercased() == lower && facade.isTrulyConnected($0) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // 顶部白色胶囊搜索栏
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
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Palette.inkMuted)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(Palette.surface, in: Capsule())

                // 分类精选大卡
                if trimmedQuery.isEmpty && !featured.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("精选")
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 4)

                        VStack(spacing: 0) {
                            ForEach(Array(featured.enumerated()), id: \.element.id) { index, entry in
                                let connected = connectedServer(for: entry.name)
                                Button {
                                    Haptics.selection()
                                    detailTarget = connected.map { .mcpServer($0.name) } ?? .catalogEntry(entry)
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

                                if index < featured.count - 1 {
                                    Divider().padding(.leading, 16)
                                }
                            }
                        }
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                }

                // 该分类全部列表
                VStack(spacing: 0) {
                    ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { index, entry in
                        let connected = connectedServer(for: entry.name)
                        let isBusy = facade.installingCatalog.contains(entry.name) || facade.startingOAuth.contains(entry.name)
                        Button {
                            Haptics.selection()
                            detailTarget = connected.map { .mcpServer($0.name) } ?? .catalogEntry(entry)
                        } label: {
                            HStack(spacing: 12) {
                                ConnectorBrandBadge(name: entry.name, size: 32)
                                Text(ConnectorBrandStyle.displayName(for: entry.name))
                                    .font(.body)
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                if isBusy {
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
                        .disabled(isBusy)

                        if index < filteredEntries.count - 1 {
                            Divider().padding(.leading, 60)
                        }
                    }
                }
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Palette.settingsBG.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $detailTarget) { target in
            switch target {
            case .mcpServer(let name):
                if let server = facade.servers.first(where: { $0.name == name }) {
                    MCPServerDetailView(server: server, facade: facade, appState: appState)
                }
            case .catalogEntry(let entry):
                MCPCatalogInstallSheet(entry: entry, facade: facade, appState: appState)
            }
        }
    }
}

// MARK: - 「你的设备」查看全部独立子页面

private struct ConnectorDevicesDetailView: View {
    @Environment(AppState.self) private var appState
    let devices: [DeviceSourceDescriptor]

    @State private var query = ""
    @State private var selectedSource: DeviceSourceID?

    private var filtered: [DeviceSourceDescriptor] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return devices }
        return devices.filter {
            $0.name.lowercased().contains(needle) || $0.sourceID.rawValue.lowercased().contains(needle)
        }
    }

    private func isGranted(_ descriptor: DeviceSourceDescriptor) -> Bool {
        let perm = appState.deviceSession.permissions[descriptor.sourceID] ?? .notDetermined
        if perm == .notApplicable {
            return appState.deviceSession.agentCallEnabled[descriptor.sourceID] ?? false
        }
        return perm == .granted || perm == .limited || perm == .writeOnly
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(Palette.inkMuted)
                    TextField("搜索本机权限", text: $query)
                        .font(.body)
                        .foregroundStyle(Palette.ink)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Palette.inkMuted)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 44)
                .background(Palette.surface, in: Capsule())

                VStack(spacing: 0) {
                    ForEach(Array(filtered.enumerated()), id: \.element.id) { index, descriptor in
                        Button {
                            Haptics.selection()
                            selectedSource = descriptor.sourceID
                        } label: {
                            HStack(spacing: 12) {
                                NativeDeviceAppIcon(descriptor: descriptor, size: 32)
                                Text(descriptor.name)
                                    .font(.body)
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text(isGranted(descriptor) ? "查看" : "连接")
                                    .font(.body)
                                    .foregroundStyle(Palette.primary)
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 54)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if index < filtered.count - 1 {
                            Divider().padding(.leading, 60)
                        }
                    }
                }
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Palette.settingsBG.ignoresSafeArea())
        .navigationTitle("你的设备")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedSource) { sourceID in
            DeviceDetailDestination(source: sourceID, inSheet: true)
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

// MARK: - 原生 iOS 风格设备图标（日历实时日期 / 提醒三色圆点 / 通讯录四色标签 / 照片八瓣彩虹花 / 文件 / 相机 / 闹钟 / 快捷指令 / 定位 / 音乐）

private struct NativeDeviceAppIcon: View {
    let descriptor: DeviceSourceDescriptor
    var size: CGFloat = 32

    private var cornerRadius: CGFloat { size * 0.25 }

    private static var todayWeekdayShort: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE"
        return formatter.string(from: Date())
    }

    private static var todayDayNumber: String {
        let day = Calendar.current.component(.day, from: Date())
        return "\(day)"
    }

    private static let photoPetalColors: [Color] = [
        Color(hex: 0xFF9500), Color(hex: 0xFFCC00), Color(hex: 0x34C759), Color(hex: 0x30B0C7),
        Color(hex: 0x007AFF), Color(hex: 0xAF52DE), Color(hex: 0xFF2D55), Color(hex: 0xFF3B30),
    ]

    var body: some View {
        Group {
            switch descriptor.sourceID {
            case .calendar:
                ZStack {
                    Color.white
                    VStack(spacing: -1) {
                        Text(Self.todayWeekdayShort)
                            .font(.system(size: size * 0.24, weight: .bold))
                            .foregroundStyle(Color(hex: 0xFF3B30))
                        Text(Self.todayDayNumber)
                            .font(.system(size: size * 0.50, weight: .regular, design: .rounded))
                            .foregroundStyle(Color(hex: 0x1C1C1E))
                    }
                }

            case .reminders:
                ZStack {
                    Color.white
                    VStack(spacing: size * 0.12) {
                        reminderRow(dotHex: 0x007AFF)
                        reminderRow(dotHex: 0xFF3B30)
                        reminderRow(dotHex: 0xFF9500)
                    }
                    .padding(.horizontal, size * 0.17)
                }

            case .contacts:
                ZStack(alignment: .trailing) {
                    LinearGradient(
                        colors: [Color(hex: 0xCFCBC3), Color(hex: 0xABA69D)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    Image(systemName: "person.fill")
                        .font(.system(size: size * 0.52, weight: .medium))
                        .foregroundStyle(.white.opacity(0.95))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.trailing, size * 0.10)
                    VStack(spacing: 0) {
                        Color(hex: 0x007AFF)
                        Color(hex: 0x34C759)
                        Color(hex: 0xFF9500)
                        Color(hex: 0xFF3B30)
                    }
                    .frame(width: size * 0.13)
                }

            case .photos:
                ZStack {
                    Color.white
                    ForEach(0..<8, id: \.self) { idx in
                        Capsule()
                            .fill(Self.photoPetalColors[idx].opacity(0.84))
                            .frame(width: size * 0.19, height: size * 0.34)
                            .offset(y: -size * 0.21)
                            .rotationEffect(.degrees(Double(idx) * 45))
                    }
                }

            case .files:
                ZStack {
                    Color.white
                    Image(systemName: "folder.fill")
                        .font(.system(size: size * 0.56, weight: .regular))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color(hex: 0x4DA6FF), Color(hex: 0x007AFF)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }

            case .camera:
                ZStack {
                    LinearGradient(
                        colors: [Color(hex: 0xE5E5EA), Color(hex: 0xAEAEB2)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    RoundedRectangle(cornerRadius: size * 0.14, style: .continuous)
                        .fill(Color(hex: 0x2C2C2E))
                        .frame(width: size * 0.72, height: size * 0.50)
                        .offset(y: size * 0.03)
                    Circle()
                        .fill(Color(hex: 0x1C1C1E))
                        .frame(width: size * 0.32, height: size * 0.32)
                        .overlay(Circle().stroke(Color(hex: 0x636366), lineWidth: max(1, size * 0.045)))
                        .offset(y: size * 0.03)
                    Circle()
                        .fill(Color(hex: 0xFFD60A))
                        .frame(width: size * 0.08, height: size * 0.08)
                        .offset(x: size * 0.21, y: -size * 0.11)
                }

            case .alarm:
                ZStack {
                    Color(hex: 0x1C1C1E)
                    Circle()
                        .fill(Color.white)
                        .frame(width: size * 0.76, height: size * 0.76)
                    Rectangle()
                        .fill(Color(hex: 0x1C1C1E))
                        .frame(width: max(1.2, size * 0.05), height: size * 0.22)
                        .offset(y: -size * 0.09)
                        .rotationEffect(.degrees(-45))
                    Rectangle()
                        .fill(Color(hex: 0x1C1C1E))
                        .frame(width: max(1.2, size * 0.045), height: size * 0.28)
                        .offset(y: -size * 0.11)
                        .rotationEffect(.degrees(60))
                    Rectangle()
                        .fill(Color(hex: 0xFF9500))
                        .frame(width: max(1, size * 0.03), height: size * 0.30)
                        .offset(y: -size * 0.11)
                        .rotationEffect(.degrees(160))
                    Circle()
                        .fill(Color(hex: 0xFF9500))
                        .frame(width: size * 0.09, height: size * 0.09)
                }

            case .shortcuts:
                ZStack {
                    LinearGradient(
                        colors: [Color(hex: 0x1D1E42), Color(hex: 0x141533)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    RoundedRectangle(cornerRadius: size * 0.11, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: 0x38D4C9), Color(hex: 0x2F7CF6)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: size * 0.44, height: size * 0.44)
                        .rotationEffect(.degrees(45))
                        .offset(y: size * 0.11)
                    RoundedRectangle(cornerRadius: size * 0.11, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: 0xFF6B81), Color(hex: 0xFF3B6B)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: size * 0.44, height: size * 0.44)
                        .rotationEffect(.degrees(45))
                        .offset(y: -size * 0.09)
                }

            case .location:
                ZStack {
                    LinearGradient(
                        colors: [Color(hex: 0xE8F4FD), Color(hex: 0xD2E9FB)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    Image(systemName: "location.fill")
                        .font(.system(size: size * 0.48, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x007AFF))
                }

            case .media:
                ZStack {
                    LinearGradient(
                        colors: [Color(hex: 0xFF5E7E), Color(hex: 0xFA243C)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.50, weight: .bold))
                        .foregroundStyle(.white)
                }

            default:
                let base = Color(hex: descriptor.tileColorHex)
                ZStack {
                    LinearGradient(
                        colors: [base.opacity(0.88), base],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    Image(systemName: descriptor.tileSymbol)
                        .font(.system(size: size * 0.48, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
        .accessibilityHidden(true)
    }

    private func reminderRow(dotHex: UInt32) -> some View {
        HStack(spacing: size * 0.10) {
            Circle()
                .fill(Color(hex: dotHex))
                .frame(width: size * 0.16, height: size * 0.16)
            Capsule()
                .fill(Color(hex: 0xC7C7CC))
                .frame(height: max(1.5, size * 0.06))
        }
    }
}

private enum ConnectorBrandStyle {
    struct Spec {
        let displayName: String
        let assetName: String?
        let domain: String?
        let fallbackMark: String
        let bgHex: UInt32
        let defaultDesc: String
    }

    static func spec(for rawName: String, fallbackTitle: String? = nil) -> Spec {
        let key = rawName.lowercased()
        if key.contains("gmail") {
            return Spec(displayName: "Gmail", assetName: "BrandGmail", domain: "mail.google.com", fallbackMark: "M", bgHex: 0xEA4335, defaultDesc: "收发、搜索与整理你的 Gmail 邮件")
        }
        if key.contains("google-calendar") || key.contains("gcal") || key == "google_calendar" {
            return Spec(displayName: "Google 日历", assetName: "BrandGoogleCalendar", domain: "calendar.google.com", fallbackMark: "31", bgHex: 0x4285F4, defaultDesc: "管理日历活动和日程安排")
        }
        if key.contains("google-drive") || key.contains("gdrive") || key == "google_drive" {
            return Spec(displayName: "Google 云端硬盘", assetName: "BrandGoogleDrive", domain: "drive.google.com", fallbackMark: "D", bgHex: 0x0F9D58, defaultDesc: "查找、读取与整理 Google 云端硬盘文件")
        }
        if key.contains("google-sheets") || key.contains("gsheets") || key == "google_sheets" {
            return Spec(displayName: "Google 表格", assetName: "BrandGoogleSheets", domain: "sheets.google.com", fallbackMark: "S", bgHex: 0x0F9D58, defaultDesc: "读取与编辑 Google 表格数据")
        }
        if key.contains("notion") {
            return Spec(displayName: "Notion", assetName: "BrandNotion", domain: "notion.so", fallbackMark: "N", bgHex: 0x191919, defaultDesc: "读写 Notion 页面、数据库与知识库")
        }
        if key.contains("github") {
            return Spec(displayName: "GitHub", assetName: "BrandGitHub", domain: "github.com", fallbackMark: "G", bgHex: 0x24292F, defaultDesc: "访问代码仓库、PR 与 Issue")
        }
        if key.contains("spotify") {
            return Spec(displayName: "Spotify", assetName: "BrandSpotify", domain: "spotify.com", fallbackMark: "S", bgHex: 0x1DB954, defaultDesc: "搜索音乐、管理歌单与播放状态")
        }
        if key.contains("instagram") {
            return Spec(displayName: "Instagram", assetName: "BrandInstagram", domain: "instagram.com", fallbackMark: "I", bgHex: 0xE1306C, defaultDesc: "了解好友和你喜爱的创作者的最新动态")
        }
        if key.contains("feishu") || key.contains("lark") {
            return Spec(displayName: "飞书", assetName: "ChannelFeishu", domain: "feishu.cn", fallbackMark: "飞", bgHex: 0x00B69B, defaultDesc: "连接飞书文档、群消息与审批流")
        }
        if key.contains("slack") {
            return Spec(displayName: "Slack", assetName: "ChannelSlack", domain: "slack.com", fallbackMark: "S", bgHex: 0x4A154B, defaultDesc: "连接 Slack 团队频道、消息与通知")
        }
        if key.contains("discord") {
            return Spec(displayName: "Discord", assetName: "ChannelDiscord", domain: "discord.com", fallbackMark: "D", bgHex: 0x5865F2, defaultDesc: "连接 Discord 频道与社区消息")
        }
        if key.contains("teams") {
            return Spec(displayName: "Microsoft Teams", assetName: "ChannelTeams", domain: "teams.microsoft.com", fallbackMark: "T", bgHex: 0x6264A7, defaultDesc: "团队会议与频道消息")
        }
        if key.contains("telegram") {
            return Spec(displayName: "Telegram", assetName: "ChannelTelegram", domain: "telegram.org", fallbackMark: "T", bgHex: 0x26A5E4, defaultDesc: "即时消息与机器人通道")
        }
        if key.contains("whatsapp") {
            return Spec(displayName: "WhatsApp", assetName: "ChannelWhatsApp", domain: "whatsapp.com", fallbackMark: "W", bgHex: 0x25D366, defaultDesc: "消息与联系人通道")
        }
        if key.contains("dingtalk") {
            return Spec(displayName: "钉钉", assetName: "ChannelDingtalk", domain: "dingtalk.com", fallbackMark: "钉", bgHex: 0x0089FF, defaultDesc: "钉钉群消息与工作流")
        }
        if key.contains("wecom") {
            return Spec(displayName: "企业微信", assetName: "ChannelWecom", domain: "work.weixin.qq.com", fallbackMark: "企", bgHex: 0x2B7DE9, defaultDesc: "企业微信消息与协同")
        }
        if key.contains("linear") {
            return Spec(displayName: "Linear", assetName: nil, domain: "linear.app", fallbackMark: "L", bgHex: 0x5E6AD2, defaultDesc: "创建与追踪 Linear Issue 与项目周期")
        }
        if key.contains("figma") {
            return Spec(displayName: "Figma", assetName: nil, domain: "figma.com", fallbackMark: "F", bgHex: 0x1E1E1E, defaultDesc: "读取 Figma 设计稿节点与组件标注")
        }
        if key.contains("atlassian") || key.contains("jira") || key.contains("confluence") {
            return Spec(displayName: "Atlassian", assetName: nil, domain: "atlassian.com", fallbackMark: "A", bgHex: 0x0052CC, defaultDesc: "连接 Jira 工单与 Confluence 文档")
        }
        if key.contains("stripe") {
            return Spec(displayName: "Stripe", assetName: nil, domain: "stripe.com", fallbackMark: "S", bgHex: 0x635BFF, defaultDesc: "查询 Stripe 账单、订阅与支付状态")
        }
        if key.contains("supabase") {
            return Spec(displayName: "Supabase", assetName: nil, domain: "supabase.com", fallbackMark: "S", bgHex: 0x1C1C1C, defaultDesc: "管理 Supabase 数据库表与 SQL 查询")
        }
        if key.contains("vercel") {
            return Spec(displayName: "Vercel", assetName: nil, domain: "vercel.com", fallbackMark: "V", bgHex: 0x111111, defaultDesc: "查看 Vercel 部署记录与日志")
        }
        if key.contains("sentry") {
            return Spec(displayName: "Sentry", assetName: nil, domain: "sentry.io", fallbackMark: "S", bgHex: 0x362D59, defaultDesc: "检索 Sentry 线上报错堆栈与异常")
        }
        if key.contains("n8n") {
            return Spec(displayName: "n8n", assetName: nil, domain: "n8n.io", fallbackMark: "n", bgHex: 0xEA4B71, defaultDesc: "自动化工作流编排")
        }
        if key.contains("asana") {
            return Spec(displayName: "Asana", assetName: nil, domain: "asana.com", fallbackMark: "A", bgHex: 0xF06A6A, defaultDesc: "同步 Asana 任务清单与项目进度")
        }
        if key.contains("airtable") {
            return Spec(displayName: "Airtable", assetName: nil, domain: "airtable.com", fallbackMark: "A", bgHex: 0x18BFFF, defaultDesc: "查询与更新 Airtable 多维表格")
        }
        if key.contains("todoist") {
            return Spec(displayName: "Todoist", assetName: nil, domain: "todoist.com", fallbackMark: "T", bgHex: 0xE44332, defaultDesc: "管理 Todoist 待办事项与清单")
        }
        if key.contains("clickup") {
            return Spec(displayName: "ClickUp", assetName: nil, domain: "clickup.com", fallbackMark: "C", bgHex: 0x7B68EE, defaultDesc: "管理 ClickUp 空间与任务")
        }
        if key.contains("dropbox") {
            return Spec(displayName: "Dropbox", assetName: nil, domain: "dropbox.com", fallbackMark: "D", bgHex: 0x0061FF, defaultDesc: "访问 Dropbox 云端文件与目录")
        }
        if key.contains("miro") {
            return Spec(displayName: "Miro", assetName: nil, domain: "miro.com", fallbackMark: "M", bgHex: 0xFFD02F, defaultDesc: "读取与协作编辑 Miro 白板")
        }
        if key.contains("calendly") {
            return Spec(displayName: "Calendly", assetName: nil, domain: "calendly.com", fallbackMark: "C", bgHex: 0x006BFF, defaultDesc: "日程预约与会议排期")
        }
        if key.contains("intercom") {
            return Spec(displayName: "Intercom", assetName: nil, domain: "intercom.com", fallbackMark: "I", bgHex: 0x1F8DED, defaultDesc: "读取 Intercom 客户会话与工单")
        }
        if key.contains("paypal") {
            return Spec(displayName: "PayPal", assetName: nil, domain: "paypal.com", fallbackMark: "P", bgHex: 0x003087, defaultDesc: "查询 PayPal 订单、发票与流水")
        }
        if key.contains("webflow") {
            return Spec(displayName: "Webflow", assetName: nil, domain: "webflow.com", fallbackMark: "W", bgHex: 0x146EF5, defaultDesc: "管理 Webflow 站点 CMS 与发布")
        }
        if key.contains("microsoft") || key.contains("m365") || key.contains("outlook") {
            return Spec(displayName: "Microsoft 365", assetName: nil, domain: "microsoft.com", fallbackMark: "M", bgHex: 0x0078D4, defaultDesc: "连接 Outlook 邮件、日历与 OneDrive")
        }
        if key.contains("cloudflare") {
            return Spec(displayName: "Cloudflare", assetName: nil, domain: "cloudflare.com", fallbackMark: "C", bgHex: 0xF38020, defaultDesc: "管理域名 DNS 与边缘服务")
        }
        if key.contains("zoom") {
            return Spec(displayName: "Zoom", assetName: nil, domain: "zoom.us", fallbackMark: "Z", bgHex: 0x0B5CFF, defaultDesc: "视频会议与日程管理")
        }
        if key.contains("canva") {
            return Spec(displayName: "Canva", assetName: nil, domain: "canva.com", fallbackMark: "C", bgHex: 0x00C4CC, defaultDesc: "在线平面设计与素材模板")
        }
        if key.contains("box") {
            return Spec(displayName: "Box 云电脑", assetName: nil, domain: "simular.ai", fallbackMark: "B", bgHex: 0x1E293B, defaultDesc: "云端桌面与浏览器操作")
        }
        let title = fallbackTitle ?? rawName
        let firstChar = title.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "M"
        let guessedDomain = key.contains(".") ? key : nil
        return Spec(displayName: title, assetName: nil, domain: guessedDomain, fallbackMark: firstChar, bgHex: 0x4A5568, defaultDesc: "")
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

    private var bundledAssetName: String? {
        guard let asset = spec.assetName, UIImage(named: asset) != nil else { return nil }
        return asset
    }

    var body: some View {
        ZStack {
            if let asset = bundledAssetName {
                Image(asset)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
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
            if bundledAssetName == nil {
                await loadRealBrandLogo()
            }
        }
    }

    private func loadRealBrandLogo() async {
        guard let domain = spec.domain else { return }
        if let cached = ConnectorBrandIconCache.shared.image(for: domain) {
            loadedImage = cached
            return
        }
        let candidates = [
            "https://logo.clearbit.com/\(domain)?size=128",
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
