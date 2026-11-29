import OneDayCore
import OneDayDesign
import SwiftUI

/// 技能页（与连接器页视觉与交互完全对齐的大厂标准）：
/// - `#F6F6F7` 浅灰底 + `#FFFFFF` 20pt 大圆角卡片 + 白色胶囊搜索栏 + 两段式大药丸切换「可安装 ｜ 已安装」；
/// - 「可安装」：精选大卡（左标题+描述，右 52×52 分类徽标）→ 场景分类（效率与研究 / 开发与工程 / 数据与文档 / 自动化与协同，带「查看全部 >」跳独立二级页，纯蓝字「查看 / 安装」）→ 在线技能商店 / 自定义技能入口卡；
/// - 「已安装」：极简纯白大圆角列表（32×32 分类图标 + 技能名 + 停用/锁定轻标 + 原生 `>` 箭头，零杂乱行内开关），点击进入 `SkillDetailView`；
/// - 安装确认：32pt 大圆角白底底部确认卡（56×56 图标 + 3 条能力说明 + 蓝渐变「安装并启用」+ 原生 Alert 错误提示）。
struct SkillsView: View {
    @Environment(AppState.self) private var appState

    @State private var skills: [SkillItem] = []
    @State private var hubSkills: [HubSkill] = []
    @State private var isLoading = false
    @State private var query = ""
    @State private var activeTab: MainTab = .discover
    @State private var showCreateSkill = false
    @State private var installTarget: HubSkill?
    @State private var alertMessage: String?
    @State private var showAlert = false

    private enum MainTab: String, CaseIterable, Identifiable {
        case discover = "可安装"
        case installed = "已安装"
        var id: String { rawValue }
    }

    enum SkillCategoryGroup: String, CaseIterable, Identifiable {
        case research = "效率与研究"
        case engineering = "开发与工程"
        case dataDocs = "数据与文档"
        case automation = "自动化与协同"
        var id: String { rawValue }
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var installedByName: [String: SkillItem] {
        var map: [String: SkillItem] = [:]
        for item in skills {
            map[item.name.lowercased()] = item
        }
        return map
    }

    private var installedNames: Set<String> {
        Set(skills.map { $0.name.lowercased() })
    }

    /// 合并远程 Skills Hub 索引与官方精选目录（远程优先，按 installedName 去重）
    private var catalogSkills: [HubSkill] {
        var byKey: [String: HubSkill] = [:]
        for item in Self.curatedPresets {
            byKey[item.installedName.lowercased()] = item
        }
        for item in hubSkills {
            byKey[item.installedName.lowercased()] = item
        }
        return byKey.values.sorted { lhs, rhs in
            let lRank = Self.featuredOrder[lhs.installedName.lowercased()] ?? 999
            let rRank = Self.featuredOrder[rhs.installedName.lowercased()] ?? 999
            if lRank != rRank { return lRank < rRank }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }

    private var featuredSkills: [HubSkill] {
        let picks = ["deep-research", "pdf-toolkit", "browser-automation"]
        let matched = picks.compactMap { key in
            catalogSkills.first { $0.installedName.lowercased() == key }
        }
        return matched.isEmpty ? Array(catalogSkills.prefix(3)) : matched
    }

    private func catalogItems(in group: SkillCategoryGroup) -> [HubSkill] {
        let base = catalogSkills.filter { Self.group(for: $0) == group }
        guard !trimmedQuery.isEmpty else { return base }
        let needle = trimmedQuery.lowercased()
        return base.filter { item in
            item.displayName.lowercased().contains(needle)
                || item.installedName.lowercased().contains(needle)
                || (item.description?.lowercased().contains(needle) ?? false)
        }
    }

    private var filteredInstalledSkills: [SkillItem] {
        guard !trimmedQuery.isEmpty else { return skills }
        let needle = trimmedQuery.lowercased()
        return skills.filter { item in
            item.name.lowercased().contains(needle)
                || (item.description?.lowercased().contains(needle) ?? false)
                || (item.category?.lowercased().contains(needle) ?? false)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                searchBar
                tabSwitcher

                if activeTab == .discover {
                    discoverContent
                } else {
                    installedContent
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Palette.settingsBG.ignoresSafeArea())
        .navigationTitle("技能")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.selection()
                    showCreateSkill = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("新建技能")
            }
        }
        .sheet(isPresented: $showCreateSkill) {
            CreateSkillSheet {
                Task { await loadAll() }
            }
        }
        .sheet(item: $installTarget) { target in
            SkillInstallConsentSheet(skill: target) {
                await loadInstalled()
            }
        }
        .alert("操作提示", isPresented: $showAlert) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "")
        }
        .refreshable { await loadAll() }
        .task { await loadAll() }
    }

    // MARK: - 顶部白色胶囊搜索栏 + 两段式大药丸切换

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(Palette.inkMuted)
            TextField("搜索技能", text: $query)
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

    // MARK: - 「可安装」Tab

    @ViewBuilder
    private var discoverContent: some View {
        if trimmedQuery.isEmpty {
            featuredSection
        }

        ForEach(SkillCategoryGroup.allCases) { group in
            let items = catalogItems(in: group)
            if !items.isEmpty {
                categorySection(group: group, items: items)
            }
        }

        if trimmedQuery.isEmpty {
            moreEntrySection
        }
    }

    private var featuredSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("精选")
                .font(.headline.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(featuredSkills.enumerated()), id: \.element.id) { index, skill in
                    let installed = installedByName[skill.installedName.lowercased()]
                    Group {
                        if let installed {
                            NavigationLink {
                                SkillDetailView(skill: installed)
                            } label: {
                                featuredRowContent(skill)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button {
                                Haptics.selection()
                                installTarget = skill
                            } label: {
                                featuredRowContent(skill)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if index < featuredSkills.count - 1 {
                        Divider().padding(.leading, 16)
                    }
                }
            }
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func featuredRowContent(_ skill: HubSkill) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(SkillStyle.displayTitle(for: skill))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                if let desc = skill.description, !desc.isEmpty {
                    Text(desc)
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 8)
            SkillCategoryBadge(name: skill.installedName, size: 52)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .contentShape(Rectangle())
    }

    private func categorySection(group: SkillCategoryGroup, items: [HubSkill]) -> some View {
        let visibleItems = trimmedQuery.isEmpty ? Array(items.prefix(5)) : items

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(group.rawValue)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                if trimmedQuery.isEmpty {
                    NavigationLink {
                        SkillCategoryDetailView(
                            title: group.rawValue,
                            items: items,
                            installedByName: installedByName,
                            onInstalled: { await loadInstalled() }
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
                ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, skill in
                    let installed = installedByName[skill.installedName.lowercased()]
                    Group {
                        if let installed {
                            NavigationLink {
                                SkillDetailView(skill: installed)
                            } label: {
                                catalogRowContent(skill, isInstalled: true)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button {
                                Haptics.selection()
                                installTarget = skill
                            } label: {
                                catalogRowContent(skill, isInstalled: false)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if index < visibleItems.count - 1 {
                        Divider().padding(.leading, 60)
                    }
                }
            }
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func catalogRowContent(_ skill: HubSkill, isInstalled: Bool) -> some View {
        HStack(spacing: 12) {
            SkillCategoryBadge(name: skill.installedName, size: 32)
            Text(SkillStyle.displayTitle(for: skill))
                .font(.body)
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(isInstalled ? "查看" : "安装")
                .font(.body)
                .foregroundStyle(Palette.primary)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
    }

    private var moreEntrySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("更多扩展")
                .font(.headline.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                NavigationLink {
                    SkillHubView()
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "bag")
                            .font(.system(size: 17, weight: .regular))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("在线技能商店")
                                .font(.body)
                                .foregroundStyle(Palette.ink)
                            Text("搜索官方与社区 8 大来源技能库")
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

                Divider().padding(.leading, 60)

                Button {
                    Haptics.selection()
                    showCreateSkill = true
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 17, weight: .regular))
                            .foregroundStyle(Palette.ink)
                            .frame(width: 32, height: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("自定义技能")
                                .font(.body)
                                .foregroundStyle(Palette.ink)
                            Text("编写专属 SKILL.md 流程与规范")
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
            }
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    // MARK: - 「已安装」Tab（极简纯白列表 + 原生 `>`，零冗余开关）

    @ViewBuilder
    private var installedContent: some View {
        if isLoading && skills.isEmpty {
            HStack(spacing: 10) {
                ProgressView()
                Text("正在读取已安装技能…")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)
                Spacer()
            }
            .padding(16)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else if filteredInstalledSkills.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "puzzlepiece.extension")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(Palette.inkMuted)
                Text(trimmedQuery.isEmpty ? "暂无已安装的技能" : "没有找到匹配的技能")
                    .font(.body.weight(.medium))
                    .foregroundStyle(Palette.ink)
                Text("切到「可安装」即可一键添加文档处理、深度研究或代码审查等技能。")
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
            .padding(.horizontal, 20)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else {
            VStack(spacing: 0) {
                ForEach(Array(filteredInstalledSkills.enumerated()), id: \.element.id) { index, skill in
                    NavigationLink {
                        SkillDetailView(skill: skill)
                    } label: {
                        HStack(spacing: 12) {
                            SkillCategoryBadge(name: skill.name, size: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(skill.name)
                                        .font(.body)
                                        .foregroundStyle(Palette.ink)
                                        .lineLimit(1)
                                    if skill.locked == true {
                                        Image(systemName: "lock.fill")
                                            .font(.caption2)
                                            .foregroundStyle(Palette.inkMuted)
                                    }
                                }
                                if !skill.isEnabled {
                                    Text("已停用")
                                        .font(.caption)
                                        .foregroundStyle(Palette.inkSecondary)
                                } else if let desc = skill.description,
                                          !desc.isEmpty,
                                          ServerLabels.isChineseText(desc) {
                                    Text(desc)
                                        .font(.caption)
                                        .foregroundStyle(Palette.inkSecondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Palette.inkMuted)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 54)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if index < filteredInstalledSkills.count - 1 {
                        Divider().padding(.leading, 60)
                    }
                }
            }
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }

        if trimmedQuery.isEmpty {
            CuratorBlock()
        }
    }

    // MARK: - 数据加载与分类映射

    private func loadAll() async {
        async let installed: Void = loadInstalled()
        async let hub: Void = loadHubCatalog()
        _ = await (installed, hub)
    }

    private func loadInstalled() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            skills = try await appState.performAdmin { client, config in
                try await client.skills(config: config)
            }
        } catch {
            // 静默保留上次列表
        }
    }

    private func loadHubCatalog() async {
        if let loaded = try? await appState.performAdmin({ client, config in
            try await client.skillHubSearch(config: config, query: "", source: nil)
        }) {
            hubSkills = loaded
        }
    }

    private static func group(for skill: HubSkill) -> SkillCategoryGroup {
        let key = "\(skill.installedName) \(skill.description ?? "")".lowercased()
        if ["code", "git", "review", "debug", "refactor", "test", "api", "sql", "docker"].contains(where: { key.contains($0) }) {
            return .engineering
        }
        if ["pdf", "excel", "csv", "data", "doc", "markdown", "slide", "ppt", "obsidian", "sheet"].contains(where: { key.contains($0) }) {
            return .dataDocs
        }
        if ["browser", "calendar", "cron", "workflow", "auto", "email", "slack", "feishu", "sync"].contains(where: { key.contains($0) }) {
            return .automation
        }
        return .research
    }

    private static let featuredOrder: [String: Int] = [
        "deep-research": 1, "pdf-toolkit": 2, "browser-automation": 3,
        "code-review": 4, "git-workflow": 5, "data-analyst": 6,
        "calendar-planner": 7, "obsidian-sync": 8,
    ]

    private static let curatedPresets: [HubSkill] = [
        .init(identifier: "official/deep-research", name: "deep-research", description: "多源信息检索、交叉核验与结构化行业研报撰写", source: "official", author: "Hermes Official", version: "2.0.0"),
        .init(identifier: "official/pdf-toolkit", name: "pdf-toolkit", description: "PDF 文档提取、合并、拆分、表格解析与格式化生成", source: "official", author: "Hermes Official", version: "1.2.0"),
        .init(identifier: "official/browser-automation", name: "browser-automation", description: "自动化浏览器网页巡检、截图取证与交互式表单操作", source: "official", author: "Hermes Official", version: "1.4.0"),
        .init(identifier: "anthropic/code-review", name: "code-review", description: "深度代码审查、安全漏洞扫描与架构重构建议", source: "anthropic", author: "Anthropic Skills", version: "1.1.0"),
        .init(identifier: "official/git-workflow", name: "git-workflow", description: "标准化分支管理、Commit 规范、PR 描述与冲突解决", source: "official", author: "Hermes Official", version: "1.0.5"),
        .init(identifier: "openai/data-analyst", name: "data-analyst", description: "CSV/Excel 数据清洗、统计建模与可视化图表生成", source: "openai", author: "OpenAI Skills", version: "1.3.0"),
        .init(identifier: "community/calendar-planner", name: "calendar-planner", description: "智能日程统筹、冲突避让与每日晨间简报生成", source: "community", author: "OneDay Community", version: "1.0.2"),
        .init(identifier: "awesome/obsidian-sync", name: "obsidian-sync", description: "双向同步 Obsidian 知识库、自动打标签与双链整理", source: "awesome", author: "Awesome Skills", version: "1.1.4"),
    ]
}

// MARK: - 技能分类「查看全部」独立二级页（与连接器二级页同款结构）

private struct SkillCategoryDetailView: View {
    let title: String
    let items: [HubSkill]
    let installedByName: [String: SkillItem]
    let onInstalled: () async -> Void

    @State private var query = ""
    @State private var installTarget: HubSkill?

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filtered: [HubSkill] {
        guard !trimmedQuery.isEmpty else { return items }
        let needle = trimmedQuery.lowercased()
        return items.filter { item in
            item.displayName.lowercased().contains(needle)
                || item.installedName.lowercased().contains(needle)
                || (item.description?.lowercased().contains(needle) ?? false)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 16, weight: .regular))
                        .foregroundStyle(Palette.inkMuted)
                    TextField("搜索技能", text: $query)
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
                    ForEach(Array(filtered.enumerated()), id: \.element.id) { index, skill in
                        let installed = installedByName[skill.installedName.lowercased()]
                        Group {
                            if let installed {
                                NavigationLink {
                                    SkillDetailView(skill: installed)
                                } label: {
                                    rowContent(skill, isInstalled: true)
                                }
                                .buttonStyle(.plain)
                            } else {
                                Button {
                                    Haptics.selection()
                                    installTarget = skill
                                } label: {
                                    rowContent(skill, isInstalled: false)
                                }
                                .buttonStyle(.plain)
                            }
                        }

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
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $installTarget) { target in
            SkillInstallConsentSheet(skill: target, onInstalled: onInstalled)
        }
    }

    private func rowContent(_ skill: HubSkill, isInstalled: Bool) -> some View {
        HStack(spacing: 12) {
            SkillCategoryBadge(name: skill.installedName, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(SkillStyle.displayTitle(for: skill))
                    .font(.body)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                if let desc = skill.description, !desc.isEmpty {
                    Text(desc)
                        .font(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Text(isInstalled ? "查看" : "安装")
                .font(.body)
                .foregroundStyle(Palette.primary)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 58)
        .contentShape(Rectangle())
    }
}

// MARK: - 技能安装底弹确认卡（32pt 白底大圆角，与连接器授权卡同款规范）

private struct SkillInstallConsentSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    let skill: HubSkill
    let onInstalled: () async -> Void

    @State private var isInstalling = false
    @State private var alertMessage: String?
    @State private var showErrorAlert = false

    private var title: String { SkillStyle.displayTitle(for: skill) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 22) {
                    VStack(spacing: 10) {
                        SkillCategoryBadge(name: skill.installedName, size: 56)
                            .padding(.top, 26)

                        Text(title)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.center)

                        if let desc = skill.description, !desc.isEmpty {
                            Text(desc)
                                .font(.subheadline)
                                .foregroundStyle(Palette.inkSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 12)
                        }
                    }

                    VStack(alignment: .leading, spacing: 18) {
                        featureRow(
                            symbol: "sparkles",
                            title: "按需自动触发",
                            detail: "安装后，当你的任务匹配「\(title)」场景时，OneDay 会自动调用对应的专业工作流。"
                        )
                        featureRow(
                            symbol: "doc.text.magnifyingglass",
                            title: "源码透明可审阅",
                            detail: "你可以随时在「已安装」列表中查看或编辑该技能的 SKILL.md 指令全文。"
                        )
                        featureRow(
                            symbol: "lock.shield",
                            title: "随时停用或锁定",
                            detail: "来自 \(skill.sourceLabel) 的扩展技能包，可在详情页一键停用、锁定或卸载。"
                        )
                    }
                    .padding(.top, 4)

                    VStack(alignment: .leading, spacing: 10) {
                        Divider()
                        Text("点击「安装并启用」后，该技能将同步安装至你的 Hermes 服务器并立即生效。")
                            .font(.caption)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }

            VStack(spacing: 10) {
                Button {
                    Haptics.selection()
                    Task { await performInstall() }
                } label: {
                    HStack(spacing: 8) {
                        if isInstalling {
                            ProgressView()
                                .tint(.white)
                                .controlSize(.small)
                        }
                        Text(isInstalling ? "正在安装…" : "安装并启用")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(
                        LinearGradient(
                            colors: isInstalling
                                ? [Color(hex: 0x8E8E93), Color(hex: 0x8E8E93)]
                                : [Color(hex: 0x007AFF), Color(hex: 0x3B5BFF)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .disabled(isInstalling)

                Button {
                    Haptics.selection()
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
        .presentationDetents([.fraction(0.76), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .alert("无法安装技能", isPresented: $showErrorAlert) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(alertMessage ?? "安装失败，请检查 Hermes 服务端网络后重试。")
        }
    }

    private func featureRow(symbol: String, title: String, detail: String) -> some View {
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

    private func performInstall() async {
        isInstalling = true
        defer { isInstalling = false }
        do {
            try await appState.performAdmin { client, config in
                try await client.skillHubInstall(config: config, identifier: skill.identifier)
            }
            await onInstalled()
            Haptics.success()
            dismiss()
        } catch {
            alertMessage = (error as? HermesError)?.userMessage ?? "安装技能「\(title)」失败，请稍后重试。"
            showErrorAlert = true
        }
    }
}

// MARK: - 技能视觉样式与苹果风圆角徽标

private enum SkillStyle {
    static func displayTitle(for skill: HubSkill) -> String {
        switch skill.installedName.lowercased() {
        case "deep-research": return "深度行业研究"
        case "pdf-toolkit": return "PDF 全能工具"
        case "browser-automation": return "浏览器自动化"
        case "code-review": return "代码审查专家"
        case "git-workflow": return "Git 工程工作流"
        case "data-analyst": return "数据分析与建模"
        case "calendar-planner": return "智能日程统筹"
        case "obsidian-sync": return "Obsidian 知识同步"
        default: return skill.displayName
        }
    }

    static func symbolAndColors(for name: String) -> (symbol: String, top: Color, bottom: Color) {
        let key = name.lowercased()
        if key.contains("pdf") || key.contains("doc") {
            return ("doc.richtext.fill", Color(hex: 0xFF5E57), Color(hex: 0xE53935))
        }
        if key.contains("browser") || key.contains("web") {
            return ("safari.fill", Color(hex: 0x38B6FF), Color(hex: 0x007AFF))
        }
        if key.contains("research") || key.contains("search") {
            return ("sparkles", Color(hex: 0x7C5CFF), Color(hex: 0x5856D6))
        }
        if key.contains("code") || key.contains("review") || key.contains("debug") {
            return ("chevron.left.forwardslash.chevron.right", Color(hex: 0x2F3640), Color(hex: 0x1C1C1E))
        }
        if key.contains("git") {
            return ("arrow.triangle.branch", Color(hex: 0xFF7A45), Color(hex: 0xE84118))
        }
        if key.contains("data") || key.contains("sheet") || key.contains("excel") || key.contains("csv") {
            return ("chart.bar.xaxis", Color(hex: 0x34C759), Color(hex: 0x1F9D55))
        }
        if key.contains("calendar") || key.contains("plan") {
            return ("calendar", Color(hex: 0xFF9F0A), Color(hex: 0xFF6B00))
        }
        if key.contains("obsidian") || key.contains("note") || key.contains("wiki") {
            return ("book.closed.fill", Color(hex: 0x9B59B6), Color(hex: 0x6C3483))
        }
        return ("puzzlepiece.extension.fill", Color(hex: 0x5AC8FA), Color(hex: 0x007AFF))
    }
}

private struct SkillCategoryBadge: View {
    let name: String
    var size: CGFloat = 32

    private var cornerRadius: CGFloat { size >= 48 ? 13 : 8 }

    var body: some View {
        let style = SkillStyle.symbolAndColors(for: name)
        ZStack {
            LinearGradient(
                colors: [style.top, style.bottom],
                startPoint: .top,
                endPoint: .bottom
            )
            Image(systemName: style.symbol)
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.black.opacity(0.06), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.05), radius: size >= 48 ? 4 : 2, y: 1)
        .accessibilityHidden(true)
    }
}

/// 技能详情：内容（SKILL.md）查看与编辑、启用开关、锁定开关
struct SkillDetailView: View {
    @Environment(AppState.self) private var appState
    let skill: SkillItem

    @State private var content: String?
    @State private var draft: String = ""
    @State private var isEditing = false
    @State private var isEnabled: Bool
    @State private var isLocked: Bool
    @State private var errorMessage: String?
    @State private var notice: String?
    @State private var isSaving = false
    @State private var showSource = false

    init(skill: SkillItem) {
        self.skill = skill
        _isEnabled = State(initialValue: skill.isEnabled)
        _isLocked = State(initialValue: skill.locked ?? false)
    }

    var body: some View {
        List {
            if let desc = skill.description, !desc.isEmpty {
                Section {
                    Text(desc)
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 4))
            }
            metaGroup
            contentGroup
            if let notice {
                Section {
                    Text(notice)
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                }
                .listRowBackground(Color.clear)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle(skill.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private var metaGroup: some View {
        Section {
            Toggle("启用", isOn: $isEnabled)
                .font(.rowTitleL)
                .disabled(isLocked)
                .onChange(of: isEnabled) { _, newValue in
                    Haptics.selection()
                    Task { await setEnabled(newValue) }
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)

            Toggle("锁定技能", isOn: $isLocked)
                .font(.rowTitleL)
                .onChange(of: isLocked) { _, newValue in
                    Haptics.selection()
                    Task { await setLocked(newValue) }
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
        } footer: {
            Text("锁定后将防止误修改技能指令或意外停用。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var contentGroup: some View {
        Section {
            DisclosureGroup("技能指令源码（SKILL.md）", isExpanded: $showSource) {
                VStack(alignment: .leading, spacing: OneDayMetrics.spacingS) {
                    HStack {
                        Spacer()
                        if isEditing {
                            Button("取消") {
                                draft = content ?? ""
                                isEditing = false
                            }
                            .font(.footnote)
                            Button(isSaving ? "保存中…" : "保存") {
                                Task { await saveContent() }
                            }
                            .font(.footnote.weight(.medium))
                            .disabled(isSaving)
                        } else if content != nil {
                            Button("编辑") {
                                draft = content ?? ""
                                isEditing = true
                            }
                            .font(.footnote.weight(.medium))
                            .disabled(isLocked)
                        }
                    }
                    if isEditing {
                        TextEditor(text: $draft)
                            .font(.metaMonospaced)
                            .frame(minHeight: 280)
                            .scrollContentBackground(.hidden)
                    } else if let content {
                        Text(content)
                            .font(.metaMonospaced)
                            .foregroundStyle(Palette.ink)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else if let errorMessage {
                        InlineError(errorMessage)
                    } else {
                        HStack(spacing: OneDayMetrics.spacingS) {
                            ProgressView()
                            Text("正在读取指令…")
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                }
                .padding(.vertical, OneDayMetrics.spacingXS)
            }
            .font(.rowTitleL)
            .foregroundStyle(Palette.ink)
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private func load() async {
        do {
            let loaded = try await appState.performAdmin { client, config in
                try await client.skillContent(config: config, name: skill.name)
            }
            content = loaded.content
            errorMessage = nil
        } catch {
            errorMessage = (error as? HermesError)?.userMessage ?? "内容没读出来，可能是网络或服务暂时没响应"
        }
    }

    private func saveContent() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await appState.performAdmin { client, config in
                try await client.updateSkillContent(
                    config: config, name: skill.name, content: draft
                )
            }
            content = draft
            isEditing = false
            notice = "内容已保存。"
        } catch {
            notice = (error as? HermesError)?.userMessage ?? "保存失败，请稍后再试。"
        }
    }

    private func setEnabled(_ newValue: Bool) async {
        do {
            try await appState.performAdmin { client, config in
                try await client.toggleSkill(
                    config: config, name: skill.name, enabled: newValue
                )
            }
        } catch {
            isEnabled = !newValue
            notice = (error as? HermesError)?.userMessage ?? "开关失败，请稍后再试。"
        }
    }

    private func setLocked(_ newValue: Bool) async {
        do {
            try await appState.performAdmin { client, config in
                try await client.lockSkill(
                    config: config, name: skill.name, locked: newValue
                )
            }
        } catch {
            isLocked = !newValue
            notice = (error as? HermesError)?.userMessage ?? "锁定操作失败，请稍后再试。"
        }
    }
}
