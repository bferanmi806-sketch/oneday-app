import OneDayCore
import OneDayDesign
import SwiftData
import SwiftUI

/// 内置热门技能目录条目（含真实官方/社区来源站点与 AI 安装提示）
struct CuratedSkillPreset: Identifiable, Hashable {
    let id: String
    let slug: String
    let title: String
    let summary: String
    let category: SkillsView.SkillCategoryGroup
    let sourceLabel: String
    let sourceURL: String
    let installIdentifier: String
}

/// 技能页（与连接器页视觉与交互完全对齐的大厂标准）：
/// - `#F6F6F7` 浅灰底 + `#FFFFFF` 20pt 大圆角卡片 + 白色胶囊搜索栏 + 两段式大药丸切换「可安装 ｜ 已安装」；
/// - 「可安装」：精选大卡（左标题+描述，右 52×52 分类徽标）→ 5 大场景分类内置 30 个热门技能（带「查看全部 >」跳独立二级页，纯蓝字「查看 / 安装」）→ 在线技能商店 / 自定义技能入口卡；
/// - 「已安装」：实时同步 Hermes `/api/skills` 已安装清单（支持分类分组、计数与错误重试），极简纯白大圆角列表 + 原生 `>` 箭头；
/// - 点击「安装」：弹出 32pt 白底大圆角确认卡，主按钮直接开启旁聊让 AI 从对应官方/社区网站下载、审计并安装技能。
struct SkillsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var skills: [SkillItem] = []
    @State private var hubSkills: [HubSkill] = []
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var query = ""
    @State private var activeTab: MainTab = .discover
    @State private var showCreateSkill = false
    @State private var installTarget: CuratedSkillPreset?

    private enum MainTab: String, CaseIterable, Identifiable {
        case discover = "可安装"
        case installed = "已安装"
        var id: String { rawValue }
    }

    enum SkillCategoryGroup: String, CaseIterable, Identifiable {
        case research = "效率与研究"
        case engineering = "开发与工程"
        case dataDocs = "数据与文档"
        case creative = "内容与创意"
        case automation = "自动化与生活"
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

    private func matchedInstalled(for preset: CuratedSkillPreset) -> SkillItem? {
        if let exact = installedByName[preset.slug.lowercased()] {
            return exact
        }
        let compact = preset.slug.lowercased().replacingOccurrences(of: "-", with: "")
        return skills.first {
            $0.name.lowercased().replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "_", with: "") == compact
        }
    }

    /// 合并内置 30 个热门技能库与远程 Skills Hub 返回条目（内置热门库保底，远程结果追加去重）
    private var allPresets: [CuratedSkillPreset] {
        var result = Self.popularSkillLibrary
        var seen = Set(result.map { $0.slug.lowercased() })
        for hub in hubSkills {
            let slug = hub.installedName.lowercased()
            guard seen.insert(slug).inserted else { continue }
            result.append(
                CuratedSkillPreset(
                    id: "hub-\(hub.identifier)",
                    slug: hub.installedName,
                    title: SkillStyle.displayTitle(forSlug: hub.installedName, fallback: hub.displayName),
                    summary: hub.description?.isEmpty == false ? (hub.description ?? "") : "来自 \(hub.sourceLabel) 的扩展技能",
                    category: Self.inferGroup(slug: hub.installedName, desc: hub.description ?? ""),
                    sourceLabel: hub.sourceLabel,
                    sourceURL: "https://skills.sh",
                    installIdentifier: hub.identifier
                )
            )
        }
        return result
    }

    private var featuredPresets: [CuratedSkillPreset] {
        let picks = ["deep-research", "pdf-toolkit", "frontend-design"]
        let matched = picks.compactMap { slug in
            allPresets.first { $0.slug.lowercased() == slug }
        }
        return matched.isEmpty ? Array(allPresets.prefix(3)) : matched
    }

    private func presets(in group: SkillCategoryGroup) -> [CuratedSkillPreset] {
        let base = allPresets.filter { $0.category == group }
        guard !trimmedQuery.isEmpty else { return base }
        let needle = trimmedQuery.lowercased()
        return base.filter { item in
            item.title.lowercased().contains(needle)
                || item.slug.lowercased().contains(needle)
                || item.summary.lowercased().contains(needle)
                || item.sourceLabel.lowercased().contains(needle)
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
                Task { await loadInstalled() }
            }
        }
        .sheet(item: $installTarget) { target in
            SkillInstallConsentSheet(preset: target) { prompt in
                installTarget = nil
                launchAIInstallSideChat(prompt: prompt)
            }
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
                let label: String = {
                    if tab == .installed && !skills.isEmpty {
                        return "已安装 (\(skills.count))"
                    }
                    return tab.rawValue
                }()
                Button {
                    Haptics.selection()
                    withAnimation(.snappy(duration: 0.22)) {
                        activeTab = tab
                    }
                } label: {
                    Text(label)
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
            let items = presets(in: group)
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
                ForEach(Array(featuredPresets.enumerated()), id: \.element.id) { index, preset in
                    let installed = matchedInstalled(for: preset)
                    Group {
                        if let installed {
                            NavigationLink {
                                SkillDetailView(skill: installed)
                            } label: {
                                featuredRowContent(preset)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button {
                                Haptics.selection()
                                installTarget = preset
                            } label: {
                                featuredRowContent(preset)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if index < featuredPresets.count - 1 {
                        Divider().padding(.leading, 16)
                    }
                }
            }
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private func featuredRowContent(_ preset: CuratedSkillPreset) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(preset.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Text(preset.summary)
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 8)
            SkillCategoryBadge(name: preset.slug, size: 52)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .contentShape(Rectangle())
    }

    private func categorySection(group: SkillCategoryGroup, items: [CuratedSkillPreset]) -> some View {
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
                            onAskAIInstall: { prompt in
                                launchAIInstallSideChat(prompt: prompt)
                            }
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
                ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, preset in
                    let installed = matchedInstalled(for: preset)
                    Group {
                        if let installed {
                            NavigationLink {
                                SkillDetailView(skill: installed)
                            } label: {
                                catalogRowContent(preset, isInstalled: true)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button {
                                Haptics.selection()
                                installTarget = preset
                            } label: {
                                catalogRowContent(preset, isInstalled: false)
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

    private func catalogRowContent(_ preset: CuratedSkillPreset, isInstalled: Bool) -> some View {
        HStack(spacing: 12) {
            SkillCategoryBadge(name: preset.slug, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(preset.title)
                    .font(.body)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(preset.summary)
                    .font(.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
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
                            Text("实时检索 Hermes Hub 与 GitHub 8 大来源")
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

    // MARK: - 「已安装」Tab（实时同步服务端 /api/skills，支持分组 + 重试 + 极简白卡）

    @ViewBuilder
    private var installedContent: some View {
        if isLoading && skills.isEmpty {
            HStack(spacing: 10) {
                ProgressView()
                Text("正在读取服务端已安装技能…")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)
                Spacer()
            }
            .padding(16)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else if let loadError, skills.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(Palette.inkMuted)
                Text("已安装技能读取失败")
                    .font(.body.weight(.medium))
                    .foregroundStyle(Palette.ink)
                Text(loadError)
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
                Button("重新加载") {
                    Task { await loadInstalled() }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.primary)
                .padding(.top, 2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
            .padding(.horizontal, 20)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else if filteredInstalledSkills.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "puzzlepiece.extension")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(Palette.inkMuted)
                Text(trimmedQuery.isEmpty ? "暂无已安装的技能" : "没有找到匹配的技能")
                    .font(.body.weight(.medium))
                    .foregroundStyle(Palette.ink)
                Text("切到「可安装」挑选热门技能，一键让 AI 自动安装并配置。")
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
            .padding(.horizontal, 20)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        } else {
            let groups = ServerLabels.grouped(filteredInstalledSkills) { $0.category }
            ForEach(groups, id: \.label) { group in
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(group.label)（\(group.items.count)）")
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 4)

                    VStack(spacing: 0) {
                        ForEach(Array(group.items.enumerated()), id: \.element.id) { index, skill in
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
                                        } else if let desc = skill.description, !desc.isEmpty {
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

                            if index < group.items.count - 1 {
                                Divider().padding(.leading, 60)
                            }
                        }
                    }
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
            }
        }

        if trimmedQuery.isEmpty {
            CuratorBlock()
        }
    }

    // MARK: - 开启旁聊让 AI 安装技能

    private func launchAIInstallSideChat(prompt: String) {
        Haptics.impact(.light)
        let thread = ChatThread()
        modelContext.insert(thread)
        try? modelContext.save()
        appState.sideChats.setDraft(prompt, for: thread.id)
        appState.router.drawerThreadSelection = thread.id
        appState.router.mainTabSwitchRequest = .chat
        dismiss()
    }

    // MARK: - 数据加载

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
            loadError = nil
        } catch {
            loadError = (error as? HermesError)?.userMessage ?? "无法连接到 Hermes 技能接口，请下拉重试。"
        }
    }

    private func loadHubCatalog() async {
        if let loaded = try? await appState.performAdmin({ client, config in
            try await client.skillHubSearch(config: config, query: "skill", source: nil)
        }) {
            hubSkills = loaded
        }
    }

    private static func inferGroup(slug: String, desc: String) -> SkillCategoryGroup {
        let key = "\(slug) \(desc)".lowercased()
        if ["code", "git", "review", "debug", "refactor", "test", "api", "sql", "docker", "frontend", "ui"].contains(where: { key.contains($0) }) {
            return .engineering
        }
        if ["pdf", "excel", "csv", "data", "doc", "markdown", "slide", "ppt", "obsidian", "sheet", "mermaid"].contains(where: { key.contains($0) }) {
            return .dataDocs
        }
        if ["write", "blog", "social", "video", "script", "brand", "prd", "translat", "copy"].contains(where: { key.contains($0) }) {
            return .creative
        }
        if ["browser", "calendar", "cron", "workflow", "auto", "travel", "finance", "monitor", "creator"].contains(where: { key.contains($0) }) {
            return .automation
        }
        return .research
    }

    /// 内置 30 个热门精选技能库（5 大分类 × 6 项，覆盖真实高频场景与官方/社区来源）
    static let popularSkillLibrary: [CuratedSkillPreset] = [
        // 1. 效率与研究
        .init(id: "deep-research", slug: "deep-research", title: "深度行业研究", summary: "多源信息检索、交叉核验与结构化行业研报撰写", category: .research, sourceLabel: "Hermes Official", sourceURL: "https://skills.sh", installIdentifier: "official/deep-research"),
        .init(id: "paper-reader", slug: "paper-reader", title: "论文精读与综述", summary: "拆解 arXiv / PDF 学术论文核心方法、实验结论与局限", category: .research, sourceLabel: "skills.sh", sourceURL: "https://skills.sh", installIdentifier: "community/paper-reader"),
        .init(id: "competitor-analysis", slug: "competitor-analysis", title: "竞品对比分析", summary: "系统梳理竞品功能矩阵、定价策略与差异化切入点", category: .research, sourceLabel: "skills.sh", sourceURL: "https://skills.sh", installIdentifier: "community/competitor-analysis"),
        .init(id: "meeting-notes", slug: "meeting-notes", title: "会议纪要与行动项", summary: "提炼会议结论、决策依据与带负责人和截止日的待办清单", category: .research, sourceLabel: "Anthropic Skills", sourceURL: "https://github.com/anthropics/skills", installIdentifier: "anthropic/meeting-notes"),
        .init(id: "daily-briefing", slug: "daily-briefing", title: "每日早报简报", summary: "按个人关注领域抓取过去 24 小时高价值资讯并附原文链接", category: .research, sourceLabel: "Hermes Official", sourceURL: "https://github.com/NousResearch/hermes-agent", installIdentifier: "official/daily-briefing"),
        .init(id: "email-writer", slug: "email-writer", title: "专业邮件起草", summary: "按商务、催办、致谢等场景生成得体、精炼的中英文邮件", category: .research, sourceLabel: "Anthropic Skills", sourceURL: "https://github.com/anthropics/skills", installIdentifier: "anthropic/email-writer"),

        // 2. 开发与工程
        .init(id: "code-review", slug: "code-review", title: "代码审查专家", summary: "深度代码审查、并发与安全漏洞扫描及可落地的重构建议", category: .engineering, sourceLabel: "Anthropic Skills", sourceURL: "https://github.com/anthropics/skills", installIdentifier: "anthropic/code-review"),
        .init(id: "frontend-design", slug: "frontend-design", title: "前端 UI/UX 设计系统", summary: "生成高质感现代 Web / iOS 界面布局、配色与交互规范", category: .engineering, sourceLabel: "Anthropic Skills", sourceURL: "https://github.com/anthropics/skills", installIdentifier: "anthropic/frontend-design"),
        .init(id: "git-workflow", slug: "git-workflow", title: "Git 工程工作流", summary: "标准化分支策略、Commit 规范、PR 描述与冲突排查", category: .engineering, sourceLabel: "Hermes Official", sourceURL: "https://github.com/NousResearch/hermes-agent", installIdentifier: "official/git-workflow"),
        .init(id: "systematic-debugging", slug: "systematic-debugging", title: "Bug 根因排查", summary: "先复现、定边界、查日志再修复，杜绝盲猜式改代码", category: .engineering, sourceLabel: "Superpowers", sourceURL: "https://github.com/obra/superpowers", installIdentifier: "community/systematic-debugging"),
        .init(id: "api-tester", slug: "api-tester", title: "API 联调与测试", summary: "自动构造边界用例、校验响应 Schema 并定位 4xx/5xx 原因", category: .engineering, sourceLabel: "skills.sh", sourceURL: "https://skills.sh", installIdentifier: "community/api-tester"),
        .init(id: "sql-optimizer", slug: "sql-optimizer", title: "SQL 查询与调优", summary: "编写复杂聚合查询、分析执行计划并给出索引优化方案", category: .engineering, sourceLabel: "skills.sh", sourceURL: "https://skills.sh", installIdentifier: "community/sql-optimizer"),

        // 3. 数据与文档
        .init(id: "pdf-toolkit", slug: "pdf-toolkit", title: "PDF 全能工具", summary: "PDF 提取、合并、拆分、表单填写、表格解析与排版生成", category: .dataDocs, sourceLabel: "Anthropic Skills", sourceURL: "https://github.com/anthropics/skills", installIdentifier: "anthropic/pdf"),
        .init(id: "data-analyst", slug: "data-analyst", title: "Excel / CSV 数据分析", summary: "表格清洗、公式建模、透视汇总与高颜值统计图表生成", category: .dataDocs, sourceLabel: "Anthropic Skills", sourceURL: "https://github.com/anthropics/skills", installIdentifier: "anthropic/xlsx"),
        .init(id: "pptx-builder", slug: "pptx-builder", title: "PPT 演示文稿生成", summary: "按商业汇报结构自动规划页数、排版图表并导出可编辑 PPTX", category: .dataDocs, sourceLabel: "Anthropic Skills", sourceURL: "https://github.com/anthropics/skills", installIdentifier: "anthropic/pptx"),
        .init(id: "docx-editor", slug: "docx-editor", title: "Word 专业文档排版", summary: "生成与修订规范目录、页眉页脚与修订批注的 DOCX 文档", category: .dataDocs, sourceLabel: "Anthropic Skills", sourceURL: "https://github.com/anthropics/skills", installIdentifier: "anthropic/docx"),
        .init(id: "mermaid-diagrams", slug: "mermaid-diagrams", title: "Mermaid 架构图绘制", summary: "一键生成系统架构图、时序图、流程图与 ER 数据模型图", category: .dataDocs, sourceLabel: "skills.sh", sourceURL: "https://skills.sh", installIdentifier: "community/mermaid-diagrams"),
        .init(id: "obsidian-sync", slug: "obsidian-sync", title: "Obsidian 知识库同步", summary: "按双链与标签规范整理笔记、自动归档与提取知识卡片", category: .dataDocs, sourceLabel: "Awesome Skills", sourceURL: "https://skills.sh", installIdentifier: "awesome/obsidian-sync"),

        // 4. 内容与创意
        .init(id: "social-content", slug: "social-content", title: "公众号 / 小红书图文", summary: "结合平台调性输出吸睛标题、结构化正文与配图建议", category: .creative, sourceLabel: "skills.sh", sourceURL: "https://skills.sh", installIdentifier: "community/social-content"),
        .init(id: "prd-writer", slug: "prd-writer", title: "产品 PRD 与需求文档", summary: "输出背景目标、用户路径、状态机与验收标准的完整 PRD", category: .creative, sourceLabel: "skills.sh", sourceURL: "https://skills.sh", installIdentifier: "community/prd-writer"),
        .init(id: "video-script", slug: "video-script", title: "短视频分镜脚本", summary: "设计黄金前 3 秒钩子、画面景别、口播节奏与字幕提示", category: .creative, sourceLabel: "skills.sh", sourceURL: "https://skills.sh", installIdentifier: "community/video-script"),
        .init(id: "native-translator", slug: "native-translator", title: "英文地道润色翻译", summary: "告别翻译腔，按技术文档、商业邮件或母语口语精准润色", category: .creative, sourceLabel: "skills.sh", sourceURL: "https://skills.sh", installIdentifier: "community/native-translator"),
        .init(id: "brand-creative", slug: "brand-creative", title: "品牌视觉与海报构思", summary: "沉淀品牌色板、排版气质、宣传标语与关键视觉提示词", category: .creative, sourceLabel: "Anthropic Skills", sourceURL: "https://github.com/anthropics/skills", installIdentifier: "anthropic/brand-guidelines"),
        .init(id: "tech-writer", slug: "tech-writer", title: "技术博客长文写作", summary: "将零散源码与调试记录整理成逻辑清晰、代码可跑的技术长文", category: .creative, sourceLabel: "skills.sh", sourceURL: "https://skills.sh", installIdentifier: "community/tech-writer"),

        // 5. 自动化与生活
        .init(id: "browser-automation", slug: "browser-automation", title: "浏览器自动化巡检", summary: "自动化打开网页、截图取证、表单填写与数据抓取", category: .automation, sourceLabel: "Hermes Official", sourceURL: "https://github.com/NousResearch/hermes-agent", installIdentifier: "official/browser-automation"),
        .init(id: "calendar-planner", slug: "calendar-planner", title: "智能日程统筹", summary: "自动排查时间冲突、预留专注时段并整理每日日程简报", category: .automation, sourceLabel: "skills.sh", sourceURL: "https://skills.sh", installIdentifier: "community/calendar-planner"),
        .init(id: "travel-planner", slug: "travel-planner", title: "差旅行程规划", summary: "综合航班、酒店位置、通勤动线与餐饮口碑输出逐日行程", category: .automation, sourceLabel: "skills.sh", sourceURL: "https://skills.sh", installIdentifier: "community/travel-planner"),
        .init(id: "finance-audit", slug: "finance-audit", title: "账单与订阅审计", summary: "排查重复扣费、闲置订阅并起草退款或降费沟通邮件", category: .automation, sourceLabel: "skills.sh", sourceURL: "https://skills.sh", installIdentifier: "community/finance-audit"),
        .init(id: "web-monitor", slug: "web-monitor", title: "网页动态监控", summary: "定期检测价格变动、版本发布或公告更新并推送摘要", category: .automation, sourceLabel: "Hermes Official", sourceURL: "https://github.com/NousResearch/hermes-agent", installIdentifier: "official/web-monitor"),
        .init(id: "skill-creator", slug: "skill-creator", title: "技能创建器", summary: "把你的常用工作流一键沉淀为标准化、可复用的 SKILL.md", category: .automation, sourceLabel: "Anthropic Skills", sourceURL: "https://github.com/anthropics/skills", installIdentifier: "anthropic/skill-creator"),
    ]
}

// MARK: - 技能分类「查看全部」独立二级页（与连接器二级页同款结构）

private struct SkillCategoryDetailView: View {
    let title: String
    let items: [CuratedSkillPreset]
    let installedByName: [String: SkillItem]
    let onAskAIInstall: (String) -> Void

    @State private var query = ""
    @State private var installTarget: CuratedSkillPreset?

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filtered: [CuratedSkillPreset] {
        guard !trimmedQuery.isEmpty else { return items }
        let needle = trimmedQuery.lowercased()
        return items.filter { item in
            item.title.lowercased().contains(needle)
                || item.slug.lowercased().contains(needle)
                || item.summary.lowercased().contains(needle)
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
                    ForEach(Array(filtered.enumerated()), id: \.element.id) { index, preset in
                        let installed = installedByName[preset.slug.lowercased()]
                        Group {
                            if let installed {
                                NavigationLink {
                                    SkillDetailView(skill: installed)
                                } label: {
                                    rowContent(preset, isInstalled: true)
                                }
                                .buttonStyle(.plain)
                            } else {
                                Button {
                                    Haptics.selection()
                                    installTarget = preset
                                } label: {
                                    rowContent(preset, isInstalled: false)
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
            SkillInstallConsentSheet(preset: target) { prompt in
                installTarget = nil
                onAskAIInstall(prompt)
            }
        }
    }

    private func rowContent(_ preset: CuratedSkillPreset, isInstalled: Bool) -> some View {
        HStack(spacing: 12) {
            SkillCategoryBadge(name: preset.slug, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(preset.title)
                    .font(.body)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(preset.summary)
                    .font(.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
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

// MARK: - 技能安装底弹确认卡（32pt 白底大圆角，一键开启旁聊让 AI 从官方/社区源安装）

private struct SkillInstallConsentSheet: View {
    @Environment(\.dismiss) private var dismiss

    let preset: CuratedSkillPreset
    let onAskAIInstall: (String) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 22) {
                    VStack(spacing: 10) {
                        SkillCategoryBadge(name: preset.slug, size: 56)
                            .padding(.top, 26)

                        Text(preset.title)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.center)

                        Text(preset.summary)
                            .font(.subheadline)
                            .foregroundStyle(Palette.inkSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                    }

                    VStack(alignment: .leading, spacing: 18) {
                        featureRow(
                            symbol: "sparkles",
                            title: "AI 自动检索并安装",
                            detail: "将开启一条专属旁聊，让 Hermes 直接从 \(preset.sourceLabel)（\(preset.sourceURL)）查找并安装「\(preset.slug)」技能。"
                        )
                        featureRow(
                            symbol: "checkmark.shield",
                            title: "安装前自动检查依赖与安全",
                            detail: "AI 会自动核对 SKILL.md 源码、补充所需工具依赖，并在安装完成后向你汇报可用方式。"
                        )
                        featureRow(
                            symbol: "slider.horizontal.3",
                            title: "随时查看、编辑或停用",
                            detail: "安装完成后会自动同步到「已安装」列表，你随时可以查看指令全文、锁定或停用。"
                        )
                    }
                    .padding(.top, 4)

                    VStack(alignment: .leading, spacing: 10) {
                        Divider()
                        Text("来源：\(preset.sourceLabel) · 标识符：\(preset.installIdentifier)")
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
                    onAskAIInstall(buildAIInstallPrompt())
                } label: {
                    Text("让 AI 安装技能")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(
                            LinearGradient(
                                colors: [Color(hex: 0x007AFF), Color(hex: 0x3B5BFF)],
                                startPoint: .leading,
                                endPoint: .trailing
                            ),
                            in: Capsule()
                        )
                }
                .buttonStyle(.plain)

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

    private func buildAIInstallPrompt() -> String {
        """
        请帮我安装技能「\(preset.title)」（\(preset.slug)）：
        - 推荐来源：\(preset.sourceLabel)（\(preset.sourceURL)）
        - 技能标识：\(preset.installIdentifier)
        - 用途：\(preset.summary)

        请你优先从 Hermes Skills Hub 或上述官方/社区仓库检索并安装对应的 SKILL.md；如果远程源暂不可达，请根据该技能最佳实践直接帮我创建并启用一份高质量的「\(preset.slug)」技能，完成后告诉我怎么在对话里调用它。
        """
    }
}

// MARK: - 技能视觉样式与苹果风圆角徽标

private enum SkillStyle {
    static func displayTitle(forSlug slug: String, fallback: String) -> String {
        if let matched = SkillsView.popularSkillLibrary.first(where: { $0.slug.lowercased() == slug.lowercased() }) {
            return matched.title
        }
        return fallback
    }

    static func symbolAndColors(for name: String) -> (symbol: String, top: Color, bottom: Color) {
        let key = name.lowercased()
        if key.contains("pdf") {
            return ("doc.richtext.fill", Color(hex: 0xFF5E57), Color(hex: 0xE53935))
        }
        if key.contains("pptx") || key.contains("slide") {
            return ("rectangle.on.rectangle.angled", Color(hex: 0xFF7A45), Color(hex: 0xE84118))
        }
        if key.contains("docx") || key.contains("doc") || key.contains("prd") {
            return ("doc.text.fill", Color(hex: 0x38A3FF), Color(hex: 0x007AFF))
        }
        if key.contains("browser") || key.contains("web") || key.contains("monitor") {
            return ("safari.fill", Color(hex: 0x38B6FF), Color(hex: 0x007AFF))
        }
        if key.contains("research") || key.contains("paper") || key.contains("competitor") {
            return ("sparkles", Color(hex: 0x7C5CFF), Color(hex: 0x5856D6))
        }
        if key.contains("meeting") || key.contains("briefing") {
            return ("text.badge.checkmark", Color(hex: 0x34C759), Color(hex: 0x1F9D55))
        }
        if key.contains("email") || key.contains("mail") {
            return ("envelope.fill", Color(hex: 0x4DA6FF), Color(hex: 0x007AFF))
        }
        if key.contains("code") || key.contains("debug") || key.contains("api") || key.contains("sql") {
            return ("chevron.left.forwardslash.chevron.right", Color(hex: 0x2F3640), Color(hex: 0x1C1C1E))
        }
        if key.contains("frontend") || key.contains("brand") || key.contains("design") {
            return ("paintbrush.pointed.fill", Color(hex: 0xFF5E7E), Color(hex: 0xFA243C))
        }
        if key.contains("git") {
            return ("arrow.triangle.branch", Color(hex: 0xFF7A45), Color(hex: 0xE84118))
        }
        if key.contains("data") || key.contains("sheet") || key.contains("excel") || key.contains("csv") || key.contains("finance") {
            return ("chart.bar.xaxis", Color(hex: 0x34C759), Color(hex: 0x1F9D55))
        }
        if key.contains("mermaid") || key.contains("diagram") {
            return ("point.3.connected.trianglepath.dotted", Color(hex: 0x30B0C7), Color(hex: 0x0A84FF))
        }
        if key.contains("calendar") || key.contains("plan") || key.contains("travel") {
            return ("calendar", Color(hex: 0xFF9F0A), Color(hex: 0xFF6B00))
        }
        if key.contains("obsidian") || key.contains("note") || key.contains("wiki") {
            return ("book.closed.fill", Color(hex: 0x9B59B6), Color(hex: 0x6C3483))
        }
        if key.contains("video") || key.contains("script") {
            return ("film.fill", Color(hex: 0xAF52DE), Color(hex: 0x7A28CB))
        }
        if key.contains("translat") || key.contains("social") || key.contains("writer") {
            return ("text.quote", Color(hex: 0xFF6B81), Color(hex: 0xE84393))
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
