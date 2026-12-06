import Foundation
import OneDayCore
import OneDayDesign
import SwiftUI
import UIKit

// MARK: - SkillHub.cn 公开 Open API 数据模型（https://github.com/Tencent/skillhub）

struct SkillHubCNCategory: Decodable, Identifiable, Hashable, Sendable {
    let key: String
    let name: String
    let nameEn: String?
    let sortOrder: Int
    let active: Bool

    var id: String { key }

    enum CodingKeys: String, CodingKey {
        case key, name, nameEn, sortOrder, active
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decodeIfPresent(String.self, forKey: .key) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? key
        nameEn = try? c.decodeIfPresent(String.self, forKey: .nameEn)
        sortOrder = (try? c.decodeIfPresent(Int.self, forKey: .sortOrder)) ?? 999
        active = (try? c.decodeIfPresent(Bool.self, forKey: .active)) ?? true
    }

    init(key: String, name: String, nameEn: String? = nil, sortOrder: Int = 0, active: Bool = true) {
        self.key = key
        self.name = name
        self.nameEn = nameEn
        self.sortOrder = sortOrder
        self.active = active
    }
}

struct SkillHubCNSkill: Decodable, Identifiable, Hashable, Sendable {
    let slug: String
    let name: String
    let description: String
    let category: String
    let author: String
    let namespace: String?
    let downloads: Int
    let score: Double?
    let iconURL: String?
    let version: String?
    let isCuratedFallback: Bool

    var id: String {
        if let ns = namespace, !ns.isEmpty { return "\(ns)/\(slug)" }
        return slug
    }

    var installIdentifier: String {
        if let ns = namespace, !ns.isEmpty, !slug.contains("/") {
            return "@\(ns)/\(slug)"
        }
        return slug
    }

    var detailPageURL: String {
        if let ns = namespace, !ns.isEmpty {
            return "https://skillhub.cn/skills/\(ns)/\(slug)"
        }
        return "https://skillhub.cn/skills/\(slug)"
    }

    var formattedDownloads: String? {
        guard downloads > 0 else { return nil }
        if downloads >= 10_000 {
            let wan = Double(downloads) / 10_000.0
            return String(format: "%.1f 万次下载", wan)
        }
        return "\(downloads) 次下载"
    }

    enum CodingKeys: String, CodingKey {
        case slug, name, title, description, summary
        case descriptionZh = "description_zh"
        case category, author, ownerName, owner, handle, namespace
        case downloads, installs, downloadCount, installCount, score
        case iconUrl, icon, avatarUrl, logoUrl, version
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawSlug = (try? c.decodeIfPresent(String.self, forKey: .slug))
            ?? (try? c.decodeIfPresent(String.self, forKey: .name))
            ?? ""
        slug = rawSlug.trimmingCharacters(in: .whitespacesAndNewlines)

        let rawTitle = (try? c.decodeIfPresent(String.self, forKey: .title))
            ?? (try? c.decodeIfPresent(String.self, forKey: .name))
            ?? slug
        name = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)

        let rawDesc = (try? c.decodeIfPresent(String.self, forKey: .descriptionZh))
            ?? (try? c.decodeIfPresent(String.self, forKey: .description))
            ?? (try? c.decodeIfPresent(String.self, forKey: .summary))
            ?? ""
        description = rawDesc.trimmingCharacters(in: .whitespacesAndNewlines)

        category = ((try? c.decodeIfPresent(String.self, forKey: .category)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let authorCandidate =
            (try? c.decodeIfPresent(String.self, forKey: .ownerName))
            ?? (try? c.decodeIfPresent(String.self, forKey: .author))
            ?? (try? c.decodeIfPresent(String.self, forKey: .handle))
            ?? (try? c.decodeIfPresent(String.self, forKey: .owner))
        let rawAuthor = authorCandidate ?? "SkillHub"
        author = rawAuthor.trimmingCharacters(in: .whitespacesAndNewlines)

        let rawNamespace = try? c.decodeIfPresent(String.self, forKey: .namespace)
        namespace = rawNamespace?.trimmingCharacters(in: .whitespacesAndNewlines)

        downloads = Self.flexibleInt(
            c, keys: [.downloads, .downloadCount, .installs, .installCount]
        ) ?? 0
        score = try? c.decodeIfPresent(Double.self, forKey: .score)

        let iconCandidate =
            (try? c.decodeIfPresent(String.self, forKey: .iconUrl))
            ?? (try? c.decodeIfPresent(String.self, forKey: .icon))
            ?? (try? c.decodeIfPresent(String.self, forKey: .logoUrl))
            ?? (try? c.decodeIfPresent(String.self, forKey: .avatarUrl))
        iconURL = iconCandidate
        version = try? c.decodeIfPresent(String.self, forKey: .version)
        isCuratedFallback = false
    }

    private static func flexibleInt(
        _ c: KeyedDecodingContainer<CodingKeys>,
        keys: [CodingKeys]
    ) -> Int? {
        for k in keys {
            if let v = try? c.decodeIfPresent(Int.self, forKey: k) { return v }
            if let d = try? c.decodeIfPresent(Double.self, forKey: k) { return Int(d) }
            if let s = try? c.decodeIfPresent(String.self, forKey: k), let v = Int(s) { return v }
        }
        return nil
    }

    init(
        slug: String,
        name: String,
        description: String,
        category: String,
        author: String = "SkillHub",
        namespace: String? = nil,
        downloads: Int = 0,
        score: Double? = nil,
        iconURL: String? = nil,
        version: String? = nil,
        isCuratedFallback: Bool = true
    ) {
        self.slug = slug
        self.name = name
        self.description = description
        self.category = category
        self.author = author
        self.namespace = namespace
        self.downloads = downloads
        self.score = score
        self.iconURL = iconURL
        self.version = version
        self.isCuratedFallback = isCuratedFallback
    }
}

private struct SkillHubCategoriesEnvelope: Decodable {
    let items: [SkillHubCNCategory]

    enum CodingKeys: String, CodingKey { case items, data, categories }

    init(from decoder: Decoder) throws {
        if let direct = try? [SkillHubCNCategory](from: decoder) {
            items = direct
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let list = try? c.decodeIfPresent([SkillHubCNCategory].self, forKey: .items) {
            items = list
            return
        }
        if let list = try? c.decodeIfPresent([SkillHubCNCategory].self, forKey: .categories) {
            items = list
            return
        }
        if let nested = try? c.decodeIfPresent(SkillHubCategoriesEnvelope.self, forKey: .data) {
            items = nested.items
            return
        }
        items = []
    }
}

private struct SkillHubSkillsEnvelope: Decodable {
    let skills: [SkillHubCNSkill]

    enum CodingKeys: String, CodingKey { case data, skills, items, list }

    init(from decoder: Decoder) throws {
        if let direct = try? [SkillHubCNSkill](from: decoder) {
            skills = direct.filter { !$0.slug.isEmpty }
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let list = try? c.decodeIfPresent([SkillHubCNSkill].self, forKey: .skills) {
            skills = list.filter { !$0.slug.isEmpty }
            return
        }
        if let list = try? c.decodeIfPresent([SkillHubCNSkill].self, forKey: .items) {
            skills = list.filter { !$0.slug.isEmpty }
            return
        }
        if let list = try? c.decodeIfPresent([SkillHubCNSkill].self, forKey: .list) {
            skills = list.filter { !$0.slug.isEmpty }
            return
        }
        if let nested = try? c.decodeIfPresent(SkillHubSkillsEnvelope.self, forKey: .data) {
            skills = nested.skills
            return
        }
        skills = []
    }
}

// MARK: - SkillHub.cn 公开 REST 客户端（带内存缓存与离线兜底）

actor SkillHubCNClient {
    static let shared = SkillHubCNClient()

    private let baseURL = "https://api.skillhub.cn"
    private var session: URLSession { OneDayHTTPTransport.shared.assetSession }
    private var cachedCategories: [SkillHubCNCategory]?
    private var cachedTop: [SkillHubCNSkill]?
    private var cachedByCategory: [String: [SkillHubCNSkill]] = [:]

    init() {}

    func fetchCategories(forceRefresh: Bool = false) async -> [SkillHubCNCategory] {
        if !forceRefresh, let cachedCategories, !cachedCategories.isEmpty {
            return cachedCategories
        }
        guard let url = URL(string: "\(baseURL)/api/v1/categories") else {
            return Self.fallbackCategories
        }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return Self.fallbackCategories
            }
            let decoded = try JSONDecoder().decode(SkillHubCategoriesEnvelope.self, from: data)
            let active = decoded.items
                .filter { $0.active && $0.key != "pay-skill" && !$0.key.isEmpty }
                .sorted { $0.sortOrder < $1.sortOrder }
            if !active.isEmpty {
                cachedCategories = active
                return active
            }
        } catch {
            // 降级到本地分类快照
        }
        return Self.fallbackCategories
    }

    func fetchTopSkills(forceRefresh: Bool = false) async -> [SkillHubCNSkill] {
        if !forceRefresh, let cachedTop, !cachedTop.isEmpty {
            return cachedTop
        }
        guard let url = URL(string: "\(baseURL)/api/skills/top") else {
            return Array(Self.fallbackSkills.prefix(6))
        }
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return Array(Self.fallbackSkills.prefix(6))
            }
            let decoded = try JSONDecoder().decode(SkillHubSkillsEnvelope.self, from: data)
            if !decoded.skills.isEmpty {
                cachedTop = decoded.skills
                return decoded.skills
            }
        } catch {
            // 降级到本地热门兜底
        }
        return Array(Self.fallbackSkills.prefix(6))
    }

    func fetchSkills(
        category: String? = nil,
        keyword: String? = nil,
        sortBy: String = "score",
        pageSize: Int = 12,
        forceRefresh: Bool = false
    ) async -> [SkillHubCNSkill] {
        let trimmedKeyword = keyword?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmedKeyword.isEmpty, let category, !forceRefresh, let cached = cachedByCategory[category], cached.count >= min(pageSize, 5) {
            return cached
        }
        var comps = URLComponents(string: "\(baseURL)/api/skills")
        var items = [
            URLQueryItem(name: "sortBy", value: sortBy),
            URLQueryItem(name: "order", value: "desc"),
            URLQueryItem(name: "pageSize", value: String(pageSize)),
        ]
        if let category, !category.isEmpty {
            items.append(URLQueryItem(name: "category", value: category))
        }
        if !trimmedKeyword.isEmpty {
            items.append(URLQueryItem(name: "keyword", value: trimmedKeyword))
        }
        comps?.queryItems = items
        guard let url = comps?.url else { return [] }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return fallbackFilter(category: category, keyword: trimmedKeyword)
            }
            let decoded = try JSONDecoder().decode(SkillHubSkillsEnvelope.self, from: data)
            if !decoded.skills.isEmpty {
                if trimmedKeyword.isEmpty, let category {
                    cachedByCategory[category] = decoded.skills
                }
                return decoded.skills
            }
        } catch {
            return fallbackFilter(category: category, keyword: trimmedKeyword)
        }
        return fallbackFilter(category: category, keyword: trimmedKeyword)
    }

    private func fallbackFilter(category: String?, keyword: String) -> [SkillHubCNSkill] {
        let needle = keyword.lowercased()
        return Self.fallbackSkills.filter { item in
            let catOK = (category == nil || category?.isEmpty == true || item.category == category)
            guard catOK else { return false }
            if needle.isEmpty { return true }
            return item.name.lowercased().contains(needle)
                || item.slug.lowercased().contains(needle)
                || item.description.lowercased().contains(needle)
        }
    }

    // MARK: - 离线与首帧兜底（对齐 SkillHub.cn 一级分类字典）

    static let fallbackCategories: [SkillHubCNCategory] = [
        .init(key: "office-efficiency", name: "办公效率", nameEn: "Office Efficiency", sortOrder: 10),
        .init(key: "dev-programming", name: "开发编程", nameEn: "Development", sortOrder: 20),
        .init(key: "data-analysis", name: "数据分析", nameEn: "Data Analysis", sortOrder: 30),
        .init(key: "content-creation", name: "内容创作", nameEn: "Content Creation", sortOrder: 40),
        .init(key: "ai-agent", name: "AI Agent", nameEn: "AI Agent", sortOrder: 50),
        .init(key: "design-media", name: "设计多媒体", nameEn: "Design & Media", sortOrder: 60),
        .init(key: "knowledge-management", name: "知识管理", nameEn: "Knowledge Management", sortOrder: 70),
        .init(key: "life-service", name: "生活服务", nameEn: "Life Service", sortOrder: 80),
    ]

    static let fallbackSkills: [SkillHubCNSkill] = [
        .init(slug: "find-skill-skillhub", name: "技能发现 · Find Skills", description: "在 SkillHub 24 万+ 技能库中按关键词与场景智能查找并安装技能", category: "ai-agent", author: "SkillHub 官方", downloads: 185000),
        .init(slug: "pdf-toolkit", name: "PDF 全能工具", description: "PDF 文档提取、合并、拆分、表单填写与表格解析生成", category: "office-efficiency", author: "SkillHub 精选", downloads: 126000),
        .init(slug: "deep-research", name: "深度行业研究", description: "多源信息检索、交叉核验与结构化行业研报撰写", category: "office-efficiency", author: "SkillHub 精选", downloads: 112000),
        .init(slug: "meeting-notes", name: "会议纪要与行动项", description: "自动提炼会议决策、待办清单与负责人时间节点", category: "office-efficiency", author: "SkillHub 精选", downloads: 84000),
        .init(slug: "pptx-builder", name: "AI PPT 汇报生成", description: "按商业演示结构自动规划页面、图表与排版导出 PPTX", category: "office-efficiency", author: "SkillHub 精选", downloads: 96000),
        .init(slug: "code-review", name: "全栈代码审查专家", description: "深度代码审查、安全漏洞扫描、重构建议与根因排查", category: "dev-programming", author: "SkillHub 精选", downloads: 168000),
        .init(slug: "git-workflow", name: "Git 工程工作流", description: "标准化分支管理、Commit 规范、PR 描述与冲突解决", category: "dev-programming", author: "SkillHub 精选", downloads: 92000),
        .init(slug: "frontend-design", name: "前端 UI/UX 设计系统", description: "打造现代高质感 Web / iOS 界面布局、配色与组件规范", category: "dev-programming", author: "SkillHub 精选", downloads: 105000),
        .init(slug: "data-analyst", name: "Excel / CSV 数据分析", description: "表格清洗、统计建模、透视汇总与高颜值可视化图表", category: "data-analysis", author: "SkillHub 精选", downloads: 118000),
        .init(slug: "sql-optimizer", name: "SQL 查询与性能调优", description: "编写复杂聚合查询、分析执行计划并给出索引优化方案", category: "data-analysis", author: "SkillHub 精选", downloads: 64000),
        .init(slug: "social-content", name: "公众号 / 小红书图文", description: "结合平台调性输出爆款标题、结构化正文与配图建议", category: "content-creation", author: "SkillHub 精选", downloads: 134000),
        .init(slug: "prd-writer", name: "产品 PRD 与需求文档", description: "输出背景目标、用户路径、状态机与验收标准的完整文档", category: "content-creation", author: "SkillHub 精选", downloads: 78000),
        .init(slug: "browser-automation", name: "浏览器自动化巡检", description: "自动化打开网页、截图取证、表单填写与信息采集", category: "ai-agent", author: "SkillHub 精选", downloads: 109000),
        .init(slug: "obsidian-sync", name: "Obsidian 知识库同步", description: "按双链与标签规范整理笔记、自动归档与提取知识卡片", category: "knowledge-management", author: "SkillHub 精选", downloads: 71000),
        .init(slug: "travel-planner", name: "差旅行程与生活助手", description: "综合航班、酒店位置、通勤动线与本地口碑生成逐日计划", category: "life-service", author: "SkillHub 精选", downloads: 68000),
    ]
}

// MARK: - 个性化技能推荐引擎（结合用户工作区偏好 + 目标 + 已安装技能使用频次）

struct PersonalizedSkillRecommendation: Sendable {
    let reason: String
    let skills: [SkillHubCNSkill]
}

enum PersonalSkillRecommender {
    private static let topicKeywords: [(needle: String, query: String, label: String)] = [
        ("ai", "AI Agent", "AI 与智能体"),
        ("agent", "Agent", "AI 与智能体"),
        ("编程", "编程", "开发编程"),
        ("代码", "代码审查", "开发编程"),
        ("swift", "iOS 开发", "开发编程"),
        ("python", "Python", "开发编程"),
        ("前端", "前端设计", "开发编程"),
        ("数据", "数据分析", "数据分析"),
        ("excel", "Excel", "数据分析"),
        ("金融", "金融分析", "商业运营"),
        ("研报", "行业研究", "办公效率"),
        ("写作", "写作", "内容创作"),
        ("小红书", "小红书", "内容创作"),
        ("公众号", "公众号", "内容创作"),
        ("视频", "短视频", "内容创作"),
        ("设计", "设计", "设计多媒体"),
        ("ppt", "PPT", "办公效率"),
        ("pdf", "PDF", "办公效率"),
        ("效率", "办公效率", "办公效率"),
        ("日程", "日程", "办公效率"),
        ("知识库", "知识管理", "知识管理"),
        ("obsidian", "Obsidian", "知识管理"),
        ("旅行", "旅行规划", "生活服务"),
    ]

    /// 基于用户工作区 `PROACTIVE_PREFERENCES.md`、`goals/INDEX.md` 以及 `/api/skills` 已装高频技能，
    /// 实时调用 SkillHub.cn 推荐最契合且尚未安装的技能。
    @MainActor
    static func recommend(
        appState: AppState,
        installedSkills: [SkillItem]
    ) async -> PersonalizedSkillRecommendation? {
        var signalText = ""
        var matchedLabels: [String] = []
        var queries: [String] = []

        // 1. 读取用户工作区偏好与目标文件（容错：读不到不影响后续）
        if appState.phase == .connected, !appState.isDemo {
            let root = (try? await appState.performAdmin { client, config in
                try await HermesWorkspaceRoot.resolve(using: client, config: config)
            }) ?? ""
            let candidates = [
                root.isEmpty ? "PROACTIVE_PREFERENCES.md" : "\(root)/PROACTIVE_PREFERENCES.md",
                root.isEmpty ? "goals/INDEX.md" : "\(root)/goals/INDEX.md",
            ]
            for path in candidates {
                if let data = try? await appState.performAdmin({ client, config in
                    try await client.fileData(config: config, path: path)
                }), let text = String(data: data, encoding: .utf8) {
                    signalText += "\n" + text
                }
            }
        }

        // 2. 提取已安装且高频使用的技能分类/名称
        let topInstalled = installedSkills
            .sorted { ($0.usage ?? 0) > ($1.usage ?? 0) }
            .prefix(8)
        for item in topInstalled {
            signalText += " \(item.name) \(item.category ?? "") \(item.description ?? "")"
        }

        let lowerSignal = signalText.lowercased()
        for entry in topicKeywords {
            if lowerSignal.contains(entry.needle) {
                if !queries.contains(entry.query) {
                    queries.append(entry.query)
                }
                if !matchedLabels.contains(entry.label) {
                    matchedLabels.append(entry.label)
                }
            }
            if queries.count >= 3 { break }
        }

        // 若用户尚未写偏好文件也无使用记录，按高口碑实用方向做冷启动推荐
        let isPersonalized = !queries.isEmpty
        if queries.isEmpty {
            queries = ["办公效率", "数据分析"]
        }

        let installedSet = Set(installedSkills.map {
            $0.name.lowercased().replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "_", with: "")
        })

        var collected: [SkillHubCNSkill] = []
        var seenSlugs: Set<String> = []
        for q in queries.prefix(3) {
            let batch = await SkillHubCNClient.shared.fetchSkills(
                category: nil,
                keyword: q,
                sortBy: "score",
                pageSize: 6
            )
            for skill in batch {
                let norm = skill.slug.lowercased().replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "_", with: "")
                guard !installedSet.contains(norm), seenSlugs.insert(skill.slug.lowercased()).inserted else { continue }
                collected.append(skill)
            }
        }

        guard !collected.isEmpty else { return nil }
        let top = Array(collected.prefix(4))
        let reason: String
        if isPersonalized && !matchedLabels.isEmpty {
            reason = "根据你的「\(matchedLabels.prefix(2).joined(separator: " · "))」偏好与常用技能推荐"
        } else {
            reason = "根据近期高频使用场景精选，随你的偏好自动调整"
        }
        return PersonalizedSkillRecommendation(reason: reason, skills: top)
    }
}

// MARK: - SkillHub 技能远程图标加载器（内存缓存 + 优雅回退苹果风渐变徽标）

@MainActor
private final class SkillHubIconCache {
    static let shared = SkillHubIconCache()
    private let cache = NSCache<NSString, UIImage>()

    func image(for url: String) -> UIImage? {
        cache.object(forKey: url as NSString)
    }

    func store(_ image: UIImage, for url: String) {
        cache.setObject(image, forKey: url as NSString)
    }
}

struct SkillHubRemoteIcon: View {
    let slug: String
    let iconURL: String?
    var size: CGFloat = 32

    @State private var loaded: UIImage?

    private var cornerRadius: CGFloat { size >= 48 ? 13 : 8 }

    var body: some View {
        Group {
            if let loaded {
                Image(uiImage: loaded)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .background(DesignTokens.pageBackground)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(DesignTokens.shadowBase.opacity(0.06), lineWidth: 0.5)
                    }
                    .shadow(color: DesignTokens.shadowBase.opacity(0.05), radius: size >= 48 ? 4 : 2, y: 1)
            } else {
                SkillCategoryBadge(name: slug, size: size)
            }
        }
        .task(id: iconURL) {
            await loadIcon()
        }
    }

    private func loadIcon() async {
        guard let raw = iconURL, !raw.isEmpty, let url = URL(string: raw) else { return }
        if let cached = SkillHubIconCache.shared.image(for: raw) {
            loaded = cached
            return
        }
        do {
            let (data, http) = try await OneDayHTTPTransport.shared.fetchAssetData(from: url)
            guard (200...299).contains(http.statusCode),
                  let img = UIImage(data: data),
                  img.size.width >= 16 else { return }
            SkillHubIconCache.shared.store(img, for: raw)
            loaded = img
        } catch {
            // 回落至原生渐变图标
        }
    }
}
