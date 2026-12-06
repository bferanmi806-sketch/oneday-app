import OneDayDesign
import OneDayCore
import SwiftUI

/// 模型与服务商（§119 两块骨架＋§151 管理面重构，
/// 报告 hermes-studio-model-picker-20261111.md 的
/// B3/B5/B6；用户 2026-11-11 批准按报告全做）：
/// 本页改系统 List 三段——①「默认」只有一行（模型
/// 的唯一语义＝新对话起点，作用域在段下写全，B3）；
/// ②「服务商」一家一行（名＋计数＋默认徽标，徽标
/// 全页只用「默认」一种说法），点进详情页再展开清
/// 单与动作；③「辅助模型」一行入口，预设降为其下
/// 一行入口（B5）。卡面信息定额：部署说明与「渠道」
/// 行话段撤出用户面（渠道读面 store.channelsFace
/// 本体保留、仅视图段退场，留合并合裁）。设默认点
/// 即生效、不再弹窗（B6）；弹窗只留删除服务商与刷
/// 新清单有移除项两类不可逆事。模型清单呈现走
/// Core ModelListGovernance（搜索＋超 40 折叠）。
/// 管道沿 §119：密钥经 /api/env 保存、配置只存引
/// 用；本包只动设置侧，顶栏选择器与 AppState 模型
/// 取数层不碰（交叉点见 DESIGN §151 记账）。
struct ModelSettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var store = ModelManagementStore()
    @State private var showProviderEditor = false
    @State private var editingProvider: ProviderRegistry.Entry?
    @State private var pendingDeleteProvider: ProviderRegistry.Entry?
    @State private var pendingRefresh: PendingRefresh?

    // 详情页本地态：测连接结果、进行中标记、清单搜索
    // （两个详情页共用一词，栈里同时只见一页，可接受）
    @State private var testResults: [String: ProviderConnectionOutcome] = [:]
    @State private var busyCards: Set<String> = []
    @State private var detailQuery = ""
    /// 隐藏网关组待确认（§158）：网关是现行默认通
    /// 道，隐藏前弹后果确认（B6 收编口径）；内置组
    /// 的恢复在本页、隐藏动作在选择面长按
    /// 隐藏网关组后的可撤销通知（287 件六）：5 秒
    /// 自清，点「撤销」即恢复
    @State private var gatewayHideUndo = false
    @State private var toast: AppToast?


    private struct PendingRefresh: Identifiable {
        var entry: ProviderRegistry.Entry
        var diff: ModelListDiff
        var models: [String]
        var id: String { entry.name }
    }

    private static let mainCardID = "默认服务商"

    /// 作用域成文（B3，Codex 式写全：管什么、不管
    /// 什么、例外是什么；全 App 只此一处口径）
    static let defaultScopeText = L10n.string("新对话使用这里的默认模型。已有对话可在中枢单独选择模型。")

    /// 默认是否在默认服务商（网关）名下（回读未到/
    /// 归属不明时回落 §119 旧呈现：默认归主通道）
    private var gatewayOwnsDefault: Bool {
        switch store.defaultAssignment?.owner {
        case .named, .other:
            return false
        case .gateway, .unknown, nil:
            return true
        }
    }

    /// 第一段「默认模型」行右值：服务商名 · 模型名
    private var defaultRowValue: String {
        guard let model = store.defaultAssignment?.model
            ?? store.currentModel else {
            return L10n.string("未配置")
        }
        switch store.defaultAssignment?.owner {
        case .named(let name):
            return "\(name) · \(model)"
        case .other(let slug):
            return "\(slug) · \(model)"
        case .gateway, .unknown, nil:
            return L10n.format(L10n.string("默认服务商 · %@"), model)
        }
    }

    private enum Area: String, CaseIterable {
        case conversation = "对话", providers = "服务商", assignments = "用途与预设"
    }
    @State private var area = Area.conversation

    var body: some View {
        List {
            Section {
                Picker(L10n.string("模型设置"), selection: $area) {
                    ForEach(Area.allCases, id: \.self) { area in
                        Text(LocalizedStringKey(area.rawValue)).tag(area)
                    }
                }.pickerStyle(.segmented)
            }.listRowBackground(Color.clear)
             .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))

            switch area {
            case .conversation: defaultSection
            case .providers: providersSection
            case .assignments: auxSection
            }
            if store.isLoading, store.userProviders.isEmpty,
               store.defaultAssignment == nil {
                Section {
                    ListSkeletonPlaceholder(rows: 4, showsAvatar: false)
                }
                .listRowBackground(Color.clear)
            }
            if let errorMessage = store.errorMessage {
                Section {
                    InlineError(errorMessage)
                }
            }
        }
        .pageSelectionMotion(area)
        .settingsListLayout()
        .navigationTitle("模型")
        .modifier(SettingsDetailTitle())
        .appToast($toast)
        .overlay(alignment: .top) {
            if gatewayHideUndo {
                FloatingToastView(
                    message: L10n.string("已隐藏默认服务商"),
                    actionTitle: L10n.string("撤销"),
                    onAction: {
                        appState.restoreProviderGroup(key: "gateway")
                        gatewayHideUndo = false
                    },
                    onDismiss: { gatewayHideUndo = false }
                )
                .padding(.top, 8)
            }
        }
        .task(id: gatewayHideUndo) {
            guard gatewayHideUndo else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { gatewayHideUndo = false }
        }
        .onChange(of: store.notice) { _, notice in
            guard let notice else { return }
            let isError =
                notice.contains("失败") || notice.contains("没能")
            toast = isError ? .error(notice) : .info(notice)
            store.notice = nil
        }
        .refreshable { await store.load(appState: appState, forceCatalog: true) }
        .task { await store.load(appState: appState) }
        .sheet(isPresented: $showProviderEditor) {
            ProviderEditorView(store: store) { added in
                if added { Task { await store.load(appState: appState) } }
            }
        }
        .sheet(item: $editingProvider) { entry in
            ProviderEditorView(store: store, editing: entry) { saved in
                if saved { Task { await store.load(appState: appState) } }
            }
        }
        .confirmAlert(
            isPresented: Binding(
                get: { pendingDeleteProvider != nil },
                set: { if !$0 { pendingDeleteProvider = nil } }
            ),
            title: L10n.string("删除服务商？"),
            message: L10n.string("将从服务端配置里移除这家服务商，它的密钥也会一并删掉；如果有辅助模型或预设还指着它，会先拦下来告诉你。"),
            actionTitle: L10n.string("删除")
        ) {
            if let entry = pendingDeleteProvider {
                Task { await store.deleteProvider(entry, appState: appState) }
            }
            pendingDeleteProvider = nil
        }
        .confirmAlert(
            isPresented: Binding(
                get: { pendingRefresh != nil },
                set: { if !$0 { pendingRefresh = nil } }
            ),
            title: L10n.string("更新模型清单？"),
            message: pendingRefresh.map { refreshDialogMessage($0) },
            actionTitle: L10n.string("更新"),
            isDestructive: false
        ) {
            if let pending = pendingRefresh {
                Task {
                    await store.applyRefreshedModels(
                        entry: pending.entry, models: pending.models,
                        appState: appState
                    )
                }
            }
            pendingRefresh = nil
        }
    }

    private func refreshDialogMessage(_ pending: PendingRefresh) -> String {
        var parts: [String] = []
        if !pending.diff.removed.isEmpty {
            parts.append(L10n.format(L10n.string("将删 %lld 个：%@"), pending.diff.removed.count,
                pending.diff.removed.joined(separator: "、")
            ))
        }
        if !pending.diff.added.isEmpty {
            parts.append(L10n.format(L10n.string("新增 %lld 个：%@"), pending.diff.added.count,
                pending.diff.added.joined(separator: "、")
            ))
        }
        parts.append(L10n.string("确认后才保存；上一份清单会留着，可以恢复。"))
        return parts.joined(separator: "\n")
    }

    // MARK: - 第一段：默认（B3，本页主角）

    private var defaultSection: some View {
        Section {
            NavigationLink {
                DefaultModelPickerView(
                    store: store,
                    gatewayModels: appState.availableModels,
                    isCurrentDefault: isCurrentDefault
                )
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("默认模型").font(.subheadline).foregroundStyle(.secondary)
                    Text(defaultRowValue).font(.title3.weight(.semibold)).foregroundStyle(DesignTokens.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }.padding(.vertical, 12)

            }

            let activeModelName = store.defaultAssignment?.model ?? store.currentModel ?? "default"
            NavigationLink {
                ReasoningEffortSheet(modelName: activeModelName)
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "brain.head.profile")
                    Text("推理强度与 Fast 档位")
                        .font(.rowTitleL)
                        .foregroundStyle(DesignTokens.primaryText)
                    Spacer(minLength: OneDayMetrics.spacingS)
                    Text(ReasoningEffortStore.shared.summaryBadge(for: activeModelName))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(DesignTokens.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(DesignTokens.accent.opacity(0.10), in: Capsule())
                        .lineLimit(1)
                }
                .frame(minHeight: 54)
            }
        } header: {
            SettingsSectionHeader(L10n.string("默认"))
        } footer: {
            Text(Self.defaultScopeText)
                .font(.footnote)
                .foregroundStyle(DesignTokens.secondaryText)
        }
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    /// 某家某模型是不是当前默认（默认的唯一判定口，
    /// 选择面/详情清单/徽标共用，不许各算各的）
    private func isCurrentDefault(
        owner: DefaultPickOwner, model: String
    ) -> Bool {
        if let pending = store.pendingDefault {
            return pending.owner == owner && pending.model == model
        }
        let currentModel = store.defaultAssignment?.model
            ?? store.currentModel
        guard model == currentModel else { return false }
        switch (owner, store.defaultAssignment?.owner) {
        case (.gateway, .gateway), (.gateway, .unknown), (.gateway, nil):
            return gatewayOwnsDefault
        case (.provider(let name), .named(let current)):
            return name == current
        case (.provider(let name), .other(let slug)):
            return name == slug
        default:
            return false
        }
    }

    private func selectDefault(_ selection: DefaultPickSelection) {
        store.selectDefault(selection, appState: appState)
    }

    // MARK: - 第二段：服务商（B5，一家一行；§158 行组折叠＋隐藏治理）

    private var providersSection: some View {
        Section {
            if !gatewayGroupHidden {
                NavigationLink {
                    gatewayDetail
                } label: {
                    providerRowLabel(
                        name: L10n.string("默认服务商"),
                        modelCount: appState.availableModels.count,
                        isDefaultOwner: gatewayOwnsDefault
                    )
                }
                // 网关组隐藏（§158）：长按行给动作。
                // 287 件六：纯切换摘确认——点按直接
                // 隐藏＋可撤销小通知（恢复入口另在设
                // 置页「已隐藏的服务商」）
                .contextMenu {
                    Button {
                        appState.hideProviderGroup(key: "gateway")
                        gatewayHideUndo = true
                    } label: {
                        Label(L10n.string("从列表中隐藏"), systemImage: "eye.slash")
                    }
                }
            }
            ForEach(store.userProviders, id: \.name) { entry in
                NavigationLink {
                    providerDetail(entry)
                } label: {
                    providerRowLabel(
                        name: entry.name,
                        modelCount: entry.models.count,
                        isDefaultOwner: store.defaultAssignment?.owner
                            == .named(entry.name)
                    )
                }
                .springSwipeActions(trailing: [
                    .destructive(L10n.string("删除")) {
                        pendingDeleteProvider = entry
                    },
                ])
            }
            Button {
                showProviderEditor = true
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "plus.circle", color: DesignTokens.accent)
                    Text("添加服务商")
                        .font(.rowTitleL)
                        .foregroundStyle(DesignTokens.accent)
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
            }
            hiddenProvidersRows
        } header: {
            SettingsSectionHeader(L10n.string("服务商"))
        } footer: {
            Text("填接口和密钥，获取模型，再选用。密钥只保存在你的服务端，App 不留存。")
                .font(.footnote)
                .foregroundStyle(DesignTokens.secondaryText)
        }
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    /// 网关组是否已被隐藏（本机账，AppState 唯一账本）
    private var gatewayGroupHidden: Bool {
        appState.hiddenProviderGroupKeys.contains("gateway")
    }

    /// 「已隐藏的服务商」恢复区（§158）：仅当本机隐
    /// 藏名单非空时出现——逐行＝回执里真实存在且已
    /// 隐藏的组（Core hiddenEntries 对账全量分组），
    /// 点「恢复」回原位；网关组隐藏后其行也归此区
    /// （标题「默认服务商」）。隐藏只是本机不呈现，
    /// footer 把这层说清（不是服务端删除）
    @ViewBuilder
    private var hiddenProvidersRows: some View {
        let entries = ProviderGroupVisibility.hiddenEntries(
            in: appState.chatModelGroups,
            hidden: appState.hiddenProviderGroupKeys
        )
        if !entries.isEmpty {
            Text("已隐藏的服务商")
                .font(.footnote)
                .foregroundStyle(DesignTokens.secondaryText)
            ForEach(entries, id: \.key) { entry in
                HStack(spacing: OneDayMetrics.spacingSM) {
                    Text(entry.title)
                        .font(.rowTitleL)
                        .foregroundStyle(DesignTokens.primaryText)
                        .lineLimit(1)
                    Spacer(minLength: OneDayMetrics.spacingS)
                    Button("恢复") {
                        appState.restoreProviderGroup(key: entry.key)
                    }
                    .font(.rowTitleL)
                    .foregroundStyle(DesignTokens.accent)
                }
            }
            Text("隐藏后，这个服务商和它的模型不会再出现在模型列表里。之后可以在设置页的「已隐藏的服务商」中恢复。")
                .font(.footnote)
                .foregroundStyle(DesignTokens.secondaryText)
        }
    }

    /// 服务商行定额：名＋计数＋默认徽标（只此一种
    /// 说法），地址/密钥状态/清单一律进详情页
    private func providerRowLabel(
        name: String, modelCount: Int, isDefaultOwner: Bool
    ) -> some View {
        HStack(spacing: OneDayMetrics.spacingSM) {
            SettingsRowIcon(symbol: "server.rack")
            Text(name)
                .font(.rowTitleL)
                .foregroundStyle(DesignTokens.primaryText)
                .lineLimit(1)
            if isDefaultOwner {
                SettingsStatusPill(text: L10n.string("默认"), tone: .healthy)
            }
            Spacer(minLength: OneDayMetrics.spacingS)
            Text(L10n.format(L10n.string("%lld 个"), modelCount))
                .font(.caption.monospacedDigit())
                .foregroundStyle(DesignTokens.secondaryText)
        }
        .frame(minHeight: 54)
    }

    // MARK: - 第三段：辅助模型＋预设入口（B5，降权）

    private var auxSection: some View {
        Section {
            NavigationLink {
                AuxModelsView(store: store)
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "slider.horizontal.3")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("给各用途分配模型")
                            .font(.rowTitleL)
                            .foregroundStyle(DesignTokens.primaryText)
                        Text(auxSummaryLine)
                            .font(.caption)
                            .foregroundStyle(DesignTokens.secondaryText)
                            .lineLimit(1)
                    }
                }
                .frame(minHeight: 54)
            }
            NavigationLink {
                PresetsView(store: store)
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "wand.and.stars")
                    Text("预设")
                        .font(.rowTitleL)
                        .foregroundStyle(DesignTokens.primaryText)
                }
                .frame(minHeight: 54)
            }
            NavigationLink {
                MoaView(modelStore: store)
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "person.3")
                    Text("多模型会商")
                        .font(.rowTitleL)
                        .foregroundStyle(DesignTokens.primaryText)
                }
                .frame(minHeight: 54)
            }
        } header: {
            SettingsSectionHeader(L10n.string("辅助模型"))
        }
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var auxSummaryLine: String {
        let specified = store.auxAssignments.values
            .filter { !$0.isFollow }.count
        return specified == 0
            ? L10n.string("全部用途都跟随主模型")
            : L10n.format(L10n.string("已给 %lld 个用途单独指定"), specified)
    }

    // MARK: - 详情页：默认服务商

    private var gatewayDetail: some View {
        List {
            Section {
                detailInfoRow(L10n.string("密钥"), "在服务器上保管")
            } header: {
                Text("默认服务商")
            }
            Section {
                GovernedModelRows(
                    models: appState.availableModels,
                    query: detailQuery,
                    isDefault: { model in
                        isCurrentDefault(owner: .gateway, model: model)
                    },
                    onSelect: { model in
                        selectDefault(.gateway(model))
                    }
                )
            } header: {
                Text(L10n.format(L10n.string("模型（%lld）"), appState.availableModels.count))
            }
            Section {
                actionRow(L10n.string("获取模型"), busy: busyCards.contains(Self.mainCardID)) {
                    await refreshMainCard()
                }
                actionRow(L10n.string("测连接"), busy: busyCards.contains(Self.mainCardID)) {
                    testResults[Self.mainCardID] = await store.testMainEndpoint(
                        appState: appState
                    )
                }
                if let outcome = testResults[Self.mainCardID] {
                    outcomeRow(outcome)
                }
            }
        }
        .settingsListLayout()
        .searchable(text: $detailQuery, prompt: Text("搜索模型"))
        .navigationTitle("默认服务商")
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - 详情页：具名服务商

    private func providerDetail(_ initialEntry: ProviderRegistry.Entry) -> some View {
        let entry = store.userProviders.first { $0.name == initialEntry.name } ?? initialEntry
        return List {
            Section {
                if let baseURL = entry.baseURL, !baseURL.isEmpty {
                    detailInfoRow(L10n.string("接口地址"), baseURL)
                }
                detailInfoRow(L10n.string("密钥"),
                    (entry.keyEnv?.isEmpty == false) ? L10n.string("已保存") : L10n.string("未保存")
                )
            } header: {
                Text(entry.name)
            }
            Section {
                if entry.models.isEmpty {
                    Text("还没有模型清单。获取一次，或在编辑里手动填。")
                        .font(.callout)
                        .foregroundStyle(DesignTokens.secondaryText)
                } else {
                    GovernedModelRows(
                        models: entry.models,
                        query: detailQuery,
                        isDefault: { model in
                            isCurrentDefault(
                                owner: .provider(entry.name), model: model
                            )
                        },
                        onSelect: { model in
                            selectDefault(.provider(entry, model))
                        }
                    )
                }
            } header: {
                Text(L10n.format(L10n.string("模型（%lld）"), entry.models.count))
            }
            Section {
                actionRow(L10n.string("获取模型"), busy: busyCards.contains(entry.name)) {
                    await refreshProviderCard(entry)
                }
                actionRow(L10n.string("测连接"), busy: busyCards.contains(entry.name)) {
                    testResults[entry.name] = await store.testConnection(
                        entry: entry, appState: appState
                    )
                }
                actionRow(L10n.string("编辑"), busy: false) {
                    editingProvider = entry
                }
                if let outcome = testResults[entry.name] {
                    outcomeRow(outcome)
                }
                if store.previousModels(for: entry) != nil {
                    actionRow(L10n.string("恢复上一份模型清单"), busy: false) {
                        await store.restorePreviousModels(
                            entry: entry, appState: appState
                        )
                    }
                }
            }
            Section {
                Button(role: .destructive) {
                    pendingDeleteProvider = entry
                } label: {
                    Text("删除服务商")
                        .font(.rowTitleL)
                }
            }
        }
        .settingsListLayout()
        .searchable(text: $detailQuery, prompt: Text("搜索模型"))
        .navigationTitle(entry.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - 详情页部件

    private func detailInfoRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: OneDayMetrics.spacingSM) {
            Text(label)
                .font(.callout)
                .foregroundStyle(DesignTokens.secondaryText)
            Spacer(minLength: OneDayMetrics.spacingS)
            Text(value)
                .font(.callout)
                .foregroundStyle(DesignTokens.primaryText)
                .lineLimit(1)
        }
    }

    private func actionRow(
        _ title: String, busy: Bool,
        action: @escaping () async -> Void
    ) -> some View {
        Button {
            Task { await action() }
        } label: {
            HStack(spacing: OneDayMetrics.spacingMicro) {
                if busy {
                    ProgressView()
                }
                Text(title)
                    .font(.rowTitleL)
                    .foregroundStyle(DesignTokens.accent)
            }
        }
        .disabled(busy)
    }

    private func outcomeRow(_ outcome: ProviderConnectionOutcome) -> some View {
        VStack(alignment: .leading, spacing: OneDayMetrics.spacingMicro) {
            Text(outcome.headline())
                .font(.footnote)
                .foregroundStyle(DesignTokens.primaryText)
            if let advice = outcome.advice() {
                Text(advice)
                    .font(.footnote)
                    .foregroundStyle(DesignTokens.secondaryText)
            }
        }
    }

    private func refreshMainCard() async {
        busyCards.insert(Self.mainCardID)
        defer { busyCards.remove(Self.mainCardID) }
        // §368：手动刷新走强制口，必真拉不清 TTL 的账
        await appState.refreshModelCatalogForced()
        testResults[Self.mainCardID] = appState.availableModels.isEmpty
            ? .failed(message: L10n.string("没能读到网关的模型清单，检查网络与登录状态后再试。"))
            : .connected(modelCount: appState.availableModels.count)
    }

    /// 获取模型（具名家）：先拉新清单算差异——没变
    /// 直接报；有移除项才弹确认（不可逆，B6 保留），
    /// 纯新增直接落（K4 的 diff 呈现打磨不在本包）
    private func refreshProviderCard(_ entry: ProviderRegistry.Entry) async {
        busyCards.insert(entry.name)
        defer { busyCards.remove(entry.name) }
        let result = await store.fetchRefreshedModels(
            entry: entry, appState: appState
        )
        guard let models = result.models else {
            testResults[entry.name] = result.outcome
            return
        }
        let diff = ModelListDiff.between(old: entry.models, new: models)
        if diff.isUnchanged {
            testResults[entry.name] = .connected(modelCount: models.count)
            store.notice = L10n.format(L10n.string("「%@」的模型清单没有变化。"), entry.name)
        } else if diff.removed.isEmpty {
            await store.applyRefreshedModels(
                entry: entry, models: models, appState: appState
            )
        } else {
            pendingRefresh = PendingRefresh(
                entry: entry, diff: diff, models: models
            )
        }
    }
}

/// 默认的归属口（选择面与详情清单共用同一套语言）
enum DefaultPickOwner: Equatable {
    case gateway
    case provider(String)
}

/// 设默认的一次点选（ModelSettingsView.performSwitch 消费）
enum DefaultPickSelection {
    case gateway(String)
    case provider(ProviderRegistry.Entry, String)

    var owner: DefaultPickOwner {
        switch self {
        case .gateway: .gateway
        case .provider(let entry, _): .provider(entry.name)
        }
    }

    var model: String {
        switch self {
        case .gateway(let model), .provider(_, let model): model
        }
    }
}

/// 治理过的模型行组（搜索＋折叠，口径在 Core
/// ModelListGovernance）：当前默认行显「默认」标
/// （全页唯一说法）且不可再点，其余行整行可点，
/// 点选动作由宿主给（设默认/选择面回填共用）
struct GovernedModelRows: View {
    let models: [String]
    /// 搜索词由宿主持有（宿主 List 挂 .searchable），
    /// 分组多实例时各组同词过滤
    let query: String
    let isDefault: (String) -> Bool
    let onSelect: (String) -> Void

    @State private var expanded = false

    var body: some View {
        let presentation = ModelListGovernance.presentation(
            models: models, query: query, expanded: expanded
        )
        if !presentation.isFiltering && models.count > ModelListGovernance.foldThreshold {
            Button {
                expanded.toggle()
            } label: {
                Label(expanded ? L10n.string("收起模型列表") : L10n.format("显示全部（共 %@ 个）", String(models.count)),
                      systemImage: expanded ? "chevron.up" : "chevron.down")
            }
            .accessibilityValue(expanded ? L10n.string("已展开") : L10n.string("已折叠"))
        }
        ForEach(presentation.shown, id: \.self) { model in
            modelRow(model)
        }
        if presentation.isFiltering && presentation.matchCount == 0 {
            Text("没有找到匹配的模型")
                .font(.callout)
                .foregroundStyle(DesignTokens.secondaryText)
        }

    }

    /// 行渲染走全 App 共用行件 ModelListRow（台账
    /// 199，与顶栏选择面同一套）：当前默认行＝勾＋
    /// 「默认」标双保险（DefaultModelPickerView 定
    /// 版口径）且静态不可再点，其余行整行可点
    private func modelRow(_ model: String) -> some View {
        let current = isDefault(model)
        return ModelListRow(
            title: model,
            isCurrent: current,
            currentTag: current ? L10n.string("默认") : nil,
            monospaced: true,
            onSelect: current ? nil : { onSelect(model) }
        )
    }
}

/// 点行只更新页面草稿；保存后才提交全局设置，返回即丢弃未保存的选择。
struct DefaultModelPickerView: View {
    let store: ModelManagementStore
    let gatewayModels: [String]
    @Environment(AppState.self) private var appState
    @State private var loadingProvider: String?
    @State private var discoveryErrors: [String: String] = [:]
    let isCurrentDefault: (DefaultPickOwner, String) -> Bool

    @State private var query = ""
    @State private var draft: DefaultPickSelection?
    @State private var saveFailed = false

    // 不加 private：普通 private 存储属性会让成员初始化器变 private（CI Xcode 26.6），跨文件构造即报错
    var disclosure = ModelProviderDisclosure()
    private var search: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func matches(_ models: [String]) -> [String] {
        search.isEmpty ? models : models.filter { $0.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        let gateway = ChatModelGroups.gatewayGroupTitle
        let gatewayMatches = matches(gatewayModels)
        let providers = store.userProviders.filter { search.isEmpty || !matches($0.models).isEmpty }
        let showGateway = search.isEmpty || !gatewayMatches.isEmpty
        List {
            Section {
                if showGateway {
                    disclosure.row(gateway, count: gatewayMatches.count, searching: !search.isEmpty)
                    if !disclosure.collapsed(gateway, searching: !search.isEmpty) {
                        rows(gatewayMatches, owner: .gateway, selection: DefaultPickSelection.gateway)
                    }
                }
                ForEach(providers, id: \.name) { entry in
                    let models = matches(entry.models)
                    disclosure.row(entry.name, count: models.count, searching: !search.isEmpty)
                    if !disclosure.collapsed(entry.name, searching: !search.isEmpty) {
                        if models.isEmpty {
                            discover(entry)
                        }
                        rows(models, owner: .provider(entry.name)) { .provider(entry, $0) }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .overlay {
            if !showGateway && providers.isEmpty { ContentUnavailableView.search(text: query) }
        }
        .onChange(of: query) { disclosure.resetSearch() }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    guard let draft, store.pendingDefault == nil else { return }
                    guard let write = store.selectDefault(draft, appState: appState) else { return }
                    Task {
                        await write.value
                        if isCurrentDefault(draft.owner, draft.model) {
                            self.draft = nil
                        } else {
                            saveFailed = true
                        }
                    }
                }
                .disabled(store.pendingDefault != nil || draft.map { isCurrentDefault($0.owner, $0.model) } != false)
            }
        }
        .alert(L10n.string("默认模型未保存"), isPresented: $saveFailed) {
            Button("好", role: .cancel) {}
        } message: {
            Text("已保留你的选择，可以再次保存。")
        }
        .searchable(text: $query, prompt: Text("搜索模型"))
        .navigationTitle("默认模型")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Text(ModelSettingsView.defaultScopeText)
                .font(.footnote)
                .foregroundStyle(DesignTokens.secondaryText)
                .padding(.horizontal, OneDayMetrics.pageGutter)
                .padding(.vertical, OneDayMetrics.spacingS)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(DesignTokens.pageBackground)
        }
    }

    private func rows(_ models: [String], owner: DefaultPickOwner,
                      selection: @escaping (String) -> DefaultPickSelection) -> some View {
        ForEach(models, id: \.self) { model in
            let current = draft.map { $0.owner == owner && $0.model == model } ?? isCurrentDefault(owner, model)
            ModelListRow(title: model, isCurrent: current,
                         monospaced: true, onSelect: current ? nil : {
                draft = selection(model)
            })
            .disabled(store.pendingDefault != nil)
        }
    }

    @ViewBuilder
    private func discover(_ entry: ProviderRegistry.Entry) -> some View {
        Button(loadingProvider == entry.name ? L10n.string("正在获取模型…") : L10n.string("获取可选模型")) {
            Task {
                guard loadingProvider == nil else { return }
                loadingProvider = entry.name
                defer { loadingProvider = nil }
                let result = await store.fetchRefreshedModels(entry: entry, appState: appState)
                if let models = result.models {
                    discoveryErrors[entry.name] = nil
                    await store.applyRefreshedModels(entry: entry, models: models, appState: appState)
                } else {
                    discoveryErrors[entry.name] = result.outcome.headline()
                }
            }
        }
        .disabled(loadingProvider != nil)
        if let message = discoveryErrors[entry.name] {
            Text(message).font(.footnote).foregroundStyle(.secondary)
        }
    }
}
