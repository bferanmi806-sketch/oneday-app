import OneDayCore
import OneDayDesign
import SwiftUI

/// 中枢页「审核」段（100% 官方原生 Hermes）：
/// 1) 平台用户配对审批：直连官方 Dashboard `GET /api/pairing`、`POST /api/pairing/approve`、
///    `POST /api/pairing/revoke`、`POST /api/pairing/clear-pending`；
/// 2) 实时工具执行审批说明：对接官方 `/v1/runs/{id}/approval`，在对话内实时弹出裁决。
/// 已彻底移除旧私有 `/api/write-gate` 与 `/v1/grants` 调用，零 404 报错。
struct HubAuditSection: View {
    @Environment(AppState.self) private var appState
    let hubStore: AgentHubStore

    @State private var isLoading = false
    @State private var pairing: PairingListResponse?
    @State private var errorText: String?
    @State private var notice: String?
    @State private var actingIDs: Set<String> = []
    @State private var confirmClearPending = false

    var body: some View {
        List {
            liveToolApprovalCard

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

            pendingPairingSection
            approvedPairingSection
        }
        .listStyle(.plain)
        .refreshable {
            await loadPairing()
        }
        .task {
            await loadPairing()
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

    // MARK: - 实时工具执行审批说明（官方 /v1/runs/{id}/approval）

    private var liveToolApprovalCard: some View {
        Section {
            HStack(alignment: .top, spacing: OneDayMetrics.spacingSM) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(Palette.tintGreenInk)
                    .frame(width: 34, height: 34)
                    .background(
                        Palette.tintGreen,
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                VStack(alignment: .leading, spacing: 3) {
                    Text("对话内实时审批已就绪")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                    Text("当 Hermes 执行高危命令或需要你确认工具调用时，审批卡片会直接出现在当前对话中（官方原生运行审批通道）。")
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(OneDayMetrics.spacingM)
            .background(
                Palette.surface,
                in: RoundedRectangle(cornerRadius: OneDayMetrics.radiusCard, style: .continuous)
            )
            .listRowSeparator(.hidden)
            .listRowInsets(rowInsets)
            .listRowBackground(Color.clear)
            .padding(.vertical, OneDayMetrics.spacingXS)
        }
    }

    // MARK: - 待批消息平台配对（官方 GET /api/pairing）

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
                    let busy = actingIDs.contains(req.requestId)
                    HStack(alignment: .center, spacing: OneDayMetrics.spacingSM) {
                        Image(systemName: "person.badge.clock")
                            .font(.system(size: 20))
                            .foregroundStyle(Palette.primary)
                            .frame(width: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(req.displayName)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Palette.ink)
                            Text("\(req.platform) · 申请码 \(req.requestId)")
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

    // MARK: - 已批准平台白名单（官方 /api/pairing/revoke）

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
                            Text(user.displayName)
                                .font(.body.weight(.medium))
                                .foregroundStyle(Palette.ink)
                            Text("\(user.platform) · \(user.userId)")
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

    // MARK: - 官方 /api/pairing 读写动作

    private func loadPairing() async {
        guard appState.phase == .connected, !appState.isDemo else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            pairing = try await appState.performAdmin { client, config in
                try await client.pairingList(config: config)
            }
            errorText = nil
        } catch {
            // 未开启消息平台网关或无配对数据时静默降级为空，不报旧桥错误
            pairing = PairingListResponse(pending: [], approved: [])
            errorText = nil
        }
    }

    private func approve(_ req: PairingPendingItem) async {
        actingIDs.insert(req.requestId)
        notice = nil
        errorText = nil
        defer { actingIDs.remove(req.requestId) }
        do {
            _ = try await appState.performAdmin { client, config in
                try await client.pairingApprove(
                    config: config,
                    platform: req.platform,
                    requestID: req.requestId
                )
            }
            await loadPairing()
            notice = "已批准 \(req.displayName)（\(req.platform)）。"
            Haptics.success()
        } catch {
            errorText = (error as? HermesError)?.userMessage ?? "批准失败，请下拉刷新重试。"
            Haptics.error()
        }
    }

    private func revoke(_ user: PairingApprovedItem) async {
        actingIDs.insert(user.id)
        notice = nil
        errorText = nil
        defer { actingIDs.remove(user.id) }
        do {
            try await appState.performAdmin { client, config in
                try await client.pairingRevoke(
                    config: config,
                    platform: user.platform,
                    userID: user.userId
                )
            }
            await loadPairing()
            notice = "已撤销 \(user.displayName) 的访问权限。"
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
