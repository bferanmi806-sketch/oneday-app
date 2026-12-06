import Foundation
import OneDayCore
import OneDayDesign
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// 同步制视图（0.36.14 立制，0.36.18 改「权限即
/// 同步」终形态）：详情页只剩一个权限开关＋安静
/// 状态字＋同步记录，照片/步数两件的详情页也在
/// 本文件。文案口径：说人话、零行话——存哪、新
/// 到什么时候、怎么删，一句说清、不成段

private func syncSectionHeader(_ title: String) -> some View {
    Text(title)
        .font(.sectionLabel)
        .foregroundStyle(DesignTokens.secondaryText)
        .textCase(nil)
}

private let syncRowInsets = EdgeInsets(
    top: 0, leading: 20, bottom: 0, trailing: 20
)

// MARK: - 详情页权限开关区（0.36.18 终形态）

struct DeviceSyncSection: View {
    @Environment(AppState.self) private var appState
    let source: DeviceSourceID

    @State private var showDeleteDialog = false
    @State private var actionNote: String?
    @State private var shareItem: FileShareItem?

    /// 只挂在五个同步数据集的详情页上（调用点已限死）
    private var dataset: DeviceSyncDataset {
        DeviceSyncDataset.fromSource(source)!
    }
    private var sync: DeviceSyncController { appState.deviceSync }
    private var session: DeviceSessionController {
        appState.deviceSession
    }
    private var permission: DevicePermissionState {
        session.permissions[source] ?? .notDetermined
    }
    private var status: DeviceSyncDatasetStatus? {
        sync.statuses[dataset]
    }
    private var hasCopy: Bool {
        status?.synced == true || sync.receipts[dataset] != nil
    }

    private var countLine: String? {
        if let status, status.synced {
            return "\(status.itemCount) \(dataset.countUnit)"
        }
        if let receipt = sync.receipts[dataset] {
            return "\(receipt.count) \(dataset.countUnit)"
        }
        return nil
    }

    private var freshnessLine: String? {
        if let status, status.synced {
            // 桥的人话新鲜度是整句现成的（与工具答
            // 案同源），在手就原样用，不二次拼装
            if let bridgeText = status.freshness,
               !bridgeText.isEmpty
            {
                return bridgeText
            }
            if let syncedAt = status.syncedAt {
                return DeviceSyncPresentation.freshnessLine(
                    syncedAt: syncedAt, now: Date(),
                    pendingWrite: status.pendingWrite
                )
            }
        }
        if let receipt = sync.receipts[dataset] {
            return DeviceSyncPresentation.freshnessLine(
                syncedAt: Date(
                    timeIntervalSince1970: receipt.syncedAt
                ),
                now: Date(), pendingWrite: false
            )
        }
        return nil
    }

    /// 状态字一行：副本条数 · 数据新到（安静呈现，
    /// 不摆行、不带控件）
    private var copyStatusLine: String? {
        guard let countLine else { return nil }
        var parts = ["服务器上的副本 \(countLine)"]
        if let freshnessLine { parts.append(freshnessLine) }
        return parts.joined(separator: " · ")
    }

    /// 权限关但副本还在（完全停供的用户面说法：
    /// 查不到、副本保留、重开恢复）
    private var revokedLine: String? {
        guard !permission.isUsable, hasCopy else { return nil }
        return "权限已关：智能体现在查不到这一件。服务器上的副本还在，重新打开权限就会恢复。"
    }

    private var expiredLine: String? {
        guard status?.expired == true, revokedLine == nil
        else { return nil }
        return "这份副本超过一天没更新了：回到 App 前台会自动同步一次。"
    }

    /// 本件同步日志（新在上，控制器与偏好同值）
    private var logEntries: [DeviceSyncLogEntry] {
        sync.logs[dataset] ?? []
    }

    /// 唯一的开关：绑真实权限状态（Core 映射一处
    /// 真源），显示永远回读现态、不认本地偏好
    private var switchBinding: Binding<Bool> {
        Binding(
            get: { DeviceSyncControl.switchIsOn(permission) },
            set: { newValue in
                if newValue { turnOn() } else { turnOff() }
            }
        )
    }

    /// 拨开（用户亲定语义）：未决定——先落日志
    /// 「正在开启」，再发那一次系统请求，授权到
    /// 手当场补首轮自动同步；已决定为不可用（系
    /// 统不再弹窗）——跳系统设置；已授权不会走
    /// 到这里（开关本就呈开态）
    private func turnOn() {
        switch DeviceSyncControl.toggleOnAction(for: permission) {
        case .requestPermission:
            sync.noteEnabling(dataset)
            actionNote = nil
            Task {
                await session.requestAccess(for: source)
                if DeviceSyncControl.switchIsOn(
                    session.permissions[source] ?? .notDetermined
                ) {
                    await sync.detailPageCheck(
                        dataset: dataset, config: appState.config
                    )
                }
            }
        case .openSettings:
            openSystemSettings()
        case .alreadyOn:
            break
        }
    }

    /// 拨关（用户亲定语义）：跳系统设置由用户亲
    /// 手关权限——App 关不掉、也不假装已关；关没
    /// 关成，回前台按真实状态回读，停供与日志记
    /// 账在状态上报里落
    private func turnOff() {
        openSystemSettings()
    }

    private func openSystemSettings() {
        if let url = URL(
            string: UIApplication.openSettingsURLString
        ) {
            UIApplication.shared.open(url)
        }
    }

    var body: some View {
        Group {
            Section {
                Toggle(isOn: switchBinding) {
                    VStack(alignment: .leading, spacing: OneDayMetrics.spacingMicro) {
                        Text("访问权限")
                            .font(.rowTitleL)
                            .foregroundStyle(DesignTokens.primaryText)
                        Text(
                            DeviceSyncControl.switchIsOn(permission)
                                ? "开着：自动同步到你的服务器，智能体可以查"
                                : "关着：智能体用不了这一件"
                        )
                        .font(.footnote)
                        .foregroundStyle(DesignTokens.secondaryText)
                    }
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)

                statusBlock

                // §468（规格 A-4）：手动同步入口恢复
                // ——只推这一件，成败由回读服务端时
                // 刻判（manualSync），失败原因走
                // statusBlock 的红字行显形
                Button {
                    Task {
                        await sync.manualSync(
                            dataset, config: appState.config
                        )
                    }
                } label: {
                    Text("立即同步这一件")
                }
                .disabled(sync.isRunning(dataset))

                if hasCopy {
                    Button(role: .destructive) {
                        showDeleteDialog = true
                    } label: {
                        Text("删除服务器上的副本")
                    }
                }
                if let actionNote {
                    Text(actionNote)
                        .font(.footnote)
                        .foregroundStyle(DesignTokens.secondaryText)
                }
            }
            .listRowBackground(DesignTokens.rowBackground)
            .listRowInsets(syncRowInsets)

            diagnosisSection

            logSection
        }
        .task {
            // 触发③：进页补查（过期才真跑同步）
            await sync.detailPageCheck(
                dataset: dataset, config: appState.config
            )
        }
        .confirmAlert(
            isPresented: $showDeleteDialog,
            title: "删掉服务器上的\(dataset.label)副本？",
            message: "删的只是服务器上的这一份副本；手机上的数据、系统权限都不动。",
            actionTitle: "删除"
        ) {
            Task {
                let ok = await sync.deleteCopy(
                    dataset, config: appState.config
                )
                actionNote = ok
                    ? "副本已删除。权限还开着，下次打开 App 会自动重新同步回来；不想再同步就关掉上方开关。"
                    : "没删成，检查服务器连接后再试。"
            }
        }
    }

    /// 开关下方的安静状态字：同步中/停供/失败/副
    /// 本现状，互斥优先、如实报——只是一行小字，
    /// 不摆行、不带控件（立即同步钮在状态字下方，
    /// §468 按规格 A-4 恢复；自动重试仍在回前台/
    /// 数据变更时发生）
    @ViewBuilder
    private var statusBlock: some View {
        if sync.isRunning(dataset) {
            HStack(spacing: OneDayMetrics.spacingSM) {
                ProgressView()
                Text(sync.progress[dataset] ?? "同步中…")
                    .font(.footnote)
                    .foregroundStyle(DesignTokens.secondaryText)
            }
        } else if let revokedLine {
            Text(revokedLine)
                .font(.footnote)
                .foregroundStyle(DesignTokens.secondaryText)
        } else if let error = sync.lastErrors[dataset] {
            Text(error)
                .font(.footnote)
                .foregroundStyle(DesignTokens.danger)
        } else if let copyStatusLine {
            Text(copyStatusLine)
                .font(.footnote)
                .foregroundStyle(DesignTokens.secondaryText)
            if let expiredLine {
                Text(expiredLine)
                    .font(.footnote)
                    .foregroundStyle(DesignTokens.warningText)
            }
        }
    }

    /// 诊断段（§468，规格 A-3/A-6）：最近一次前
    /// 台自检的结论、全量退避状态、同步基线（回
    /// 执有无与最近成功时刻）——断供时先看这里，
    /// 不许再出现「什么记录都没有」的黑箱
    private var diagnosisSection: some View {
        Section {
            if let check = sync.lastSelfChecks[dataset] {
                diagnosisRow(
                    "最近自检",
                    "\(check.outcomeLine) · \(DeviceSyncPresentation.dayLabel(Date(timeIntervalSince1970: check.at), now: Date()))"
                )
            } else {
                diagnosisRow("最近自检", "还没有自检过")
            }
            if let receipt = sync.receipts[dataset] {
                diagnosisRow(
                    "同步基线",
                    "最近成功 \(DeviceSyncPresentation.dayLabel(Date(timeIntervalSince1970: receipt.syncedAt), now: Date()))"
                )
            } else {
                diagnosisRow("同步基线", "还没有成功同步过")
            }
            if let backoff = sync.backoffs[dataset],
               backoff.failureCount > 0,
               let next = backoff.nextAllowedAt, next > Date()
            {
                diagnosisRow(
                    "全量退避",
                    "连续失败 \(backoff.failureCount) 次，下次可试 \(DeviceSyncPresentation.dayLabel(next, now: Date()))"
                )
            }
            // 2026-12-02 通则：诊断段与同步记录同属
            // 诊断类文本——整段导出（诊断三行＋同步
            // 记录全条）走文件分享，不再只能逐行看
            Button {
                shareItem = try? FileShareItem.write(
                    data: Data(syncDiagnosticsText().utf8),
                    name: "device-sync-diagnostics.txt"
                )
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    Image(systemName: "square.and.arrow.up")
                        .foregroundStyle(DesignTokens.accent)
                    Text("导出诊断与同步记录")
                        .font(.footnote)
                        .foregroundStyle(DesignTokens.accent)
                    Spacer(minLength: OneDayMetrics.spacingS)
                }
            }
            .buttonStyle(.plain)
        } header: {
            syncSectionHeader("诊断")
        }
        .listRowBackground(DesignTokens.rowBackground)
        .listRowInsets(syncRowInsets)
        .sheet(item: $shareItem) { item in
            FileShareSheet(url: item.url)
        }
    }

    /// 同步诊断全文（导出口）：诊断三行＋同步记录
    /// 全条（时间＋事由，与屏上同源呈现函数）
    private func syncDiagnosticsText() -> String {
        var lines = ["Hodie 设备同步诊断"]
        if let check = sync.lastSelfChecks[dataset] {
            lines.append(
                "最近自检：\(check.outcomeLine) · "
                    + DeviceSyncPresentation.dayLabel(
                        Date(timeIntervalSince1970: check.at), now: Date()
                    )
            )
        } else {
            lines.append("最近自检：还没有自检过")
        }
        if let receipt = sync.receipts[dataset] {
            lines.append(
                "同步基线：最近成功 "
                    + DeviceSyncPresentation.dayLabel(
                        Date(timeIntervalSince1970: receipt.syncedAt),
                        now: Date()
                    )
            )
        } else {
            lines.append("同步基线：还没有成功同步过")
        }
        if let backoff = sync.backoffs[dataset],
           backoff.failureCount > 0,
           let next = backoff.nextAllowedAt, next > Date()
        {
            lines.append(
                "全量退避：连续失败 \(backoff.failureCount) 次，下次可试 "
                    + DeviceSyncPresentation.dayLabel(next, now: Date())
            )
        }
        lines.append("")
        lines.append("同步记录（\(logEntries.count) 条）")
        for entry in logEntries {
            lines.append(
                DeviceSyncLogPresentation.timeText(
                    for: entry, now: Date()
                )
                    + " "
                    + DeviceSyncLogPresentation.line(
                        for: entry, dataset: dataset
                    )
            )
        }
        return lines
            .map { FeedbackDiagnosticSnapshot.scrub($0) }
            .joined(separator: "\n")
    }

    private func diagnosisRow(
        _ title: String, _ value: String
    ) -> some View {
        HStack(spacing: OneDayMetrics.spacingSM) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(DesignTokens.secondaryText)
            Spacer(minLength: OneDayMetrics.spacingS)
            Text(value)
                .font(.footnote)
                .foregroundStyle(DesignTokens.primaryText)
                .multilineTextAlignment(.trailing)
        }
    }

    /// 同步日志（用户亲定形态）：时间打头一行一
    /// 条——时间 12pt 次级色在前、事由脚注级常
    /// 规字重、数字等宽；发丝线分隔、密排；只有
    /// 失败行带红点＋红字。事件分类与存储上限沿
    /// 0.36.16 不变
    private var logSection: some View {
        Section {
            if logEntries.isEmpty {
                Text("还没有记录。")
                    .font(.footnote)
                    .foregroundStyle(DesignTokens.secondaryText)
            } else {
                ForEach(
                    Array(logEntries.enumerated()), id: \.offset
                ) { _, entry in
                    logRow(entry)
                }
            }
        } header: {
            syncSectionHeader("同步记录")
        }
        .listRowBackground(DesignTokens.rowBackground)
        .listRowInsets(syncRowInsets)
    }

    private func logRow(_ entry: DeviceSyncLogEntry) -> some View {
        let failed = DeviceSyncLogPresentation.isFailure(entry)
        return HStack(
            alignment: .firstTextBaseline,
            spacing: OneDayMetrics.spacingSM
        ) {
            NumberText(
                DeviceSyncLogPresentation.timeText(
                    for: entry, now: Date()
                ), font: .caption
            )
            .foregroundStyle(DesignTokens.secondaryText)
            if failed {
                Circle()
                    .fill(DesignTokens.danger)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
            }
            Text(
                DeviceSyncLogPresentation.line(
                    for: entry, dataset: dataset
                )
            )
            .font(.footnote)
            .foregroundStyle(failed ? DesignTokens.danger : DesignTokens.primaryText)
        }
        .padding(.vertical, OneDayMetrics.spacingMicro)
    }
}

// MARK: - 照片详情页
