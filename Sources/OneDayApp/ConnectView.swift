import OneDayDesign
import OneDayCore
import SwiftUI

/// 大厂级纯原生 Hermes 引导连接线
/// （欢迎三页 IP 叙事 / 登录 / 连接中 / 成功 / 通知 / 帮助）。
/// 仅保留官方 Hermes 原生支持的两种认证方式：
/// 1. 密码登录：走官方 Dashboard `POST /auth/password-login`，验过后自动换取 `API_SERVER_KEY`；
/// 2. 密钥登录：直接使用官方 Gateway `API_SERVER_KEY` Bearer 凭据。
/// 已移除非官方私有扫码认领（`/v1/enrollment/claim`）及预填示例网址。
struct ConnectView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    private enum Page {
        case welcome, login, connecting, success, firstRunSetup, notifications, help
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
    @State private var appeared = false
    /// 欢迎故事页索引（品牌故事三幕）
    @State private var welcomeStoryIndex = 0
    /// 角色轻呼吸动画开关（入场后再开，避免与 entrance 抢戏）
    @State private var characterBreathing = false
    /// 欢迎横滑跟手位移（自定义 pager，松手走 liquidSpring）
    @State private var welcomeDragOffset: CGFloat = 0
    @GestureState private var welcomeDragging = false
    /// 欢迎→登录角色共用几何（大厂连续画风）
    @Namespace private var connectHeroNS
    /// 成功页入场完成（角色弹入后再亮 CTA）
    @State private var successHeroReady = false
    /// 连接页协议全文（与设置同源 LegalDocumentView）
    @State private var legalSheet: LegalDocumentView.Kind?
    /// 帮助页直达原生应用内反馈表单
    @State private var showFeedbackSheet = false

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
                .animation(
                    MotionTokens.resolved(
                        MotionTokens.pageCrossfade, reduceMotion: reduceMotion
                    ),
                    value: welcomeStoryIndex
                )

            Group {
                switch page {
                case .welcome:
                    welcomePage
                        .transition(connectPageTransition(edge: .leading))
                case .login:
                    ScrollView {
                        loginPage
                            .padding(.horizontal, OneDayMetrics.pageGutter)
                            .padding(.bottom, OneDayMetrics.spacingXL)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .transition(connectPageTransition(edge: .trailing))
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
                // 回访用户（有历史服务器 / 被踢回登录 / 钥匙串仍有地址）直接进登录表，
                // 不再每次冷启重看欢迎三幕——对齐 Slack / Notion 回访登录页标准。
                let hasReturningServer = !(
                    appState.lastConnectedBaseURL
                        ?? KeychainStore.read(account: CredentialKey.baseURL)
                        ?? ""
                ).isEmpty
                if appState.authExpiredNotice != nil || hasReturningServer {
                    page = .login
                }
            }
            withAnimation(
                MotionTokens.resolved(
                    MotionTokens.entrance, reduceMotion: reduceMotion
                )
            ) {
                appeared = true
            }
            if !reduceMotion {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    characterBreathing = true
                }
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

    // MARK: - 欢迎页（品牌故事三幕：配色 / 翻页弹簧 / 交互）
    //
    // 故事：遇见 → 日轮 → 归你（README「总有一天→今天」）
    // 配色：一日伴暖米毡 + 胸口日轮 #C45C26，逐幕换光晕，不用蓝紫工具感
    // 动效：自定义横滑 pager + liquidSpring 归位；角色轻呼吸；幕切 haptic
    // 交互：跟手拖、点页点跳幕、未完「下一幕」、随时「连接 / 跳过」

    private enum WelcomeStory: Int, CaseIterable, Identifiable {
        case meet, day, home

        var id: Int { rawValue }

        var assetName: String {
            switch self {
            case .meet: return "YiribanOnboardWave"
            case .day: return "YiribanOnboardSun"
            case .home: return "YiribanOnboardHeart"
            }
        }

        var title: String {
            switch self {
            case .meet: return "OneDay"
            case .day: return "陪你过好这一天"
            case .home: return "住在你自己那边"
            }
        }

        var subtitle: String {
            switch self {
            case .meet:
                return "认识一日伴。把「总有一天」拉回今天。"
            case .day:
                return "胸口那轮太阳，是每一天的开始。"
            case .home:
                return "连接你的 Hermes，一日伴就在身边。"
            }
        }

        /// 幕氛围：毡底暖光（meet）→ 日轮橙（day）→ 心暖粉桃（home）
        var wash: Color {
            switch self {
            case .meet:
                return Color(red: 0.969, green: 0.945, blue: 0.910) // #F7F1E8
            case .day:
                return Color(red: 0.992, green: 0.941, blue: 0.875) // 日轮浅晕
            case .home:
                return Color(red: 0.980, green: 0.925, blue: 0.910) // 心暖桃
            }
        }

        var glow: Color {
            switch self {
            case .meet:
                return Color(red: 0.95, green: 0.78, blue: 0.62).opacity(0.45)
            case .day:
                return Self.sunDisk.opacity(0.38)
            case .home:
                return Color(red: 0.93, green: 0.55, blue: 0.55).opacity(0.32)
            }
        }

        /// 胸口日轮品牌色 #C45C26
        static let sunDisk = Color(red: 0.769, green: 0.361, blue: 0.149)
    }

    private var welcomeStories: [WelcomeStory] { WelcomeStory.allCases }

    private var currentWelcomeStory: WelcomeStory {
        welcomeStories[safeWelcomeIndex(welcomeStoryIndex)]
    }

    private func safeWelcomeIndex(_ index: Int) -> Int {
        min(max(index, 0), welcomeStories.count - 1)
    }

    /// 整条连接线共用暖色氛围：欢迎逐幕洗色 → 登录心暖 → 连接日轮 → 成功辉光
    private var connectAtmosphere: some View {
        ZStack {
            Palette.pageBG
            atmosphereWash
                .opacity(colorScheme == .dark ? 0.12 : atmosphereWashOpacity)
            RadialGradient(
                colors: [
                    atmosphereGlow
                        .opacity(colorScheme == .dark ? 0.55 : 1),
                    atmosphereWash
                        .opacity(colorScheme == .dark ? 0.08 : 0.42),
                    Color.clear,
                ],
                center: atmosphereGlowCenter,
                startRadius: 12,
                endRadius: atmosphereGlowRadius
            )
            .allowsHitTesting(false)
        }
    }

    private var atmosphereWash: Color {
        switch page {
        case .welcome:
            currentWelcomeStory.wash
        case .login:
            WelcomeStory.home.wash
        case .connecting:
            WelcomeStory.day.wash
        case .success:
            Color(red: 0.995, green: 0.948, blue: 0.880)
        case .firstRunSetup, .notifications, .help:
            WelcomeStory.meet.wash
        }
    }

    private var atmosphereWashOpacity: Double {
        switch page {
        case .welcome: 0.62
        case .login: 0.58
        case .connecting: 0.64
        case .success: 0.72
        case .firstRunSetup, .notifications, .help: 0.48
        }
    }

    private var atmosphereGlow: Color {
        switch page {
        case .welcome:
            currentWelcomeStory.glow
        case .login:
            WelcomeStory.home.glow
        case .connecting:
            WelcomeStory.day.glow
        case .success:
            WelcomeStory.sunDisk.opacity(0.42)
        case .firstRunSetup, .notifications, .help:
            WelcomeStory.meet.glow.opacity(0.7)
        }
    }

    private var atmosphereGlowCenter: UnitPoint {
        switch page {
        case .welcome: .init(x: 0.5, y: 0.26)
        case .login: .init(x: 0.5, y: 0.12)
        case .connecting: .init(x: 0.5, y: 0.28)
        case .success: .init(x: 0.5, y: 0.22)
        case .firstRunSetup, .notifications, .help: .init(x: 0.5, y: 0.18)
        }
    }

    private var atmosphereGlowRadius: CGFloat {
        switch page {
        case .success: 520
        case .connecting: 460
        default: 440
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
            insertion: .opacity.combined(with: .scale(scale: 0.94)),
            removal: .opacity
        )
    }

    private var welcomePage: some View {
        VStack(spacing: 0) {
            HStack {
                if welcomeStoryIndex > 0 {
                    Button {
                        advanceWelcome(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(
                                width: OneDayMetrics.minTapTarget,
                                height: OneDayMetrics.minTapTarget
                            )
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(L10n.string("上一幕"))
                    .buttonStyle(.odPressable)
                } else {
                    Color.clear.frame(
                        width: OneDayMetrics.minTapTarget,
                        height: OneDayMetrics.minTapTarget
                    )
                }
                Spacer(minLength: 0)
                Button {
                    goToLogin()
                } label: {
                    Text("跳过")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(minWidth: OneDayMetrics.minTapTarget,
                               minHeight: OneDayMetrics.minTapTarget)
                }
                .accessibilityIdentifier("connect.skipWelcome")
                .buttonStyle(.odPressable)
            }
            .padding(.horizontal, OneDayMetrics.pageGutter)
            .padding(.top, OneDayMetrics.spacingXS)

            welcomeStoryPager
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            welcomePageDots
                .padding(.top, OneDayMetrics.spacingS)
                .padding(.bottom, OneDayMetrics.spacingM)

            VStack(spacing: OneDayMetrics.spacingS) {
                if welcomeStoryIndex < welcomeStories.count - 1 {
                    Button {
                        advanceWelcome(by: 1)
                    } label: {
                        Text("下一幕")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: OneDayMetrics.primaryButtonHeight)
                            .background(
                                Palette.ink,
                                in: Capsule(style: .continuous)
                            )
                    }
                    .buttonStyle(.odPressable)
                    .accessibilityIdentifier("connect.welcomeNext")

                    Button {
                        goToLogin()
                    } label: {
                        Text("连接我的 Hermes")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(WelcomeStory.sunDisk)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: OneDayMetrics.minTapTarget)
                    }
                    .accessibilityIdentifier("connect.existingServer")
                    .buttonStyle(.odPressable)
                } else {
                    Button {
                        goToLogin()
                    } label: {
                        Text("连接我的 Hermes")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: OneDayMetrics.primaryButtonHeight)
                            .background(
                                WelcomeStory.sunDisk,
                                in: Capsule(style: .continuous)
                            )
                    }
                    .accessibilityIdentifier("connect.existingServer")
                    .buttonStyle(.odPressable)

                    Button {
                        helpReturn = .welcome
                        goToPage(.help)
                    } label: {
                        Text("还没有部署 Hermes？查看官方指南")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(WelcomeStory.sunDisk)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: OneDayMetrics.minTapTarget)
                    }
                    .buttonStyle(.odPressable)
                }
            }
            .padding(.horizontal, OneDayMetrics.pageGutter)
            .padding(.bottom, OneDayMetrics.spacingL)
            .animation(
                MotionTokens.resolved(MotionTokens.swap, reduceMotion: reduceMotion),
                value: welcomeStoryIndex
            )
        }
    }

    private var welcomeStoryPager: some View {
        GeometryReader { geo in
            let width = geo.size.width
            HStack(spacing: 0) {
                ForEach(welcomeStories) { story in
                    welcomeStoryPage(story)
                        .frame(width: width, height: geo.size.height)
                }
            }
            .offset(
                x: -CGFloat(welcomeStoryIndex) * width + welcomeDragOffset
            )
            .frame(width: width, height: geo.size.height, alignment: .leading)
            .clipped()
            .contentShape(Rectangle())
            .gesture(welcomePagerGesture(pageWidth: width))
            .animation(
                welcomeDragging
                    ? nil
                    : MotionTokens.resolved(
                        MotionTokens.liquidSpring, reduceMotion: reduceMotion
                    ),
                value: welcomeStoryIndex
            )
            .animation(
                welcomeDragging
                    ? nil
                    : MotionTokens.resolved(
                        MotionTokens.liquidSpring, reduceMotion: reduceMotion
                    ),
                value: welcomeDragOffset
            )
        }
    }

    private func welcomePagerGesture(pageWidth: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .local)
            .updating($welcomeDragging) { _, state, _ in
                state = true
            }
            .onChanged { value in
                let raw = value.translation.width
                let atStart = welcomeStoryIndex == 0 && raw > 0
                let atEnd = welcomeStoryIndex == welcomeStories.count - 1 && raw < 0
                // 边界橡皮筋：跟手但不松垮
                welcomeDragOffset = (atStart || atEnd) ? raw * 0.28 : raw
            }
            .onEnded { value in
                let distance = value.translation.width
                let velocity = value.predictedEndTranslation.width - distance
                let threshold = pageWidth * 0.18
                var next = welcomeStoryIndex
                if distance + velocity * 0.35 < -threshold {
                    next += 1
                } else if distance + velocity * 0.35 > threshold {
                    next -= 1
                }
                commitWelcomeIndex(next)
            }
    }

    private func welcomeStoryPage(_ story: WelcomeStory) -> some View {
        let active = story.rawValue == welcomeStoryIndex
        return VStack(spacing: 0) {
            Spacer(minLength: OneDayMetrics.spacingM)

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                story.glow,
                                story.glow.opacity(0.0),
                            ],
                            center: .center,
                            startRadius: 8,
                            endRadius: 160
                        )
                    )
                    .frame(width: 310, height: 310)
                    .scaleEffect(active && characterBreathing && !reduceMotion ? 1.04 : 1.0)
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeInOut(duration: 2.6).repeatForever(autoreverses: true),
                        value: characterBreathing
                    )
                    .accessibilityHidden(true)

                Image(story.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 268, maxHeight: 268)
                    .scaleEffect(active ? 1.0 : 0.94)
                    .opacity(active ? 1.0 : 0.72)
                    .offset(y: active && characterBreathing && !reduceMotion ? -7 : 0)
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeInOut(duration: 2.4).repeatForever(autoreverses: true),
                        value: characterBreathing
                    )
                    .matchedGeometryEffect(
                        id: "connectHero",
                        in: connectHeroNS,
                        isSource: story == .home && active
                    )
                    .accessibilityLabel(L10n.string("一日伴"))
            }
            .frame(height: 288)

            VStack(spacing: OneDayMetrics.spacingS) {
                Text(L10n.string(story.title))
                    .font(story == .meet ? .largeTitle.weight(.bold) : .title.weight(.bold))
                    .tracking(story == .meet ? -0.8 : -0.4)
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .opacity(active ? 1 : 0.55)
                    .offset(y: active ? 0 : 8)

                Text(L10n.string(story.subtitle))
                    .font(.body)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, OneDayMetrics.spacingL)
                    .opacity(active ? 1 : 0.5)
            }
            .padding(.top, OneDayMetrics.spacingL)
            .padding(.horizontal, OneDayMetrics.pageGutter)
            .animation(
                MotionTokens.resolved(
                    MotionTokens.pageCrossfade, reduceMotion: reduceMotion
                ),
                value: welcomeStoryIndex
            )

            Spacer(minLength: OneDayMetrics.spacingL)
        }
    }

    private var welcomePageDots: some View {
        HStack(spacing: 8) {
            ForEach(welcomeStories.indices, id: \.self) { index in
                Button {
                    commitWelcomeIndex(index)
                } label: {
                    Capsule()
                        .fill(
                            index == welcomeStoryIndex
                                ? WelcomeStory.sunDisk
                                : Palette.ink.opacity(0.14)
                        )
                        .frame(
                            width: index == welcomeStoryIndex ? 20 : 8,
                            height: 8
                        )
                        .frame(
                            width: 28,
                            height: OneDayMetrics.minTapTarget
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    L10n.format("第 %lld 幕", Int64(index + 1))
                )
                .accessibilityAddTraits(
                    index == welcomeStoryIndex ? .isSelected : []
                )
            }
        }
        .animation(
            MotionTokens.resolved(
                MotionTokens.liquidSpring, reduceMotion: reduceMotion
            ),
            value: welcomeStoryIndex
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            L10n.format(
                "介绍第 %lld 页，共 %lld 页",
                Int64(welcomeStoryIndex + 1),
                Int64(welcomeStories.count)
            )
        )
    }

    private func advanceWelcome(by delta: Int) {
        commitWelcomeIndex(welcomeStoryIndex + delta)
    }

    private func commitWelcomeIndex(_ index: Int) {
        let next = safeWelcomeIndex(index)
        guard next != welcomeStoryIndex || welcomeDragOffset != 0 else {
            withAnimation(
                MotionTokens.resolved(
                    MotionTokens.liquidSpring, reduceMotion: reduceMotion
                )
            ) {
                welcomeDragOffset = 0
            }
            return
        }
        if next != welcomeStoryIndex {
            Haptics.selection()
        }
        withAnimation(
            MotionTokens.resolved(
                MotionTokens.liquidSpring, reduceMotion: reduceMotion
            )
        ) {
            welcomeStoryIndex = next
            welcomeDragOffset = 0
        }
    }

    private func goToLogin() {
        Haptics.light()
        successHeroReady = false
        withAnimation(
            MotionTokens.resolved(
                MotionTokens.liquidSpring, reduceMotion: reduceMotion
            )
        ) {
            page = .login
        }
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

    // MARK: - 登录页（暖色延续欢迎末幕，日轮 CTA，无冷蓝工具感）

    private var loginPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            backButton("欢迎") { goToPage(.welcome) }
                .disabled(isConnecting)

            loginHero
                .padding(.top, OneDayMetrics.spacingS)

            if let expiredNotice = appState.authExpiredNotice,
               !expiredNotice.isEmpty {
                authExpiredBanner(expiredNotice)
                    .padding(.top, OneDayMetrics.spacingM)
            }

            loginModeChips
                .disabled(isConnecting)
                .padding(.top, OneDayMetrics.spacingL)

            Group {
                if mode == .password {
                    passwordFields
                } else {
                    keyFields
                }
            }
            .disabled(isConnecting)
            .padding(.top, OneDayMetrics.spacingL)
            .animation(
                MotionTokens.resolved(
                    MotionTokens.swap, reduceMotion: reduceMotion
                ),
                value: mode
            )

            noticeRow(
                mode == .password
                    ? "使用 Hermes Web 面板的账号与密码。密码正确即完成登录，之后一切以密码为准，无需再填其它凭据。"
                    : "开发者直连：使用网关 API 密钥。日常请用「密码登录」。"
            )
            .padding(.top, OneDayMetrics.spacingM)

            if let formError {
                InlineError(formError)
                    .padding(.top, OneDayMetrics.spacingM)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            connectionButton
                .padding(.top, OneDayMetrics.spacingXL)

            connectLegalConsent
                .padding(.top, OneDayMetrics.spacingM)

            if failure != nil, !isConnecting {
                Button("查看连接自检") { showSelfCheck = true }
                    .font(.callout.weight(.medium))
                    .foregroundStyle(WelcomeStory.sunDisk)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: OneDayMetrics.minTapTarget)
                    .padding(.top, OneDayMetrics.spacingS)
            }

            Button {
                helpReturn = .login
                goToPage(.help)
            } label: {
                Text("连接遇到问题？查看帮助")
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

    /// 大厂现行：「连接即同意」文案 + 可点开全文，无强制勾选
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
        privacy.foregroundColor = WelcomeStory.sunDisk
        text.append(privacy)
        text.append(AttributedString("与"))
        var terms = AttributedString(L10n.string("《用户协议》"))
        terms.link = URL(string: "oneday://legal/terms")
        terms.foregroundColor = WelcomeStory.sunDisk
        text.append(terms)
        return text
    }

    private var loginHero: some View {
        HStack(alignment: .center, spacing: OneDayMetrics.spacingM) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                WelcomeStory.home.glow,
                                WelcomeStory.home.glow.opacity(0),
                            ],
                            center: .center,
                            startRadius: 4,
                            endRadius: 52
                        )
                    )
                    .frame(width: 96, height: 96)
                    .accessibilityHidden(true)

                Image("YiribanOnboardHeart")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 72, height: 72)
                    .matchedGeometryEffect(
                        id: "connectHero",
                        in: connectHeroNS,
                        isSource: false
                    )
                    .accessibilityHidden(true)
            }
            .frame(width: 88, height: 88)

            VStack(alignment: .leading, spacing: OneDayMetrics.spacingMicro) {
                Text("接回家")
                    .font(.title.weight(.bold))
                    .tracking(-0.4)
                    .foregroundStyle(Palette.ink)
                Text("连接你的 Hermes，一日伴就在身边。")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L10n.string("接回家，连接你的 Hermes"))
    }

    private var loginModeChips: some View {
        // 密码权威：主路径只有「密码登录」；密钥登录收进次要样式，避免用户以为还要密钥
        HStack(spacing: 4) {
            loginModeChip(.password, title: "密码登录")
            loginModeChip(.key, title: "高级")
        }
        .padding(4)
        .background(
            Palette.surface.opacity(colorScheme == .dark ? 0.6 : 0.94),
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
                            .fill(WelcomeStory.sunDisk)
                            .matchedGeometryEffect(id: "loginModePill", in: connectHeroNS)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var connectionButton: some View {
        let title = mode == .password ? "验证并连接" : "测试并连接"
        let height = OneDayMetrics.primaryButtonHeight
        return Button(action: submit) {
            Text(L10n.string(title))
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.white)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(
                    WelcomeStory.sunDisk.opacity(canSubmit ? 1 : 0.38),
                    in: Capsule(style: .continuous)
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
                .foregroundStyle(WelcomeStory.sunDisk)
            Text(L10n.string(text))
                .font(.caption)
                .foregroundStyle(Palette.inkSecondary)
                .lineSpacing(2)
        }
        .padding(OneDayMetrics.spacingM)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            WelcomeStory.home.wash.opacity(colorScheme == .dark ? 0.18 : 0.55),
            in: RoundedRectangle(
                cornerRadius: OneDayMetrics.fieldCorner, style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: OneDayMetrics.fieldCorner, style: .continuous
            )
            .strokeBorder(WelcomeStory.sunDisk.opacity(0.12), lineWidth: 1)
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
            .foregroundStyle(WelcomeStory.sunDisk)
            .frame(minHeight: OneDayMetrics.minTapTarget)
        }
        .buttonStyle(.odPressable)
    }

    // MARK: - 连接中页（角色陪伴 + 四步真实检查）

    private var connectingPage: some View {
        Group {
            if let failure {
                failureFace(failure)
            } else {
                VStack(spacing: 0) {
                    connectingHero
                        .padding(.top, OneDayMetrics.spacingXXL)

                    Text("正在接回家")
                        .font(.title.weight(.bold))
                        .tracking(-0.3)
                        .foregroundStyle(Palette.ink)
                        .padding(.top, OneDayMetrics.spacingL)

                    Text("确认这台 Hermes 可以安全使用。")
                        .font(.callout)
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, OneDayMetrics.spacingXS)

                    stepsList
                        .padding(.top, OneDayMetrics.spacingXL)

                    Text("每一步都以服务器的真实回应为准，通常几秒内完成。")
                        .font(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, OneDayMetrics.spacingM)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var connectingHero: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            WelcomeStory.day.glow,
                            WelcomeStory.day.glow.opacity(0),
                        ],
                        center: .center,
                        startRadius: 10,
                        endRadius: 120
                    )
                )
                .frame(width: 220, height: 220)
                .scaleEffect(characterBreathing && !reduceMotion ? 1.06 : 1.0)
                .animation(
                    reduceMotion
                        ? nil
                        : .easeInOut(duration: 1.8).repeatForever(autoreverses: true),
                    value: characterBreathing
                )
                .accessibilityHidden(true)

            Image("YiribanOnboardSun")
                .resizable()
                .scaledToFit()
                .frame(width: 128, height: 128)
                .scaleEffect(characterBreathing && !reduceMotion ? 1.03 : 1.0)
                .animation(
                    reduceMotion
                        ? nil
                        : .easeInOut(duration: 1.8).repeatForever(autoreverses: true),
                    value: characterBreathing
                )
                .accessibilityLabel(L10n.string("一日伴"))

            ProgressView()
                .controlSize(.regular)
                .tint(WelcomeStory.sunDisk)
                .offset(y: 78)
        }
        .frame(height: 200)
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
                            .foregroundStyle(WelcomeStory.sunDisk)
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
                .foregroundStyle(WelcomeStory.sunDisk)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: FrameworkIcon.composerGlyphSize))
                .foregroundStyle(Palette.danger)
        case .active:
            ProgressView()
                .tint(WelcomeStory.sunDisk)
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
                        WelcomeStory.sunDisk,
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
                        Palette.surface.opacity(colorScheme == .dark ? 0.6 : 0.92),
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
                .foregroundStyle(WelcomeStory.sunDisk)
                .frame(maxWidth: .infinity, minHeight: OneDayMetrics.minTapTarget)

                Button("查看连接自检") { showSelfCheck = true }
                    .font(.callout.weight(.medium))
                    .foregroundStyle(WelcomeStory.sunDisk)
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

    // MARK: - 成功页（角色弹入 + 日轮 CTA）

    private var successPage: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                WelcomeStory.sunDisk.opacity(0.28),
                                WelcomeStory.sunDisk.opacity(0),
                            ],
                            center: .center,
                            startRadius: 12,
                            endRadius: 150
                        )
                    )
                    .frame(width: 280, height: 280)
                    .scaleEffect(successHeroReady ? 1.0 : 0.82)
                    .opacity(successHeroReady ? 1 : 0.4)
                    .accessibilityHidden(true)

                Image("YiribanOnboardCheer")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 168, height: 168)
                    .scaleEffect(successHeroReady ? 1.0 : 0.86)
                    .opacity(successHeroReady ? 1 : 0.35)
                    .offset(y: successHeroReady ? 0 : 12)
                    .accessibilityLabel(L10n.string("一日伴欢呼"))
            }
            .frame(height: 220)
            .padding(.top, OneDayMetrics.spacingXL)

            Text("今天可以开始了")
                .font(.title.weight(.bold))
                .tracking(-0.4)
                .foregroundStyle(Palette.ink)
                .multilineTextAlignment(.center)
                .opacity(successHeroReady ? 1 : 0)
                .offset(y: successHeroReady ? 0 : 8)

            Text(L10n.format(
                "%@ 已就绪，可以开始对话了。", appState.agentDisplayName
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
                            .foregroundStyle(WelcomeStory.sunDisk)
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
                    Palette.surface.opacity(colorScheme == .dark ? 0.5 : 0.9),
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
                    .strokeBorder(WelcomeStory.sunDisk.opacity(0.12), lineWidth: 1)
                }
                .padding(.top, OneDayMetrics.spacingXL)
                .opacity(successHeroReady ? 1 : 0)
            }

            VStack(alignment: .leading, spacing: OneDayMetrics.spacingM) {
                nextItem(
                    systemImage: "sparkles",
                    title: firstRunSetupNeeded ? "一步步让它更懂你" : "形象与名称",
                    detail: firstRunSetupNeeded
                        ? "接下来会逐项引导权限与模型测通，拒绝也可平滑跳过"
                        : "稍后可在设置里修改，同步你的智能体配置档案"
                )
                nextItem(
                    systemImage: "shield",
                    title: "设备权限",
                    detail: firstRunSetupNeeded
                        ? "每项权限均由你决定，仅在你的设备与自有服务器间使用"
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
                            Text("开始个性化设置")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: OneDayMetrics.primaryButtonHeight)
                                .background(
                                    WelcomeStory.sunDisk,
                                    in: Capsule(style: .continuous)
                                )
                                .shadow(
                                    color: WelcomeStory.sunDisk.opacity(0.22),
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
                            Text("跳过引导，直接聊天")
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
                                WelcomeStory.sunDisk,
                                in: Capsule(style: .continuous)
                            )
                    }
                    .buttonStyle(.odPressable)
                } else {
                    Button {
                        appState.activatePreparedConnection()
                    } label: {
                        Text("开始聊天")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: OneDayMetrics.primaryButtonHeight)
                            .background(
                                WelcomeStory.sunDisk,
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
                .foregroundStyle(WelcomeStory.sunDisk)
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

    // MARK: - 帮助页（日轮暖色叙事，与登录线同画风）

    private var helpPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            backButton("返回") { goToPage(helpReturn) }

            HStack(alignment: .center, spacing: OneDayMetrics.spacingM) {
                Image("YiribanOnboardWave")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 56, height: 56)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: OneDayMetrics.spacingMicro) {
                    Text("帮你接回家")
                        .font(.title.weight(.bold))
                        .tracking(-0.3)
                        .foregroundStyle(Palette.ink)
                    Text("连接不上，或想先看官方 Hermes 怎么配。")
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, OneDayMetrics.spacingS)

            helpGroupTitle("连接帮助")
            VStack(spacing: 0) {
                helpRow(
                    systemImage: "server.rack", title: "服务器地址",
                    detail: "填可公网或局域网直达的 Hermes 地址（如 https://hermes.example.com），不要结尾斜杠，也别填 localhost。"
                )
                GroupDivider()
                helpRow(
                    systemImage: "person.crop.circle", title: "密码登录（推荐）",
                    detail: "用官方 Dashboard 账号密码。密码正确即登录完成，对话与管理自动可用，无需再填其它凭据。"
                )
                GroupDivider()
                helpRow(
                    systemImage: "key", title: "高级直连",
                    detail: "仅开发者/自动化：直接填网关密钥。日常请用密码登录。"
                )
            }
            .helpBrandCard()

            helpGroupTitle("还没有部署？")
            VStack(alignment: .leading, spacing: OneDayMetrics.spacingM) {
                Text("Hermes 是 Nous Research 开源的个人 AI 智能体，跑在你自己的服务器或 Mac 上。按官方文档启动 Gateway 与 Dashboard 后，再回来连接。")
                    .font(.callout)
                    .foregroundStyle(Palette.inkSecondary)
                Link(destination: URL(string: "https://github.com/NousResearch/hermes-agent")!) {
                    HStack(spacing: OneDayMetrics.spacingXS) {
                        Text("打开 Hermes 官方仓库")
                        Image(systemName: "arrow.up.forward.square")
                            .font(.caption)
                    }
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(WelcomeStory.sunDisk)
                }
            }
            .padding(OneDayMetrics.spacingM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .helpBrandCard()

            helpGroupTitle("反馈")
            VStack(spacing: 0) {
                Button {
                    Haptics.selection()
                    showFeedbackSheet = true
                } label: {
                    HStack(spacing: OneDayMetrics.spacingM) {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: FrameworkIcon.fileGlyphSize))
                            .foregroundStyle(WelcomeStory.sunDisk)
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
                            .foregroundStyle(WelcomeStory.sunDisk.opacity(0.75))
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
                            .foregroundStyle(WelcomeStory.sunDisk)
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
                            .foregroundStyle(WelcomeStory.sunDisk.opacity(0.7))
                    }
                    .padding(.horizontal, OneDayMetrics.spacingM)
                    .frame(minHeight: 54)
                }
            }
            .helpBrandCard()

            Text("请勿在公开议题中粘贴密钥、服务器地址或个人数据。")
                .font(.caption)
                .foregroundStyle(Palette.inkSecondary)
                .padding(.top, OneDayMetrics.spacingS)
        }
    }

    private func helpGroupTitle(_ title: String) -> some View {
        Text(L10n.string(title))
            .font(.footnote.weight(.semibold))
            .foregroundStyle(WelcomeStory.sunDisk.opacity(0.85))
            .padding(.top, OneDayMetrics.spacingXL)
            .padding(.bottom, OneDayMetrics.spacingS)
    }

    private func helpRow(
        systemImage: String, title: String, detail: String
    ) -> some View {
        HStack(alignment: .top, spacing: OneDayMetrics.spacingM) {
            Image(systemName: systemImage)
                .font(.system(size: FrameworkIcon.fileGlyphSize))
                .foregroundStyle(WelcomeStory.sunDisk)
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

private struct HelpBrandCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .background(
                colorScheme == .dark
                    ? Palette.surface.opacity(0.68)
                    : Color(red: 0.980, green: 0.925, blue: 0.910).opacity(0.55),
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
                    Color(red: 0.769, green: 0.361, blue: 0.149)
                        .opacity(colorScheme == .dark ? 0.24 : 0.12),
                    lineWidth: 1
                )
            }
    }
}

private extension View {
    /// 帮助页信息卡：浅色暖底 + 深色高对比表面 + 日轮轻描边
    func helpBrandCard() -> some View {
        modifier(HelpBrandCardModifier())
    }
}
