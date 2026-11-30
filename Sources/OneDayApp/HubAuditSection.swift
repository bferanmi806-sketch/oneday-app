import OneDayCore
import OneDayDesign
import SwiftUI

/// 中枢页「审核」段（对齐 Muse Approvals 收件箱口径）：
/// 1) 待你确认的工具审批——本机对话流抛出的 pending
///    ＋可选 GET /v1/approvals 投影；点行跳回对应对话；
///    投影可裁决时就地一次/拒绝。
/// 2) 消息平台配对待批——官方 `/api/pairing`。
/// 3) 近期已决——服务端投影已决 ∪ 本机刚批过的回落。
/// 说明卡不再当唯一内容；没有待办时才给一句轻提示。
struct HubAuditSection: View {
    @Environment(AppState.self) private var appState
    var onOpenSession: (String) -> Void

    @State private var isLoading = false
    @State private var pairing: PairingListResponse?
    @State private var remoteApprovals: ApprovalsListResponse?
    @State private var approvalsAvailable = true
    @State private var errorText: String?
    @State private var notice: String?
    @State private var actingIDs: Set<String> = []
    @State private var confirmClearPending = false

    var body: some View {
        List {
            pendingToolSection
            pendingPairingSection
            recentDecidedSection
            approvedPairingSection

            if let notice {
                Section {
                    Label(notice, systemImage: "checkmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(Palette.successText)
                        .listRowSeparator(.hidden)
                        .listRowInsets(rowInsets)
                }
            }
            if let errorText {
                Section {
                    InlineError(errorText)
                        .listRowSeparator(.hidden)
                        .listRowInsets(rowInsets)
                }
            }
        }
        .listStyle(.plain)
        .refreshable {
            await refreshAll()
        }
        .task {
            await refreshAll()
        }
        .confirmationDialog(
            "清空全部待批配对申请？",
            isPresented: $confirmClearPending,
            titleVisibility: .visible
        ) {
            Button("全部清空", role: .destructive) {
                Task { await clearPending() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("所有尚未批准的消息平台配对请求将被清除。")
        }
    }

    // MARK: - 待确认工具审批

    private var mergedPendingTools: [ExecApprovalRecord] {
        var byID: [String: ExecApprovalRecord] = [:]
        for record in remoteApprovals?.pending ?? [] {
            byID[record.requestID] = record
        }
        // 本机对话流优先（人话描述更新、可跳会话）
        for record in appState.hubLiveToolApprovals {
            byID[record.requestID] = record
        }
        return byID.values.sorted {
            ($0.createdAt ?? 0) > ($1.createdAt ?? 0)
        }
    }

    @ViewBuilder
    private var pendingToolSection: some View {
        let pending = mergedPendingTools
        Section {
            if isLoading && remoteApprovals == nil && pending.isEmpty {
                ProgressView()
                    .listRowSeparator(.hidden)
                    .listRowInsets(rowInsets)
            } else if pending.isEmpty {
                quietRow(
                    approvalsAvailable
                        ? "当前没有待你确认的工具审批"
                        : "工具审批会在对话里弹出；跨会话列表暂不可用"
                )
            } else {
                ForEach(pending) { record in
                    toolApprovalRow(record, pending: true)
                }
            }
        } header: {
            Text("待你确认")
                .font(.system(size: OneDayMetrics.hubTitleSize, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .textCase(nil)
        } footer: {
            if pending.isEmpty {
                Text("高危命令与工具确认仍会出现在当前对话；此处汇总待办，并可跳回对应会话。")
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
            }
        }
    }

    // MARK: - 近期已决

    private var mergedDecided: [ExecApprovalRecord] {
        var byID: [String: ExecApprovalRecord] = [:]
        for record in remoteApprovals?.decided ?? [] {
            byID[record.requestID] = record
        }
        for record in appState.hubRecentToolDecisions {
            byID[record.requestID] = record
        }
        return byID.values.sorted {
            ($0.decidedAt ?? $0.createdAt ?? 0)
                > ($1.decidedAt ?? $1.createdAt ?? 0)
        }
    }

    @ViewBuilder
    private var recentDecidedSection: some View {
        let decided = Array(mergedDecided.prefix(20))
        Section {
            if decided.isEmpty {
                quietRow("暂无近期已决记录")
            } else {
                ForEach(decided) { record in
                    toolApprovalRow(record, pending: false)
                }
            }
        } header: {
            Text("近期已决")
                .font(.system(size: OneDayMetrics.hubTitleSize, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .textCase(nil)
        }
    }

    @ViewBuilder
    private func toolApprovalRow(
        _ record: ExecApprovalRecord, pending: Bool
    ) -> some View {
        let busy = actingIDs.contains(record.requestID)
        VStack(alignment: .leading, spacing: OneDayMetrics.spacingS) {
            Button {
                if let sessionID = record.sessionID, !sessionID.isEmpty {
                    onOpenSession(sessionID)
                }
            } label: {
                HStack(alignment: .top, spacing: OneDayMetrics.spacingSM) {
                    Image(systemName: pending
                          ? "exclamationmark.shield"
                          : "checkmark.shield")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(pending ? Palette.warning : Palette.success)
                        .frame(width: 26)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(toolTitle(record))
                            .font(.body.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.leading)
                        Text(toolSubtitle(record, pending: pending))
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                    if record.sessionID != nil {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Palette.inkMuted)
                            .padding(.top, 4)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(record.sessionID == nil)

            if pending, record.answerable, !record.choices.isEmpty {
                HStack(spacing: OneDayMetrics.spacingS) {
                    ForEach(primaryChoices(record.choices), id: \.self) { choice in
                        if let title = ExecApprovalChoiceCopy.title(for: choice) {
                            if choice == "deny" {
                                Button(busy ? "处理中" : title, role: .destructive) {
                                    Task { await decideRemote(record, choice: choice) }
                                }
                                .font(.subheadline.weight(.medium))
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(busy)
                            } else {
                                Button(busy ? "处理中" : title) {
                                    Task { await decideRemote(record, choice: choice) }
                                }
                                .font(.subheadline.weight(.medium))
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(busy)
                            }
                        }
                    }
                    if record.sessionID != nil {
                        Button("去对话") {
                            if let sessionID = record.sessionID {
                                onOpenSession(sessionID)
                            }
                        }
                        .font(.subheadline.weight(.medium))
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            } else if pending, record.sessionID != nil {
                Button("去对话确认") {
                    if let sessionID = record.sessionID {
                        onOpenSession(sessionID)
                    }
                }
                .font(.subheadline.weight(.medium))
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .listRowSeparator(.hidden)
        .listRowInsets(rowInsets)
        .padding(.vertical, OneDayMetrics.spacingXS)
    }

    private func toolTitle(_ record: ExecApprovalRecord) -> String {
        let desc = record.description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !desc.isEmpty { return desc }
        let cmd = record.command.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cmd.isEmpty { return cmd }
        return "工具审批"
    }

    private func toolSubtitle(
        _ record: ExecApprovalRecord, pending: Bool
    ) -> String {
        var parts: [String] = []
        if !pending {
            parts.append(ExecApprovalChoiceCopy.decidedLabel(for: record))
        }
        let cmd = record.command.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cmd.isEmpty, cmd != toolTitle(record) {
            parts.append(cmd)
        }
        if let sessionID = record.sessionID, !sessionID.isEmpty {
            parts.append("会话 \(sessionID.prefix(8))")
        }
        return parts.isEmpty ? (pending ? "等待确认" : "已处理") : parts.joined(separator: " · ")
    }

    private func primaryChoices(_ choices: [String]) -> [String] {
        let preferred = ["once", "deny", "session", "always"]
        let ordered = preferred.filter { choices.contains($0) }
        return ordered.isEmpty ? Array(choices.prefix(2)) : Array(ordered.prefix(2))
    }

    // MARK: - 待批消息平台配对

    @ViewBuilder
    private var pendingPairingSection: some View {
        let pending = pairing?.pending ?? []
        Section {
            if isLoading && pairing == nil {
                ProgressView()
                    .listRowSeparator(.hidden)
                    .listRowInsets(rowInsets)
            } else if pending.isEmpty {
                quietRow("当前没有待审批的平台配对申请")
            } else {
                ForEach(pending) { req in
                    let busy = actingIDs.contains(req.requestID)
                    HStack(alignment: .center, spacing: OneDayMetrics.spacingSM) {
                        Image(systemName: "person.badge.clock")
                            .font(.system(size: 20))
                            .foregroundStyle(Palette.primary)
                            .frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(req.userName)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Palette.ink)
                            Text("\(req.platform) · 申请码 \(req.requestID)")
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: OneDayMetrics.spacingS)
                        Button(busy ? "处理中" : "批准") {
                            Task { await approve(req) }
                        }
                        .font(.subheadline.weight(.medium))
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(busy)
                    }
                    .listRowSeparator(.hidden)
                    .listRowInsets(rowInsets)
                    .padding(.vertical, OneDayMetrics.spacingXS)
                }
            }
        } header: {
            HStack {
                Text("待审批配对")
                    .font(.system(size: OneDayMetrics.hubTitleSize, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                    .textCase(nil)
                Spacer()
                if !pending.isEmpty {
                    Button("清空") {
                        confirmClearPending = true
                    }
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Palette.danger)
                }
            }
        }
    }

    // MARK: - 已批准平台白名单

    @ViewBuilder
    private var approvedPairingSection: some View {
        let approved = pairing?.approved ?? []
        Section {
            if approved.isEmpty {
                quietRow("暂无已批准的消息平台用户")
            } else {
                ForEach(approved) { user in
                    let busy = actingIDs.contains(user.id)
                    HStack(alignment: .center, spacing: OneDayMetrics.spacingSM) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 18))
                            .foregroundStyle(Palette.success)
                            .frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(user.userName)
                                .font(.body.weight(.medium))
                                .foregroundStyle(Palette.ink)
                            Text("\(user.platform) · \(user.userID)")
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: OneDayMetrics.spacingS)
                        Button("撤销", role: .destructive) {
                            Task { await revoke(user) }
                        }
                        .font(.subheadline)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(busy)
                    }
                    .listRowSeparator(.hidden)
                    .listRowInsets(rowInsets)
                    .padding(.vertical, OneDayMetrics.spacingXS)
                }
            }
        } header: {
            Text("已批准用户")
                .font(.system(size: OneDayMetrics.hubTitleSize, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .textCase(nil)
        }
    }

    // MARK: - 加载与动作

    private func refreshAll() async {
        isLoading = true
        defer { isLoading = false }
        async let pairingTask: Void = loadPairing()
        async let approvalsTask: Void = loadApprovals()
        _ = await (pairingTask, approvalsTask)
    }

    private func loadPairing() async {
        guard appState.phase == .connected, !appState.isDemo else { return }
        do {
            pairing = try await appState.performAdmin { client, config in
                try await client.pairingList(config: config)
            }
        } catch {
            pairing = PairingListResponse(pending: [], approved: [])
        }
    }

    private func loadApprovals() async {
        guard appState.phase == .connected,
              !appState.isDemo,
              let config = appState.config,
              let apiKey = appState.apiKey
        else { return }
        do {
            remoteApprovals = try await appState.client.listApprovals(
                config: config, apiKey: apiKey
            )
            approvalsAvailable = true
        } catch {
            // 官方原生可能无此投影面——静默降级，本机
            // 对话流 pending / 近期已决仍可用
            approvalsAvailable = false
            remoteApprovals = nil
        }
    }

    private func decideRemote(
        _ record: ExecApprovalRecord, choice: String
    ) async {
        guard let config = appState.config,
              let apiKey = appState.apiKey else { return }
        actingIDs.insert(record.requestID)
        notice = nil
        errorText = nil
        defer { actingIDs.remove(record.requestID) }
        do {
            try await appState.client.resolveApproval(
                config: config, apiKey: apiKey,
                requestID: record.requestID,
                choice: choice, reason: nil
            )
            appState.clearHubLiveToolApproval(
                requestID: record.requestID, decidedChoice: choice
            )
            await loadApprovals()
            notice = choice == "deny" ? "已拒绝此操作。" : "已批准继续执行。"
            Haptics.success()
        } catch {
            errorText = (error as? HermesError)?.userMessage
                ?? "裁决失败，请下拉刷新或去对话确认。"
            Haptics.error()
        }
    }

    private func approve(_ req: PairingPendingEntry) async {
        actingIDs.insert(req.requestID)
        notice = nil
        errorText = nil
        defer { actingIDs.remove(req.requestID) }
        do {
            _ = try await appState.performAdmin { client, config in
                try await client.pairingApprove(
                    config: config,
                    platform: req.platform,
                    requestID: req.requestID
                )
            }
            await loadPairing()
            notice = "已批准 \(req.userName)（\(req.platform)）。"
            Haptics.success()
        } catch {
            errorText = (error as? HermesError)?.userMessage ?? "批准失败，请下拉刷新重试。"
            Haptics.error()
        }
    }

    private func revoke(_ user: PairingApprovedEntry) async {
        actingIDs.insert(user.id)
        notice = nil
        errorText = nil
        defer { actingIDs.remove(user.id) }
        do {
            try await appState.performAdmin { client, config in
                try await client.pairingRevoke(
                    config: config,
                    platform: user.platform,
                    userID: user.userID
                )
            }
            await loadPairing()
            notice = "已撤销 \(user.userName) 的访问权限。"
            Haptics.success()
        } catch {
            errorText = (error as? HermesError)?.userMessage ?? "撤销失败，请下拉刷新重试。"
            Haptics.error()
        }
    }

    private func clearPending() async {
        notice = nil
        errorText = nil
        do {
            _ = try await appState.performAdmin { client, config in
                try await client.pairingClearPending(config: config)
            }
            await loadPairing()
            notice = "已清空待批配对申请。"
            Haptics.success()
        } catch {
            errorText = (error as? HermesError)?.userMessage ?? "清空失败，请稍后重试。"
            Haptics.error()
        }
    }

    private func quietRow(_ text: String) -> some View {
        Text(text)
            .font(.body)
            .foregroundStyle(Palette.inkSecondary)
            .listRowSeparator(.hidden)
            .listRowInsets(rowInsets)
            .padding(.vertical, OneDayMetrics.spacingXS)
    }

    private var rowInsets: EdgeInsets {
        EdgeInsets(
            top: 0,
            leading: OneDayMetrics.hubGutter,
            bottom: 0,
            trailing: OneDayMetrics.hubGutter
        )
    }
}
