import Foundation
import OneDayCore
import OneDayDesign
import SwiftUI

/// 宿主机进程快照条目（用于后台进程注册表与控制面板）
struct HostProcessEntry: Identifiable, Equatable {
    let pid: Int
    let cpu: String
    let mem: String
    let elapsed: String
    let command: String

    var id: Int { pid }
}

/// 宿主机实时 PTY 终端与后台进程注册表（Hermes v0.23.5 `WS /api/pty` + Process Registry）：
/// 顶部 Segmented 切换：
/// 1. 实时终端：经一次性票据拨号 Hermes PTY WebSocket，支持交互式 CLI、快捷控制键与断线重连；
/// 2. 后台进程：实时拉取宿主机运行中进程列表，支持新建后台任务、查看输出与一键发送 SIGTERM / SIGKILL。
///
/// 连接鉴权（2026-12-02 按 v0.23.5 源码定版）：gated 模式下 /api/pty 的升级门
/// （`web_server_chat._ws_gate`）只认一次性票据 `?ticket=`、`?internal=` 与经会话
/// 提供方核验的 `?token=`——面板会话 Cookie 与 Bearer 密钥均不在认可之列，
/// 旧「预热 Cookie 后直连」必被拒（握手 403）。票据走面板会话铸造口
/// `POST /api/auth/ws-ticket`（dashboard_auth/routes.py：无名票、30 秒、单次），
/// 按 `ticket_refusal` 口径无名票可开 socket 名为 pty 的本端点；临拨现铸、不缓存复用。
/// 实时终端连接失败分型（2026-12-02）：铸票失败与票据被拒必须分开说清，
/// 不许再用一句假文案把锅甩给 Nginx——v0.23.5 的 403 来自服务端 WS 升级门，
/// 与反向代理的 Upgrade 透传无关（公网与直连面板两路同拒可证）。
enum PTYTerminalFailure: Equatable, Sendable {
    /// 尚未配置服务器
    case missingConfig
    /// 铸票时面板会话已过期（performAdmin 静默重登亦未能恢复）
    case mintSessionExpired
    /// 铸票请求本身失败（网络不通 / 服务端异常），附人话细节
    case mintFailed(String)
    /// 拨号地址构造失败
    case invalidDialURL
    /// 票已铸出但升级被门拒绝（票过期 / 会话已更换 / 票被拒）
    case ticketRejected
    /// 连接已建立后中断，附人话细节
    case dropped(String)

    /// 给用户看的横幅文案（按真实原因分型）
    var bannerText: String {
        switch self {
        case .missingConfig:
            return "请先连接到 Hermes 服务器。"
        case .mintSessionExpired:
            return "面板会话已过期，终端票据没铸出来，请重新登录后再试。"
        case .mintFailed(let detail):
            return "终端票据铸造失败：\(detail)"
        case .invalidDialURL:
            return "无法构造 WS /api/pty 地址。"
        case .ticketRejected:
            return "服务器拒绝了终端连接：一次性票据未被接受（可能已过期或面板会话已更换），请点右上角重连——重连会重新铸票。"
        case .dropped(let detail):
            return "PTY 连接已断开：\(detail)"
        }
    }
}

/// 实时终端拨号计划（2026-12-02）：纯函数面，供视图连接流程与钉测共用。
enum PTYTerminalDial {
    /// 带票拨号地址：https→wss / http→ws，query 恒含本次现铸的 ticket，
    /// fresh 时附 fresh=1（与服务端 force_fresh 口径一致）。
    static func webSocketURL(config: ServerConfig, ticket: String, fresh: Bool) -> URL? {
        let httpURL = config.endpoint("/api/pty")
        guard var comps = URLComponents(url: httpURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        comps.scheme = (comps.scheme == "https") ? "wss" : "ws"
        var items = [URLQueryItem(name: "ticket", value: ticket)]
        if fresh {
            items.append(URLQueryItem(name: "fresh", value: "1"))
        }
        comps.queryItems = items
        return comps.url
    }

    /// 铸票失败分型：会话过期单列（用户动作是重登），其余归铸造失败并带细节。
    static func mintFailure(for error: Error) -> PTYTerminalFailure {
        if let hermesError = error as? HermesError {
            if case .sessionExpired = hermesError {
                return .mintSessionExpired
            }
            if hermesError.isHTTPUnauthorized {
                return .mintSessionExpired
            }
            return .mintFailed(hermesError.userMessage)
        }
        return .mintFailed(error.localizedDescription)
    }
}

struct HostPTYTerminalView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Mode: String, CaseIterable, Identifiable {
        case terminal = "实时终端"
        case processes = "后台进程"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .terminal
    @State private var outputBuffer = ""
    @State private var commandInput = ""
    @State private var connectionState: PTYConnectionState = .disconnected
    @State private var statusBanner: String?
    @State private var socketTask: URLSessionWebSocketTask?
    @State private var receiveTask: Task<Void, Never>?
    @State private var startFresh = false

    // 后台进程注册表状态
    @State private var processes: [HostProcessEntry] = []
    @State private var processSearch = ""
    @State private var isRefreshingProcesses = false
    @State private var capturingProcessList = false
    @State private var processCaptureBuffer = ""
    @State private var showLaunchBgSheet = false
    @State private var newBgCommand = ""
    @State private var processNotice: String?

    private static let psStartMarker = "__ONEDAY_PS_BEGIN__"
    private static let psEndMarker = "__ONEDAY_PS_END__"

    private enum PTYConnectionState: Equatable {
        case disconnected
        case connecting
        case connected
        case failed(String)

        var label: String {
            switch self {
            case .disconnected: return "未连接"
            case .connecting: return "连接中"
            case .connected: return "已连接"
            case .failed: return "连接异常"
            }
        }

        var tone: SettingsStatusTone {
            switch self {
            case .disconnected: return .neutral
            case .connecting: return .warning
            case .connected: return .healthy
            case .failed: return .error
            }
        }
    }

    private var filteredProcesses: [HostProcessEntry] {
        let q = processSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return processes }
        return processes.filter {
            $0.command.lowercased().contains(q) || String($0.pid).contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            modeBar
            if mode == .terminal {
                headerBar
                terminalCanvas
                quickKeyBar
                inputComposer
            } else {
                processRegistryPanel
            }
        }
        .background(mode == .terminal ? terminalCanvasBG : Palette.settingsBG)
        .animation(MotionTokens.resolved(MotionTokens.swap, reduceMotion: reduceMotion), value: mode)
        .navigationTitle(mode == .terminal ? "宿主机实时终端" : "后台进程注册表")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if mode == .terminal {
                    Button {
                        outputBuffer = ""
                        Haptics.selection()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("清空终端输出")

                    Button {
                        if connectionState == .connected {
                            disconnect()
                        } else {
                            connect()
                        }
                    } label: {
                        Image(systemName: connectionState == .connected ? "bolt.slash.fill" : "bolt.fill")
                    }
                    .accessibilityLabel(connectionState == .connected ? "断开终端" : "重连终端")
                } else {
                    Button {
                        refreshProcesses()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("刷新进程列表")

                    Button {
                        newBgCommand = ""
                        showLaunchBgSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("启动后台任务")
                }
            }
        }
        .onAppear {
            if connectionState == .disconnected {
                connect()
            }
        }
        .onDisappear {
            disconnect()
        }
        .onChange(of: mode) { _, newMode in
            if newMode == .processes && processes.isEmpty && connectionState == .connected {
                refreshProcesses()
            }
        }
        .sheet(isPresented: $showLaunchBgSheet) {
            NavigationStack {
                Form {
                    Section("在宿主机后台启动任务") {
                        TextField("例如：python3 -m http.server 8080", text: $newBgCommand)
                            .font(.body.monospaced())
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Section {
                        Text("任务将通过 `nohup ... > /tmp/oneday_bg.log 2>&1 &` 在宿主机后台持续运行，可在进程列表中随时停止或查看日志。")
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
                .navigationTitle("新建后台进程")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showLaunchBgSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("启动") {
                            let cmd = newBgCommand.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !cmd.isEmpty else { return }
                            sendRaw("nohup \(cmd) > /tmp/oneday_bg.log 2>&1 & echo $!\r")
                            processNotice = "已下发后台任务：\(cmd)"
                            Haptics.success()
                            showLaunchBgSheet = false
                            Task {
                                try? await Task.sleep(for: .milliseconds(600))
                                refreshProcesses()
                            }
                        }
                        .disabled(newBgCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private var modeBar: some View {
        Picker("视图模式", selection: $mode) {
            ForEach(Mode.allCases) { item in
                Text(item.rawValue).tag(item)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(mode == .terminal ? terminalChromeBG : Palette.settingsBG)
    }

    // MARK: - 后台进程注册表与控制面板

    private var processRegistryPanel: some View {
        List {
            SettingsHeroCard(
                symbol: "cpu",
                tint: Palette.tintSkyInk,
                title: "终端",
                subtitle: "正在跑的进程。",
                statusText: connectionState == .connected ? "\(processes.count) 个活跃进程" : connectionState.label,
                statusTone: connectionState.tone
            )

            if let processNotice {
                Section {
                    Text(processNotice)
                        .font(.footnote)
                        .foregroundStyle(Palette.successText)
                }
                .listRowBackground(Palette.surface)
            }

            Section {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Palette.inkSecondary)
                    TextField("按 PID 或命令筛选进程…", text: $processSearch)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
            .listRowBackground(Palette.surface)

            Section {
                if isRefreshingProcesses && processes.isEmpty {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        ProgressView()
                        Text("正在采样宿主机进程表…")
                            .font(.rowSubtitle)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                } else if filteredProcesses.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(connectionState == .connected ? "暂无进程快照" : "终端未连接")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Text("点击右上角刷新按钮，通过宿主机 PTY 实时拉取前 25 个活跃进程。")
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    .padding(.vertical, 6)
                } else {
                    ForEach(filteredProcesses) { proc in
                        processRow(proc)
                    }
                }
            } header: {
                SettingsSectionHeader("运行中进程 (CPU 排序)")
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            Section {
                Button {
                    mode = .terminal
                    sendRaw("tail -n 40 /tmp/oneday_bg.log\r")
                    Haptics.selection()
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsRowIcon(symbol: "doc.text.magnifyingglass", color: Palette.tintSkyInk)
                        Text("在终端查看后台任务日志 (/tmp/oneday_bg.log)")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                    }
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                }
            } header: {
                SettingsSectionHeader("快捷观测")
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
    }

    private func processRow(_ proc: HostProcessEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text("PID \(proc.pid)")
                    .font(.caption.monospaced().weight(.semibold))
                    .foregroundStyle(Palette.tintSkyInk)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Palette.tintSky, in: Capsule())

                Text("CPU \(proc.cpu)% · MEM \(proc.mem)% · \(proc.elapsed)")
                    .font(.caption.monospaced())
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)

                Spacer()
            }

            Text(proc.command)
                .font(.footnote.monospaced())
                .foregroundStyle(Palette.ink)
                .lineLimit(2)

            HStack(spacing: 10) {
                Button("SIGTERM 停止") {
                    sendSignal(pid: proc.pid, signal: "TERM")
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button("SIGKILL 强杀", role: .destructive) {
                    sendSignal(pid: proc.pid, signal: "KILL")
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(.vertical, 4)
    }

    private func refreshProcesses() {
        guard connectionState == .connected else {
            connect()
            return
        }
        isRefreshingProcesses = true
        capturingProcessList = true
        processCaptureBuffer = ""
        let cmd = "echo \(Self.psStartMarker); ps -eo pid=,pcpu=,pmem=,etime=,args= | sort -k2 -nr | head -n 25; echo \(Self.psEndMarker)\r"
        sendRaw(cmd)
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if capturingProcessList {
                capturingProcessList = false
                isRefreshingProcesses = false
                parseCapturedProcesses()
            }
        }
    }

    private func sendSignal(pid: Int, signal: String) {
        sendRaw("kill -\(signal) \(pid)\r")
        processNotice = "已向 PID \(pid) 发送 SIG\(signal)。"
        Haptics.selection()
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            refreshProcesses()
        }
    }

    private func parseCapturedProcesses() {
        guard let startRange = processCaptureBuffer.range(of: Self.psStartMarker) else { return }
        let afterStart = processCaptureBuffer[startRange.upperBound...]
        let body: Substring
        if let endRange = afterStart.range(of: Self.psEndMarker) {
            body = afterStart[..<endRange.lowerBound]
        } else {
            body = afterStart
        }

        var parsed: [HostProcessEntry] = []
        for rawLine in body.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let parts = line.split(maxSplits: 4, omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace })
            guard parts.count >= 5, let pid = Int(parts[0]) else { continue }
            let cmd = String(parts[4])
            if cmd.contains(Self.psStartMarker) || cmd.contains("ps -eo pid=") { continue }
            parsed.append(
                HostProcessEntry(
                    pid: pid,
                    cpu: String(parts[1]),
                    mem: String(parts[2]),
                    elapsed: String(parts[3]),
                    command: cmd
                )
            )
        }
        if !parsed.isEmpty {
            processes = parsed
        }
    }

    // MARK: - 终端深色画布语义色令牌（遵循 OneDayDesign 纪律，消除散落裸色）

    private var terminalCanvasBG: Color { Color(red: 0.08, green: 0.09, blue: 0.11) }
    private var terminalChromeBG: Color { Color(red: 0.05, green: 0.06, blue: 0.08) }
    private var terminalInkPrimary: Color { Color(red: 0.88, green: 0.94, blue: 0.90) }
    private var terminalInkSecondary: Color { Color(red: 0.66, green: 0.70, blue: 0.74) }
    private var terminalKeyFill: Color { Color(red: 0.16, green: 0.18, blue: 0.22) }

    // MARK: - 实时 PTY 终端视图

    private var headerBar: some View {
        HStack(spacing: OneDayMetrics.spacingS) {
            SettingsStatusPill(text: connectionState.label, tone: connectionState.tone)
            if let host = appState.config?.host {
                Text(host)
                    .font(.metaMonospaced)
                    .foregroundStyle(terminalInkSecondary)
                    .lineLimit(1)
            }
            Spacer()
            Toggle("新会话", isOn: $startFresh)
                .labelsHidden()
                .tint(Palette.primary)
            Text("新会话")
                .font(.caption)
                .foregroundStyle(terminalInkSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(terminalChromeBG)
    }

    private var terminalCanvas: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if let statusBanner {
                        Text(statusBanner)
                            .font(.metaMonospaced)
                            .foregroundStyle(Palette.warning)
                            .padding(.bottom, 4)
                    }
                    if outputBuffer.isEmpty {
                        Text(connectionState == .connecting
                             ? "正在连接 Hermes 宿主机 PTY (WS /api/pty)…"
                             : "终端输出将实时显示在此处。可输入命令或点击下方快捷控制键。")
                            .font(.metaMonospaced)
                            .foregroundStyle(terminalInkSecondary)
                    } else {
                        Text(outputBuffer)
                            .font(.metaMonospaced)
                            .foregroundStyle(terminalInkPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("pty-bottom-anchor")
                }
                .padding(12)
            }
            .onChange(of: outputBuffer) { _, _ in
                withAnimation(MotionTokens.resolved(MotionTokens.streamIn, reduceMotion: reduceMotion)) {
                    proxy.scrollTo("pty-bottom-anchor", anchor: .bottom)
                }
            }
        }
    }

    private var quickKeyBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                quickKeyButton("Ctrl+C") { sendRaw("\u{03}") }
                quickKeyButton("Ctrl+D") { sendRaw("\u{04}") }
                quickKeyButton("Tab") { sendRaw("\t") }
                quickKeyButton("Esc") { sendRaw("\u{1B}") }
                quickKeyButton("Enter") { sendRaw("\r") }
                quickKeyButton("ls -la") { sendRaw("ls -la\r") }
                quickKeyButton("pwd") { sendRaw("pwd\r") }
                quickKeyButton("重连") { connect() }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background(terminalChromeBG)
    }

    private func quickKeyButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            Text(title)
                .font(.caption.monospaced().weight(.medium))
                .foregroundStyle(terminalInkPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(terminalKeyFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var inputComposer: some View {
        HStack(spacing: 8) {
            TextField("输入命令并发送…", text: $commandInput)
                .font(.callout.monospaced())
                .foregroundStyle(terminalInkPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(terminalKeyFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .onSubmit {
                    submitCommand()
                }

            Button {
                submitCommand()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title2)
                    .foregroundStyle(connectionState == .connected ? Palette.primary : Palette.inkMuted)
            }
            .disabled(connectionState != .connected)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(terminalChromeBG)
    }

    private func applyFailure(_ failure: PTYTerminalFailure) {
        connectionState = .failed(failure.bannerText)
        statusBanner = failure.bannerText
    }

    private func connect() {
        disconnect()
        guard let config = appState.config else {
            applyFailure(.missingConfig)
            return
        }

        connectionState = .connecting
        statusBanner = nil

        receiveTask = Task {
            // 预热面板会话＋临拨铸票（2026-12-02）：performAdmin 在 401 时静默
            // 重登，铸票口 POST /api/auth/ws-ticket 以会话换一次性票据（30 秒、
            // 单次有效）；票不落任何存储，本次拨号用完即弃，重连必重铸。
            // gated 门只认 ?ticket=，Cookie/Bearer 不再附带（均不在认可之列）。
            let ticket: String
            do {
                ticket = try await appState.performAdmin { client, cfg in
                    try await client.issueWebSocketTicket(config: cfg)
                }
            } catch {
                guard !Task.isCancelled else { return }
                let failure = PTYTerminalDial.mintFailure(for: error)
                await MainActor.run { applyFailure(failure) }
                return
            }
            guard !Task.isCancelled else { return }

            guard let wsURL = PTYTerminalDial.webSocketURL(
                config: config, ticket: ticket, fresh: startFresh
            ) else {
                await MainActor.run { applyFailure(.invalidDialURL) }
                return
            }

            var request = URLRequest(url: wsURL)
            request.timeoutInterval = 30
            let task = OneDayNetworkTransport.shared.standardSession.webSocketTask(with: request)
            await MainActor.run {
                socketTask = task
            }
            task.resume()

            // 发送一次 ping 确认握手真正建立，避免假显示「已连接」
            let handshakeOK: Bool = await withCheckedContinuation { cont in
                task.sendPing { error in
                    cont.resume(returning: error == nil)
                }
            }
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if handshakeOK {
                    connectionState = .connected
                    statusBanner = nil
                } else {
                    // 票已铸出而拨号被拒：按票据被拒分型，不甩锅代理层
                    applyFailure(.ticketRejected)
                }
            }
            if handshakeOK {
                await listenLoop(task: task)
            }
        }
    }

    private func disconnect() {
        receiveTask?.cancel()
        receiveTask = nil
        socketTask?.cancel(with: .normalClosure, reason: nil)
        socketTask = nil
        if connectionState != .disconnected {
            connectionState = .disconnected
        }
    }

    private func listenLoop(task: URLSessionWebSocketTask) async {
        while !Task.isCancelled {
            do {
                let message = try await task.receive()
                await MainActor.run {
                    switch message {
                    case .string(let text):
                        appendOutput(text)
                    case .data(let data):
                        if let text = String(data: data, encoding: .utf8) {
                            appendOutput(text)
                        }
                    @unknown default:
                        break
                    }
                }
            } catch {
                await MainActor.run {
                    if !Task.isCancelled {
                        applyFailure(.dropped(error.localizedDescription))
                    }
                }
                break
            }
        }
    }

    private func submitCommand() {
        let text = commandInput
        commandInput = ""
        sendRaw(text + "\r")
    }

    private func sendRaw(_ text: String) {
        guard let task = socketTask else { return }
        task.send(.string(text)) { error in
            if let error {
                Task { @MainActor in
                    statusBanner = "发送失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func appendOutput(_ raw: String) {
        if raw.hasPrefix("{\"type\":\"resume\"") { return }
        let cleaned = stripANSI(raw)
        if capturingProcessList {
            processCaptureBuffer.append(cleaned)
            if processCaptureBuffer.contains(Self.psEndMarker) {
                capturingProcessList = false
                isRefreshingProcesses = false
                parseCapturedProcesses()
            }
        }
        outputBuffer.append(cleaned)
        if outputBuffer.count > 24_000 {
            outputBuffer = String(outputBuffer.suffix(20_000))
        }
    }

    private func stripANSI(_ text: String) -> String {
        text.replacingOccurrences(
            of: #"\u{001B}\[[0-9;?]*[ -/]*[@-~]"#,
            with: "",
            options: .regularExpression
        )
    }
}
