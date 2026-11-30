import Foundation
import OneDayCore
import OneDayDesign
import SwiftData
import SwiftUI

/// 主动功能类型（纯官方 Hermes 原生技能 + 工作区文件 + 定时任务）
enum ProactiveFeatureKind: String, Identifiable, Sendable {
    case feed
    case ideas

    var id: String { rawValue }

    var title: String {
        switch self {
        case .feed: return "每日主动动态"
        case .ideas: return "每日点子提炼"
        }
    }

    var jobName: String {
        switch self {
        case .feed: return "OneDay 每日动态"
        case .ideas: return "OneDay 每日点子"
        }
    }

    var skillName: String {
        switch self {
        case .feed: return "oneday-daily-briefing"
        case .ideas: return "oneday-idea-harvester"
        }
    }

    var defaultHour: Int {
        switch self {
        case .feed: return 8
        case .ideas: return 21
        }
    }

    var defaultMinute: Int {
        switch self {
        case .feed: return 30
        case .ideas: return 0
        }
    }

    var defaultSchedule: String {
        "\(defaultMinute) \(defaultHour) * * *"
    }

    var cronPrompt: String {
        switch self {
        case .feed:
            return "先读工作区 taste/signals.md 口味账（点赞主题抬权、取消点赞/讨论说不要的降权）与根目录 PROACTIVE_PREFERENCES.md，再联网检索近 24 小时真实动态，写入 briefings/YYYY-MM-DD-morning.md：一帖一条、每条一个 ## 小节，标题≤30 字、正文 80–180 字且≤3 句、「为什么值得看：」≤60 字、链接逐字抄本轮检索结果、配图 0–2 张只许检索页里的图；事实只许来自本轮检索，材料里没有的一个字不许编，正文或链接出现检索结果之外的地址整条作废重写；读不到偏好或检索无结果宁可不写文件，禁止把说明文字写成简报条目；生成时间/数据源/检索窗口只写文件头 frontmatter、不进正文。"
        case .ideas:
            return "先读工作区 taste/signals.md 口味账（点赞主题抬权、讨论说不要的避开），再读 goals/INDEX.md、PROACTIVE_PREFERENCES.md、最近对话与 ideas/INBOX.md（避重复），提炼 2-3 个点子追加到 ideas/INBOX.md 的「## 待评估灵感」下：每卡必须指得出依据（哪条目标/哪段对话），指不出不产出、素材不足宁可少产；标题用第一人称承揽句式「我可以…」、扎在主人真实事务上；分类限七类（健康/人际关系/财务/事业/兴趣/效率提升/其他）、标签短语≤12 字、形态 chat/routine/goal 三选一、emoji 按每卡内容逐卡选；行格式：- [YYYY-MM-DD] #分类键 emoji 标题 ｜ 说明 ｜ 标签：短语 ｜ 依据：一句话 ｜ 交付物：名（说明）、名2 ｜ 形态：kind。"
        }
    }

    var skillMarkdown: String {
        switch self {
        case .feed:
            return """
            ---
            name: oneday-daily-briefing
            description: 读取口味账与关注偏好，联网检索后按一帖一条硬规格生成每日简报写入 briefings/ 目录，供 OneDay 动态页展示。
            ---
            # OneDay 每日动态简报技能

            ## 步骤
            0. 先读工作区 `taste/signals.md` 口味账（不存在跳过）：点赞过的主题本轮抬权；取消点赞、讨论里说不要的主题降权避开；点赞帖若源自某个点子主题，围绕该主题深挖。
            1. 读工作区 `PROACTIVE_PREFERENCES.md` 了解关注主题、排除项与噪音预算。
            2. 联网检索近 24 小时动态，筛选 3-5 条。**事实只许来自本轮真实检索结果，材料里没有的一个字不许编。**

            ## 硬规格（一帖一条）
            - 文件头先写 YAML frontmatter（`---` 包裹），只放账目：生成时间、数据源、检索窗口；其后正文首行 `# YYYY-MM-DD 每日动态`。
            - 每条新闻独立成帖：一个 `## 标题` 小节，标题 ≤30 字；正文 80–180 字、≤3 句；其后一行「为什么值得看：…」≤60 字。
            - 链接逐字抄本轮检索结果；配图 0–2 张，只许用检索页里出现的图、写成 `![](图片地址)`。
            - 审计口径：正文或链接出现本轮检索结果之外的地址，整条作废重写；写完逐条自查字数与句数。
            - 元信息（生成时间/数据源/检索窗口）只许进 frontmatter，禁止写成正文小节。

            ## 空转禁令
            读不到偏好/记忆、或检索无结果时，宁可不写文件；禁止把「记忆尚未加载完成」这类说明文字写成简报条目。
            """
        case .ideas:
            return """
            ---
            name: oneday-idea-harvester
            description: 结合口味账、用户目标与近期对话提炼扎在真实事务上的点子，按结构化行格式写入 ideas/INBOX.md，供 OneDay 点子页展示。
            ---
            # OneDay 每日点子提炼技能

            ## 步骤
            0. 先读工作区 `taste/signals.md` 口味账（不存在跳过）：点赞主题方向抬权、讨论说不要的避开；点赞帖主题对应 INBOX 里某个点子的，同类点子优先（已验证受欢迎）。
            1. 读工作区 `goals/INDEX.md`、`PROACTIVE_PREFERENCES.md`、最近对话与 `ideas/INBOX.md`（避免重复）。

            ## 素材门（硬规矩）
            - 每卡必须指得出依据：来自哪条目标、哪段对话，写进「依据：」段；指不出依据就不产出。
            - 内容必须扎在主人真实事务上（真实项目、真实数字、真实进展）；素材不足宁可少产或不产，禁止放之四海的空泛卡。

            ## 文案与字段规格
            - 标题用第一人称承揽句式「我可以…」（如「我可以查清首页下滑和 504 原因并修复」），不用话题短语。
            - 分类限七类，行内写键：health 健康 / relationships 人际关系 / finance 财务 / career 事业 / interest 兴趣 / efficiency 效率提升 / other 其他。
            - 标签：分类下的自由短语 ≤12 字（如「服务器运维」）。
            - 形态：chat 对话 / routine 例行 / goal 目标，三选一。
            - emoji 按每卡内容逐卡选、与主题对应（数据📊／商城🏪／文档📄／计划📅／住户🏠／清单📋），不许整批同图。
            - 交付物：这张卡做成后包含哪些东西，以「名（说明）」式列出。

            ## 产出格式（v2 行，追加到 `## 待评估灵感` 下）
            `- [YYYY-MM-DD] #<分类键> <emoji> <标题> ｜ <说明> ｜ 标签：<短语> ｜ 依据：<一句话> ｜ 交付物：<名（说明）、名2> ｜ 形态：<chat|routine|goal>`
            说明之后各段按有无省略（形态为 chat 时可省）；旧一行式 `- [日期] #分类 标题 ｜ 说明` 仍兼容，不要改写存量行。
            """
        }
    }

    var consentItems: [(symbol: String, title: String, detail: String)] {
        switch self {
        case .feed:
            return [
                (
                    "puzzlepiece.extension.fill",
                    "安装 1 个官方格式技能（oneday-daily-briefing）",
                    "让 Hermes 知道如何读取你的关注偏好，并将调研结果按规范写入工作区。"
                ),
                (
                    "doc.text.fill",
                    "初始化工作区偏好文件（PROACTIVE_PREFERENCES.md）",
                    "仅在文件不存在时创建模板，绝不覆盖你已有的内容；随时可在动态页顶部编辑。"
                ),
                (
                    "clock.arrow.2.circlepath",
                    "创建 1 条官方定时任务（默认每天 08:30）",
                    "由你自己的 Hermes 本体在后台定时执行，并写入 briefings/ 目录。随时可一键暂停或直接让 AI 改时间。"
                ),
            ]
        case .ideas:
            return [
                (
                    "puzzlepiece.extension.fill",
                    "安装 1 个官方格式技能（oneday-idea-harvester）",
                    "让 Hermes 结合你的长期目标与近期上下文，自动提炼可执行的灵感。"
                ),
                (
                    "lightbulb.fill",
                    "初始化灵感收集箱（ideas/INBOX.md）",
                    "仅在文件不存在时创建标准 Markdown 清单，与 App 内手动记点子双向同步。"
                ),
                (
                    "clock.arrow.2.circlepath",
                    "创建 1 条官方定时任务（默认每天 21:00）",
                    "由你自己的 Hermes 本体在后台定时提炼点子。关闭开关仅暂停任务，绝不删除历史点子。"
                ),
            ]
        }
    }
}

/// 主动动态与点子自动化中枢（100% 官方原生 Hermes API）：
/// 直接管理 `/api/cron/jobs`、`/api/skills` 与 `/api/files/upload`，零私有服务端依赖。
@MainActor
@Observable
final class ProactiveAutomationStore {
    private(set) var isLoading = false
    private(set) var isMutating = false
    private(set) var feedJob: CronJob?
    private(set) var ideasJob: CronJob?
    private(set) var notice: String?
    private(set) var errorText: String?

    var feedEnabled: Bool { feedJob?.enabled == true }
    var ideasEnabled: Bool { ideasJob?.enabled == true }

    func job(for kind: ProactiveFeatureKind) -> CronJob? {
        switch kind {
        case .feed: return feedJob
        case .ideas: return ideasJob
        }
    }

    func isEnabled(_ kind: ProactiveFeatureKind) -> Bool {
        job(for: kind)?.enabled == true
    }

    func scheduledTime(for kind: ProactiveFeatureKind) -> Date {
        if let schedule = job(for: kind).flatMap(Self.cronExpression(from:)),
           let parsed = Self.parseDailyCronTime(schedule) {
            return parsed
        }
        return Self.date(hour: kind.defaultHour, minute: kind.defaultMinute)
    }

    func scheduleSummary(for kind: ProactiveFeatureKind) -> String {
        guard let job = job(for: kind) else {
            return "未开启"
        }
        if !job.enabled {
            return "已暂停"
        }
        if let display = job.scheduleDisplay, !display.isEmpty {
            return display
        }
        if let schedule = Self.cronExpression(from: job),
           let date = Self.parseDailyCronTime(schedule) {
            let f = DateFormatter()
            f.dateFormat = "HH:mm"
            return "每天 \(f.string(from: date))"
        }
        return job.scheduleText
    }

    func refresh(appState: AppState) async {
        guard appState.phase == .connected else { return }
        if appState.isDemo { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let jobs = try await appState.performAdmin { client, config in
                try await client.cronJobs(config: config)
            }
            feedJob = jobs.first {
                let n = ($0.name ?? "").lowercased()
                return n.contains("oneday 每日动态")
                    || n.contains("每日早报")
                    || n.contains("daily-briefing")
                    || n.contains("动态调研")
                    || n.contains("feed")
            }
            ideasJob = jobs.first {
                let n = ($0.name ?? "").lowercased()
                return n.contains("oneday 每日点子")
                    || n.contains("灵感")
                    || n.contains("idea-harvester")
                    || n.contains("点子")
                    || n.contains("idea")
            }
            errorText = nil
        } catch {
            errorText = (error as? HermesError)?.userMessage ?? "读取定时任务状态失败，请稍后重试。"
        }
    }

    /// 知情同意后一键开启：
    /// 1) 如任务已存在则直接恢复；
    /// 2) 如未建则自动装官方技能 + 初始化工作区模板文件 + 新建官方 Cron 任务。
    func enable(kind: ProactiveFeatureKind, appState: AppState, triggerImmediately: Bool = false) async {
        guard !isMutating else { return }
        isMutating = true
        errorText = nil
        notice = nil
        defer { isMutating = false }

        do {
            if let existing = job(for: kind) {
                try await appState.performAdmin { client, config in
                    try await client.resumeCronJob(config: config, id: existing.id)
                }
                // 前台先给即时反馈，触发与回读改后台执行，避免按钮长时间转圈。
                notice = triggerImmediately
                    ? "已恢复「\(kind.title)」，正在后台触发首轮生成。"
                    : "已恢复「\(kind.title)」。"
                Haptics.success()
                if triggerImmediately {
                    Task {
                        _ = try? await appState.performAdmin { client, config in
                            try await client.triggerCronJob(config: config, id: existing.id)
                        }
                        await refresh(appState: appState)
                    }
                } else {
                    Task { await refresh(appState: appState) }
                }
                return
            }

            // 1. 安装官方格式技能（若已存在则忽略）
            _ = try? await appState.performAdmin { client, config in
                try await client.createSkill(
                    config: config,
                    name: kind.skillName,
                    content: kind.skillMarkdown,
                    category: "oneday"
                )
            }

            // 2. 初始化工作区文件（不覆盖已有内容）
            await ensureWorkspaceTemplates(for: kind, appState: appState)

            // 3. 创建官方定时任务
            let created = try await appState.performAdmin { client, config in
                try await client.createCronJob(
                    config: config,
                    name: kind.jobName,
                    prompt: kind.cronPrompt,
                    schedule: kind.defaultSchedule,
                    deliver: "local"
                )
            }

            if triggerImmediately {
                Task {
                    _ = try? await appState.performAdmin { client, config in
                        try await client.triggerCronJob(config: config, id: created.id)
                    }
                    await refresh(appState: appState)
                }
            } else {
                Task { await refresh(appState: appState) }
            }

            notice = triggerImmediately
                ? "「\(kind.title)」已开启，正在后台触发首轮生成。"
                : "「\(kind.title)」已开启（默认 \(scheduleSummary(for: kind))）。"
            Haptics.success()
        } catch {
            errorText = (error as? HermesError)?.userMessage ?? "开启「\(kind.title)」失败，请检查 Hermes 服务连接。"
            Haptics.error()
        }
    }

    /// 关闭开关：仅暂停官方定时任务，绝不删除历史动态或点子文件。
    func disable(kind: ProactiveFeatureKind, appState: AppState) async {
        guard !isMutating, let existing = job(for: kind) else { return }
        isMutating = true
        errorText = nil
        notice = nil
        defer { isMutating = false }
        do {
            try await appState.performAdmin { client, config in
                try await client.pauseCronJob(config: config, id: existing.id)
            }
            await refresh(appState: appState)
            notice = "已暂停「\(kind.title)」，历史记录均已保留。"
            Haptics.success()
        } catch {
            errorText = (error as? HermesError)?.userMessage ?? "暂停失败，请稍后重试。"
            Haptics.error()
        }
    }

    /// 修改每日定时时间（仅更新小时与分钟，用户无需碰 cron 语法）
    func updateTime(kind: ProactiveFeatureKind, to date: Date, appState: AppState) async {
        guard !isMutating, let existing = job(for: kind) else { return }
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        let hour = comps.hour ?? kind.defaultHour
        let minute = comps.minute ?? kind.defaultMinute
        let expr = "\(minute) \(hour) * * *"
        isMutating = true
        errorText = nil
        defer { isMutating = false }
        do {
            try await appState.performAdmin { client, config in
                try await client.updateCronJob(
                    config: config,
                    id: existing.id,
                    updates: ["schedule": .string(expr)]
                )
            }
            await refresh(appState: appState)
            notice = String(format: "「%@」已调整为每天 %02d:%02d。", kind.title, hour, minute)
            Haptics.success()
        } catch {
            errorText = (error as? HermesError)?.userMessage ?? "更新时间失败，请稍后重试。"
            Haptics.error()
        }
    }

    /// 显式「立即生成」：单独消耗一次大模型执行，与下拉刷新彻底分离
    func triggerNow(kind: ProactiveFeatureKind, appState: AppState) async {
        guard !isMutating, let existing = job(for: kind) else { return }
        isMutating = true
        errorText = nil
        notice = nil
        defer { isMutating = false }
        do {
            try await appState.performAdmin { client, config in
                try await client.triggerCronJob(config: config, id: existing.id)
            }
            notice = "已让 Hermes 在后台执行「\(kind.title)」，完成后下拉刷新即可看到最新内容。"
            Haptics.success()
        } catch {
            errorText = (error as? HermesError)?.userMessage ?? "触发生成失败，请稍后重试。"
            Haptics.error()
        }
    }

    private func ensureWorkspaceTemplates(for kind: ProactiveFeatureKind, appState: AppState) async {
        let templates: [(path: String, content: String)]
        switch kind {
        case .feed:
            templates = [
                (
                    "PROACTIVE_PREFERENCES.md",
                    "# 我的关注偏好\n\n- 关注领域：AI 产品、科技趋势、个人效率\n- 风格要求：简洁直接、附真实来源链接、过滤水文与营销号\n"
                ),
            ]
        case .ideas:
            templates = [
                (
                    "ideas/INBOX.md",
                    "# 灵感收集箱（ideas/INBOX.md）\n\n## 待评估灵感\n- （暂无）\n\n## 已转为调研或目标\n- （暂无）\n\n## 已归档 / 暂不推进\n- （暂无）\n"
                ),
            ]
        }
        for item in templates {
            let absolutePath = (try? await appState.performAdmin { client, config in
                let root = try await HermesWorkspaceRoot.resolve(using: client, config: config)
                let clean = item.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                return root.isEmpty ? clean : "\(root)/\(clean)"
            }) ?? item.path
            let exists = (try? await appState.performAdmin { client, config in
                try await client.fileData(config: config, path: absolutePath)
            }) != nil
            if !exists {
                let dataURL = "data:text/markdown;base64," + Data(item.content.utf8).base64EncodedString()
                _ = try? await appState.performAdmin { client, config in
                    try await client.uploadFile(
                        config: config,
                        path: absolutePath,
                        dataURL: dataURL,
                        overwrite: false
                    )
                }
            }
        }
    }

    private static func parseDailyCronTime(_ expr: String) -> Date? {
        let parts = expr.split(whereSeparator: { $0.isWhitespace })
        guard parts.count >= 2,
              let minute = Int(parts[0]),
              let hour = Int(parts[1]),
              (0...59).contains(minute),
              (0...23).contains(hour) else {
            return nil
        }
        return date(hour: hour, minute: minute)
    }

    private static func cronExpression(from job: CronJob) -> String? {
        switch job.scheduleRaw {
        case .string(let value):
            return value
        case .object(let object):
            for key in ["expression", "expr", "cron"] {
                if let value = object[key]?.stringValue, !value.isEmpty {
                    return value
                }
            }
            return nil
        default:
            return nil
        }
    }

    private static func date(hour: Int, minute: Int) -> Date {
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = hour
        comps.minute = minute
        return Calendar.current.date(from: comps) ?? Date()
    }
}

/// 偏好设置二级页：主动动态与点子（大厂标准开关 + 知情同意 + 时间选择 + AI 自然语言调整）
struct ProactiveSettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var store = ProactiveAutomationStore()
    @State private var pendingConsent: ProactiveFeatureKind?
    @State private var feedTime = Date()
    @State private var ideasTime = Date()
    @State private var toast: AppToast?

    private var activeAutomationCount: Int {
        (store.feedEnabled ? 1 : 0) + (store.ideasEnabled ? 1 : 0)
    }

    var body: some View {
        List {
            SettingsHeroCard(
                symbol: "sparkles",
                tint: Color(hex: 0xFF9F0A),
                title: "定时与主动提醒",
                subtitle: "后台按官方定时任务调研动态并提炼点子。",
                statusText: activeAutomationCount > 0 ? "运行中 \(activeAutomationCount)/2" : "未开启",
                statusTone: activeAutomationCount > 0 ? .healthy : .neutral
            )

            Section {
                SettingsKPIRow(items: [
                    .init(title: "已开启", value: "\(activeAutomationCount)"),
                    .init(title: "动态", value: store.feedEnabled ? "开" : "关", valueColor: store.feedEnabled ? Palette.successText : nil),
                    .init(title: "点子", value: store.ideasEnabled ? "开" : "关", valueColor: store.ideasEnabled ? Palette.successText : nil),
                ])
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            if let error = store.errorText {
                Section {
                    InlineError(error)
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            }

            featureSection(
                kind: .feed,
                icon: "newspaper",
                subtitle: "联网调研关注主题，更新「动态」每日简报。",
                timeBinding: $feedTime
            )

            featureSection(
                kind: .ideas,
                icon: "lightbulb",
                subtitle: "结合目标与近期对话，写入「点子」收集箱。",
                timeBinding: $ideasTime
            )

            Section {
                Button {
                    askHermesToCustomize()
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsRowIcon(symbol: "bubble.left.and.text.bubble.right")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("告诉 Hermes 调整节奏与主题")
                                .font(.rowTitleL)
                                .foregroundStyle(Palette.ink)
                            Text("对话定制推送时间与关注领域")
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        Spacer(minLength: OneDayMetrics.spacingS)
                    }
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } header: {
                SettingsSectionHeader("自然语言定制")
            } footer: {
                Text("更细规则（仅工作日、增删关注领域）可直接发消息给 Hermes。")
                    .font(.footnote)
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle("定时与主动提醒")
        .navigationBarTitleDisplayMode(.inline)
        .appToast($toast)
        .onChange(of: store.notice) { _, notice in
            guard let notice else { return }
            toast = .info(notice)
        }
        .task {
            await store.refresh(appState: appState)
            feedTime = store.scheduledTime(for: .feed)
            ideasTime = store.scheduledTime(for: .ideas)
        }
        .refreshable {
            await store.refresh(appState: appState)
            feedTime = store.scheduledTime(for: .feed)
            ideasTime = store.scheduledTime(for: .ideas)
        }
        .sheet(item: $pendingConsent) { kind in
            ProactiveConsentSheet(
                kind: kind,
                isWorking: store.isMutating,
                onAgree: { triggerNow in
                    Task {
                        await store.enable(kind: kind, appState: appState, triggerImmediately: triggerNow)
                        feedTime = store.scheduledTime(for: .feed)
                        ideasTime = store.scheduledTime(for: .ideas)
                        pendingConsent = nil
                    }
                },
                onCancel: {
                    pendingConsent = nil
                }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder
    private func featureSection(
        kind: ProactiveFeatureKind,
        icon: String,
        subtitle: String,
        timeBinding: Binding<Date>
    ) -> some View {
        let enabled = store.isEnabled(kind)
        Section {
            Toggle(isOn: Binding(
                get: { enabled },
                set: { wantOn in
                    Haptics.selection()
                    if wantOn {
                        pendingConsent = kind
                    } else {
                        Task { await store.disable(kind: kind, appState: appState) }
                    }
                }
            )) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: icon)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title)
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Text(enabled ? "后台按计划自动执行" : "开启后配置技能与定时任务")
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
            .disabled(store.isMutating)
            .frame(minHeight: OneDayMetrics.settingsRowHeight)

            if enabled {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "clock")
                    Text("每日执行时间")
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: OneDayMetrics.spacingS)
                    DatePicker(
                        "",
                        selection: timeBinding,
                        displayedComponents: .hourAndMinute
                    )
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .disabled(store.isMutating)
                    .onChange(of: timeBinding.wrappedValue) { _, newTime in
                        Task {
                            await store.updateTime(kind: kind, to: newTime, appState: appState)
                        }
                    }
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)

                Button {
                    Task {
                        await store.triggerNow(kind: kind, appState: appState)
                    }
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsRowIcon(symbol: "bolt")
                        Text("立即生成一轮")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.primary)
                        Spacer()
                        if store.isMutating {
                            ProgressView().controlSize(.small)
                        }
                    }
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(store.isMutating)
            }
        } header: {
            SettingsSectionHeader(kind.title)
        } footer: {
            Text(enabled ? "\(store.scheduleSummary(for: kind)) · \(subtitle)" : subtitle)
                .font(.footnote)
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private func askHermesToCustomize() {
        Haptics.impact(.light)
        let thread = ChatThread()
        modelContext.insert(thread)
        try? modelContext.save()
        appState.sideChats.setDraft(
            "帮我调整一下 OneDay 的「每日动态」和「每日点子」计划：我希望每天几点推送、重点关注哪些主题，请你直接帮我更新工作区偏好和定时任务。",
            for: thread.id
        )
        appState.router.drawerThreadSelection = thread.id
        appState.router.mainTabSwitchRequest = .chat
        dismiss()
    }
}

/// 透明知情同意面板：开启前逐条告知将在用户的 Hermes 服务器上执行哪些操作
/// 287 件六例外保留：本面是长内容知情同意（逐条
/// 列明将执行的操作），系统 .alert 装不下——按定
/// 版例外保留 sheet 形态，不走统一确认封装
struct ProactiveConsentSheet: View {
    let kind: ProactiveFeatureKind
    let isWorking: Bool
    let onAgree: (_ triggerImmediately: Bool) -> Void
    let onCancel: () -> Void

    @State private var triggerImmediately = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: OneDayMetrics.spacingL) {
                    VStack(alignment: .leading, spacing: OneDayMetrics.spacingXS) {
                        Text("开启「\(kind.title)」")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(Palette.ink)
                        Text("确认后将通过官方接口完成以下配置：")
                            .font(.body)
                            .foregroundStyle(Palette.inkSecondary)
                    }

                    VStack(alignment: .leading, spacing: OneDayMetrics.spacingM) {
                        ForEach(Array(kind.consentItems.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .top, spacing: OneDayMetrics.spacingSM) {
                                SettingsRowIcon(symbol: item.symbol)
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title)
                                        .font(.rowTitleL)
                                        .foregroundStyle(Palette.ink)
                                    Text(item.detail)
                                        .font(.footnote)
                                        .foregroundStyle(Palette.inkSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    .padding(OneDayMetrics.spacingM)
                    .background(
                        Palette.surface,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )

                    Toggle(isOn: $triggerImmediately) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("开启后立即生成第一轮")
                                .font(.rowTitleL)
                                .foregroundStyle(Palette.ink)
                            Text("约 1 分钟后下拉即可看到内容")
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                    .padding(OneDayMetrics.spacingM)
                    .background(
                        Palette.surface,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )

                    VStack(spacing: OneDayMetrics.spacingS) {
                        Button {
                            onAgree(triggerImmediately)
                        } label: {
                            if isWorking {
                                ProgressView().tint(.white)
                                    .frame(maxWidth: .infinity)
                            } else {
                                Text("同意并开启")
                                    .font(.body.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.odPrimary)
                        .disabled(isWorking)

                        Button("暂不开启", role: .cancel, action: onCancel)
                            .font(.body)
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: OneDayMetrics.minTapTarget)
                            .disabled(isWorking)
                    }
                }
                .padding(OneDayMetrics.pageGutter)
            }
            .background(Palette.pageBG)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭", action: onCancel)
                }
            }
        }
    }
}
