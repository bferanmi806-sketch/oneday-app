import OneDayCore
import OneDayDesign
import SwiftData
import SwiftUI

/// 云电脑管理与配置页（设置 → 扩展 → 云电脑）：
/// 实时同步 Hermes 服务端的三大真源：
/// 1) Box 云电脑桥接状态（BoxBridgeStore）与 box 技能/工具集；
/// 2) 6 大终端后端（Docker / SSH VPS / Daytona / Modal / Vercel Sandbox / Local）；
/// 3) 已安装技能清单（/api/skills）。
/// 支持顶部查看已接入数量、右上角「+」新增云电脑（选择类型与技能 → 缺技能拦截并引导 AI 安装 → 测试连接 → 保存启用）。
struct CloudComputerSettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var store = ToolsetsStore()
    @State private var boxStore = BoxBridgeStore()
    @State private var installedSkills: [SkillItem] = []
    @State private var isSyncing = false
    @State private var configuringBackend: TerminalBackend?
    @State private var showAddSheet = false
    @State private var statusBanner: String?
    @State private var statusIsError = false
    @State private var testingKey: String?

    private var backends: [TerminalBackend] {
        store.backends?.backends ?? []
    }

    private var activeBackendName: String {
        store.backends?.active
            ?? backends.first(where: { $0.active })?.name
            ?? "local"
    }

    /// 检测服务端是否已安装或配置 Box 云电脑（技能 / 工具集 / 盒桥状态任一命中即同步展示）
    private var boxSkillInstalled: Bool {
        installedSkills.contains { skill in
            let n = skill.name.lowercased()
            return n == "box" || n.contains("box") || n.contains("cloud-computer") || n.contains("browser-box")
        }
    }

    private var boxToolsetConfigured: Bool {
        store.list?.data.contains { row in
            let n = row.name.lowercased()
            return (n == "box" || n.contains("box")) && (row.configured || row.enabled)
        } ?? false
    }

    private var hasBoxComputer: Bool {
        boxStore.status != nil || boxSkillInstalled || boxToolsetConfigured
    }

    /// 已就绪的非本机云电脑列表（含 Box + 已就绪 Docker/SSH/Daytona/Modal/Vercel）
    private var readyCloudBackends: [TerminalBackend] {
        backends.filter {
            !$0.name.lowercased().contains("local") && $0.status == .ready
        }
    }

    private var localBackend: TerminalBackend? {
        backends.first { $0.name.lowercased().contains("local") }
    }

    private var unreadyCloudBackends: [TerminalBackend] {
        backends.filter {
            !$0.name.lowercased().contains("local") && $0.status != .ready
        }
    }

    private var syncedCloudCount: Int {
        readyCloudBackends.count + (hasBoxComputer ? 1 : 0)
    }

    var body: some View {
        List {
            if let banner = statusBanner ?? store.note {
                Section {
                    Text(banner)
                        .font(.footnote)
                        .foregroundStyle(
                            (statusIsError || store.noteIsProblem)
                                ? Palette.danger : Palette.inkSecondary
                        )
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            }

            if isSyncing && backends.isEmpty && !hasBoxComputer {
                Section {
                    HStack(spacing: OneDayMetrics.spacingS) {
                        ProgressView()
                        Text("正在同步云电脑与技能状态…")
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            } else {
                syncedComputersSection
                if let local = localBackend {
                    localFallbackSection(local)
                }
                if !unreadyCloudBackends.isEmpty {
                    availableToAddSection
                }
                aiSetupGuideSection
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle("云电脑")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Haptics.selection()
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("新增云电脑")
            }
        }
        .task {
            await syncAll()
        }
        .refreshable {
            await syncAll()
        }
        .sheet(item: $configuringBackend) { backend in
            TerminalBackendConfigSheet(backend: backend)
                .onDisappear {
                    Task { await syncAll() }
                }
        }
        .sheet(isPresented: $showAddSheet) {
            AddCloudComputerSheet(
                backends: backends,
                installedSkills: installedSkills,
                boxToolsetConfigured: boxToolsetConfigured,
                boxStatus: boxStore.status,
                onSaved: { message in
                    statusIsError = false
                    statusBanner = message
                    await syncAll()
                },
                onAskAIInstall: { prompt in
                    showAddSheet = false
                    jumpToChat(prompt: prompt)
                }
            )
        }
    }

    // MARK: - 1. 已同步的云电脑（显示数量 + 实时状态 + 切换/测试/配置）

    private var syncedComputersSection: some View {
        Section {
            if syncedCloudCount == 0 {
                VStack(spacing: 8) {
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(Palette.inkMuted)
                    Text("暂未接入云电脑")
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                    Text("点右上角 + 新增 Docker、Box、VPS 或云沙箱；缺少技能时可一键让 AI 安装。")
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                    Button("新增云电脑") {
                        Haptics.selection()
                        showAddSheet = true
                    }
                    .font(.rowTitleL.weight(.medium))
                    .foregroundStyle(Palette.primary)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, OneDayMetrics.spacingL)
            } else {
                if hasBoxComputer {
                    boxComputerRow
                }
                ForEach(readyCloudBackends) { backend in
                    backendRow(backend)
                }
            }
        } header: {
            SettingsSectionHeader("已接入云电脑（\(syncedCloudCount)）")
        } footer: {
            Text("自动同步服务端已就绪的容器、Box 云电脑与远程主机；左滑可测试连接或修改参数。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var boxComputerRow: some View {
        let stateText: String = {
            if let st = boxStore.status {
                if st.isRunning { return "运行中" }
                return st.state.isEmpty ? "已就绪" : "已休眠（按需唤醒）"
            }
            if boxToolsetConfigured && boxSkillInstalled {
                return "技能与工具集已就绪"
            }
            return boxSkillInstalled ? "技能已安装" : "工具集已配置"
        }()

        return HStack(spacing: OneDayMetrics.spacingSM) {
            SettingsRowIcon(symbol: "macwindow")
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Box 云电脑")
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                    if let name = boxStore.status?.name, !name.isEmpty {
                        Text(name)
                            .font(.caption)
                            .foregroundStyle(Palette.inkMuted)
                    }
                }
                Text(stateText)
                    .font(.footnote)
                    .foregroundStyle(Palette.successText)
            }
            Spacer(minLength: OneDayMetrics.spacingS)
            if testingKey == "box" {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button("测试") {
                    Task { await testBoxConnection() }
                }
                .font(.footnote.weight(.medium))
                .foregroundStyle(Palette.primary)
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 8)
        .frame(minHeight: OneDayMetrics.settingsRowHeight)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("测试") {
                Task { await testBoxConnection() }
            }
            .tint(Palette.primary)
        }
    }

    // MARK: - 2. 本机回退环境

    private func localFallbackSection(_ local: TerminalBackend) -> some View {
        Section {
            backendRow(local)
        } header: {
            SettingsSectionHeader("默认宿主机")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    // MARK: - 3. 未接入的云环境（待配置）

    private var availableToAddSection: some View {
        Section {
            ForEach(unreadyCloudBackends) { backend in
                backendRow(backend)
            }
        } header: {
            SettingsSectionHeader("可扩展云环境（\(unreadyCloudBackends.count)）")
        } footer: {
            Text("点任意一项填写参数，或点右上角 + 按向导检测技能并配置。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private func backendRow(_ backend: TerminalBackend) -> some View {
        let isActive = backend.name == activeBackendName || backend.active
        let isReady = backend.status == .ready
        return HStack(spacing: OneDayMetrics.spacingSM) {
            Button {
                Haptics.selection()
                if !isReady {
                    configuringBackend = backend
                } else if !isActive {
                    Task {
                        await store.selectBackend(backend, appState: appState)
                        statusIsError = false
                        statusBanner = "已切换默认执行环境为「\(Self.friendlyTitle(for: backend.name, fallback: backend.displayLabel))」。"
                    }
                }
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: Self.symbol(for: backend.name))
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(Self.friendlyTitle(for: backend.name, fallback: backend.displayLabel))
                                .font(.rowTitleL)
                                .foregroundStyle(Palette.ink)
                            if !isReady {
                                Text(Self.statusWord(for: backend.status))
                                    .font(.caption)
                                    .foregroundStyle(Palette.warningText)
                            }
                        }
                        Text(Self.friendlySubtitle(for: backend))
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: OneDayMetrics.spacingS)
                    if store.selectingBackend || testingKey == backend.name {
                        ProgressView()
                            .controlSize(.small)
                    } else if isActive {
                        Image(systemName: "checkmark")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Palette.primary)
                    }
                }
                .padding(.vertical, 8)
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(store.selectingBackend)

            Button {
                Haptics.selection()
                configuringBackend = backend
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("配置 \(Self.friendlyTitle(for: backend.name, fallback: backend.displayLabel))")
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("配置") {
                configuringBackend = backend
            }
            .tint(Palette.inkSecondary)
            if isReady {
                Button("测试") {
                    Task { await testBackend(backend) }
                }
                .tint(Palette.primary)
            }
        }
    }

    // MARK: - 4. AI 协助与依赖入口

    private var aiSetupGuideSection: some View {
        Section {
            Button {
                askAIToSetupCloudComputer()
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "sparkles")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("让 AI 帮我安装与配置")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.primary)
                        Text("自动检查缺少的技能、Docker/Box 状态或 API Key")
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: OneDayMetrics.spacingS)
                    DisclosureChevron(font: .caption2.weight(.semibold))
                }
                .padding(.vertical, 8)
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            NavigationLink(value: SettingsRoute.envVars) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "key")
                    Text("环境变量与 API Key")
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
            }

            NavigationLink(value: SettingsRoute.agent(.skills)) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "puzzlepiece.extension")
                    Text("已安装技能（\(installedSkills.count)）")
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
            }
        } header: {
            SettingsSectionHeader("依赖与协助")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    // MARK: - 同步与测试动作

    private func syncAll() async {
        isSyncing = true
        defer { isSyncing = false }
        async let toolsetsTask: Void = store.load(appState: appState)
        async let boxTask: Void = boxStore.refreshStatus(appState: appState)
        async let skillsTask: [SkillItem]? = try? appState.performAdmin { client, config in
            try await client.skills(config: config)
        }
        _ = await (toolsetsTask, boxTask)
        if let skills = await skillsTask {
            installedSkills = skills
        }
    }

    private func testBoxConnection() async {
        testingKey = "box"
        defer { testingKey = nil }
        await boxStore.refreshStatus(appState: appState)
        if let st = boxStore.status {
            statusIsError = false
            statusBanner = "Box 云电脑连接正常（状态：\(st.isRunning ? "运行中" : "已休眠待命")）。"
            Haptics.success()
        } else if boxToolsetConfigured && boxSkillInstalled {
            statusIsError = false
            statusBanner = "Box 技能与工具集已就绪，将在首次调用时按需唤醒云电脑。"
            Haptics.success()
        } else {
            statusIsError = true
            statusBanner = "未检测到可用的 Box 云电脑桥接，可点「让 AI 帮我安装与配置」排查。"
            Haptics.error()
        }
    }

    private func testBackend(_ backend: TerminalBackend) async {
        testingKey = backend.name
        defer { testingKey = nil }
        await store.load(appState: appState)
        if let latest = store.backends?.backends.first(where: { $0.name == backend.name }),
           latest.status == .ready {
            statusIsError = false
            statusBanner = "「\(Self.friendlyTitle(for: backend.name, fallback: backend.displayLabel))」探活通过，状态就绪。"
            Haptics.success()
        } else {
            statusIsError = true
            statusBanner = "「\(Self.friendlyTitle(for: backend.name, fallback: backend.displayLabel))」当前未就绪，请检查参数或依赖。"
            Haptics.error()
        }
    }

    private func askAIToSetupCloudComputer() {
        let prompt = """
        请帮我检查当前 Hermes 的云电脑配置（Docker、Box 云电脑、SSH VPS、Daytona、Modal）：
        1. 列出目前已就绪可直接使用的云电脑与对应技能；
        2. 如果我想新增或启用新的云电脑但缺少技能或依赖，请直接帮我安装所需技能，并告诉我还需要填写哪些参数。
        """
        jumpToChat(prompt: prompt)
    }

    private func jumpToChat(prompt: String) {
        Haptics.impact(.light)
        let thread = ChatThread()
        modelContext.insert(thread)
        try? modelContext.save()
        appState.sideChats.setDraft(prompt, for: thread.id)
        appState.router.drawerThreadSelection = thread.id
        appState.router.mainTabSwitchRequest = .chat
        dismiss()
    }

    // MARK: - 静态映射（供主页面与新增向导共用）

    static func symbol(for name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("box") { return "macwindow" }
        if lower.contains("local") { return "desktopcomputer" }
        if lower.contains("ssh") { return "server.rack" }
        if lower.contains("docker") { return "shippingbox" }
        return "cloud"
    }

    static func friendlyTitle(for name: String, fallback: String) -> String {
        let lower = name.lowercased()
        if lower.contains("box") { return "Box 云电脑" }
        if lower.contains("local") { return "本机运行" }
        if lower.contains("daytona") { return "Daytona 云沙箱" }
        if lower.contains("modal") { return "Modal 云算力" }
        if lower.contains("vercel") { return "Vercel 云沙箱" }
        if lower.contains("ssh") { return "我的云服务器（VPS / SSH）" }
        if lower.contains("docker") { return "Docker 容器沙箱" }
        return fallback
    }

    static func friendlySubtitle(for backend: TerminalBackend) -> String {
        let lower = backend.name.lowercased()
        if !backend.detail.isEmpty, ServerLabels.isChineseText(backend.detail) {
            return backend.detail
        }
        if lower.contains("local") { return "直接在当前 Hermes 服务器运行，无需额外配置" }
        if lower.contains("daytona") { return "托管云端开发容器，空闲自动休眠，唤醒即用" }
        if lower.contains("modal") { return "Serverless 云端沙箱，按秒计费，适合临时算力任务" }
        if lower.contains("vercel") { return "轻量云端 microVM，支持文件系统快照持久化" }
        if lower.contains("ssh") { return "连接阿里云、腾讯云或海外 Linux 服务器远程执行" }
        if lower.contains("docker") { return "独立隔离容器环境，保护宿主机文件" }
        return backend.detail.isEmpty ? "远程执行环境" : backend.detail
    }

    static func statusWord(for status: TerminalBackend.Status) -> String {
        switch status {
        case .ready: return "就绪"
        case .needsSetup: return "待配置"
        case .unavailable: return "未就绪"
        case .other(let raw): return raw.isEmpty ? "待配置" : raw
        }
    }
}

// MARK: - 新增云电脑向导（选类型 + 选技能 + 缺技能引导 AI 安装 + 测试 + 保存）

private struct AddCloudComputerSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    enum ProviderKind: String, CaseIterable, Identifiable {
        case box
        case docker
        case ssh
        case daytona
        case modal
        case vercel

        var id: String { rawValue }

        var title: String {
            switch self {
            case .box: return "Box 云电脑"
            case .docker: return "Docker 容器沙箱"
            case .ssh: return "我的云服务器（VPS / SSH）"
            case .daytona: return "Daytona 云沙箱"
            case .modal: return "Modal 云算力"
            case .vercel: return "Vercel 云沙箱"
            }
        }

        var backendKey: String {
            switch self {
            case .box: return "box"
            case .docker: return "docker"
            case .ssh: return "ssh"
            case .daytona: return "daytona"
            case .modal: return "modal"
            case .vercel: return "vercel_sandbox"
            }
        }

        var skillKeywords: [String] {
            switch self {
            case .box: return ["box", "browser", "cloud-computer"]
            case .docker: return ["docker", "container", "sandbox"]
            case .ssh: return ["ssh", "vps", "remote", "server"]
            case .daytona: return ["daytona"]
            case .modal: return ["modal"]
            case .vercel: return ["vercel"]
            }
        }
    }

    let backends: [TerminalBackend]
    let installedSkills: [SkillItem]
    let boxToolsetConfigured: Bool
    let boxStatus: BoxBridgeStatus?
    let onSaved: (String) async -> Void
    let onAskAIInstall: (String) -> Void

    @State private var kind: ProviderKind = .docker
    @State private var selectedSkillName: String = ""
    @State private var dockerImage = "python:3.12-slim"
    @State private var sshHost = ""
    @State private var sshUser = "root"
    @State private var sshPort = "22"
    @State private var sshKeyPath = "~/.ssh/id_ed25519"
    @State private var sandboxWorkspace = ""
    @State private var isTesting = false
    @State private var isSaving = false
    @State private var testPassed = false
    @State private var feedbackMessage: String?
    @State private var feedbackIsError = false

    private var matchingBackend: TerminalBackend? {
        backends.first { $0.name.lowercased().contains(kind.backendKey) }
    }

    private var matchingSkills: [SkillItem] {
        installedSkills.filter { skill in
            let lower = skill.name.lowercased()
            return kind.skillKeywords.contains { lower.contains($0) }
        }
    }

    /// 判断当前选中的云电脑是否满足「已具备技能或服务端后端已就绪」的前置门槛
    private var prerequisiteMet: Bool {
        switch kind {
        case .box:
            return boxStatus != nil || boxToolsetConfigured || !matchingSkills.isEmpty
        case .docker, .ssh, .daytona, .modal, .vercel:
            return matchingBackend?.status == .ready || !matchingSkills.isEmpty
        }
    }

    private var canTestOrSave: Bool {
        guard prerequisiteMet else { return false }
        if kind == .ssh {
            return !sshHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return true
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("选择云电脑类型") {
                    Picker("类型", selection: $kind) {
                        ForEach(ProviderKind.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .onChange(of: kind) { _, _ in
                        testPassed = false
                        feedbackMessage = nil
                        feedbackIsError = false
                        selectedSkillName = matchingSkills.first?.name ?? ""
                    }
                }

                Section {
                    if prerequisiteMet {
                        HStack(spacing: OneDayMetrics.spacingS) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Palette.success)
                            Text(matchingBackend?.status == .ready ? "服务端环境已就绪" : "对应技能已安装，可测试连接")
                                .font(.footnote)
                                .foregroundStyle(Palette.successText)
                        }
                        if !matchingSkills.isEmpty {
                            Picker("关联技能", selection: $selectedSkillName) {
                                ForEach(matchingSkills) { skill in
                                    Text(skill.name).tag(skill.name)
                                }
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(Palette.warning)
                                Text("未检测到「\(kind.title)」所需技能或运行时")
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(Palette.ink)
                            }
                            Text("安装对应技能与环境后，才能在这里测试连接并保存启用。")
                                .font(.caption)
                                .foregroundStyle(Palette.inkSecondary)
                            Button {
                                onAskAIInstall(installPrompt(for: kind))
                            } label: {
                                Label("让 AI 安装「\(kind.title)」技能", systemImage: "sparkles")
                                    .font(.callout.weight(.medium))
                            }
                            .foregroundStyle(Palette.primary)
                            .padding(.top, 2)
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("技能与环境校验")
                }

                if prerequisiteMet {
                    parametersSection
                    Section {
                        Button {
                            Task { await runConnectionTest() }
                        } label: {
                            HStack {
                                Text(isTesting ? "正在测试连接…" : (testPassed ? "测试通过（可再次测试）" : "测试连接"))
                                    .foregroundStyle(canTestOrSave ? Palette.primary : Palette.inkMuted)
                                Spacer()
                                if isTesting {
                                    ProgressView().controlSize(.small)
                                } else if testPassed {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Palette.success)
                                }
                            }
                        }
                        .disabled(!canTestOrSave || isTesting || isSaving)
                    } footer: {
                        if let feedbackMessage {
                            Text(feedbackMessage)
                                .foregroundStyle(feedbackIsError ? Palette.danger : Palette.successText)
                        }
                    }
                }
            }
            .navigationTitle("新增云电脑")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "保存中…" : "保存") {
                        Task { await saveConfiguration() }
                    }
                    .disabled(!canTestOrSave || isSaving || isTesting)
                }
            }
            .onAppear {
                selectedSkillName = matchingSkills.first?.name ?? ""
            }
        }
    }

    @ViewBuilder
    private var parametersSection: some View {
        switch kind {
        case .docker:
            Section("Docker 参数") {
                LabeledContent("默认镜像") {
                    TextField("python:3.12-slim", text: $dockerImage)
                        .multilineTextAlignment(.trailing)
                        .font(.metaMonospaced)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
        case .ssh:
            Section("SSH 主机参数") {
                LabeledContent("主机地址") {
                    TextField("IP 或域名", text: $sshHost)
                        .multilineTextAlignment(.trailing)
                        .font(.metaMonospaced)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                LabeledContent("登录用户") {
                    TextField("root", text: $sshUser)
                        .multilineTextAlignment(.trailing)
                        .font(.metaMonospaced)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                LabeledContent("端口") {
                    TextField("22", text: $sshPort)
                        .multilineTextAlignment(.trailing)
                        .font(.metaMonospaced)
                        .keyboardType(.numberPad)
                }
                LabeledContent("私钥路径") {
                    TextField("~/.ssh/id_ed25519", text: $sshKeyPath)
                        .multilineTextAlignment(.trailing)
                        .font(.metaMonospaced)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
        case .daytona, .modal, .vercel:
            Section("云沙箱参数") {
                LabeledContent("镜像 / 工作区") {
                    TextField("留空使用默认环境", text: $sandboxWorkspace)
                        .multilineTextAlignment(.trailing)
                        .font(.metaMonospaced)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
        case .box:
            Section("Box 云电脑") {
                LabeledContent("桥接状态", value: boxStatus?.isRunning == true ? "运行中" : "已就绪")
            }
        }
    }

    private func runConnectionTest() async {
        isTesting = true
        feedbackMessage = nil
        feedbackIsError = false
        defer { isTesting = false }

        do {
            if kind == .box {
                let checker = BoxBridgeStore()
                await checker.refreshStatus(appState: appState)
                if checker.status != nil || boxToolsetConfigured {
                    testPassed = true
                    feedbackMessage = "测试通过：Box 云电脑技能与桥接可用。"
                    Haptics.success()
                } else {
                    testPassed = false
                    feedbackIsError = true
                    feedbackMessage = "未检测到活跃的 Box 服务，建议让 AI 检查服务端配置。"
                    Haptics.error()
                }
            } else {
                let latest = try await appState.performAdmin { client, config in
                    try await client.terminalBackends(config: config)
                }
                let matched = latest.backends.first { $0.name.lowercased().contains(kind.backendKey) }
                if matched?.status == .ready {
                    testPassed = true
                    feedbackMessage = "测试通过：服务端「\(kind.title)」已就绪，可保存并启用。"
                    Haptics.success()
                } else {
                    testPassed = false
                    feedbackIsError = true
                    feedbackMessage = "服务端返回状态为「待配置」，请先确认环境变量 Key 或依赖已就绪。"
                    Haptics.error()
                }
            }
        } catch {
            testPassed = false
            feedbackIsError = true
            feedbackMessage = (error as? HermesError)?.userMessage ?? "测试失败：\(error.localizedDescription)"
            Haptics.error()
        }
    }

    private func saveConfiguration() async {
        isSaving = true
        feedbackMessage = nil
        feedbackIsError = false
        defer { isSaving = false }

        do {
            if kind != .box {
                var patch: [String: JSONValue] = [
                    "backend": .string(kind.backendKey),
                ]
                switch kind {
                case .docker:
                    patch["docker_image"] = .string(dockerImage.trimmingCharacters(in: .whitespacesAndNewlines))
                case .ssh:
                    patch["ssh_host"] = .string(sshHost.trimmingCharacters(in: .whitespacesAndNewlines))
                    patch["ssh_user"] = .string(sshUser.trimmingCharacters(in: .whitespacesAndNewlines))
                    patch["ssh_port"] = .number(Double(Int(sshPort) ?? 22))
                    let key = sshKeyPath.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !key.isEmpty { patch["ssh_key"] = .string(key) }
                case .daytona, .modal, .vercel:
                    let ws = sandboxWorkspace.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !ws.isEmpty { patch["sandbox_image"] = .string(ws) }
                case .box:
                    break
                }
                try await appState.applyDashboardConfig(["terminal": .object(patch)])
            }
            Haptics.success()
            await onSaved("已保存并同步「\(kind.title)」。")
            dismiss()
        } catch {
            feedbackIsError = true
            feedbackMessage = (error as? HermesError)?.userMessage ?? "保存失败：\(error.localizedDescription)"
            Haptics.error()
        }
    }

    private func installPrompt(for kind: ProviderKind) -> String {
        """
        我想在 OneDay 的「云电脑」里启用「\(kind.title)」，但目前检测到还没有安装对应的技能或运行时依赖。
        请你帮我：
        1. 检查并自动安装「\(kind.title)」所需的技能与依赖；
        2. 告诉我还需要填写哪些参数或 API Key；
        3. 装好后通知我回设置页测试并保存。
        """
    }
}
