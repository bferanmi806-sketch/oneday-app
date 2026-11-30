import OneDayCore
import OneDayDesign
import PhotosUI
import SwiftUI

/// 身份写穿失败的人话出口（§253 编辑器共用）：
/// IdentityBridgeError 的 failed 文案已过 §232 安全
/// 门、原样呈现；无钥/未授权/未知错误落编辑器侧通
/// 用人话，不露任何内部细节
private func identityWriteErrorText(_ error: Error) -> String {
    switch error as? IdentityBridgeError {
    case .noKey:
        return L10n.string("还没连上服务器，先完成连接再试。")
    case .unauthorized:
        return L10n.string("登录已失效，重新登录后再试。")
    case .bridgeMissing:
        return L10n.string("身份桥还没开通，本机形象已保存。")
    case .failed(let message):
        return message
    case nil:
        return L10n.string("保存失败，再试一次。")
    }
}

/// 更换虚拟形象（对齐 Poki 衣橱）：
/// 顶部大预览（随任务态可动）+ 装扮 / 头饰 / 服装分区 + 相册。
/// 仅一日伴同一 IP；无经典 SF 图标。
struct AgentAvatarEditorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var photoItem: PhotosPickerItem?
    @State private var isSaving = false
    @State private var errorText: String?
    @State private var wardrobeTab: AgentAvatarPreset.WardrobeCategory = .outfits
    /// 预览区演示动效：idle / working / waiting
    @State private var previewMotion: BotAvatarMotionState = .idle
    /// 点选即时预览（不等写穿回读）；nil＝跟商店真值
    @State private var previewPresetID: String?
    @State private var previewIsCustom = false

    private var store: AgentProfileStore { appState.agentProfileStore }

    private var tabPresets: [AgentAvatarPreset] {
        AgentAvatarPreset.presets(in: wardrobeTab)
    }

    private var currentGlowColor: Color {
        Color(red: 0.96, green: 0.90, blue: 0.82)
    }

    /// 大预览用的 preset：本地点选优先，保证换装立刻看到
    private var livePreviewPresetID: String? {
        if previewIsCustom { return nil }
        if let previewPresetID { return previewPresetID }
        return appState.agentCharacterPresetID
    }

    private var currentPresetTitle: String {
        if previewIsCustom {
            return L10n.string("自定义照片")
        }
        if let id = livePreviewPresetID {
            return "一日伴 · "
                + AgentAvatarPreset.resolve(id: id).displayName
        }
        switch store.currentAvatarSelection {
        case .preset(let id):
            return "一日伴 · "
                + AgentAvatarPreset.resolve(id: id).displayName
        case .custom:
            return L10n.string("自定义照片")
        case nil:
            return "一日伴 · "
                + AgentAvatarPreset.resolve(
                    id: AgentAvatarPreset.defaultID
                ).displayName
        }
    }

    private let gridColumns = Array(
        repeating: GridItem(.flexible(), spacing: OneDayMetrics.spacingSM),
        count: 4
    )

    var body: some View {
        NavigationStack {
            List {
                previewSection
                wardrobeTabSection
                characterGridSection
                photoPickerSection
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
            .scrollContentBackground(.hidden)
            .background(Palette.settingsBG)
            .navigationTitle("更换形象")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .disabled(isSaving)
                }
            }
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                Task { await loadPickedPhoto(item) }
            }
            .onAppear { syncPreviewFromStore() }
            .onChange(of: store.revision) { _, _ in
                // 写穿回读后对齐；若用户刚点过则以本地点选为准
                if previewPresetID == nil, !previewIsCustom {
                    syncPreviewFromStore()
                }
            }
        }
        .fullscreenPopBridge()
    }

    private func syncPreviewFromStore() {
        switch store.currentAvatarSelection {
        case .preset(let id):
            previewPresetID = id
            previewIsCustom = false
        case .custom:
            previewPresetID = nil
            previewIsCustom = true
        case nil:
            previewPresetID = AgentAvatarPreset.defaultID
            previewIsCustom = false
        }
    }

    // MARK: - 顶部大预览（OpenBot 风格：120pt 头像 + 柔和环境光晕）

    private var previewSection: some View {
        Section {
            VStack(spacing: OneDayMetrics.spacingSM) {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [currentGlowColor.opacity(0.32), .clear],
                                center: .center,
                                startRadius: 12,
                                endRadius: 96
                            )
                        )
                        .frame(width: 180, height: 180)

                    // 点选立刻换底板 + 连续微动（不等服务器）
                    AgentLiveAvatarView(
                        presetID: livePreviewPresetID,
                        fallback: appState.agentAvatarImage,
                        diameter: 132,
                        motion: previewMotion
                    )
                    .id(livePreviewPresetID ?? "custom")
                    .overlay {
                        Circle().stroke(.white.opacity(0.42), lineWidth: 1.5)
                    }
                    .shadow(color: currentGlowColor.opacity(0.28), radius: 18, y: 7)
                }

                VStack(spacing: 3) {
                    Text(currentPresetTitle)
                        .font(.headline)
                        .foregroundStyle(Palette.ink)
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.2), value: currentPresetTitle)
                    Text(appState.agentDisplayName)
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                    Text("点选下方装扮即可实时预览 · 头像一直轻动")
                        .font(.caption2)
                        .foregroundStyle(Palette.inkMuted)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, OneDayMetrics.spacingS)
            .listRowBackground(Color.clear)
        }
    }

    // MARK: - 衣橱分区（Poki：装扮 / 头饰 / 服装）

    private var wardrobeTabSection: some View {
        Section {
            Picker("衣橱", selection: $wardrobeTab) {
                ForEach(AgentAvatarPreset.WardrobeCategory.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .listRowInsets(OneDayMetrics.settingsRowInsets)
            .listRowBackground(Palette.surface)

            Picker("预览动效", selection: $previewMotion) {
                Text("待机").tag(BotAvatarMotionState.idle)
                Text("干活").tag(BotAvatarMotionState.working)
                Text("等待").tag(BotAvatarMotionState.waiting)
                Text("庆祝").tag(BotAvatarMotionState.milestone)
            }
            .pickerStyle(.segmented)
            .listRowInsets(OneDayMetrics.settingsRowInsets)
            .listRowBackground(Palette.surface)
        } header: {
            SettingsSectionHeader("一日伴衣橱")
        }
    }

    private var characterGridSection: some View {
        Section {
            LazyVGrid(columns: gridColumns, spacing: OneDayMetrics.spacingM) {
                ForEach(tabPresets) { preset in
                    presetGridCell(preset)
                }
            }
            .padding(.vertical, OneDayMetrics.spacingXS)
            .animation(.easeInOut(duration: 0.2), value: wardrobeTab)
        } header: {
            HStack {
                SettingsSectionHeader(wardrobeTab.title)
                Spacer()
                Button {
                    shuffleCharacter()
                } label: {
                    Label("随机", systemImage: "shuffle")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Palette.primary)
                }
                .buttonStyle(.plain)
                .disabled(isSaving || tabPresets.isEmpty)
            }
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    // MARK: - 相册选图

    private var photoPickerSection: some View {
        Section {
            PhotosPicker(
                selection: $photoItem,
                matching: .images,
                photoLibrary: .shared()
            ) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "photo.on.rectangle")
                    Text("从相册选择")
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    if store.currentAvatarSelection == .custom {
                        SettingsStatusPill(text: "使用中", tone: .healthy)
                    }
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
            }
            .disabled(isSaving)
            .accessibilityLabel(
                store.currentAvatarSelection == .custom
                    ? L10n.string("从相册选择") + "，"
                        + L10n.string("已选")
                    : L10n.string("从相册选择")
            )
            .accessibilityAddTraits(
                store.currentAvatarSelection == .custom
                    ? [.isSelected] : []
            )
            if isSaving {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    ProgressView()
                    Text("正在保存…")
                        .font(.rowSubtitle)
                        .foregroundStyle(Palette.inkSecondary)
                }
            }
            if let errorText {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(Palette.danger)
            }
        } footer: {
            Text("头像保存在你的服务器上，改一次，所有地方看到的都是新头像。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    @ViewBuilder
    private func presetGridCell(_ preset: AgentAvatarPreset) -> some View {
        // 选中环跟预览点选走，写穿中也不挡「看到换了」
        let selected = (previewPresetID == preset.id && !previewIsCustom)
            || (previewPresetID == nil
                && !previewIsCustom
                && store.currentAvatarSelection == .preset(id: preset.id))
        Button {
            Haptics.selection()
            selectPreset(preset)
        } label: {
            VStack(spacing: 6) {
                presetPreview(preset, diameter: 56)
                    .frame(width: 56, height: 56)
                    .clipShape(Circle())
                    .padding(3)
                    .overlay {
                        if selected {
                            Circle()
                                .stroke(Palette.primary, lineWidth: 2.5)
                        }
                    }
                Text(preset.displayName)
                    .font(.caption2.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Palette.primary : Palette.inkSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // 保存中仍可点选预览；写穿串行在 selectPreset 内处理
        .accessibilityLabel(
            selected
                ? preset.displayName + "，" + L10n.string("已选")
                : preset.displayName
        )
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    @ViewBuilder
    private func presetPreview(_ preset: AgentAvatarPreset, diameter: CGFloat) -> some View {
        if let assetName = preset.assetName {
            // 与大预览同口径：全身装进圆
            Image(assetName)
                .resizable()
                .scaledToFit()
                .padding(diameter * 0.06)
                .frame(width: diameter, height: diameter)
                .clipped()
        } else if let symbolName = preset.symbolName {
            AgentAvatarPresetDisc(
                symbolName: symbolName,
                tint: AgentProfileStore.presetTint(id: preset.id),
                diameter: diameter
            )
        } else {
            BotCharacterAvatarView(
                presetID: preset.id,
                diameter: diameter
            )
        }
    }

    private func shuffleCharacter() {
        let currentID: String?
        if case .preset(let id) = store.currentAvatarSelection {
            currentID = id
        } else {
            currentID = nil
        }
        let candidates = tabPresets.filter { $0.id != currentID }
        guard let next = candidates.randomElement() ?? tabPresets.first else { return }
        Haptics.selection()
        selectPreset(next)
    }

    private func selectPreset(_ preset: AgentAvatarPreset) {
        // 先改预览底板，再后台写穿——点一下就动起来
        previewPresetID = preset.id
        previewIsCustom = false
        previewMotion = .idle
        guard store.currentAvatarSelection
                != .preset(id: preset.id) else { return }
        isSaving = true
        errorText = nil
        Task {
            do {
                try await appState.selectAvatarPreset(id: preset.id)
            } catch {
                errorText = identityWriteErrorText(error)
            }
            isSaving = false
        }
    }

    private func loadPickedPhoto(_ item: PhotosPickerItem) async {
        errorText = nil
        guard let data = try? await item.loadTransferable(
            type: Data.self
        ) else {
            errorText = L10n.string("这张图读不出来，换一张试试。")
            photoItem = nil
            return
        }
        previewIsCustom = true
        previewPresetID = nil
        isSaving = true
        do {
            try await appState.setCustomAvatar(imageData: data)
        } catch {
            errorText = identityWriteErrorText(error)
        }
        isSaving = false
        photoItem = nil
    }
}

/// 编辑名称（0.36.22 立、§253 改写穿）：改的就是服
/// 务器上的身份名本身——经桥写口写穿（服务端复校、
/// 带备份与留痕），成功后全 App 以回读刷新。旧「本
/// 机显示名覆盖＋恢复自动」整套退役：名字只有一份、
/// 没有第二层。校验与服务端同口径（Core AgentName-
/// Edit：≤20 字、无句读、非结构词），不合口径不许
/// 保存并明示原因，不静默截断用户输入。
struct AgentNameEditorView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var draft: String
    @State private var isSaving = false
    @State private var errorText: String?

    init(initialName: String) {
        _draft = State(initialValue: initialName)
    }

    /// 净化后的可存名（与服务端校验同口径）；nil＝
    /// 不合口径（空/超长/带句读/结构词），不许保存
    private var sanitizedName: String? {
        AgentNameEdit.sanitizedRename(draft)
    }

    /// 与现行名相同：保存即关闭、不发无谓写穿
    private var isUnchanged: Bool {
        sanitizedName != nil
            && sanitizedName == appState.identityName
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("名称", text: $draft)
                        .autocorrectionDisabled()
                        .disabled(isSaving)
                } footer: {
                    if sanitizedName == nil {
                        Text("名字不能为空，最多 20 个字，且不能带标点。")
                            .foregroundStyle(Palette.danger)
                    } else {
                        Text("改名会直接改服务器上的身份名，所有地方看到的都会跟着变。")
                    }
                }
                if isSaving {
                    Section {
                        HStack(spacing: OneDayMetrics.spacingSM) {
                            ProgressView()
                            Text("正在保存…")
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                }
                if let errorText {
                    Section {
                        Text(errorText)
                            .font(.caption)
                            .foregroundStyle(Palette.danger)
                    }
                }
            }
            .navigationTitle("编辑名称")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(
                            sanitizedName == nil || isSaving
                        )
                }
            }
        }
        .fullscreenPopBridge()
    }

    private func save() {
        guard let name = sanitizedName else { return }
        if isUnchanged {
            dismiss()
            return
        }
        isSaving = true
        errorText = nil
        Task {
            do {
                try await appState.renameAgent(to: name)
                dismiss()
            } catch {
                errorText = identityWriteErrorText(error)
            }
            isSaving = false
        }
    }
}
