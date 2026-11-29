import OneDayCore
import OneDayDesign
import SwiftData
import SwiftUI

/// 云电脑与运行环境配置页（设置 → 扩展 → 云电脑）：
/// 将 Hermes 原生 6 大终端后端（本机 / Daytona / Modal / Vercel Sandbox / SSH VPS / Docker）
/// 以清晰人话呈现，支持直接填写参数保存，并在缺少技能或依赖时一键引导让 AI 协助安装配置。
struct CloudComputerSettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @State private var store = ToolsetsStore()
    @State private var configuringBackend: TerminalBackend?
    @State private var statusBanner: String?

    private var backends: [TerminalBackend] {
        store.backends?.backends ?? []
    }

    private var activeBackendName: String {
        store.backends?.active
            ?? backends.first(where: { $0.active })?.name
            ?? "local"
    }

    private var hasUnreadyCloudBackend: Bool {
        backends.contains { !$0.name.lowercased().contains("local") && $0.status != .ready }
    }

    var body: some View {
        List {
            if let banner = statusBanner ?? store.note {
                Section {
                    Text(banner)
                        .font(.footnote)
                        .foregroundStyle(store.noteIsProblem ? Palette.danger : Palette.inkSecondary)
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            }

            switch store.state {
            case .idle, .loading:
                Section {
                    HStack(spacing: OneDayMetrics.spacingS) {
                        ProgressView()
                        Text("正在读取云电脑与运行环境…")
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)

            case .unavailable(let message), .failed(let message):
                Section {
                    VStack(alignment: .leading, spacing: OneDayMetrics.spacingS) {
                        InlineError(message)
                        Button("重试") {
                            Task { await store.load(appState: appState) }
                        }
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.primary)
                    }
                    .padding(.vertical, OneDayMetrics.spacingS)
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)

            case .ready:
                environmentsSection
                aiSetupGuideSection
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle("云电脑")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await store.load(appState: appState)
        }
        .refreshable {
            await store.load(appState: appState)
        }
        .sheet(item: $configuringBackend) { backend in
            TerminalBackendConfigSheet(backend: backend)
                .onDisappear {
                    Task { await store.load(appState: appState) }
                }
        }
    }

    // MARK: - 运行环境列表

    private var environmentsSection: some View {
        Section {
            if backends.isEmpty {
                Text("当前服务器暂未返回可用的运行环境，请下拉刷新或让 AI 协助检查。")
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.vertical, 6)
            } else {
                ForEach(backends) { backend in
                    backendRow(backend)
                }
            }
        } header: {
            SettingsSectionHeader("运行环境")
        } footer: {
            Text("选择智能体执行命令、写代码和生成文件时使用的电脑环境。点右侧按钮可修改 IP、镜像或工作区参数。")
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
                        statusBanner = "已切换为「\(friendlyTitle(for: backend))」。"
                    }
                }
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: symbol(for: backend))
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(friendlyTitle(for: backend))
                                .font(.rowTitleL)
                                .foregroundStyle(Palette.ink)
                            if !isReady {
                                Text(statusWord(for: backend))
                                    .font(.caption)
                                    .foregroundStyle(Palette.warningText)
                            }
                        }
                        Text(friendlySubtitle(for: backend))
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: OneDayMetrics.spacingS)
                    if store.selectingBackend {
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
            .accessibilityLabel("配置 \(friendlyTitle(for: backend))")
        }
    }

    // MARK: - AI 引导安装与快捷入口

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
                        Text(
                            hasUnreadyCloudBackend
                                ? "自动检查缺少的技能、依赖或 API Key，并一步步引导配置"
                                : "让 Hermes 检查云电脑连接状态或切换新的云沙箱"
                        )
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
                    VStack(alignment: .leading, spacing: 2) {
                        Text("配置云沙箱 API Key")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Text("填写 DAYTONA_API_KEY、MODAL 等环境变量")
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                    }
                }
                .padding(.vertical, 6)
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
            }

            NavigationLink(value: SettingsRoute.agent(.skills)) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "puzzlepiece.extension")
                    Text("查看已安装技能")
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
            }
        } header: {
            SettingsSectionHeader("快速配置与依赖")
        } footer: {
            Text("如果还没有安装云电脑或远程操作相关技能，点「让 AI 帮我安装与配置」，Hermes 会在对话里自动替你补齐。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    // MARK: - 一键跳转聊天引导 AI 安装配置

    private func askAIToSetupCloudComputer() {
        Haptics.impact(.light)
        let unreadyNames = backends
            .filter { !$0.name.lowercased().contains("local") && $0.status != .ready }
            .map { friendlyTitle(for: $0) }
        let targetHint = unreadyNames.isEmpty
            ? "云电脑（Daytona / Modal / SSH 云服务器 / Docker）"
            : unreadyNames.joined(separator: "、")
        let prompt = """
        请帮我检查并配置 Hermes 的云电脑运行环境（当前待配置：\(targetHint)）。
        1. 先检查服务端是否已安装对应的技能、工具集或云沙箱依赖，如果缺少请直接帮我安装所需技能；
        2. 用最简单的话告诉我还差哪一步（比如需要填哪个 API Key 或 SSH 信息），然后引导我完成配置。
        """

        let thread = ChatThread()
        modelContext.insert(thread)
        try? modelContext.save()
        appState.sideChats.setDraft(prompt, for: thread.id)
        appState.router.drawerThreadSelection = thread.id
        appState.router.mainTabSwitchRequest = .chat
        dismiss()
    }

    // MARK: - 文案与图标映射

    private func symbol(for backend: TerminalBackend) -> String {
        let lower = backend.name.lowercased()
        if lower.contains("local") { return "desktopcomputer" }
        if lower.contains("ssh") { return "server.rack" }
        if lower.contains("docker") { return "shippingbox" }
        return "cloud"
    }

    private func friendlyTitle(for backend: TerminalBackend) -> String {
        let lower = backend.name.lowercased()
        if lower.contains("local") { return "本机运行" }
        if lower.contains("daytona") { return "Daytona 云沙箱" }
        if lower.contains("modal") { return "Modal 云算力" }
        if lower.contains("vercel") { return "Vercel 云沙箱" }
        if lower.contains("ssh") { return "我的云服务器（VPS / SSH）" }
        if lower.contains("docker") { return "Docker 容器沙箱" }
        return backend.displayLabel
    }

    private func friendlySubtitle(for backend: TerminalBackend) -> String {
        let lower = backend.name.lowercased()
        if lower.contains("local") {
            return "直接在当前 Hermes 服务器运行，无需额外配置"
        }
        if lower.contains("daytona") {
            return "托管云端开发容器，空闲自动休眠，唤醒即用"
        }
        if lower.contains("modal") {
            return "Serverless 云端沙箱，按秒计费，适合临时算力任务"
        }
        if lower.contains("vercel") {
            return "轻量云端 microVM，支持文件系统快照持久化"
        }
        if lower.contains("ssh") {
            return "连接阿里云、腾讯云或海外 Linux 服务器远程执行"
        }
        if lower.contains("docker") {
            return "独立隔离容器环境，避免误动宿主机文件"
        }
        return backend.detail.isEmpty ? "远程执行环境" : backend.detail
    }

    private func statusWord(for backend: TerminalBackend) -> String {
        switch backend.status {
        case .ready: return "就绪"
        case .needsSetup: return "待配置"
        case .unavailable: return "未就绪"
        case .other(let raw): return raw.isEmpty ? "待配置" : raw
        }
    }
}
