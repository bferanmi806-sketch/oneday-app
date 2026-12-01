import OneDayCore
import OneDayDesign
import SwiftUI

/// 运行中「必须动手」舱：审批 / 澄清 / 分身·待办 / 待发队列。
/// 「回复中」状态归顶栏胶囊；停止归发送键变形；后台 CLI
/// 步骤不进本舱——避免与既有功能三处重复。
struct ChatLiveRunDockView: View {
    /// 需用户看/点的卡（分身／清单／澄清等）
    let liveToolCards: [ToolCard]
    let canSteer: Bool
    let pendingApproval: RunApprovalPrompt?
    let pendingClarify: RunClarifyPrompt?
    /// 客户端工具现调的只读状态卡数据（2026-12-02
    /// 试点）：执行自动完成、卡只负责「让用户看见
    /// 在读什么」，无按钮、不等点按（设计稿 §3.4）
    var pendingClientTool: RunClientToolPrompt? = nil
    let onSteer: (String) -> Void
    let onRespondApproval: (RunApprovalPrompt, String) -> Void
    let onRespondClarify: (RunClarifyPrompt, String) -> Void
    var queuedMessages: [String] = []
    var onQueueMessage: ((String) -> Void)? = nil
    var onPromoteQueuedToSteer: ((Int) -> Void)? = nil
    var onRemoveQueued: ((Int) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showToolStream = false
    @State private var showSteerInput = false
    @State private var showQueueList = true
    @State private var steerText = ""
    @State private var clarifyInput = ""

    private struct SpecialistCapsuleItem: Identifiable {
        let id: String
        let name: String
        let isRunning: Bool
        let isFailed: Bool
    }

    private var parallelSpecialistCapsules: [SpecialistCapsuleItem] {
        var items: [SpecialistCapsuleItem] = []
        for card in liveToolCards {
            guard let delegation = SubagentDelegationParser.parse(from: card) else { continue }
            for (idx, task) in delegation.tasks.enumerated() {
                let label = (task.profile?.isEmpty == false) ? task.profile! : "分身 \(idx + 1)"
                items.append(SpecialistCapsuleItem(
                    id: "\(card.id)-\(idx)-\(label)",
                    name: label,
                    isRunning: delegation.state == .running,
                    isFailed: delegation.state == .failed
                ))
            }
        }
        return items
    }

    private var latestTodoItems: [TodoChecklistItem] {
        for card in liveToolCards.reversed() {
            if let items = TodoChecklistParser.parse(from: card), !items.isEmpty {
                return items
            }
        }
        return []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OneDayMetrics.spacingS) {
            // 仅在有待动手内容时给一条轻操作行（纠偏）；
            // 状态词 / 停止键已在顶栏与发送键，不重复。
            if canSteer && pendingApproval == nil && pendingClarify == nil && pendingClientTool == nil {
                HStack(spacing: OneDayMetrics.spacingS) {
                    Spacer(minLength: 0)
                    Button {
                        withAnimation(
                            MotionTokens.resolved(
                                MotionTokens.swap, reduceMotion: reduceMotion
                            )
                        ) {
                            showSteerInput.toggle()
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.triangle.turn.up.right.diamond.fill")
                                .font(.caption2)
                            Text("纠偏")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(showSteerInput ? Palette.onPrimary : Palette.primary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            showSteerInput ? Palette.primary : Palette.primaryTint,
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.odPressable)
                }
            }

            // 并行干活态：分身 / 待办胶囊（用户要看进度才留）
            if !parallelSpecialistCapsules.isEmpty || !latestTodoItems.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if !latestTodoItems.isEmpty {
                            let done = latestTodoItems.filter { $0.status == .completed }.count
                            let activeTitle = latestTodoItems.first(where: { $0.status == .inProgress })?.content
                            Button {
                                withAnimation(MotionTokens.resolved(MotionTokens.swap, reduceMotion: reduceMotion)) {
                                    showToolStream.toggle()
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: done == latestTodoItems.count ? "checkmark.circle.fill" : "checklist")
                                        .font(.caption2)
                                        .foregroundStyle(done == latestTodoItems.count ? Palette.success : Palette.primary)
                                    Text("清单 \(done)/\(latestTodoItems.count)")
                                        .font(.caption2.monospacedDigit().weight(.semibold))
                                        .foregroundStyle(Palette.ink)
                                    if let activeTitle, !activeTitle.isEmpty {
                                        Text("· \(activeTitle)")
                                            .font(.caption2)
                                            .foregroundStyle(Palette.inkSecondary)
                                            .lineLimit(1)
                                            .frame(maxWidth: 140, alignment: .leading)
                                    }
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Palette.primaryTint, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        ForEach(parallelSpecialistCapsules) { item in
                            Button {
                                withAnimation(MotionTokens.resolved(MotionTokens.swap, reduceMotion: reduceMotion)) {
                                    showToolStream = true
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    if item.isRunning {
                                        ProgressView().controlSize(.mini)
                                    } else {
                                        Image(systemName: item.isFailed ? "xmark.circle.fill" : "checkmark.circle.fill")
                                            .font(.caption2)
                                            .foregroundStyle(item.isFailed ? Palette.danger : Palette.success)
                                    }
                                    Text(item.name)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Palette.ink)
                                        .lineLimit(1)
                                    Text(item.isRunning ? "执行中" : (item.isFailed ? "异常" : "已完成"))
                                        .font(.caption2)
                                        .foregroundStyle(Palette.inkSecondary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Palette.pageBG, in: Capsule())
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Palette.hairline, lineWidth: 0.75)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .transition(.opacity)
            }

            // 运行中实时审批卡片（POST /v1/runs/{id}/approval）
            if let approval = pendingApproval {
                liveApprovalCard(approval)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .move(edge: .top).combined(with: .opacity)
                    )
            }

            // 运行中多选澄清卡片（POST /v1/runs/{id}/clarify）
            if let clarify = pendingClarify {
                liveClarifyCard(clarify)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .move(edge: .top).combined(with: .opacity)
                    )
            }

            // 客户端工具现调状态卡（只读：让用户看见
            // 正在读什么，执行完由事件流自动收起）
            if let clientTool = pendingClientTool {
                liveClientToolCard(clientTool)
                    .transition(.opacity)
            }

            // 中途插话纠偏 / 排队追加输入栏
            if showSteerInput && canSteer && pendingApproval == nil && pendingClarify == nil && pendingClientTool == nil {
                HStack(spacing: OneDayMetrics.spacingS) {
                    TextField("中途纠偏或排队下一句…", text: $steerText)
                        .font(.footnote)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Palette.pageBG, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Palette.hairline, lineWidth: 1)
                        )
                        .submitLabel(.send)
                        .onSubmit { submitSteer() }

                    if let onQueueMessage {
                        Button("排队") {
                            let trimmed = steerText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            steerText = ""
                            onQueueMessage(trimmed)
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Palette.primaryTint, in: Capsule())
                        .disabled(steerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    Button("插入") { submitSteer() }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(
                            steerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                ? Palette.inkMuted : Palette.primary,
                            in: Capsule()
                        )
                        .disabled(steerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .transition(.move(edge: .top).combined(with: .opacity))
            }

            // 待发消息队列管理条（本轮完成后自动按序发送，或一键转为立即纠偏）
            if !queuedMessages.isEmpty {
                Divider().overlay(Palette.hairline)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Label("待发队列（\(queuedMessages.count) 条，本轮结束自动发送）", systemImage: "text.badge.plus")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Palette.inkSecondary)
                        Spacer()
                        Button(showQueueList ? "收起" : "展开") {
                            withAnimation(
                                MotionTokens.resolved(
                                    MotionTokens.swap, reduceMotion: reduceMotion
                                )
                            ) { showQueueList.toggle() }
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Palette.primary)
                    }
                    if showQueueList {
                        ForEach(Array(queuedMessages.enumerated()), id: \.offset) { idx, msg in
                            HStack(spacing: 6) {
                                Text("\(idx + 1). \(msg)")
                                    .font(.caption)
                                    .foregroundStyle(Palette.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                if canSteer, let onPromoteQueuedToSteer {
                                    Button("立即插话") { onPromoteQueuedToSteer(idx) }
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Palette.primary)
                                }
                                if let onRemoveQueued {
                                    Button {
                                        onRemoveQueued(idx)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(Palette.inkMuted)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(Palette.pageBG, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
                .transition(.opacity)
            }

            // 展开的实时工具流（分身 / CLI / 云电脑原生卡片）
            if showToolStream && !liveToolCards.isEmpty {
                Divider().overlay(Palette.hairline)
                ScrollView {
                    VStack(spacing: OneDayMetrics.spacingS) {
                        ForEach(liveToolCards) { card in
                            liveCardRow(card)
                        }
                    }
                }
                .frame(maxHeight: 220)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            Palette.surface,
            in: RoundedRectangle(cornerRadius: OneDayMetrics.radiusCard, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OneDayMetrics.radiusCard, style: .continuous)
                .strokeBorder(
                    (pendingApproval != nil || pendingClarify != nil)
                        ? Palette.warning.opacity(0.55)
                        : Palette.hairline,
                    lineWidth: 1
                )
        )
        .padding(.horizontal, OneDayMetrics.spacingSM)
    }

    @ViewBuilder
    private func liveApprovalCard(_ approval: RunApprovalPrompt) -> some View {
        VStack(alignment: .leading, spacing: OneDayMetrics.spacingS) {
            Divider().overlay(Palette.warning.opacity(0.35))
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                    .font(.subheadline)
                    .foregroundStyle(Palette.warning)
                Text(approval.description)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.tintOrange, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            if !approval.command.isEmpty {
                Text(approval.command)
                    .font(.caption.monospaced())
                    .foregroundStyle(Palette.ink)
                    .lineLimit(3)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.pageBG, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            HStack(spacing: OneDayMetrics.spacingS) {
                if approval.choices.contains("once") {
                    Button("仅本次允许") {
                        onRespondApproval(approval, "once")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Palette.primary, in: Capsule())
                    .buttonStyle(.odPressable)
                }
                if approval.choices.contains("session") {
                    Button("本会话允许") {
                        onRespondApproval(approval, "session")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.tintSkyInk)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Palette.tintSky, in: Capsule())
                    .buttonStyle(.odPressable)
                }
                Spacer(minLength: 0)
                Button("拒绝") {
                    onRespondApproval(approval, "deny")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.danger)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Palette.danger.opacity(0.12), in: Capsule())
                .buttonStyle(.odPressable)
            }
        }
    }

    /// 客户端工具状态卡：图标随类目（定位/日历/提
    /// 醒），文案走 RunClientToolPrompt.statusText
    /// 的人话句；无任何按钮——只读免审批，关供靠
    /// 系统权限与 App 内开关（单一真源）
    @ViewBuilder
    private func liveClientToolCard(
        _ prompt: RunClientToolPrompt
    ) -> some View {
        let icon: String = {
            switch prompt.toolName {
            case ClientToolName.location: return "location.fill"
            case ClientToolName.calendar: return "calendar"
            case ClientToolName.reminders: return "checklist"
            default: return "iphone"
            }
        }()
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(Palette.primary)
            Text(prompt.statusText)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            ProgressView().controlSize(.mini)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Palette.primaryTint,
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
    }

    @ViewBuilder
    private func liveClarifyCard(_ clarify: RunClarifyPrompt) -> some View {
        // P4：大点击选项 +「其他」；琥珀「你的回合」
        let primaryOptions = Array(clarify.options.prefix(3))
        VStack(alignment: .leading, spacing: OneDayMetrics.spacingS) {
            Divider().overlay(Palette.warning.opacity(0.35))
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "hand.tap.fill")
                    .font(.subheadline)
                    .foregroundStyle(Palette.warning)
                Text(clarify.question)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.tintOrange, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            if !primaryOptions.isEmpty {
                VStack(spacing: 8) {
                    ForEach(primaryOptions, id: \.self) { option in
                        Button {
                            onRespondClarify(clarify, option)
                        } label: {
                            Text(option)
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(Palette.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .background(
                                    Palette.pageBG,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(Palette.warning.opacity(0.35), lineWidth: 1)
                                )
                        }
                        .buttonStyle(.odPressable)
                    }
                }
            }

            HStack(spacing: OneDayMetrics.spacingS) {
                TextField("其他…", text: $clarifyInput)
                    .font(.footnote)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        Palette.pageBG,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Palette.hairline, lineWidth: 1)
                    )
                    .submitLabel(.send)
                    .onSubmit { submitClarify(clarify) }

                Button("发送") { submitClarify(clarify) }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.onPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        clarifyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? Palette.inkMuted : Palette.primary,
                        in: Capsule()
                    )
                    .disabled(clarifyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    @ViewBuilder
    private func liveCardRow(_ card: ToolCard) -> some View {
        if let todoItems = TodoChecklistParser.parse(from: card), !todoItems.isEmpty {
            TodoChecklistCardView(items: todoItems)
        } else if let subagent = SubagentDelegationParser.parse(from: card) {
            SubagentDelegationCardView(card: subagent)
        } else if let terminal = TerminalExecutionParser.parse(from: card) {
            TerminalExecutionCardView(card: terminal)
        } else {
            LiveActivityStepRow(card: card)
        }
    }

    /// 直播步一行（活动规格新卡面，与活动页共用
    /// ActivityStepRowView）：首见时刻由本行 state
    /// 钉住——events 通道不带步时刻，落定后活动页
    /// 以 transcript 的真实时刻重建
    private struct LiveActivityStepRow: View {
        let card: ToolCard
        @State private var firstSeenAt = Date()

        var body: some View {
            ActivityStepRowView(
                record: ActivityStepFactory.record(
                    from: card, sessionID: "",
                    startedAt: firstSeenAt.timeIntervalSince1970
                ),
                isLast: true, showsRail: false
            )
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                Palette.pageBG,
                in: RoundedRectangle(
                    cornerRadius: 9, style: .continuous
                )
            )
        }
    }

    private func submitSteer() {
        let trimmed = steerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        steerText = ""
        showSteerInput = false
        onSteer(trimmed)
    }

    private func submitClarify(_ clarify: RunClarifyPrompt) {
        let trimmed = clarifyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        clarifyInput = ""
        onRespondClarify(clarify, trimmed)
    }
}
