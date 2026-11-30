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
    @State private var toast: AppToast?
    @Namespace private var tabNamespace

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

    var body: some View {
        Group {
            if activeTab == .connected {
                VStack(alignment: .leading, spacing: 20) {
                    searchBar
                    tabSwitcher
                    connectedContent
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 32)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        searchBar
                        tabSwitcher
                        availableContent
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
            }
        }
        .background(Palette.settingsBG.ignoresSafeArea())
        .appToast($toast)
        .onChange(of: facade.notice) { _, newValue in
            presentFacadeNotice(newValue)
        }
        .onChange(of: facade.catalogNotice) { _, newValue in
            presentFacadeNotice(newValue)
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
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.82)) {
                        activeTab = tab
                    }
                } label: {
                    Text(tab.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 36)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(Palette.fillTertiary)
                                    .matchedGeometryEffect(id: "connectorsTabPill", in: tabNamespace)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Palette.surface, in: Capsule())
    }

    private func presentFacadeNotice(_ text: String?) {
        guard let text, !text.isEmpty else { return }
        toast = AppToast(text, tone: noticeTone(for: text))
        facade.notice = nil
        facade.catalogNotice = nil
    }

    private func noticeTone(for text: String) -> FloatingToastView.Tone {
        if text.contains("失败") || text.contains("异常") || text.contains("无法") {
            return .error
        }
        return .info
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
        List {
            if connectedDevices.isEmpty && filteredConnectedServers.isEmpty {
                connectedEmptyState
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            } else {
                let knownNames = Set(allCatalogEntries.map { $0.name.lowercased() })
                Section {
                    ForEach(connectedDevices) { descriptor in
                        connectedDeviceRow(descriptor)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                connectedDeviceSwipeActions(for: descriptor)
                            }
                    }
                    ForEach(filteredConnectedServers) { server in
                        let isCustom = !server.isPluginProvided
                            && !knownNames.contains(server.name.lowercased())
                        connectedServerRow(server, isCustom: isCustom)
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                connectedServerSwipeActions(for: server)
                            }
                    }
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 12))
                .listRowBackground(Palette.surface)
                .listRowSeparatorTint(Palette.separator.opacity(0.6))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var connectedEmptyState: some View {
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
    }

    private func connectedDeviceRow(_ descriptor: DeviceSourceDescriptor) -> some View {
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
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func connectedDeviceSwipeActions(for descriptor: DeviceSourceDescriptor) -> some View {
        let agentOn = appState.deviceSession.agentCallEnabled[descriptor.sourceID] ?? false
        Button {
            Haptics.selection()
            let next = !agentOn
            appState.deviceSession.setAgentCallEnabled(descriptor.sourceID, next)
            toast = AppToast.info(
                next
                    ? "已启用「\(descriptor.name)」的设备访问。"
                    : "已停用「\(descriptor.name)」的设备访问。"
            )
        } label: {
            Label(agentOn ? "停用" : "启用", systemImage: agentOn ? "pause.circle" : "play.circle")
        }
        .tint(agentOn ? .orange : Palette.primary)

        Button(role: .destructive) {
            Haptics.selection()
            appState.deviceSession.setAgentCallEnabled(descriptor.sourceID, false)
            toast = AppToast.info("已断开「\(descriptor.name)」。")
        } label: {
            Label("断开", systemImage: "link.badge.minus")
        }
    }

    @ViewBuilder
    private func connectedServerRow(_ server: MCPServerItem, isCustom: Bool) -> some View {
        let current = resolvedConnectedServer(server)
        Button {
            Haptics.selection()
            detailTarget = .mcpServer(current.name)
        } label: {
            HStack(spacing: 12) {
                if isCustom {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 32, height: 32)
                } else {
                    ConnectorBrandBadge(name: current.name, size: 32)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(ConnectorBrandStyle.displayName(for: current.name))
                        .font(.body)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    if isCustom {
                        Text("自定义")
                            .font(.caption)
                            .foregroundStyle(Palette.inkSecondary)
                    } else if !current.enabled {
                        Text("已停用")
                            .font(.caption)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.inkMuted)
            }
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func resolvedConnectedServer(_ server: MCPServerItem) -> MCPServerItem {
        facade.servers.first(where: { $0.id == server.id }) ?? server
    }

    @ViewBuilder
    private func connectedServerSwipeActions(for server: MCPServerItem) -> some View {
        let current = resolvedConnectedServer(server)
        if !current.isPluginProvided {
            Button(role: .destructive) {
                Haptics.selection()
                Task {
                    _ = await facade.deleteServer(current, appState: appState)
                }
            } label: {
                Label("断开", systemImage: "trash")
            }
            .disabled(facade.deletingServers.contains(current.name))
        }

        Button {
            Haptics.selection()
            Task {
                await facade.setEnabled(current, to: !current.enabled, appState: appState)
            }
        } label: {
            Label(
                current.enabled ? "停用" : "启用",
                systemImage: current.enabled ? "pause.circle" : "play.circle"
            )
        }
        .tint(current.enabled ? .orange : Palette.primary)
        .disabled(facade.toggling.contains(current.name))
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

// 品牌图标与设备图标组件已拆出至 ConnectorBrandIcons.swift（单文件边界瘦身 + 统一走 OneDayHTTPTransport.assetSession）

