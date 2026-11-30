import OneDayCore
import OneDayDesign
import SwiftUI

/// 首次登录渐进式引导流（Progressive Onboarding）：
/// 1. 权限预热（日历 → 待办提醒 → 位置 → 照片 → 通知），一步一进度，授权或拒绝均平滑推进；
/// 2. 模型配置与连通性实测（已配好自动亮绿灯可实测，未配好支持就地添加服务商并验证）；
/// 3. 完成后触发首聊惊艳流（自动新建「初次见面」旁聊）。
struct FirstRunOnboardingView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    let onFinish: (_ shouldLaunchFirstWowChat: Bool) -> Void

    @State private var machine = FirstRunOnboardingMachine()
    @State private var permissionStates: [DeviceSourceID: DevicePermissionState] = [:]
    @State private var isRequestingPermission = false

    // 模型配置与探活状态
    @State private var modelStore = ModelManagementStore()
    @State private var showProviderEditor = false
    @State private var isTestingModel = false
    @State private var modelTestOutcome: ProviderConnectionOutcome?
    @State private var modelVerifiedOK = false

    private static let brandAccent = Color(red: 0.769, green: 0.361, blue: 0.149)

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

    private var activeModelDisplayName: String? {
        if let model = modelStore.defaultAssignment?.model, !model.isEmpty {
            return model
        }
        if let model = modelStore.currentModel, !model.isEmpty {
            return model
        }
        if let firstGateway = appState.availableModels.first {
            return firstGateway
        }
        return modelStore.userProviders.first?.models.first
    }

    var body: some View {
        VStack(spacing: 0) {
            topProgressBar
                .padding(.top, OneDayMetrics.spacingS)

            ScrollView {
                VStack(alignment: .leading, spacing: OneDayMetrics.spacingL) {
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
                .padding(.top, OneDayMetrics.spacingXL)
                .padding(.bottom, OneDayMetrics.spacingXXL)
            }
            .scrollIndicators(.hidden)

            bottomActionDock
                .padding(.top, OneDayMetrics.spacingS)
                .padding(.bottom, OneDayMetrics.spacingM)
        }
        .animation(
            MotionTokens.resolved(MotionTokens.liquidSpring, reduceMotion: reduceMotion),
            value: machine.currentIndex
        )
        .task {
            await refreshAllPermissionStates()
            await modelStore.load(appState: appState)
        }
        .sheet(isPresented: $showProviderEditor) {
            ProviderEditorView(store: modelStore) { added in
                guard added else { return }
                Task {
                    await modelStore.load(appState: appState, forceCatalog: true)
                    // 新添加服务商后，如果尚无默认模型，自动把第一条模型设为默认并立即测通
                    if modelStore.defaultAssignment?.model == nil,
                       let newest = modelStore.userProviders.last,
                       let firstModel = newest.models.first {
                        await modelStore.setDefaultModel(
                            provider: newest,
                            model: firstModel,
                            appState: appState
                        )
                    }
                    await runLiveModelTest()
                }
            }
        }
    }

    // MARK: - 顶部线性进度条

    private var topProgressBar: some View {
        VStack(spacing: OneDayMetrics.spacingS) {
            HStack(spacing: OneDayMetrics.spacingS) {
                if machine.currentIndex > 0 {
                    Button {
                        Haptics.light()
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

                Text(machine.stepCounterText)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(Palette.inkSecondary)

                Spacer(minLength: 0)

                if machine.currentStep.isPermissionStep {
                    Button {
                        Haptics.light()
                        machine.skipToModelSetup()
                    } label: {
                        Text("跳过权限")
                            .font(.callout.weight(.medium))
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

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous)
                        .fill(Palette.ink.opacity(0.08))
                    Capsule(style: .continuous)
                        .fill(Self.brandAccent)
                        .frame(width: max(12, geo.size.width * machine.progress))
                }
            }
            .frame(height: 5)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.format("引导进度 %@", machine.stepCounterText))
        }
    }

    // MARK: - 权限预热单步页（一步一卡，授权/拒绝均推进）

    private func permissionStepContent(_ step: FirstRunStep) -> some View {
        let state = currentPermissionState(for: step)
        return VStack(alignment: .leading, spacing: OneDayMetrics.spacingL) {
            HStack(spacing: OneDayMetrics.spacingM) {
                Image(systemName: step.symbol)
                    .font(.system(size: 26, weight: .regular))
                    .foregroundStyle(Self.brandAccent)
                    .frame(width: 58, height: 58)
                    .background(
                        Self.brandAccent.opacity(colorScheme == .dark ? 0.18 : 0.10),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(step.title())
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Self.brandAccent)
                        permissionStatusPill(state)
                    }
                    Text(step.headline(agentName: agentName))
                        .font(.title2.weight(.bold))
                        .tracking(-0.3)
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Text(step.detail())
                .font(.callout)
                .foregroundStyle(Palette.inkSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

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
                            .frame(width: 24, alignment: .center)
                            .padding(.top, 2)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title)
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(Palette.ink)
                            Text(item.detail)
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(OneDayMetrics.spacingM)
                }
            }
            .background(
                Palette.surface.opacity(colorScheme == .dark ? 0.65 : 0.92),
                in: RoundedRectangle(cornerRadius: OneDayMetrics.fieldCorner, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: OneDayMetrics.fieldCorner, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 0.75)
            }
        }
    }

    @ViewBuilder
    private func permissionStatusPill(_ state: DevicePermissionState) -> some View {
        if state.isUsable {
            Text("已开启")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color(hex: 0x248A3D))
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Color(hex: 0x34C759).opacity(0.14), in: Capsule())
        } else if state == .denied || state == .restricted {
            Text("系统未开启")
                .font(.caption2.weight(.medium))
                .foregroundStyle(Palette.inkSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Palette.ink.opacity(0.06), in: Capsule())
        }
    }

    // MARK: - 模型配置与连通性实测步

    private var modelSetupStepContent: some View {
        VStack(alignment: .leading, spacing: OneDayMetrics.spacingL) {
            HStack(spacing: OneDayMetrics.spacingM) {
                Image(systemName: "cpu")
                    .font(.system(size: 26, weight: .regular))
                    .foregroundStyle(Self.brandAccent)
                    .frame(width: 58, height: 58)
                    .background(
                        Self.brandAccent.opacity(colorScheme == .dark ? 0.18 : 0.10),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text("最后一步")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Self.brandAccent)
                    Text(FirstRunStep.modelSetup.headline(agentName: agentName))
                        .font(.title2.weight(.bold))
                        .tracking(-0.3)
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Text(FirstRunStep.modelSetup.detail())
                .font(.callout)
                .foregroundStyle(Palette.inkSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            // 当前模型状态卡
            VStack(alignment: .leading, spacing: OneDayMetrics.spacingM) {
                HStack(spacing: OneDayMetrics.spacingS) {
                    Image(
                        systemName: hasConfiguredModels
                            ? (modelVerifiedOK ? "checkmark.seal.fill" : "sparkles")
                            : "exclamationmark.circle"
                    )
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(
                        modelVerifiedOK
                            ? Color(hex: 0x34C759)
                            : (hasConfiguredModels ? Self.brandAccent : Palette.inkSecondary)
                    )

                    VStack(alignment: .leading, spacing: 2) {
                        Text(hasConfiguredModels ? "已检测到可用模型" : "尚未配置对话模型")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                        if let activeModelDisplayName {
                            Text(activeModelDisplayName)
                                .font(.footnote.monospaced())
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                        } else {
                            Text("添加一家 OpenAI 兼容服务商并填好 API Key 即可开始对话。")
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if modelStore.isLoading {
                        ProgressView().controlSize(.small)
                    }
                }

                if let outcome = modelTestOutcome {
                    GroupDivider()
                    HStack(alignment: .top, spacing: OneDayMetrics.spacingS) {
                        Image(systemName: modelVerifiedOK ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(modelVerifiedOK ? Color(hex: 0x34C759) : Palette.danger)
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
                        showProviderEditor = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus.circle")
                                .font(.system(size: 14, weight: .medium))
                            Text(hasConfiguredModels ? "添加服务商" : "配置服务商与密钥")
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
                            Task { await runLiveModelTest() }
                        } label: {
                            HStack(spacing: 6) {
                                if isTestingModel {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "bolt.horizontal")
                                        .font(.system(size: 14, weight: .medium))
                                }
                                Text(isTestingModel ? "测试中…" : "测试连接")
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
                Palette.surface.opacity(colorScheme == .dark ? 0.65 : 0.92),
                in: RoundedRectangle(cornerRadius: OneDayMetrics.fieldCorner, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: OneDayMetrics.fieldCorner, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 0.75)
            }

            HStack(alignment: .top, spacing: OneDayMetrics.spacingS) {
                Image(systemName: "sparkles")
                    .font(.system(size: 14))
                    .foregroundStyle(Self.brandAccent)
                    .padding(.top, 2)
                Text("完成后会自动新建一条「初次见面」对话，由 \(agentName) 结合你刚才授权的信息跟你打招呼，并引导你自定义称呼。")
                    .font(.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineSpacing(2)
            }
            .padding(OneDayMetrics.spacingM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Self.brandAccent.opacity(colorScheme == .dark ? 0.10 : 0.06),
                in: RoundedRectangle(cornerRadius: OneDayMetrics.fieldCorner, style: .continuous)
            )
        }
    }

    // MARK: - 底部主次操作区

    private var bottomActionDock: some View {
        VStack(spacing: OneDayMetrics.spacingS) {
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
                        Text(step.primaryButtonTitle(permissionState: state))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Color.white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: OneDayMetrics.primaryButtonHeight)
                    .background(Self.brandAccent, in: Capsule(style: .continuous))
                }
                .disabled(isRequestingPermission)
                .buttonStyle(.odPressable)

                if !state.isUsable && state != .denied && state != .restricted {
                    Button {
                        Haptics.light()
                        advanceStep()
                    } label: {
                        Text("先跳过这一项")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: OneDayMetrics.minTapTarget)
                    }
                    .disabled(isRequestingPermission)
                    .buttonStyle(.odPressable)
                }
            } else {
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
                                ? (modelVerifiedOK ? "进入聊天，认识 \(agentName)" : "测试并进入聊天")
                                : "先配置模型"
                        )
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.white)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: OneDayMetrics.primaryButtonHeight)
                    .background(Self.brandAccent, in: Capsule(style: .continuous))
                }
                .disabled(isTestingModel)
                .buttonStyle(.odPressable)

                Button {
                    Haptics.light()
                    onFinish(hasConfiguredModels)
                } label: {
                    Text(hasConfiguredModels ? "直接进入聊天" : "稍后再配，先逛逛")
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

    // MARK: - 交互逻辑

    private var stepTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .move(edge: .trailing)),
            removal: .opacity.combined(with: .move(edge: .leading))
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
            } else {
                Haptics.light()
            }
            // 给用户一个极短暂的落定感再平滑推进下一步
            if !reduceMotion {
                try? await Task.sleep(for: .milliseconds(220))
            }
            advanceStep()
        } else {
            Haptics.selection()
            advanceStep()
        }
    }

    private func advanceStep() {
        if !machine.advance() {
            onFinish(hasConfiguredModels)
        }
    }

    private func handleModelContinueTap() async {
        guard hasConfiguredModels else {
            showProviderEditor = true
            return
        }
        if modelVerifiedOK {
            Haptics.success()
            onFinish(true)
            return
        }
        await runLiveModelTest()
        if modelVerifiedOK {
            if !reduceMotion {
                try? await Task.sleep(for: .milliseconds(320))
            }
            onFinish(true)
        }
    }

    private func runLiveModelTest() async {
        guard !isTestingModel else { return }
        isTestingModel = true
        defer { isTestingModel = false }

        let outcome: ProviderConnectionOutcome
        if case .named(let providerName) = modelStore.defaultAssignment?.owner,
           let entry = modelStore.userProviders.first(where: { $0.name == providerName }) {
            outcome = await modelStore.testConnection(entry: entry, appState: appState)
        } else if !appState.availableModels.isEmpty {
            outcome = await modelStore.testMainEndpoint(appState: appState)
        } else if let firstUserProvider = modelStore.userProviders.first {
            outcome = await modelStore.testConnection(entry: firstUserProvider, appState: appState)
        } else {
            outcome = await modelStore.testMainEndpoint(appState: appState)
        }

        modelTestOutcome = outcome
        if case .connected = outcome {
            modelVerifiedOK = true
            Haptics.success()
        } else {
            modelVerifiedOK = false
            Haptics.error()
        }
    }
}
