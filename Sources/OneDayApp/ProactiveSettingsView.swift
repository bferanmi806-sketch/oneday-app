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
            return "请阅读工作区根目录的 PROACTIVE_PREFERENCES.md（如不存在则围绕 AI、科技产品与个人效率），联网调研近 24 小时值得关注的 3-5 条信息，按 Markdown 格式写入 briefings/YYYY-MM-DD-morning.md（含 # 标题、来源链接与简明要点），供 OneDay「动态」页展示。"
        case .ideas:
            return "请回顾最近对话与工作区 goals/INDEX.md、PROACTIVE_PREFERENCES.md，提炼 2-3 个具体可执行的点子，按 `- [YYYY-MM-DD] #分类 标题 ｜ 一句话说明` 的格式追加到 ideas/INBOX.md 的「## 待评估灵感」小节下，供 OneDay「点子」页展示。"
        }
    }

    var skillMarkdown: String {
        switch self {
        case .feed:
            return """
            ---
            name: oneday-daily-briefing
            description: 读取 PROACTIVE_PREFERENCES.md 并生成每日 Markdown 简报写入 briefings/ 目录，供 OneDay 动态页展示。
            ---
            # OneDay 每日动态简报技能

            1. 读取工作区 `PROACTIVE_PREFERENCES.md` 了解用户关注主题与排除项。
            2. 联网检索近 24 小时高价值动态，筛选 3-5 条核心内容并附上真实来源链接。
            3. 使用标准 Markdown 写入 `briefings/YYYY-MM-DD-morning.md`，首行为 `# YYYY-MM-DD 每日动态`。
            """
        case .ideas:
            return """
            ---
            name: oneday-idea-harvester
            description: 结合用户目标与近期对话提炼可执行点子，按标准清单格式写入 ideas/INBOX.md，供 OneDay 点子页展示。
            ---
            # OneDay 每日点子提炼技能

            1. 阅读工作区 `goals/INDEX.md`、`PROACTIVE_PREFERENCES.md` 与 `ideas/INBOX.md`（避免重复）。
            2. 提炼 2-3 条具体、可落地的行动灵感。
            3. 追加到 `ideas/INBOX.md` 的 `## 待评估灵感` 小节下，每行格式：
               `- [YYYY-MM-DD] #效率提升 标题 ｜ 简短说明与行动建议`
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

    var body: some View {
        List {
            SettingsHeroCard(
                symbol: "sparkles",
                tint: Palette.tintOrangeInk,
                title: "主动动态与点子",
                subtitle: "由你自己的官方 Hermes 定时在后台整理简报与灵感。默认关闭，开启前会明确告知将在服务器创建的技能与任务。",
                statusText: (store.feedEnabled || store.ideasEnabled) ? "自动运行中" : "未开启",
                statusTone: (store.feedEnabled || store.ideasEnabled) ? .healthy : .neutral
            )

            if let notice = store.notice {
                Section {
                    Label(notice, systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(Palette.successText)
                }
                .listRowBackground(Palette.surface)
            }

            if let error = store.errorText {
                Section {
                    InlineError(error)
                }
                .listRowBackground(Palette.surface)
            }

            featureSection(
                kind: .feed,
                icon: "newspaper.fill",
                tint: Palette.tintOrangeInk,
                subtitle: "定时联网调研你关心的主题，写入工作区 briefings/ 并呈现在「动态」页。",
                timeBinding: $feedTime
            )

            featureSection(
                kind: .ideas,
                icon: "lightbulb.fill",
                tint: Palette.tintLavenderInk,
                subtitle: "结合你的目标与近期对话，每天提炼可执行灵感写入 ideas/INBOX.md。",
                timeBinding: $ideasTime
            )

            Section {
                Button {
                    askHermesToCustomize()
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsRowIcon(symbol: "bubble.left.and.sparkles", color: Palette.primary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("直接告诉 Hermes 调整节奏与主题")
                                .font(.rowTitleL)
                                .foregroundStyle(Palette.ink)
                            Text("例如「工作日 7:45 发早报、周末停发，多看 AI 与出海」")
                                .font(.rowSubtitle)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: OneDayMetrics.spacingS)
                        DisclosureChevron(font: .caption2.weight(.semibold))
                    }
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } header: {
                SettingsSectionHeader("AI 自然语言定制")
            } footer: {
                Text("想设置更复杂的规则（如仅工作日推送、调整关注板块、过滤特定内容），直接和 Hermes 对话即可，它会自动更新定时任务与偏好文件。")
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle("主动动态与点子")
        .navigationBarTitleDisplayMode(.inline)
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
        tint: Color,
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
                    SettingsRowIcon(symbol: icon, color: tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title)
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Text(store.scheduleSummary(for: kind))
                            .font(.rowSubtitle)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
            }
            .disabled(store.isMutating)
            .frame(minHeight: OneDayMetrics.settingsRowHeight)

            if enabled {
                DatePicker(
                    "每日执行时间",
                    selection: timeBinding,
                    displayedComponents: .hourAndMinute
                )
                .font(.rowTitleL)
                .foregroundStyle(Palette.ink)
                .disabled(store.isMutating)
                .onChange(of: timeBinding.wrappedValue) { _, newTime in
                    Task {
                        await store.updateTime(kind: kind, to: newTime, appState: appState)
                    }
                }

                Button {
                    Task {
                        await store.triggerNow(kind: kind, appState: appState)
                    }
                } label: {
                    HStack {
                        Label("立即生成一轮", systemImage: "bolt.fill")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(Palette.primary)
                        Spacer()
                        if store.isMutating {
                            ProgressView().controlSize(.small)
                        }
                    }
                    .frame(minHeight: 40)
                }
                .disabled(store.isMutating)
            }
        } header: {
            SettingsSectionHeader(kind.title)
        } footer: {
            Text(subtitle)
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
                            .font(.title2.bold())
                            .foregroundStyle(Palette.ink)
                        Text("确认后，OneDay 会通过官方接口在你的 Hermes 服务器上完成以下 3 项配置：")
                            .font(.subheadline)
                            .foregroundStyle(Palette.inkSecondary)
                    }

                    VStack(alignment: .leading, spacing: OneDayMetrics.spacingM) {
                        ForEach(Array(kind.consentItems.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .top, spacing: OneDayMetrics.spacingM) {
                                Image(systemName: item.symbol)
                                    .font(.system(size: 17, weight: .medium))
                                    .foregroundStyle(Palette.ink.opacity(0.78))
                                    .frame(width: 24, height: 24)
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title)
                                        .font(.callout.weight(.semibold))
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
                        in: RoundedRectangle(cornerRadius: OneDayMetrics.containerCorner, style: .continuous)
                    )

                    Toggle(isOn: $triggerImmediately) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("开启后立即生成第一轮")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(Palette.ink)
                            Text("立刻在后台运行一次，约 1 分钟后下拉即可看到内容")
                                .font(.caption)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                    .padding(OneDayMetrics.spacingM)
                    .background(
                        Palette.surface,
                        in: RoundedRectangle(cornerRadius: OneDayMetrics.fieldCorner, style: .continuous)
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
                            .font(.callout)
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
