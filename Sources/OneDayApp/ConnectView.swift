import OneDayCore
import OneDayDesign
import SwiftUI

/// 大厂级纯原生 Hermes 极简连接线（去陪伴化 · 冷感靛蓝 · 流体光球一镜到底）：
/// - 单屏直达连接表单，零毛绒插画、零三幕叙事阻力；
/// - 同一颗 `DynamicPresenceOrbView` 流体光球通过 `matchedGeometryEffect` 串联
///   登录（`.idle`）→ 真实四步校验（`.connecting`）→ 就绪（`.milestone`）；
/// - 仅保留官方 Hermes 原生支持的密码登录与高级密钥直连，并内置免服务器「先体验一下」入口。
struct ConnectView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    private enum Page {
        case login, connecting, success, firstRunSetup, notifications, help
    }

    private enum LoginMode: String, CaseIterable {
        case password, key
    }

    private enum StepState {
        case waiting, active, done, failed
    }

    /// 腾讯蓝主强调色（浅色 #0052D9，深色 #367BF6）
    private var indigoAccent: Color {
        colorScheme == .dark
            ? Color(red: 0.212, green: 0.482, blue: 0.965) // #367BF6
            : Color(red: 0.000, green: 0.322, blue: 0.851) // #0052D9 腾讯蓝
    }

    private var indigoTextAccent: Color {
        colorScheme == .dark
            ? Color(red: 0.337, green: 0.584, blue: 1.000) // #5695FF
            : Color(red: 0.000, green: 0.322, blue: 0.851) // #0052D9
    }

    @State private var page: Page = .login
    @State private var helpReturn: Page = .login
    @State private var mode: LoginMode = .password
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
    @State private var appeared = false
    @State private var successHeroReady = false
    @State private var legalSheet: LegalDocumentView.Kind?
    @State private var showFeedbackSheet = false
    @Namespace private var connectHeroNS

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
        ZStack {
            connectAtmosphere
                .ignoresSafeArea()
                .animation(
                    MotionTokens.resolved(
                        MotionTokens.pageCrossfade, reduceMotion: reduceMotion
                    ),
                    value: page
                )

            Group {
                switch page {
                case .login:
                    ScrollView {
                        loginPage
                            .padding(.horizontal, OneDayMetrics.pageGutter)
                            .padding(.bottom, OneDayMetrics.spacingXL)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .transition(connectPageTransition(edge: .leading))
                case .connecting:
                    ScrollView {
                        connectingPage
                            .padding(.horizontal, OneDayMetrics.pageGutter)
                            .padding(.bottom, OneDayMetrics.spacingXL)
                    }
                    .transition(connectPageTransition(edge: .trailing))
                case .success:
                    ScrollView {
                        successPage
                            .padding(.horizontal, OneDayMetrics.pageGutter)
                            .padding(.bottom, OneDayMetrics.spacingXL)
                    }
                    .transition(connectSuccessTransition)
                case .firstRunSetup:
                    FirstRunOnboardingView { shouldLaunchFirstWowChat in
                        if let baseURL = appState.config?.baseString {
                            FirstRunOnboardingPersistence.markCompleted(for: baseURL)
                        }
                        if shouldLaunchFirstWowChat {
                            appState.router.pendingFirstWowOnboarding = true
                        }
                        appState.activatePreparedConnection()
                    }
                    .padding(.horizontal, OneDayMetrics.pageGutter)
                    .transition(connectPageTransition(edge: .trailing))
                case .notifications:
                    ScrollView {
                        notificationsPage
                            .padding(.horizontal, OneDayMetrics.pageGutter)
                            .padding(.bottom, OneDayMetrics.spacingXL)
                    }
                    .transition(connectPageTransition(edge: .trailing))
                case .help:
                    ScrollView {
                        helpPage
                            .padding(.horizontal, OneDayMetrics.pageGutter)
                            .padding(.bottom, OneDayMetrics.spacingXL)
                    }
                    .transition(connectPageTransition(edge: .trailing))
                }
            }
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared || reduceMotion ? 0 : 10)
        }
        .animation(
            MotionTokens.resolved(
                MotionTokens.liquidSpring, reduceMotion: reduceMotion
            ),
            value: page
        )
        .onAppear {
            if DemoMode.current == .connectPage {
                serverText = "https://your-hermes.example.com"
                username = "admin"
                password = "demo-password"
                apiKey = "demo-api-key"
            } else {
                if serverText.isEmpty,
                   let savedBase = appState.config?.baseString
                    ?? appState.lastConnectedBaseURL
                    ?? KeychainStore.read(account: CredentialKey.baseURL),
                   !savedBase.isEmpty {
                    serverText = savedBase
                }
                if username.isEmpty,
                   let stored = appState.config?.username
                    ?? KeychainStore.read(account: CredentialKey.username)
                    ?? appState.lastDashboardUsername,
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
        .sheet(item: $legalSheet) { kind in
            NavigationStack {
                LegalDocumentView(kind: kind)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { legalSheet = nil }
                        }
                    }
            }
            .fullscreenPopBridge()
        }
        .sheet(isPresented: $showFeedbackSheet) {
            NavigationStack {
                FeedbackView(initialCategory: .connection, isPresentedModally: true)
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

    // MARK: - 冷感靛蓝极简背景氛围（克制中性底 + 顶部微弱冷光）

    private var connectAtmosphere: some View {
        ZStack {
            Palette.pageBG
            RadialGradient(
                colors: [
                    indigoAccent.opacity(colorScheme == .dark ? 0.22 : 0.10),
                    Color(red: 0.220, green: 0.741, blue: 0.973)
                        .opacity(colorScheme == .dark ? 0.08 : 0.04),
                    Color.clear,
                ],
                center: .init(x: 0.5, y: 0.14),
                startRadius: 16,
                endRadius: 420
            )
            .allowsHitTesting(false)
        }
    }

    private func connectPageTransition(edge: Edge) -> AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .move(edge: edge)),
            removal: .opacity.combined(
                with: .move(edge: edge == .trailing ? .leading : .trailing)
            )
        )
    }

    private var connectSuccessTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.95)),
            removal: .opacity
        )
    }

    private func goToPage(_ next: Page) {
        withAnimation(
            MotionTokens.resolved(
                MotionTokens.liquidSpring, reduceMotion: reduceMotion
            )
        ) {
            page = next
        }
    }

    // MARK: - 主连接页（单屏极简：顶部流体光球 + 登录卡片 + 体验模式）

    private var loginPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            loginHero
                .frame(maxWidth: .infinity)
                .padding(.top, OneDayMetrics.spacingXL)

            if let expiredNotice = appState.authExpiredNotice,
               !expiredNotice.isEmpty {
                authExpiredBanner(expiredNotice)
                    .padding(.top, OneDayMetrics.spacingL)
            }

            loginModeChips
                .disabled(isConnecting)
                .padding(.top, OneDayMetrics.spacingXL)

            Group {
                if mode == .password {
                    passwordFields
                } else {
                    keyFields
                }
            }
            .disabled(isConnecting)
            .padding(.top, OneDayMetrics.spacingM)
            .animation(
                MotionTokens.resolved(
                    MotionTokens.swap, reduceMotion: reduceMotion
                ),
                value: mode
            )

            noticeRow(
                mode == .password
                    ? "使用 Hermes Web 面板的账号与密码。验证通过后自动同步对话与管理权限。"
                    : "开发者直连：直接使用网关 API 密钥。日常推荐使用「密码登录」。"
            )
            .padding(.top, OneDayMetrics.spacingM)

            if let formError {
                InlineError(formError)
                    .padding(.top, OneDayMetrics.spacingM)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            connectionButton
                .padding(.top, OneDayMetrics.spacingXL)

            Button {
                Haptics.selection()
                appState.enterInteractiveDemo()
            } label: {
                Text("先体验一下（无需服务器）")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: OneDayMetrics.minTapTarget)
                    .background(
                        Palette.surface.opacity(colorScheme == .dark ? 0.72 : 0.94),
                        in: Capsule(style: .continuous)
                    )
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(Palette.ink.opacity(0.10), lineWidth: 1)
                    }
            }
            .disabled(isConnecting)
            .accessibilityIdentifier("connect.tryDemo")
            .buttonStyle(.odPressable)
            .padding(.top, OneDayMetrics.spacingS)

            connectLegalConsent
                .padding(.top, OneDayMetrics.spacingM)

            if failure != nil, !isConnecting {
                Button("查看连接自检") { showSelfCheck = true }
                    .font(.callout.weight(.medium))
                    .foregroundStyle(indigoTextAccent)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: OneDayMetrics.minTapTarget)
                    .padding(.top, OneDayMetrics.spacingXS)
            }

            Button {
                helpReturn = .login
                goToPage(.help)
            } label: {
                Text("还没有部署或连接遇到问题？查看指南")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: OneDayMetrics.minTapTarget)
            }
            .disabled(isConnecting)
            .buttonStyle(.odPressable)
            .padding(.top, OneDayMetrics.spacingXS)
        }
    }

    private var loginHero: some View {
        VStack(spacing: OneDayMetrics.spacingM) {
            DynamicPresenceOrbView(diameter: 84, motion: .idle)
                .matchedGeometryEffect(id: "connectOrb", in: connectHeroNS)
                .padding(.top, OneDayMetrics.spacingXS)

            VStack(spacing: OneDayMetrics.spacingXS) {
                Text("OneDay")
                    .font(.largeTitle.weight(.bold))
                    .tracking(-0.6)
                    .foregroundStyle(Palette.ink)
                Text("直连你的 Hermes，掌控个人 AI 工作台。")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L10n.string("OneDay，直连你的 Hermes 个人 AI 工作台"))
    }

    private var connectLegalConsent: some View {
        Text(connectLegalAttributed)
            .font(.caption)
            .foregroundStyle(Palette.inkSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .environment(
                \.openURL,
                OpenURLAction { url in
                    switch url.absoluteString {
                    case "oneday://legal/privacy":
                        legalSheet = .privacy
                        return .handled
                    case "oneday://legal/terms":
                        legalSheet = .terms
                        return .handled
                    default:
                        return .systemAction
                    }
                }
            )
            .accessibilityElement(children: .combine)
    }

    private var connectLegalAttributed: AttributedString {
        var text = AttributedString(
            L10n.string("连接即表示已阅读并同意")
        )
        text.append(AttributedString(" "))
        var privacy = AttributedString(L10n.string("《隐私政策》"))
        privacy.link = URL(string: "oneday://legal/privacy")
        privacy.foregroundColor = indigoTextAccent
        text.append(privacy)
        text.append(AttributedString("与"))
        var terms = AttributedString(L10n.string("《用户协议》"))
        terms.link = URL(string: "oneday://legal/terms")
        terms.foregroundColor = indigoTextAccent
        text.append(terms)
        return text
    }

    private var loginModeChips: some View {
        HStack(spacing: 4) {
            loginModeChip(.password, title: "密码登录")
            loginModeChip(.key, title: "高级")
        }
        .padding(4)
        .background(
            Palette.surface.opacity(colorScheme == .dark ? 0.65 : 0.94),
            in: Capsule(style: .continuous)
        )
        .overlay {
            Capsule(style: .continuous)
                .strokeBorder(Palette.ink.opacity(0.08), lineWidth: 0.75)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.string("登录方式"))
    }

    private func loginModeChip(_ value: LoginMode, title: String) -> some View {
        let selected = mode == value
        return Button {
            guard mode != value else { return }
            Haptics.selection()
            formError = nil
            failure = nil
            withAnimation(
                MotionTokens.resolved(
                    MotionTokens.liquidSpring, reduceMotion: reduceMotion
                )
            ) {
                mode = value
            }
        } label: {
            Text(L10n.string(title))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(selected ? Color.white : Palette.inkSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 38)
                .background {
                    if selected {
                        Capsule(style: .continuous)
                            .fill(indigoAccent)
                            .matchedGeometryEffect(id: "loginModePill", in: connectHeroNS)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var connectionButton: some View {
        let title = mode == .password ? "验证并连接" : "测试并连接"
        return Button(action: submit) {
            Text(L10n.string(title))
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity)
                .frame(height: OneDayMetrics.primaryButtonHeight)
                .background(
                    indigoAccent.opacity(canSubmit ? 1 : 0.38),
                    in: Capsule(style: .continuous)
                )
                .shadow(
                    color: canSubmit ? indigoAccent.opacity(0.24) : .clear,
                    radius: 10,
                    y: 4
                )
        }
        .buttonStyle(.odPressable)
        .disabled(!canSubmit)
        .accessibilityIdentifier("connect.submit")
        .accessibilityLabel(L10n.string(title))
    }

    private var passwordFields: some View {
        VStack(spacing: 0) {
            ServerAddressFieldRow(text: $serverText)
            GroupDivider()
            ServerUsernameFieldRow(text: $username)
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
                label: "API 密钥", text: $apiKey,
                placeholder: "仅开发者直连",
                demoObscured: DemoMode.current == .connectPage
            )
        }
        .odGroup()
    }

    private func authExpiredBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: OneDayMetrics.spacingS) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: FrameworkIcon.composerGlyphSize))
                .foregroundStyle(Palette.danger)
            Text(L10n.string(text))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Palette.ink)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(OneDayMetrics.spacingM)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Palette.errorSurface.opacity(colorScheme == .dark ? 0.35 : 0.88),
            in: RoundedRectangle(
                cornerRadius: OneDayMetrics.fieldCorner, style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: OneDayMetrics.fieldCorner, style: .continuous
            )
            .strokeBorder(Palette.danger.opacity(0.24), lineWidth: 1)
        }
    }

    private func noticeRow(_ text: String) -> some View {
        HStack(alignment: .top, spacing: OneDayMetrics.spacingS) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: FrameworkIcon.composerGlyphSize))
                .foregroundStyle(indigoAccent)
            Text(L10n.string(text))
                .font(.caption)
                .foregroundStyle(Palette.inkSecondary)
                .lineSpacing(2)
        }
        .padding(OneDayMetrics.spacingM)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            indigoAccent.opacity(colorScheme == .dark ? 0.14 : 0.06),
            in: RoundedRectangle(
                cornerRadius: OneDayMetrics.fieldCorner, style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: OneDayMetrics.fieldCorner, style: .continuous
            )
            .strokeBorder(indigoAccent.opacity(0.14), lineWidth: 1)
        }
    }

    private func backButton(_ label: String, action: @escaping () -> Void)
        -> some View
    {
        Button(action: action) {
            HStack(spacing: OneDayMetrics.spacingMicro) {
                Image(systemName: "chevron.left")
                    .font(.system(size: FrameworkIcon.composerGlyphSize, weight: .semibold))
                Text(L10n.string(label))
                    .font(.callout.weight(.medium))
            }
            .foregroundStyle(indigoTextAccent)
            .frame(minHeight: OneDayMetrics.minTapTarget)
        }
        .buttonStyle(.odPressable)
    }

    // MARK: - 连接中页（流体光球 .connecting 态 + 四步真实检查）

    private var connectingPage: some View {
        Group {
            if let failure {
                failureFace(failure)
            } else {
                VStack(spacing: 0) {
                    DynamicPresenceOrbView(diameter: 108, motion: .connecting)
                        .matchedGeometryEffect(id: "connectOrb", in: connectHeroNS)
                        .frame(height: 152)
                        .padding(.top, OneDayMetrics.spacingXXL)

                    Text("正在连接服务器")
                        .font(.title.weight(.bold))
                        .tracking(-0.3)
                        .foregroundStyle(Palette.ink)
                        .padding(.top, OneDayMetrics.spacingM)

                    Text("正在校验服务器连通性与账号权限。")
                        .font(.callout)
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, OneDayMetrics.spacingXS)

                    stepsList
                        .padding(.top, OneDayMetrics.spacingXL)

                    Text("每一步均以服务器真实响应为准，通常在数秒内完成。")
                        .font(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, OneDayMetrics.spacingM)
                }
                .frame(maxWidth: .infinity)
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
                            .foregroundStyle(indigoTextAccent)
                    case .failed:
                        Text("失败")
                            .font(.footnote)
                            .foregroundStyle(Palette.danger)
                    case .active:
                        Text(mode == .password && step == .serviceInfo
                            ? "完成登录"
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
                .foregroundStyle(indigoAccent)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: FrameworkIcon.composerGlyphSize))
                .foregroundStyle(Palette.danger)
        case .active:
            ProgressView()
                .tint(indigoAccent)
                .frame(width: 18, height: 18)
        case .waiting:
            Image(systemName: "circle")
                .font(.system(size: FrameworkIcon.composerGlyphSize))
                .foregroundStyle(Palette.inkMuted)
        }
    }

    private func failureFace(_ failure: OnboardingFailure) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            orb(systemImage: "exclamationmark.triangle.fill", isDanger: true)
            Text(failure.headline())
                .font(.title.weight(.bold))
                .tracking(-0.3)
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: OneDayMetrics.spacingXS) {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.danger)
                        .accessibilityHidden(true)
                    Text("可能的原因")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.danger)
                }
                Text(failure.advice())
                    .font(.subheadline)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(OneDayMetrics.spacingM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Palette.errorSurface.opacity(colorScheme == .dark ? 0.35 : 0.85),
                in: RoundedRectangle(cornerRadius: OneDayMetrics.fieldCorner, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: OneDayMetrics.fieldCorner, style: .continuous)
                    .strokeBorder(Palette.danger.opacity(0.20), lineWidth: 1)
            }
            .padding(.top, OneDayMetrics.spacingL)

            Button { submit() } label: {
                Text("重新连接")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: OneDayMetrics.primaryButtonHeight)
                    .background(
                        indigoAccent,
                        in: Capsule(style: .continuous)
                    )
            }
            .buttonStyle(.odPressable)
            .padding(.top, OneDayMetrics.spacingXL)

            Button { goToPage(.login) } label: {
                Text("修改连接信息")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: OneDayMetrics.minTapTarget)
                    .background(
                        Palette.surface.opacity(colorScheme == .dark ? 0.65 : 0.92),
                        in: Capsule(style: .continuous)
                    )
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(Palette.ink.opacity(0.10), lineWidth: 1)
                    }
            }
            .buttonStyle(.odPressable)
            .padding(.top, OneDayMetrics.spacingS)

            HStack(spacing: OneDayMetrics.spacingM) {
                Button("查看连接帮助") {
                    helpReturn = .connecting
                    goToPage(.help)
                }
                .font(.callout.weight(.medium))
                .foregroundStyle(indigoTextAccent)
                .frame(maxWidth: .infinity, minHeight: OneDayMetrics.minTapTarget)

                Button("查看连接自检") { showSelfCheck = true }
                    .font(.callout.weight(.medium))
                    .foregroundStyle(indigoTextAccent)
                    .frame(maxWidth: .infinity, minHeight: OneDayMetrics.minTapTarget)
            }
            .padding(.top, OneDayMetrics.spacingS)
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
            .foregroundStyle(isDanger ? Palette.danger : indigoAccent)
            .frame(width: 70, height: 70)
            .background(
                isDanger ? Palette.errorSurface : indigoAccent.opacity(0.12),
                in: RoundedRectangle(
                    cornerRadius: OneDayMetrics.containerCorner,
                    style: .continuous
                )
            )
            .padding(.bottom, OneDayMetrics.spacingXL)
            .accessibilityHidden(true)
    }

    // MARK: - 成功页（流体光球 .milestone 态 + 冷感靛蓝 CTA）

    private var successPage: some View {
        VStack(spacing: 0) {
            DynamicPresenceOrbView(diameter: 112, motion: .milestone)
                .matchedGeometryEffect(id: "connectOrb", in: connectHeroNS)
                .scaleEffect(successHeroReady ? 1.0 : 0.88)
                .opacity(successHeroReady ? 1 : 0.4)
                .frame(height: 164)
                .padding(.top, OneDayMetrics.spacingXL)

            Text("已连接，准备就绪")
                .font(.title.weight(.bold))
                .tracking(-0.4)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
                .opacity(successHeroReady ? 1 : 0)
                .offset(y: successHeroReady ? 0 : 8)

            Text(L10n.format(
                "%@ 实例在线，现在可以开始工作。", appState.agentDisplayName
            ))
            .font(.callout)
            .foregroundStyle(Palette.inkSecondary)
            .multilineTextAlignment(.center)
            .padding(.top, OneDayMetrics.spacingXS)
            .opacity(successHeroReady ? 1 : 0)

            if let serviceInfo {
                VStack(alignment: .leading, spacing: OneDayMetrics.spacingXS) {
                    HStack(spacing: OneDayMetrics.spacingS) {
                        Image(systemName: "server.rack")
                            .font(.system(size: FrameworkIcon.fileGlyphSize))
                            .foregroundStyle(indigoAccent)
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
                .background(
                    Palette.surface.opacity(colorScheme == .dark ? 0.65 : 0.94),
                    in: RoundedRectangle(
                        cornerRadius: OneDayMetrics.fieldCorner,
                        style: .continuous
                    )
                )
                .overlay {
                    RoundedRectangle(
                        cornerRadius: OneDayMetrics.fieldCorner,
                        style: .continuous
                    )
                    .strokeBorder(indigoAccent.opacity(0.14), lineWidth: 1)
                }
                .padding(.top, OneDayMetrics.spacingXL)
                .opacity(successHeroReady ? 1 : 0)
            }

            VStack(alignment: .leading, spacing: OneDayMetrics.spacingM) {
                nextItem(
                    systemImage: "cpu",
                    title: firstRunSetupNeeded ? "模型与工作台初始化" : "形象与配置",
                    detail: firstRunSetupNeeded
                        ? "接下来可快速核对默认模型与设备权限，随时可跳过"
                        : "稍后可在设置里自定义光球配色与智能体档案"
                )
                nextItem(
                    systemImage: "shield",
                    title: "设备权限",
                    detail: firstRunSetupNeeded
                        ? "所有权限按需开启，数据仅在本机与自有服务器间流转"
                        : (notificationsSegmentNeeded
                            ? "通知接下来会单独询问，其余需要时逐项开启"
                            : "默认关闭，需要时逐项开启")
                )
            }
            .padding(.top, OneDayMetrics.spacingXL)
            .opacity(successHeroReady ? 1 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)

            Group {
                if firstRunSetupNeeded {
                    VStack(spacing: OneDayMetrics.spacingXS) {
                        Button {
                            Haptics.selection()
                            goToPage(.firstRunSetup)
                        } label: {
                            Text("初始化模型与权限")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: OneDayMetrics.primaryButtonHeight)
                                .background(
                                    indigoAccent,
                                    in: Capsule(style: .continuous)
                                )
                                .shadow(
                                    color: indigoAccent.opacity(0.24),
                                    radius: 10,
                                    y: 4
                                )
                        }
                        .buttonStyle(.odPressable)

                        Button {
                            Haptics.light()
                            if let baseURL = appState.config?.baseString {
                                FirstRunOnboardingPersistence.markCompleted(for: baseURL)
                            }
                            appState.activatePreparedConnection()
                        } label: {
                            Text("跳过引导，直接进入工作台")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(Palette.inkSecondary)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: OneDayMetrics.minTapTarget)
                        }
                        .buttonStyle(.odPressable)
                    }
                } else if notificationsSegmentNeeded {
                    Button {
                        goToPage(.notifications)
                    } label: {
                        Text("继续")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: OneDayMetrics.primaryButtonHeight)
                            .background(
                                indigoAccent,
                                in: Capsule(style: .continuous)
                            )
                    }
                    .buttonStyle(.odPressable)
                } else {
                    Button {
                        appState.activatePreparedConnection()
                    } label: {
                        Text("进入工作台")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: OneDayMetrics.primaryButtonHeight)
                            .background(
                                indigoAccent,
                                in: Capsule(style: .continuous)
                            )
                    }
                    .buttonStyle(.odPressable)
                }
            }
            .padding(.top, OneDayMetrics.spacingXL)
            .opacity(successHeroReady ? 1 : 0)
            .offset(y: successHeroReady ? 0 : 10)
        }
        .frame(maxWidth: .infinity)
        .animation(
            MotionTokens.resolved(
                MotionTokens.liquidSpring, reduceMotion: reduceMotion
            ),
            value: successHeroReady
        )
        .onAppear {
            successHeroReady = false
            if reduceMotion {
                successHeroReady = true
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    successHeroReady = true
                }
            }
        }
        .task {
            if notificationState == nil {
                notificationState =
                    await NotificationPermissionGate.currentState()
            }
        }
    }

    private var firstRunSetupNeeded: Bool {
        guard !appState.isDemo, let baseURL = appState.config?.baseString else {
            return false
        }
        return !FirstRunOnboardingPersistence.isCompleted(for: baseURL)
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
            advanceTitle: L10n.string("进入工作台"),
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
                .foregroundStyle(indigoAccent)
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

    // MARK: - 帮助页（冷感靛蓝极简指南）

    private var helpPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            backButton("返回") { goToPage(helpReturn) }

            HStack(alignment: .center, spacing: OneDayMetrics.spacingM) {
                DynamicPresenceOrbView(diameter: 48, motion: .idle)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: OneDayMetrics.spacingMicro) {
                    Text("连接指南")
                        .font(.title.weight(.bold))
                        .tracking(-0.3)
                        .foregroundStyle(Palette.ink)
                    Text("了解如何部署并连接到你的 Hermes 实例。")
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, OneDayMetrics.spacingS)

            helpGroupTitle("连接说明")
            VStack(spacing: 0) {
                helpRow(
                    systemImage: "server.rack", title: "服务器地址",
                    detail: "填可公网或局域网直达的 Hermes 地址（如 https://hermes.example.com），不要结尾斜杠，也别填 localhost。"
                )
                GroupDivider()
                helpRow(
                    systemImage: "person.crop.circle", title: "密码登录（推荐）",
                    detail: "使用官方 Dashboard 账号密码。验证通过后对话与管理权限自动就绪，无需额外配置密钥。"
                )
                GroupDivider()
                helpRow(
                    systemImage: "key", title: "高级直连",
                    detail: "仅开发者或自动化场景：直接填网关 API 密钥。日常推荐使用密码登录。"
                )
            }
            .helpIndigoCard()

            helpGroupTitle("还没有部署？")
            VStack(alignment: .leading, spacing: OneDayMetrics.spacingM) {
                Text("Hermes 是 Nous Research 开源的个人 AI 智能体，运行在你自己的服务器或 Mac 上。按官方文档启动 Gateway 与 Dashboard 后，即可回到这里直连。")
                    .font(.callout)
                    .foregroundStyle(Palette.inkSecondary)
                Link(destination: URL(string: "https://github.com/NousResearch/hermes-agent")!) {
                    HStack(spacing: OneDayMetrics.spacingXS) {
                        Text("打开 Hermes 官方仓库")
                        Image(systemName: "arrow.up.forward.square")
                            .font(.caption)
                    }
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(indigoTextAccent)
                }
            }
            .padding(OneDayMetrics.spacingM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .helpIndigoCard()

            helpGroupTitle("反馈")
            VStack(spacing: 0) {
                Button {
                    Haptics.selection()
                    showFeedbackSheet = true
                } label: {
                    HStack(spacing: OneDayMetrics.spacingM) {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: FrameworkIcon.fileGlyphSize))
                            .foregroundStyle(indigoAccent)
                        VStack(alignment: .leading, spacing: OneDayMetrics.spacingMicro) {
                            Text("应用内提交反馈")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(Palette.ink)
                            Text("免登录直达，自动附带脱敏设备与版本信息")
                                .font(.caption)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(indigoTextAccent.opacity(0.75))
                    }
                    .padding(.horizontal, OneDayMetrics.spacingM)
                    .frame(minHeight: 54)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                GroupDivider()

                Link(destination: URL(string: "https://github.com/yyyyymmmmm/oneday-app/issues")!) {
                    HStack(spacing: OneDayMetrics.spacingM) {
                        Image(systemName: "text.bubble")
                            .font(.system(size: FrameworkIcon.fileGlyphSize))
                            .foregroundStyle(indigoAccent)
                        VStack(alignment: .leading, spacing: OneDayMetrics.spacingMicro) {
                            Text("在 GitHub 提交公开议题")
                                .font(.callout.weight(.medium))
                                .foregroundStyle(Palette.ink)
                            Text("适合开发者追踪开源进展")
                                .font(.caption)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.up.forward.square")
                            .font(.caption)
                            .foregroundStyle(indigoTextAccent.opacity(0.7))
                    }
                    .padding(.horizontal, OneDayMetrics.spacingM)
                    .frame(minHeight: 54)
                }
            }
            .helpIndigoCard()

            Text("请勿在公开议题中粘贴密钥、服务器地址或个人数据。")
                .font(.caption)
                .foregroundStyle(Palette.inkSecondary)
                .padding(.top, OneDayMetrics.spacingS)
        }
    }

    private func helpGroupTitle(_ title: String) -> some View {
        Text(L10n.string(title))
            .font(.footnote.weight(.semibold))
            .foregroundStyle(indigoTextAccent.opacity(0.9))
            .padding(.top, OneDayMetrics.spacingXL)
            .padding(.bottom, OneDayMetrics.spacingS)
    }

    private func helpRow(
        systemImage: String, title: String, detail: String
    ) -> some View {
        HStack(alignment: .top, spacing: OneDayMetrics.spacingM) {
            Image(systemName: systemImage)
                .font(.system(size: FrameworkIcon.fileGlyphSize))
                .foregroundStyle(indigoAccent)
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
        formError = nil
        failure = nil
        successHeroReady = false
        guard let config = ServerConfig(rawInput: serverText) else {
            formError = OnboardingFailure(
                step: .addressFormat, kind: .invalidAddress
            ).advice()
            if page != .login {
                goToPage(.login)
            }
            Haptics.error()
            return
        }
        stepStates = [.addressFormat: .done]
        withAnimation(
            MotionTokens.resolved(
                MotionTokens.liquidSpring, reduceMotion: reduceMotion
            )
        ) {
            page = .connecting
        }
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
                Haptics.success()
                if !reduceMotion {
                    try? await Task.sleep(for: .milliseconds(360))
                }
                withAnimation(
                    MotionTokens.resolved(
                        MotionTokens.liquidSpring, reduceMotion: reduceMotion
                    )
                ) {
                    page = .success
                }
            } catch let failureError as OnboardingFailure {
                if let current {
                    stepStates[current] = .failed
                }
                failure = failureError
                Haptics.error()
            } catch {
                if let current {
                    stepStates[current] = .failed
                }
                failure = OnboardingFailure(
                    step: current ?? .serviceInfo, kind: .other
                )
                Haptics.error()
            }
        }
    }
}

private struct HelpIndigoCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .background(
                Palette.surface.opacity(colorScheme == .dark ? 0.72 : 0.94),
                in: RoundedRectangle(
                    cornerRadius: OneDayMetrics.fieldCorner,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: OneDayMetrics.fieldCorner,
                    style: .continuous
                )
                .strokeBorder(
                    Color(red: 0.000, green: 0.322, blue: 0.851)
                        .opacity(colorScheme == .dark ? 0.26 : 0.12),
                    lineWidth: 1
                )
            }
    }
}

private extension View {
    /// 帮助页信息卡：冷感中性卡面 + 克制靛蓝轻描边
    func helpIndigoCard() -> some View {
        modifier(HelpIndigoCardModifier())
    }
}
