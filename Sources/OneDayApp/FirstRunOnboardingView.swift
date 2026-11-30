import OneDayCore
import OneDayDesign
import SwiftUI

/// 首次登录渐进式激活漏斗（大厂 Model-First + Permission Priming + Speculative Pre-warming）：
/// 1. 第 1 步前置模型配置与连通实测：
///    - 自动识别用户在网页端已配置好的服务商与默认模型，已通即可直接沿用；
///    - 在引导页新增服务商后，**无条件切换为默认模型**并立刻实测新模型（彻底告别旧默认模型残留）；
/// 2. 第 2–6 步逐项权限预热（日历 → 待办提醒 → 位置 → 照片 → 通知），随时可跳过；
/// 3. 收尾阶段在 1.5–5s 柔和过渡中后台预生成「初次见面」开场白，进聊天框 0ms 秒出（超时则无缝回落流式）。
struct FirstRunOnboardingView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    let onFinish: (_ shouldLaunchFirstWowChat: Bool) -> Void

    @State private var machine = FirstRunOnboardingMachine()
    @State private var permissionStates: [DeviceSourceID: DevicePermissionState] = [:]
    @State private var isRequestingPermission = false
    /// 刚授权成功时的瞬时绿色对勾庆祝态
    @State private var justGrantedStep: FirstRunStep?
    /// 英雄徽章弹跳触发计数
    @State private var heroBounceTick = 0
    /// 柔和呼吸光晕开关
    @State private var haloBreathing = false
    /// 步进方向（控制非对称滑入/滑出方向）
    @State private var isMovingBackward = false

    // 模型配置与探活状态
    @State private var modelStore = ModelManagementStore()
    @State private var showProviderEditor = false
    @State private var isTestingModel = false
    @State private var hasAutoProbedModel = false
    @State private var modelTestOutcome: ProviderConnectionOutcome?
    @State private var modelVerifiedOK = false

    // 收尾后台预生成状态（Speculative Pre-warming）
    @State private var isPreparingFirstWow = false
    @State private var preparingHintText = "正在为你整理今天的安排…"

    private static let brandAccent = Color(red: 0.769, green: 0.361, blue: 0.149)
    private static let emeraldAccent = Color(hex: 0x248A3D)

    private var agentName: String {
        let name = appState.agentDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "软圆" : name
    }

    private var hasConfiguredModels: Bool {
        !appState.availableModels.isEmpty
            || modelStore.userProviders.contains(where: { !$0.models.isEmpty })
            || (modelStore.defaultAssignment?.model?.isEmpty == false)
            || (modelStore.currentModel?.isEmpty == false)
    }

    /// 检测是否已经同步了用户在网页端/服务端配置好的模型
    private var syncedProviderTitle: String? {
        switch modelStore.defaultAssignment?.owner {
        case .named(let name):
            return name
        case .other(let slug) where slug != "auto":
            return slug
        default:
            return modelStore.userProviders.first?.name
        }
    }

    private var activeModelDisplayName: String? {
        if let model = modelStore.defaultAssignment?.model, !model.isEmpty {
            return model
        }
        if let model = modelStore.currentModel, !model.isEmpty {
            return model
        }
        if let firstProviderModel = modelStore.userProviders.last?.models.first {
            return firstProviderModel
        }
        return appState.availableModels.first
    }

    var body: some View {
        Group {
            if isPreparingFirstWow {
                preparingFirstWowView
                    .transition(.opacity.combined(with: .scale(scale: 0.97)))
            } else {
                VStack(spacing: 0) {
                    topProgressHeader
                        .padding(.top, OneDayMetrics.spacingXS)

                    ScrollView {
                        VStack(spacing: OneDayMetrics.spacingL) {
                            if machine.currentStep.isPermissionStep {
                                permissionStepContent(machine.currentStep)
                                    .id(machine.currentStep.id)
                                    .transition(stepTransition)
                            } else {
                                modelSetupStepContent
                                    .id(FirstRunStep.modelSetup.id)
                                    .transition(stepTransition)
                            }
                        }
                        .padding(.top, OneDayMetrics.spacingL)
                        .padding(.bottom, OneDayMetrics.spacingXL)
                    }
                    .scrollIndicators(.hidden)

                    bottomActionDock
                        .padding(.top, OneDayMetrics.spacingS)
                        .padding(.bottom, OneDayMetrics.spacingL)
                }
            }
        }
        .animation(
            MotionTokens.resolved(MotionTokens.liquidSpring, reduceMotion: reduceMotion),
            value: machine.currentIndex
        )
        .animation(
            MotionTokens.resolved(MotionTokens.liquidSpring, reduceMotion: reduceMotion),
            value: isPreparingFirstWow
        )
        .onAppear {
            if !reduceMotion {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    haloBreathing = true
                }
            }
        }
        .task {
            await refreshAllPermissionStates()
            await modelStore.load(appState: appState)
            if machine.currentStep == .modelSetup, !hasAutoProbedModel {
                hasAutoProbedModel = true
                if hasConfiguredModels {
                    await runLiveModelTest(silentHaptics: true)
                }
            }
        }
        .onChange(of: machine.currentStep) { _, _ in
            heroBounceTick += 1
        }
        .sheet(isPresented: $showProviderEditor) {
            ProviderEditorView(store: modelStore) { added in
                guard added else { return }
                Task {
                    let beforeNames = Set(modelStore.userProviders.map(\.name))
                    await modelStore.load(appState: appState, forceCatalog: true)
                    // 无条件将用户刚刚新配置的服务商首模型设为全局默认（彻底覆盖旧 auto/默认模型）
                    let targetProvider = modelStore.userProviders.first(where: { !beforeNames.contains($0.name) })
                        ?? modelStore.userProviders.last
                    if let newest = targetProvider,
                       let firstModel = newest.models.first {
                        await modelStore.setDefaultModel(
                            provider: newest,
                            model: firstModel,
                            appState: appState
                        )
                    }
                    await runLiveModelTest(silentHaptics: false)
                }
            }
        }
    }

    // MARK: - 收尾后台预热过渡页（吃掉大模型首字延迟，进聊天即刻秒出）

    private var preparingFirstWowView: some View {
        VStack(spacing: OneDayMetrics.spacingL) {
            Spacer(minLength: 32)

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Self.brandAccent.opacity(colorScheme == .dark ? 0.26 : 0.20),
                                Color.clear,
                            ],
                            center: .center,
                            startRadius: 10,
                            endRadius: 96
                        )
                    )
                    .frame(width: 196, height: 196)
                    .scaleEffect(haloBreathing && !reduceMotion ? 1.08 : 0.94)
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeInOut(duration: 1.8).repeatForever(autoreverses: true),
                        value: haloBreathing
                    )
                    .accessibilityHidden(true)

                Image("YiribanOnboardWave")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 112, height: 112)
                    .offset(y: haloBreathing && !reduceMotion ? -6 : 0)
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeInOut(duration: 1.8).repeatForever(autoreverses: true),
                        value: haloBreathing
                    )
                    .accessibilityLabel(agentName)
            }
            .frame(height: 176)

            VStack(spacing: 8) {
                Text("\(agentName) 正在准备见面礼")
                    .font(.title2.weight(.bold))
                    .tracking(-0.3)
                    .foregroundStyle(Palette.ink)
                Text(preparingHintText)
                    .font(.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .contentTransition(.numericText())
            }

            ProgressView()
                .tint(Self.brandAccent)
                .padding(.top, 4)

            Spacer(minLength: 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 顶部：返回 + 步数 + 分段胶囊进度条

    private var topProgressHeader: some View {
        VStack(spacing: OneDayMetrics.spacingS) {
            HStack(spacing: OneDayMetrics.spacingS) {
                if machine.currentIndex > 0 {
                    Button {
                        Haptics.light()
                        isMovingBackward = true
                        machine.goBack()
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
                    .buttonStyle(.odPressable)
                    .accessibilityLabel(L10n.string("上一步"))
                } else {
                    Color.clear
                        .frame(
                            width: OneDayMetrics.minTapTarget,
                            height: OneDayMetrics.minTapTarget
                        )
                }

                Spacer(minLength: 0)

                Text(L10n.format(
                    "第 %lld 步 · 共 %lld 步",
                    Int64(machine.currentIndex + 1),
                    Int64(machine.steps.count)
                ))
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(Palette.inkSecondary)

                Spacer(minLength: 0)

                if machine.currentStep.isPermissionStep {
                    Button {
                        Haptics.selection()
                        Task { await finishWithPrewarm() }
                    } label: {
                        Text("跳过权限")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(minHeight: OneDayMetrics.minTapTarget)
                    }
                    .buttonStyle(.odPressable)
                } else {
                    Color.clear
                        .frame(
                            width: OneDayMetrics.minTapTarget,
                            height: OneDayMetrics.minTapTarget
                        )
                }
            }

            // 分段胶囊进度条
            HStack(spacing: 6) {
                ForEach(Array(machine.steps.enumerated()), id: \.element.id) { idx, _ in
                    let isCompleted = idx < machine.currentIndex
                    let isCurrent = idx == machine.currentIndex
                    Capsule(style: .continuous)
                        .fill(
                            isCompleted || isCurrent
                                ? Self.brandAccent.opacity(isCurrent ? 1.0 : 0.55)
                                : Palette.ink.opacity(colorScheme == .dark ? 0.14 : 0.08)
                        )
                        .frame(height: isCurrent ? 5.5 : 4.5)
                        .animation(
                            MotionTokens.resolved(
                                .spring(response: 0.36, dampingFraction: 0.82),
                                reduceMotion: reduceMotion
                            ),
                            value: machine.currentIndex
                        )
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.format("引导进度 %@", machine.stepCounterText))
        }
    }

    // MARK: - 权限预热单步页（第 2–6 步）

    private func permissionStepContent(_ step: FirstRunStep) -> some View {
        let state = currentPermissionState(for: step)
        let showingGrantedCelebration = (justGrantedStep == step) || state.isUsable

        return VStack(spacing: OneDayMetrics.spacingL) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                (showingGrantedCelebration ? Color(hex: 0x34C759) : Self.brandAccent)
                                    .opacity(colorScheme == .dark ? 0.24 : 0.18),
                                Color.clear,
                            ],
                            center: .center,
                            startRadius: 8,
                            endRadius: 68
                        )
                    )
                    .frame(width: 136, height: 136)
                    .scaleEffect(haloBreathing && !reduceMotion ? 1.08 : 0.96)
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeInOut(duration: 2.6).repeatForever(autoreverses: true),
                        value: haloBreathing
                    )
                    .accessibilityHidden(true)

                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(
                            Palette.surface.opacity(colorScheme == .dark ? 0.85 : 0.96)
                        )
                        .frame(width: 78, height: 78)
                        .shadow(
                            color: (showingGrantedCelebration ? Color(hex: 0x34C759) : Self.brandAccent)
                                .opacity(colorScheme == .dark ? 0.18 : 0.14),
                            radius: 16,
                            y: 6
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .strokeBorder(
                                    (showingGrantedCelebration ? Color(hex: 0x34C759) : Self.brandAccent)
                                        .opacity(0.22),
                                    lineWidth: 1
                                )
                        }

                    Image(systemName: showingGrantedCelebration ? "checkmark" : step.symbol)
                        .font(.system(size: 30, weight: showingGrantedCelebration ? .semibold : .regular))
                        .foregroundStyle(showingGrantedCelebration ? Self.emeraldAccent : Self.brandAccent)
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.bounce, value: heroBounceTick)
                }
            }
            .frame(height: 122)

            VStack(spacing: OneDayMetrics.spacingS) {
                HStack(spacing: 8) {
                    Text(step.title())
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Self.brandAccent)
                    permissionStatusPill(state, celebrated: justGrantedStep == step)
                }

                Text(step.headline(agentName: agentName))
                    .font(.title2.weight(.bold))
                    .tracking(-0.4)
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Text(step.detail())
                    .font(.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, OneDayMetrics.spacingS)
            }

            VStack(spacing: 0) {
                let benefits = step.benefits()
                ForEach(Array(benefits.enumerated()), id: \.offset) { index, item in
                    if index > 0 {
                        GroupDivider()
                    }
                    HStack(alignment: .top, spacing: OneDayMetrics.spacingM) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 16, weight: .regular))
                            .foregroundStyle(Self.brandAccent)
                            .frame(width: 26, height: 26)
                            .background(
                                Self.brandAccent.opacity(colorScheme == .dark ? 0.16 : 0.09),
                                in: Circle()
                            )
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title)
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(Palette.ink)
                            Text(item.detail)
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, OneDayMetrics.spacingM)
                    .padding(.vertical, 14)
                }
            }
            .background(
                Palette.surface.opacity(colorScheme == .dark ? 0.72 : 0.94),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 0.75)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func permissionStatusPill(_ state: DevicePermissionState, celebrated: Bool) -> some View {
        if celebrated || state.isUsable {
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11))
                Text(celebrated ? "已开启，记住了" : "已开启")
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(Self.emeraldAccent)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color(hex: 0x34C759).opacity(0.14), in: Capsule())
            .transition(.scale.combined(with: .opacity))
        } else if state == .denied || state == .restricted {
            Text("系统未开启")
                .font(.caption2.weight(.medium))
                .foregroundStyle(Palette.inkSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Palette.ink.opacity(0.06), in: Capsule())
        }
    }

    // MARK: - 第 1 步：模型配置与连通性实测（State-Aware 自动同步网页端配置）

    private var modelSetupStepContent: some View {
        VStack(spacing: OneDayMetrics.spacingL) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                (modelVerifiedOK ? Color(hex: 0x34C759) : Self.brandAccent)
                                    .opacity(colorScheme == .dark ? 0.24 : 0.18),
                                Color.clear,
                            ],
                            center: .center,
                            startRadius: 8,
                            endRadius: 68
                        )
                    )
                    .frame(width: 136, height: 136)
                    .scaleEffect(haloBreathing && !reduceMotion ? 1.08 : 0.96)
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeInOut(duration: 2.6).repeatForever(autoreverses: true),
                        value: haloBreathing
                    )
                    .accessibilityHidden(true)

                ZStack {
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(Palette.surface.opacity(colorScheme == .dark ? 0.85 : 0.96))
                        .frame(width: 78, height: 78)
                        .shadow(
                            color: (modelVerifiedOK ? Color(hex: 0x34C759) : Self.brandAccent)
                                .opacity(colorScheme == .dark ? 0.18 : 0.14),
                            radius: 16,
                            y: 6
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 24, style: .continuous)
                                .strokeBorder(
                                    (modelVerifiedOK ? Color(hex: 0x34C759) : Self.brandAccent)
                                        .opacity(0.22),
                                    lineWidth: 1
                                )
                        }

                    Image(systemName: modelVerifiedOK ? "checkmark.seal.fill" : "cpu")
                        .font(.system(size: 30, weight: .regular))
                        .foregroundStyle(modelVerifiedOK ? Self.emeraldAccent : Self.brandAccent)
                        .contentTransition(.symbolEffect(.replace))
                        .symbolEffect(.bounce, value: heroBounceTick)
                }
            }
            .frame(height: 122)

            VStack(spacing: OneDayMetrics.spacingS) {
                Text("第 1 步 · 大脑模型")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Self.brandAccent)

                Text(FirstRunStep.modelSetup.headline(agentName: agentName))
                    .font(.title2.weight(.bold))
                    .tracking(-0.4)
                    .foregroundStyle(Palette.ink)
                    .multilineTextAlignment(.center)

                Text("如果已在网页端配好模型会自动沿用；也可以现在添加自己的服务商，新配好会自动设为默认。")
                    .font(.callout)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .padding(.horizontal, OneDayMetrics.spacingS)
            }

            // 模型状态与实测卡
            VStack(alignment: .leading, spacing: OneDayMetrics.spacingM) {
                HStack(spacing: OneDayMetrics.spacingS) {
                    Image(
                        systemName: modelVerifiedOK
                            ? "checkmark.circle.fill"
                            : (hasConfiguredModels ? "sparkles" : "exclamationmark.circle")
                    )
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(
                        modelVerifiedOK
                            ? Self.emeraldAccent
                            : (hasConfiguredModels ? Self.brandAccent : Palette.inkSecondary)
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(
                            modelVerifiedOK
                                ? "已同步服务端模型 · 连接畅通"
                                : (hasConfiguredModels ? "已检测到服务端模型" : "尚未配置对话模型")
                        )
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Palette.ink)

                        if let activeModelDisplayName {
                            let prefix = syncedProviderTitle.map { "\($0) · " } ?? ""
                            Text("\(prefix)\(activeModelDisplayName)")
                                .font(.footnote.monospaced())
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                        } else {
                            Text("添加一家 OpenAI 兼容服务商并填好 API Key 即可。")
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if modelStore.isLoading || isTestingModel {
                        ProgressView().controlSize(.small)
                    }
                }

                if let outcome = modelTestOutcome {
                    GroupDivider()
                    HStack(alignment: .top, spacing: OneDayMetrics.spacingS) {
                        Image(systemName: modelVerifiedOK ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(modelVerifiedOK ? Self.emeraldAccent : Palette.danger)
                            .padding(.top, 1)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(outcome.headline())
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Palette.ink)
                            if let advice = outcome.advice(), !advice.isEmpty {
                                Text(advice)
                                    .font(.caption)
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                        }
                    }
                }

                GroupDivider()

                HStack(spacing: OneDayMetrics.spacingS) {
                    Button {
                        Haptics.selection()
                        showProviderEditor = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle")
                                .font(.system(size: 14, weight: .medium))
                            Text(hasConfiguredModels ? "更换 / 添加服务商" : "配置服务商与密钥")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(Self.brandAccent)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: OneDayMetrics.minTapTarget)
                        .background(
                            Self.brandAccent.opacity(colorScheme == .dark ? 0.16 : 0.10),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                    }
                    .buttonStyle(.odPressable)

                    if hasConfiguredModels {
                        Button {
                            Haptics.selection()
                            Task { await runLiveModelTest(silentHaptics: false) }
                        } label: {
                            HStack(spacing: 6) {
                                if isTestingModel {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "bolt.horizontal")
                                        .font(.system(size: 14, weight: .medium))
                                }
                                Text(isTestingModel ? "测通中…" : "重新测试")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .foregroundStyle(Palette.ink)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: OneDayMetrics.minTapTarget)
                            .background(
                                Palette.ink.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                            )
                        }
                        .disabled(isTestingModel)
                        .buttonStyle(.odPressable)
                    }
                }
            }
            .padding(OneDayMetrics.spacingM)
            .background(
                Palette.surface.opacity(colorScheme == .dark ? 0.72 : 0.94),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 0.75)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 底部主次操作区

    private var bottomActionDock: some View {
        VStack(spacing: OneDayMetrics.spacingXS) {
            if machine.currentStep.isPermissionStep {
                let step = machine.currentStep
                let state = currentPermissionState(for: step)
                Button {
                    Task { await handlePermissionPrimaryTap(for: step) }
                } label: {
                    HStack(spacing: 8) {
                        if isRequestingPermission {
                            ProgressView()
                                .tint(.white)
                                .controlSize(.small)
                        }
                        Text(
                            machine.isLastStep && state.isUsable
                                ? "完成设置，见见 \(agentName)"
                                : step.primaryButtonTitle(permissionState: state)
                        )
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: OneDayMetrics.primaryButtonHeight)
                    .background(
                        (state.isUsable ? Self.emeraldAccent : Self.brandAccent),
                        in: Capsule(style: .continuous)
                    )
                    .shadow(
                        color: (state.isUsable ? Self.emeraldAccent : Self.brandAccent).opacity(0.22),
                        radius: 10,
                        y: 4
                    )
                }
                .disabled(isRequestingPermission)
                .buttonStyle(.odPressable)

                if !state.isUsable && state != .denied && state != .restricted {
                    Button {
                        Haptics.selection()
                        advanceStep()
                    } label: {
                        Text(machine.isLastStep ? "跳过，直接见 \(agentName)" : "先跳过这一项")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: OneDayMetrics.minTapTarget)
                    }
                    .disabled(isRequestingPermission)
                    .buttonStyle(.odPressable)
                }
            } else {
                // 第 1 步（模型配置）主按钮：测通后直接推进到权限预热
                Button {
                    Task { await handleModelContinueTap() }
                } label: {
                    HStack(spacing: 8) {
                        if isTestingModel {
                            ProgressView()
                                .tint(.white)
                                .controlSize(.small)
                        }
                        Text(
                            hasConfiguredModels
                                ? (modelVerifiedOK ? "使用当前模型，下一步" : "测通并继续")
                                : "去配置模型"
                        )
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: OneDayMetrics.primaryButtonHeight)
                    .background(Self.brandAccent, in: Capsule(style: .continuous))
                    .shadow(
                        color: Self.brandAccent.opacity(0.24),
                        radius: 10,
                        y: 4
                    )
                }
                .disabled(isTestingModel)
                .buttonStyle(.odPressable)

                Button {
                    Haptics.selection()
                    advanceStep()
                } label: {
                    Text(hasConfiguredModels ? "暂不测试，先看权限" : "稍后再配，先看权限")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: OneDayMetrics.minTapTarget)
                }
                .disabled(isTestingModel)
                .buttonStyle(.odPressable)
            }
        }
    }

    // MARK: - 交互、测通与后台预热逻辑

    private var stepTransition: AnyTransition {
        if reduceMotion { return .opacity }
        let enterEdge: Edge = isMovingBackward ? .leading : .trailing
        let exitEdge: Edge = isMovingBackward ? .trailing : .leading
        return .asymmetric(
            insertion: .opacity
                .combined(with: .move(edge: enterEdge))
                .combined(with: .scale(scale: 0.97)),
            removal: .opacity
                .combined(with: .move(edge: exitEdge))
        )
    }

    private func currentPermissionState(for step: FirstRunStep) -> DevicePermissionState {
        guard let source = step.deviceSourceID else { return .notApplicable }
        return permissionStates[source] ?? .notDetermined
    }

    private func refreshAllPermissionStates() async {
        var states = DevicePermissions.currentStates()
        states[.notifications] = await NotificationPermissionGate.currentState()
        permissionStates = states
    }

    private func handlePermissionPrimaryTap(for step: FirstRunStep) async {
        guard !isRequestingPermission else { return }
        guard let source = step.deviceSourceID else {
            advanceStep()
            return
        }
        let before = currentPermissionState(for: step)
        if before == .notDetermined {
            Haptics.light()
            isRequestingPermission = true
            defer { isRequestingPermission = false }
            let after: DevicePermissionState
            if source == .notifications {
                after = await NotificationPermissionGate.requestAccess()
            } else {
                after = await DevicePermissions.requestAccess(for: source)
            }
            permissionStates[source] = after
            if after.isUsable {
                Haptics.success()
                withAnimation(MotionTokens.resolved(.snappy(duration: 0.25), reduceMotion: reduceMotion)) {
                    justGrantedStep = step
                    heroBounceTick += 1
                }
                if !reduceMotion {
                    try? await Task.sleep(for: .milliseconds(420))
                }
                justGrantedStep = nil
            } else {
                Haptics.selection()
                if !reduceMotion {
                    try? await Task.sleep(for: .milliseconds(150))
                }
            }
            advanceStep()
        } else {
            Haptics.selection()
            advanceStep()
        }
    }

    private func advanceStep() {
        isMovingBackward = false
        if !machine.advance() {
            Task { await finishWithPrewarm() }
        }
    }

    /// 引导收尾：后台预生成「初次见面」开场白（吃掉模型首字延迟），
    /// 最多等待 5.5 秒——拿到完整回复立即 0ms 呈现，超时则平滑进页走流式生成。
    private func finishWithPrewarm() async {
        guard !isPreparingFirstWow else { return }
        guard hasConfiguredModels,
              let config = appState.config,
              let apiKey = appState.apiKey,
              let model = activeModelDisplayName, !model.isEmpty
        else {
            Haptics.success()
            onFinish(hasConfiguredModels)
            return
        }

        isPreparingFirstWow = true
        preparingHintText = "正在读取你刚授权的近期安排…"

        let prompt = await FirstWowContextBuilder.buildPrompt(agentName: agentName)
        preparingHintText = "\(agentName) 正在为你写第一句问候…"

        let prefetched = await prefetchFirstWowGreeting(
            config: config,
            apiKey: apiKey,
            model: model,
            prompt: prompt,
            timeoutSeconds: 5.5
        )
        if let prefetched, !prefetched.isEmpty {
            appState.router.pendingFirstWowPrefetchedReply = prefetched
        }
        Haptics.success()
        onFinish(true)
    }

    private func prefetchFirstWowGreeting(
        config: ServerConfig,
        apiKey: String,
        model: String,
        prompt: String,
        timeoutSeconds: Double
    ) async -> String? {
        let client = appState.client
        return await withTaskGroup(of: String?.self) { group in
            group.addTask {
                var buffer = ""
                let stream = client.chatStream(
                    config: config,
                    apiKey: apiKey,
                    model: model,
                    messages: [ChatMessage(role: "user", content: prompt)],
                    sessionID: nil
                )
                do {
                    for try await event in stream {
                        if Task.isCancelled { return nil }
                        if case .content(let delta) = event {
                            buffer.append(delta)
                        }
                    }
                    let trimmed = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                    return trimmed.isEmpty ? nil : trimmed
                } catch {
                    return nil
                }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(timeoutSeconds))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private func handleModelContinueTap() async {
        guard hasConfiguredModels else {
            Haptics.selection()
            showProviderEditor = true
            return
        }
        if modelVerifiedOK {
            Haptics.selection()
            advanceStep()
            return
        }
        await runLiveModelTest(silentHaptics: false)
        if modelVerifiedOK {
            if !reduceMotion {
                try? await Task.sleep(for: .milliseconds(280))
            }
            advanceStep()
        }
    }

    private func runLiveModelTest(silentHaptics: Bool) async {
        guard !isTestingModel else { return }
        isTestingModel = true
        defer { isTestingModel = false }

        let outcome: ProviderConnectionOutcome
        if case .named(let providerName) = modelStore.defaultAssignment?.owner,
           let entry = modelStore.userProviders.first(where: { $0.name == providerName }) {
            outcome = await modelStore.testConnection(entry: entry, appState: appState)
        } else if let newestProvider = modelStore.userProviders.last,
                  modelStore.defaultAssignment?.owner != .gateway {
            outcome = await modelStore.testConnection(entry: newestProvider, appState: appState)
        } else if !appState.availableModels.isEmpty {
            outcome = await modelStore.testMainEndpoint(appState: appState)
        } else if let firstUserProvider = modelStore.userProviders.first {
            outcome = await modelStore.testConnection(entry: firstUserProvider, appState: appState)
        } else {
            outcome = await modelStore.testMainEndpoint(appState: appState)
        }

        withAnimation(MotionTokens.resolved(.snappy(duration: 0.25), reduceMotion: reduceMotion)) {
            modelTestOutcome = outcome
            if case .connected = outcome {
                modelVerifiedOK = true
                heroBounceTick += 1
            } else {
                modelVerifiedOK = false
            }
        }
        if !silentHaptics {
            if modelVerifiedOK {
                Haptics.success()
            } else {
                Haptics.error()
            }
        }
    }
}
