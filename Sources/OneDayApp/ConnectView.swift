import OneDayDesign
import OneDayCore
import SwiftUI

/// 大厂级纯原生 Hermes 引导连接线（欢迎 / 登录 / 连接中 / 成功 / 通知 / 帮助）。
/// 仅保留官方 Hermes 原生支持的两种认证方式：
/// 1. 密码登录：走官方 Dashboard `POST /auth/password-login`，验过后自动换取 `API_SERVER_KEY`；
/// 2. 密钥登录：直接使用官方 Gateway `API_SERVER_KEY` Bearer 凭据。
/// 已移除非官方私有扫码认领（`/v1/enrollment/claim`）及预填示例网址。
struct ConnectView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private enum Page {
        case welcome, login, connecting, success, notifications, help
    }

    private enum LoginMode: String, CaseIterable {
        case password, key
    }

    private enum StepState {
        case waiting, active, done, failed
    }

    @State private var page: Page = .welcome
    @State private var helpReturn: Page = .login
    @State private var mode: LoginMode = .password
    /// 默认留空，示例地址仅作为输入框 placeholder 展示，避免用户手动删除
    @State private var serverText = ""
    @State private var username = ""
    @State private var password = ""
    @State private var apiKey = ""
    @State private var formError: String?
    @State private var stepStates: [OnboardingStep: StepState] = [:]
    @State private var failure: OnboardingFailure?
    @State private var serviceInfo: ConnectionServiceInfo?
    @State private var notificationState: DevicePermissionState?
    @State private var showSelfCheck = false
    @State private var isConnecting = false
    @State private var connectionConfirmed = false
    @State private var appeared = false

    private var canSubmit: Bool {
        guard !isConnecting,
              !serverText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return false }
        switch mode {
        case .password:
            return !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !password.isEmpty
        case .key:
            return !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    var body: some View {
        ScrollView {
            Group {
                switch page {
                case .welcome: welcomePage
                case .login: loginPage
                case .connecting: connectingPage
                case .success: successPage
                case .notifications: notificationsPage
                case .help: helpPage
                }
            }
            .padding(.horizontal, OneDayMetrics.pageGutter)
            .padding(.bottom, OneDayMetrics.spacingXL)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 8)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.pageBG.ignoresSafeArea())
        .onAppear {
            if DemoMode.current == .connectPage {
                serverText = "https://your-hermes.example.com"
                username = "admin"
                password = "demo-password"
                apiKey = "demo-api-key"
            } else {
                if serverText.isEmpty,
                   let savedBase = appState.config?.baseString,
                   !savedBase.isEmpty {
                    serverText = savedBase
                }
                if username.isEmpty,
                   let stored = appState.config?.username
                    ?? KeychainStore.read(account: CredentialKey.username),
                   !stored.isEmpty {
                    username = stored
                }
            }
            withAnimation(
                MotionTokens.resolved(
                    MotionTokens.entrance, reduceMotion: reduceMotion
                )
            ) {
                appeared = true
            }
        }
        .sheet(isPresented: $showSelfCheck) {
            NavigationStack {
                ConnectionSelfCheckView(target: selfCheckTarget)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { showSelfCheck = false }
                        }
                    }
            }
            .fullscreenPopBridge()
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active, page == .notifications else {
                return
            }
            Task {
                notificationState =
                    await NotificationPermissionGate.currentState()
            }
        }
    }

    // MARK: - 欢迎页（大厂标准：极简品牌 Hero + 三大核心特性 + 主次 CTA）

    private var welcomePage: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .center, spacing: OneDayMetrics.spacingM) {
                welcomeBrandMark

                VStack(spacing: OneDayMetrics.spacingS) {
                    Text("欢迎使用 OneDay")
                        .font(.system(size: 32, weight: .bold, design: .default))
                        .tracking(-0.4)
                        .foregroundStyle(Palette.ink)
                    Text("直连你自己的官方 Hermes 智能体，\n对话、动态、点子、目标与文件全链路掌控。")
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, OneDayMetrics.spacingXXL + 12)

            VStack(alignment: .leading, spacing: OneDayMetrics.spacingL) {
                welcomePillar(
                    symbol: "lock.shield.fill",
                    tint: Palette.tintSkyInk,
                    title: "数据完全归你所有",
                    detail: "直连你的官方 Hermes 服务器，账号密码与密钥仅存于本机钥匙串，不经任何中转。"
                )
                welcomePillar(
                    symbol: "sparkles.rectangle.stack.fill",
                    tint: Palette.tintLavenderInk,
                    title: "后台长时自主运行",
                    detail: "复杂任务与定时简报在服务端持续执行，锁屏或切出应用都不会中断。"
                )
                welcomePillar(
                    symbol: "waveform.and.mic",
                    tint: Palette.tintGreenInk,
                    title: "随身语音与多端同步",
                    detail: "全双工语音通话、工作区文件预览与多配置分身，随时随地无缝衔接。"
                )
            }
            .padding(.vertical, OneDayMetrics.spacingL)
            .padding(.horizontal, OneDayMetrics.spacingM)
            .background(
                Palette.surface,
                in: RoundedRectangle(
                    cornerRadius: OneDayMetrics.containerCorner,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: OneDayMetrics.containerCorner,
                    style: .continuous
                )
                .stroke(Palette.hairline, lineWidth: 0.5)
            }
            .padding(.top, OneDayMetrics.spacingXL + 4)

            VStack(spacing: OneDayMetrics.spacingS) {
                Button {
                    withAnimation(MotionTokens.resolved(MotionTokens.swap, reduceMotion: reduceMotion)) {
                        page = .login
                    }
                } label: {
                    Text("连接我的 Hermes")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("connect.existingServer")
                .buttonStyle(.odPrimary)

                Button {
                    helpReturn = .welcome
                    page = .help
                } label: {
                    Text("还没有部署 Hermes？查看官方指南")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(Palette.primary)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: OneDayMetrics.minTapTarget)
                }
                .buttonStyle(.odPressable)
            }
            .padding(.top, OneDayMetrics.spacingXL + 10)
        }
    }

    @ViewBuilder
    private var welcomeBrandMark: some View {
        if AppIconBitmap.image != nil {
            AppIconView(size: 84, cornerRadius: 22)
                .overlay {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Palette.hairline, lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.10), radius: 18, y: 8)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Palette.primary.gradient)
                    .frame(width: 84, height: 84)
                Image(systemName: "bubble.left.and.text.bubble.right.fill")
                    .font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .shadow(color: Palette.primary.opacity(0.24), radius: 18, y: 8)
            .accessibilityHidden(true)
        }
    }

    private func welcomePillar(
        symbol: String,
        tint: Color,
        title: String,
        detail: String
    ) -> some View {
        HStack(alignment: .top, spacing: OneDayMetrics.spacingM) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(
                    tint.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2)
            }
        }
    }

    // MARK: - 登录页（纯官方双模式：密码登录 / 密钥登录）

    private var loginPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            backButton("欢迎") { page = .welcome }
                .disabled(isConnecting)

            Text("连接 Hermes 服务器")
                .font(.system(size: 30, weight: .bold))
                .tracking(-0.3)
                .foregroundStyle(Palette.ink)
                .padding(.top, OneDayMetrics.spacingS)
            Text("输入你的服务器地址与官方凭据，所有数据仅保存在你的服务器上。")
                .font(.subheadline)
                .foregroundStyle(Palette.inkSecondary)
                .padding(.top, OneDayMetrics.spacingXS)

            Picker("登录方式", selection: $mode) {
                Text("密码登录").tag(LoginMode.password)
                Text("密钥登录").tag(LoginMode.key)
            }
            .pickerStyle(.segmented)
            .disabled(isConnecting)
            .padding(.top, OneDayMetrics.spacingL)
            .onChange(of: mode) { _, _ in
                formError = nil
                failure = nil
            }

            Group {
                if mode == .password {
                    passwordFields
                } else {
                    keyFields
                }
            }
            .disabled(isConnecting)
            .padding(.top, OneDayMetrics.spacingL)

            noticeRow(
                mode == .password
                    ? "使用 Hermes Web 面板的账号与密码登录。验证通过后，App 会自动换取 API 密钥并安全存入本机钥匙串。"
                    : "使用 Hermes 网关的 API_SERVER_KEY 直接连接，适合仅开启 API 网关或自动化部署的场景。"
            )
            .padding(.top, OneDayMetrics.spacingM)

            if let formError {
                InlineError(formError)
                    .padding(.top, OneDayMetrics.spacingM)
            }

            connectionButton
                .padding(.top, OneDayMetrics.spacingXL)

            if isConnecting, !connectionConfirmed {
                stepsList.padding(.top, OneDayMetrics.spacingM)
            }
            if failure != nil, !isConnecting {
                Button("查看连接自检") { showSelfCheck = true }
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Palette.primary)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: OneDayMetrics.minTapTarget)
                    .padding(.top, OneDayMetrics.spacingS)
            }

            Button("连接遇到问题？查看帮助") { helpReturn = .login; page = .help }
                .disabled(isConnecting)
                .font(.callout)
                .foregroundStyle(Palette.inkSecondary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: OneDayMetrics.minTapTarget)
                .padding(.top, OneDayMetrics.spacingXS)
        }
    }

    private var connectionButton: some View {
        let title = mode == .password ? "验证并连接" : "测试并连接"
        let height = OneDayMetrics.primaryButtonHeight
        return Button(action: submit) {
            GeometryReader { geometry in
                ZStack {
                    Capsule()
                        .fill(Palette.primarySaturated.opacity(canSubmit || isConnecting ? 1 : 0.35))
                        .frame(width: isConnecting && !reduceMotion ? height : geometry.size.width)
                    if connectionConfirmed {
                        Image(systemName: "checkmark")
                            .font(.body.weight(.semibold))
                            .transition(.opacity.combined(with: .scale(scale: 0.8)))
                    } else if isConnecting {
                        ProgressView().tint(.white)
                            .transition(.opacity)
                    } else {
                        Text(L10n.string(title))
                            .font(.body.weight(.semibold))
                            .transition(.opacity)
                    }
                }
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .animation(MotionTokens.resolved(MotionTokens.swap, reduceMotion: reduceMotion), value: isConnecting)
                .animation(MotionTokens.resolved(MotionTokens.swap, reduceMotion: reduceMotion), value: connectionConfirmed)
            }
            .frame(height: height)
        }
        .buttonStyle(.odPressable)
        .disabled(!canSubmit)
        .accessibilityIdentifier("connect.submit")
        .accessibilityLabel(L10n.string(connectionConfirmed ? "连接成功" : isConnecting ? "正在连接" : title))
    }

    private var passwordFields: some View {
        VStack(spacing: 0) {
            ServerAddressFieldRow(text: $serverText)
            GroupDivider()
            ServerSecretFieldRow(
                label: "账号", text: $username,
                placeholder: "面板登录账号"
            )
            GroupDivider()
            ServerSecretFieldRow(
                label: "密码", text: $password,
                placeholder: "面板登录密码"
            )
        }
        .odGroup()
    }

    private var keyFields: some View {
        VStack(spacing: 0) {
            ServerAddressFieldRow(text: $serverText)
            GroupDivider()
            ServerSecretFieldRow(
                label: "密钥", text: $apiKey,
                placeholder: "输入 API_SERVER_KEY",
                demoObscured: DemoMode.current == .connectPage
            )
        }
        .odGroup()
    }

    private func noticeRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: OneDayMetrics.spacingS) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: FrameworkIcon.composerGlyphSize))
                .foregroundStyle(Palette.primary)
            Text(L10n.string(text))
                .font(.caption)
                .foregroundStyle(Palette.inkSecondary)
                .lineSpacing(2)
        }
        .padding(OneDayMetrics.spacingM)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Palette.surface,
            in: RoundedRectangle(
                cornerRadius: OneDayMetrics.fieldCorner, style: .continuous
            )
        )
    }

    private func backButton(_ label: String, action: @escaping () -> Void)
        -> some View
    {
        Button(action: action) {
            HStack(spacing: OneDayMetrics.spacingMicro) {
                Image(systemName: "chevron.left")
                    .font(.system(size: FrameworkIcon.composerGlyphSize, weight: .semibold))
                Text(L10n.string(label))
                    .font(.callout)
            }
            .foregroundStyle(Palette.primary)
            .frame(minHeight: OneDayMetrics.minTapTarget)
        }
    }

    // MARK: - 连接中页（四步真实检查）

    private var connectingPage: some View {
        Group {
            if let failure {
                failureFace(failure)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    orb(systemImage: "server.rack")
                    Text("正在连接")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(Palette.ink)
                    Text("正在确认这台 Hermes 服务器可以安全使用。")
                        .font(.callout)
                        .foregroundStyle(Palette.inkSecondary)
                        .padding(.top, OneDayMetrics.spacingS)
                    stepsList
                        .padding(.top, OneDayMetrics.spacingXL)
                    Text("每一步都以服务器的真实回应为准，通常几秒内完成。")
                        .font(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .padding(.top, OneDayMetrics.spacingM)
                }
                .padding(.top, OneDayMetrics.spacingXXL)
            }
        }
    }

    private var stepsList: some View {
        VStack(spacing: 0) {
            ForEach(
                Array(OnboardingStep.allCases.enumerated()),
                id: \.element.rawValue
            ) { index, step in
                if index > 0 {
                    GroupDivider()
                }
                HStack(spacing: OneDayMetrics.spacingS) {
                    stepIcon(stepStates[step] ?? .waiting)
                        .frame(width: 18, alignment: .center)
                    Text(step.label())
                        .font(.callout)
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    switch stepStates[step] ?? .waiting {
                    case .done:
                        Text("通过")
                            .font(.footnote)
                            .foregroundStyle(Palette.successText)
                    case .failed:
                        Text("失败")
                            .font(.footnote)
                            .foregroundStyle(Palette.danger)
                    case .active:
                        Text(mode == .password && step == .serviceInfo
                            ? "换取 API 密钥"
                            : "检查中")
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                    case .waiting:
                        EmptyView()
                    }
                }
                .padding(.horizontal, OneDayMetrics.spacingM)
                .frame(minHeight: OneDayMetrics.minTapTarget)
            }
        }
        .odGroup()
    }

    @ViewBuilder
    private func stepIcon(_ state: StepState) -> some View {
        switch state {
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: FrameworkIcon.composerGlyphSize))
                .foregroundStyle(Palette.success)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: FrameworkIcon.composerGlyphSize))
                .foregroundStyle(Palette.danger)
        case .active:
            ProgressView()
                .frame(width: 18, height: 18)
        case .waiting:
            Image(systemName: "circle")
                .font(.system(size: FrameworkIcon.composerGlyphSize))
                .foregroundStyle(Palette.inkMuted)
        }
    }

    private func failureFace(_ failure: OnboardingFailure) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            orb(systemImage: "exclamationmark.triangle", isDanger: true)
            Text(failure.headline())
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Palette.ink)
            Text("可能的原因")
                .font(.callout.weight(.semibold))
                .foregroundStyle(Palette.danger)
                .padding(.top, OneDayMetrics.spacingL)
            Text(failure.advice())
                .font(.callout)
                .foregroundStyle(Palette.danger)
                .padding(.top, OneDayMetrics.spacingXS)
            Button("重新连接") { submit() }
                .buttonStyle(.odPrimary)
                .padding(.top, OneDayMetrics.spacingXL)
            Button("修改连接信息") { page = .login }
                .font(.callout.weight(.medium))
                .foregroundStyle(Palette.ink)
                .frame(maxWidth: .infinity)
                .frame(minHeight: OneDayMetrics.minTapTarget)
            Button("查看连接帮助") { helpReturn = .connecting; page = .help }
                .font(.callout)
                .foregroundStyle(Palette.primary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: OneDayMetrics.minTapTarget)
            Button("查看连接自检") { showSelfCheck = true }
                .font(.callout)
                .foregroundStyle(Palette.primary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: OneDayMetrics.minTapTarget)
        }
        .padding(.top, OneDayMetrics.spacingXXL)
    }

    private var selfCheckTarget: ConnectionSelfCheckView.Target? {
        guard let config = ServerConfig(rawInput: serverText) else {
            return nil
        }
        let key = mode == .key && !apiKey.isEmpty ? apiKey : nil
        return ConnectionSelfCheckView.Target(
            config: config, apiKey: key
        )
    }

    private func orb(systemImage: String, isDanger: Bool = false) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: FrameworkIcon.largeGlyphSize))
            .foregroundStyle(isDanger ? Palette.danger : Palette.primary)
            .frame(width: 70, height: 70)
            .background(
                isDanger ? Palette.errorSurface : Palette.primaryPale,
                in: RoundedRectangle(
                    cornerRadius: OneDayMetrics.containerCorner,
                    style: .continuous
                )
            )
            .padding(.bottom, OneDayMetrics.spacingXL)
            .accessibilityHidden(true)
    }

    // MARK: - 成功页

    private var successPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            orb(systemImage: "checkmark")
            Text("已连接")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Palette.ink)
            Text(L10n.format(
                "%@ 已就绪，可以开始对话了。", appState.agentDisplayName
            ))
                .font(.callout)
                .foregroundStyle(Palette.inkSecondary)
                .padding(.top, OneDayMetrics.spacingS)
            if let serviceInfo {
                VStack(alignment: .leading, spacing: OneDayMetrics.spacingXS) {
                    HStack(spacing: OneDayMetrics.spacingS) {
                        Image(systemName: "server.rack")
                            .font(.system(size: FrameworkIcon.fileGlyphSize))
                            .foregroundStyle(Palette.primary)
                        Text(serviceInfo.host)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                    }
                    let line = serviceInfo.summaryLine()
                    if !line.isEmpty {
                        Text(line)
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
                .padding(OneDayMetrics.spacingM)
                .frame(maxWidth: .infinity, alignment: .leading)
                .odGroup()
                .padding(.top, OneDayMetrics.spacingXL)
            }
            VStack(alignment: .leading, spacing: OneDayMetrics.spacingM) {
                nextItem(
                    systemImage: "person.crop.circle",
                    title: "形象与名称",
                    detail: "稍后可在设置里修改，同步你的智能体配置档案"
                )
                nextItem(
                    systemImage: "shield",
                    title: "设备权限",
                    detail: notificationsSegmentNeeded
                        ? "通知接下来会单独询问，其余需要时逐项开启"
                        : "默认关闭，需要时逐项开启"
                )
            }
            .padding(.top, OneDayMetrics.spacingXL)
            if notificationsSegmentNeeded {
                Button("继续") { page = .notifications }
                    .buttonStyle(.odPrimary)
                    .padding(.top, OneDayMetrics.spacingXL)
            } else {
                Button("开始聊天") {
                    appState.activatePreparedConnection()
                }
                .buttonStyle(.odPrimary)
                .padding(.top, OneDayMetrics.spacingXL)
            }
        }
        .padding(.top, OneDayMetrics.spacingXXL)
        .task {
            if notificationState == nil {
                notificationState =
                    await NotificationPermissionGate.currentState()
            }
        }
    }

    private var notificationsSegmentNeeded: Bool {
        guard let notificationState else { return false }
        return OnboardingGuide.neededSegments(
            hasConnection: true,
            notificationState: notificationState
        ).contains(.notifications)
    }

    // MARK: - 通知权限段

    private var notificationsPage: some View {
        NotificationGuideView(
            state: notificationState ?? .notDetermined,
            advanceTitle: L10n.string("开始聊天"),
            onRequest: {
                Task {
                    notificationState = await NotificationPermissionGate
                        .requestAccess()
                }
            },
            onOpenSettings: {
                NotificationPermissionGate.openSystemSettings()
            },
            onAdvance: {
                appState.activatePreparedConnection()
            }
        )
        .padding(.top, OneDayMetrics.spacingXXL)
    }

    private func nextItem(
        systemImage: String, title: String, detail: String
    ) -> some View {
        HStack(alignment: .top, spacing: OneDayMetrics.spacingM) {
            Image(systemName: systemImage)
                .font(.system(size: FrameworkIcon.fileGlyphSize))
                .foregroundStyle(Palette.primary)
            VStack(alignment: .leading, spacing: OneDayMetrics.spacingMicro) {
                Text(L10n.string(title))
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Palette.ink)
                Text(L10n.string(detail))
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
            }
        }
    }

    // MARK: - 帮助页（纯官方 Hermes 指南）

    private var helpPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            backButton("返回") { page = helpReturn }
            Text("帮助与反馈")
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(Palette.ink)
                .padding(.top, OneDayMetrics.spacingS)
            Text("连接不上，或者想了解官方 Hermes 的配置方式？")
                .font(.callout)
                .foregroundStyle(Palette.inkSecondary)
                .padding(.top, OneDayMetrics.spacingS)

            helpGroupTitle("连接帮助")
            VStack(spacing: 0) {
                helpRow(
                    systemImage: "server.rack", title: "服务器地址",
                    detail: "填写你的 Hermes 服务公网或局域网 HTTPS/HTTP 地址（如 https://hermes.example.com），不要带结尾斜杠，手机必须能直接访问，不能填 localhost。"
                )
                GroupDivider()
                helpRow(
                    systemImage: "person.crop.circle", title: "密码登录（推荐）",
                    detail: "输入官方 Hermes Web Dashboard 的账号与密码。登录成功后，App 会自动读取 .env 中的 API_SERVER_KEY 并存入本机钥匙串，一步完成配置。"
                )
                GroupDivider()
                helpRow(
                    systemImage: "key", title: "密钥登录",
                    detail: "输入 ~/.hermes/.env 里配置的 API_SERVER_KEY（Bearer 密钥）。凭据仅保存在本机钥匙串，不会上传到任何第三方。"
                )
            }
            .odGroup()

            helpGroupTitle("还没有部署 Hermes？")
            VStack(alignment: .leading, spacing: OneDayMetrics.spacingM) {
                Text("Hermes 是 Nous Research 开源的个人 AI 智能体，部署在你自己的服务器或 Mac 上。按官方文档启动 Gateway 与 Dashboard 后，即可回来连接。")
                    .font(.callout)
                    .foregroundStyle(Palette.inkSecondary)
                Link(destination: URL(string: "https://github.com/NousResearch/hermes-agent")!) {
                    HStack(spacing: OneDayMetrics.spacingXS) {
                        Text("Hermes 官方仓库")
                        Image(systemName: "arrow.up.forward.square")
                            .font(.caption)
                    }
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Palette.primary)
                }
            }
            .padding(OneDayMetrics.spacingM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .odGroup()

            helpGroupTitle("反馈")
            VStack(spacing: 0) {
                Link(destination: URL(string: "https://github.com/issues")!) {
                    HStack(spacing: OneDayMetrics.spacingM) {
                        Image(systemName: "text.bubble")
                            .font(.system(size: FrameworkIcon.fileGlyphSize))
                            .foregroundStyle(Palette.inkSecondary)
                        VStack(alignment: .leading, spacing: OneDayMetrics.spacingMicro) {
                            Text("在 GitHub 提交问题")
                                .font(.callout)
                                .foregroundStyle(Palette.ink)
                            Text("附上复现步骤与系统版本")
                                .font(.caption)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.forward.square")
                            .font(.caption)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    .padding(.horizontal, OneDayMetrics.spacingM)
                    .frame(minHeight: OneDayMetrics.minTapTarget)
                }
            }
            .odGroup()
            Text("请勿在公开议题中粘贴密钥、服务器地址或个人数据。")
                .font(.caption)
                .foregroundStyle(Palette.inkSecondary)
                .padding(.top, OneDayMetrics.spacingS)
        }
    }

    private func helpGroupTitle(_ title: String) -> some View {
        Text(L10n.string(title))
            .font(.footnote)
            .foregroundStyle(Palette.inkSecondary)
            .padding(.top, OneDayMetrics.spacingXL)
            .padding(.bottom, OneDayMetrics.spacingS)
    }

    private func helpRow(
        systemImage: String, title: String, detail: String
    ) -> some View {
        HStack(alignment: .top, spacing: OneDayMetrics.spacingM) {
            Image(systemName: systemImage)
                .font(.system(size: FrameworkIcon.fileGlyphSize))
                .foregroundStyle(Palette.inkSecondary)
            VStack(alignment: .leading, spacing: OneDayMetrics.spacingMicro) {
                Text(L10n.string(title))
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Palette.ink)
                Text(L10n.string(detail))
                    .font(.caption)
                    .foregroundStyle(Palette.inkSecondary)
            }
        }
        .padding(OneDayMetrics.spacingM)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 提交（四步真实检查）

    private func submit() {
        guard !isConnecting else { return }
        let submittedFromLogin = page == .login
        formError = nil
        connectionConfirmed = false
        failure = nil
        guard let config = ServerConfig(rawInput: serverText) else {
            formError = OnboardingFailure(
                step: .addressFormat, kind: .invalidAddress
            ).advice()
            Haptics.error()
            return
        }
        stepStates = [.addressFormat: .done]
        if !submittedFromLogin { page = .connecting }
        isConnecting = true
        Task {
            defer { isConnecting = false }
            var current: OnboardingStep?
            let onStep: (OnboardingStep) -> Void = { step in
                if let previous = current {
                    stepStates[previous] = .done
                }
                current = step
                stepStates[step] = .active
            }
            do {
                let info: ConnectionServiceInfo
                switch mode {
                case .password:
                    info = try await appState.connectWithPassword(
                        config: config,
                        username: username.trimmingCharacters(in: .whitespacesAndNewlines),
                        password: password,
                        onStep: onStep
                    )
                case .key:
                    info = try await appState.connectWithKey(
                        config: config,
                        apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
                        onStep: onStep
                    )
                }
                for step in OnboardingStep.allCases {
                    stepStates[step] = .done
                }
                serviceInfo = info
                connectionConfirmed = true
                Haptics.success()
                if submittedFromLogin, !reduceMotion {
                    try? await Task.sleep(for: .milliseconds(240))
                }
                page = .success
            } catch let failureError as OnboardingFailure {
                if let current {
                    stepStates[current] = .failed
                }
                failure = failureError
                if submittedFromLogin { formError = failureError.advice() }
                Haptics.error()
            } catch {
                if let current {
                    stepStates[current] = .failed
                }
                let unexpectedFailure = OnboardingFailure(
                    step: current ?? .serviceInfo, kind: .other
                )
                failure = unexpectedFailure
                if submittedFromLogin { formError = unexpectedFailure.advice() }
                Haptics.error()
            }
        }
    }
}
