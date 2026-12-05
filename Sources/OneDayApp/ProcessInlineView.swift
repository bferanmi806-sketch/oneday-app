import OneDayCore
import OneDayDesign
import SwiftUI

/// 过程时长文案（落定头行与直播头行共用）：<60 秒
/// 给「N 秒」，≥60 秒给「M 分 SS 秒」（秒两位补零）。
enum ProcessDurationText {
    static func format(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        if total < 60 {
            return L10n.format("%lld 秒", total)
        }
        return L10n.format(
            "%lld 分 %02lld 秒", total / 60, total % 60
        )
    }
}

/// 过程一步：思考段、工具步或旁白段。直播与落定
/// 同从有序部件派生（2026-12-05 有序部件重构）——
/// 直播展开区只出思考/工具（旁白气泡已在流内），
/// 落定折叠三类同列、旁白不再另起气泡。
struct ProcessInlineStep: Identifiable {
    enum Kind {
        case thought
        case progress
        case narration
    }

    let id: String
    let kind: Kind
    let text: String
    let detail: String?
    let at: Date?

    /// 直播部件 → 过程步：思考与工具按到达序
    static func liveSteps(
        from parts: [TurnPart]
    ) -> [ProcessInlineStep] {
        steps(from: parts, includeNarration: false)
    }

    /// 落定折叠部件 → 过程步：思考/旁白/工具同列原序
    static func foldSteps(
        from parts: [TurnPart]
    ) -> [ProcessInlineStep] {
        steps(from: parts, includeNarration: true)
    }

    private static func steps(
        from parts: [TurnPart], includeNarration: Bool
    ) -> [ProcessInlineStep] {
        parts.compactMap { part in
            switch part.kind {
            case .thinking:
                let text = part.text.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                guard !text.isEmpty else { return nil }
                return ProcessInlineStep(
                    id: part.id,
                    kind: .thought,
                    text: text,
                    detail: nil,
                    at: Date(
                        timeIntervalSinceReferenceDate: part.startedAt
                    )
                )
            case .tool:
                let title = part.toolTitle ?? part.toolName ?? "工具"
                var detail = part.toolSummary
                if part.toolFailed {
                    detail = [detail, "未成功"]
                        .compactMap { $0 }
                        .joined(separator: " · ")
                }
                return ProcessInlineStep(
                    id: part.id,
                    kind: .progress,
                    text: title,
                    detail: detail,
                    at: Date(
                        timeIntervalSinceReferenceDate: part.startedAt
                    )
                )
            case .narration:
                guard includeNarration else { return nil }
                let text = part.text.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                guard !text.isEmpty else { return nil }
                return ProcessInlineStep(
                    id: part.id,
                    kind: .narration,
                    text: text,
                    detail: nil,
                    at: Date(
                        timeIntervalSinceReferenceDate: part.startedAt
                    )
                )
            case .final, .interactive:
                return nil
            }
        }
    }
}

/// 原地展开区：左竖引用线＋灰字分段（先生 2026-12-05
/// 给图定版，DeepSeek 式）。摘要就绪时节数组替思考
/// 原文，工具步仍同列在后；其余状态显原文分段。
struct ProcessInlineContentView: View {
    let steps: [ProcessInlineStep]
    let summarySections: [ThinkingSummarySection]?
    let emptyText: String

    /// 摘要替思考原文后，工具步与旁白段仍同列原序
    private var progressSteps: [ProcessInlineStep] {
        steps.filter { $0.kind != .thought }
    }

    var body: some View {
        Group {
            if let summarySections, !summarySections.isEmpty {
                VStack(
                    alignment: .leading,
                    spacing: OneDayMetrics.spacingM
                ) {
                    ForEach(
                        Array(summarySections.enumerated()),
                        id: \.offset
                    ) { _, section in
                        ProcessSummarySectionBlock(section: section)
                    }
                    ForEach(progressSteps) { step in
                        ProcessInlineStepBlock(step: step)
                    }
                }
            } else if steps.isEmpty {
                Text(emptyText)
                    .font(.footnote)
                    .foregroundStyle(Palette.inkMuted)
            } else {
                VStack(
                    alignment: .leading,
                    spacing: OneDayMetrics.spacingM
                ) {
                    ForEach(steps) { step in
                        ProcessInlineStepBlock(step: step)
                    }
                }
            }
        }
        .padding(.leading, OneDayMetrics.spacingSM + 1)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(Palette.separator)
                .frame(width: 1)
        }
        .padding(.leading, OneDayMetrics.bubblePaddingH)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }
}

/// 摘要一节：小标题＋短段，灰字分段同式。
private struct ProcessSummarySectionBlock: View {
    let section: ThinkingSummarySection

    var body: some View {
        VStack(
            alignment: .leading,
            spacing: OneDayMetrics.spacingXS
        ) {
            Text(section.title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Palette.inkSecondary)
            ForEach(
                Array(
                    ProcessInlineStepBlock.paragraphs(section.body)
                        .enumerated()
                ),
                id: \.offset
            ) { _, paragraph in
                Text(paragraph)
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 过程一步的灰字块：思考段分段呈现，工具步紧凑
/// 灰行（小图标＋标题＋细节）。失败只以文字呈现，
/// 不标红（既有口径）。
struct ProcessInlineStepBlock: View {
    let step: ProcessInlineStep

    static func paragraphs(_ text: String) -> [String] {
        text.components(separatedBy: "\n\n")
            .map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        switch step.kind {
        case .thought, .narration:
            VStack(
                alignment: .leading,
                spacing: OneDayMetrics.spacingS
            ) {
                ForEach(
                    Array(Self.paragraphs(step.text).enumerated()),
                    id: \.offset
                ) { _, paragraph in
                    Text(paragraph)
                        .font(.footnote)
                        // 旁白是说出口的话、思考是心里的话：
                        // 同列灰字区内以墨色深浅分开
                        .foregroundStyle(
                            step.kind == .narration
                                ? Palette.ink
                                : Palette.inkSecondary
                        )
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .progress:
            HStack(
                alignment: .top,
                spacing: OneDayMetrics.spacingS
            ) {
                Image(systemName: "puzzlepiece.extension")
                    .font(.caption2)
                    .foregroundStyle(Palette.inkMuted)
                    .frame(width: 12)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(step.text)
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail = step.detail, !detail.isEmpty {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(Palette.inkMuted)
                            .lineSpacing(2)
                            .fixedSize(
                                horizontal: false, vertical: true
                            )
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

/// 落定态过程行（2026-12-05 先生给图定版）：灰字头
/// 「已思考（用时 X）· N 步」＋chevron（收起朝右、
/// 展开朝下），点按原地展开/收起，不弹 sheet。
/// 展开时经 onExpanded 取服务端摘要：返回 true 表示
/// 仍在生成中、本视图隔一秒再问，整理稿就绪且仍
/// 展开时换上；其余状态恒显原文。
struct ProcessInlineRowView: View {
    /// generating 轮询间隔：仅展开期间问，整理稿
    /// 就绪后最坏约一秒换稿（原两秒）
    static let summaryPollInterval: Duration = .seconds(1)

    let label: String
    let meta: String
    let expanded: Bool
    let steps: [ProcessInlineStep]
    let summarySections: [ThinkingSummarySection]?
    let onToggle: () -> Void
    let onExpanded: () async -> Bool

    var body: some View {
        VStack(
            alignment: .leading,
            spacing: expanded ? OneDayMetrics.spacingXS : 0
        ) {
            Button(action: onToggle) {
                HStack(spacing: OneDayMetrics.spacingXS) {
                    Text(label)
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                    Text(meta)
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkMuted)
                    Image(
                        systemName: expanded
                            ? "chevron.down" : "chevron.right"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.inkMuted)
                    Spacer(minLength: 0)
                }
                .padding(.leading, OneDayMetrics.bubblePaddingH)
                .frame(
                    maxWidth: .infinity,
                    minHeight: OneDayMetrics.minTapTarget,
                    alignment: .leading
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(label) \(meta)")
            .accessibilityValue(
                L10n.string(expanded ? "已展开" : "已收起")
            )
            .accessibilityHint(
                L10n.string(
                    expanded
                        ? "点按收起思考过程" : "点按展开思考过程"
                )
            )
            if expanded {
                ProcessInlineContentView(
                    steps: steps,
                    summarySections: summarySections,
                    emptyText: L10n.string("暂无过程记录")
                )
                .transition(.opacity)
            }
        }
        .task(id: expanded) {
            guard expanded else { return }
            var keepPolling = await onExpanded()
            while keepPolling, !Task.isCancelled {
                try? await Task.sleep(
                    for: Self.summaryPollInterval
                )
                guard !Task.isCancelled else { return }
                keepPolling = await onExpanded()
            }
        }
    }
}

/// 智能体活动行（直播态）：未展开时微光形态逐字不
/// 动；点按原地展开，头行活态「思考中 · 已用时」，
/// 展开区随回合生长，再点收起。
struct LiveActivityRowView: View {
    /// 文案派生结果（行构建拍定行高、行内定文案共用）
    enum Label: Equatable {
        /// 正文已在流：不成行（文本部件即尾元素，
        /// 行构建按 activity.rendersAsRow 判），
        /// 保留标签供修订口径；309 过程头形态退役
        case replying
        case tool(String)
        case title(String)
        case reasoning(String)
        case phase

        /// 行修订标签（模式切换即换修订、驱动行高更新）
        var revisionTag: String {
            switch self {
            case .replying: return "replying"
            case .tool: return "tool"
            case .title: return "title"
            case .reasoning: return "reasoning"
            case .phase: return "phase"
            }
        }
    }

    let store: ChatLiveTurnStore
    /// 相位词（agentActivity 派生、行构建拍快照）：思
    /// 考相位为「思考中…」，其余为发送/同步/发件箱文案
    let phaseLabel: String
    /// 相位词是否走微光（思考相位 true；等待相位 false）
    let phaseShimmers: Bool
    /// 是否原地展开（账本记账，行构建拍传入）
    let expanded: Bool
    /// 点按切换展开（无过程段时行内自关）
    let onToggle: (() -> Void)?

    /// 文案派生：活动状态由有序部件单源派生
    /// （Core `OrderedTurnParts.activity`：工具期
    /// 短语优先、正文在流 replying、滚动标题替思考
    /// 尾巴、无标题回落最新思考段尾巴、再否则相
    /// 位）；本处只把活动翻译成行文案。replying
    /// 不成行（行构建按 activity.rendersAsRow 判），
    /// 此处保留标签供修订口径
    static func derive(
        parts: [TurnPart], publishedTextEmpty: Bool,
        liveTitle: String?
    ) -> Label {
        let turn = OrderedTurnParts(parts: parts, isSettled: false)
        switch turn.activity(
            liveTitle: liveTitle,
            hasPublishedText: !publishedTextEmpty
        ) {
        case .none, .phase:
            return .phase
        case .replying:
            return .replying
        case .tool(let partID):
            let tool = parts.first { $0.id == partID }
            return .tool(
                ToolCardClassifier.capsuleStatusPhrase(
                    forToolName: tool?.toolName ?? "",
                    preview: tool?.toolSummary ?? ""
                )
            )
        case .thinking(let title):
            guard let title, !title.isEmpty else { return .phase }
            if title == liveTitle { return .title(title) }
            return .reasoning(title)
        }
    }

    private var hasProcess: Bool {
        // 过程代次触碰：思考原文增长只抬它，展开区
        // 据此重绘（部件本体不进观察面）
        _ = store.processGeneration
        return store.structureParts.contains {
            $0.kind == .thinking || $0.kind == .tool
        }
    }

    var body: some View {
        if expanded, hasProcess {
            VStack(
                alignment: .leading,
                spacing: OneDayMetrics.spacingXS
            ) {
                expandedHeader
                ProcessInlineContentView(
                    steps: ProcessInlineStep.liveSteps(
                        from: store.structureParts
                    ),
                    summarySections: nil,
                    emptyText: L10n.string("思考中")
                )
                .transition(.opacity)
            }
        } else {
            collapsedBody
        }
    }

    /// 展开头行：灰字「思考中 · 已用时 X · N 步」＋
    /// chevron 朝下，点按收起。
    private var expandedHeader: some View {
        let steps = ProcessInlineStep.liveSteps(
            from: store.structureParts
        )
        let startedAt = store.structureParts.first?.startedAt
        return Button {
            onToggle?()
        } label: {
            HStack(spacing: OneDayMetrics.spacingXS) {
                if let startedAt {
                    TimelineView(
                        .periodic(
                            from: Date(
                                timeIntervalSinceReferenceDate: startedAt
                            ),
                            by: 1
                        )
                    ) { context in
                        let elapsed = context.date
                            .timeIntervalSinceReferenceDate
                            - startedAt
                        Text(
                            L10n.format(
                                store.publishedText.isEmpty
                                    ? "思考中 · 已用时 %@ · %lld 步"
                                    : "已思考 · 已用时 %@ · %lld 步",
                                ProcessDurationText.format(
                                    max(elapsed, 1)
                                ),
                                steps.count
                            )
                        )
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                    }
                } else {
                    Text(
                        L10n.format(
                            store.publishedText.isEmpty
                                ? "思考中 · %lld 步"
                                : "已思考 · %lld 步",
                            steps.count
                        )
                    )
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                }
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.inkMuted)
                Spacer(minLength: 0)
            }
            .padding(.leading, OneDayMetrics.bubblePaddingH)
            .frame(
                maxWidth: .infinity,
                minHeight: OneDayMetrics.minTapTarget,
                alignment: .leading
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            L10n.string(
                store.publishedText.isEmpty
                    ? "思考中，已展开" : "已思考，已展开"
            )
        )
        .accessibilityHint(L10n.string("点按收起思考过程"))
    }

    /// 未展开形态：文案与微光照旧；有过程可展开时
    /// 文案后带 chevron 朝右（与落定行同式，先生
    /// 2026-12-05 亲点：思考进行中也要看得出能点
    /// 开看思考过程），整行点按原地展开。
    private var collapsedBody: some View {
        let label = Self.derive(
            parts: store.structureParts,
            publishedTextEmpty: store.publishedText.isEmpty,
            liveTitle: store.liveTitle
        )
        return Group {
            if let onToggle, hasProcess {
                Button(action: onToggle) {
                    content(
                        label, showsChevron: true,
                        startedAt: store.structureParts
                            .first?.startedAt
                    )
                }
                .buttonStyle(.plain)
                .accessibilityValue("已收起")
                .accessibilityHint("点按展开思考过程")
            } else {
                content(
                    label, showsChevron: false, startedAt: nil
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func content(
        _ label: Label, showsChevron: Bool,
        startedAt: TimeInterval?
    ) -> some View {
        HStack(spacing: OneDayMetrics.spacingXS) {
            Group {
                switch label {
                case .replying:
                    // 不成行，理论不可达；保留兜底渲染
                    LiveShimmerText(
                        text: "正在回复", bandColor: Palette.inkMuted
                    )
                case .tool(let phrase):
                    LiveShimmerText(
                        text: phrase, bandColor: Palette.inkMuted
                    )
                case .title(let title):
                    // 动态标题微光表进行中（开源通行口径），
                    // 换题淡入淡出不跳字（swap 档）
                    LiveShimmerText(
                        text: title, bandColor: Palette.inkMuted
                    )
                    .id(title)
                    .transition(.opacity)
                    .animation(MotionTokens.swap, value: title)
                case .reasoning(let text):
                    LiveShimmerText(
                        text: text, bandColor: Palette.inkMuted,
                        lineLimit: 2
                    )
                case .phase:
                    if phaseShimmers {
                        LiveShimmerText(
                            text: phaseLabel, bandColor: Palette.inkMuted
                        )
                    } else {
                        Text(phaseLabel)
                    }
                }
            }
            .font(.subheadline)
            .foregroundStyle(Palette.inkSecondary)
            if showsChevron, let startedAt {
                // 进行中已用时实时走秒（整秒，≥60 秒转
                // 分秒，与落定头行同格式单源）
                TimelineView(
                    .periodic(
                        from: Date(
                            timeIntervalSinceReferenceDate:
                                startedAt
                        ),
                        by: 1
                    )
                ) { context in
                    Text(
                        "· "
                            + ProcessDurationText.format(
                                max(
                                    context.date
                                        .timeIntervalSinceReferenceDate
                                        - startedAt,
                                    1
                                )
                            )
                    )
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Palette.inkMuted)
                    .lineLimit(1)
                }
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, OneDayMetrics.bubblePaddingH)
        .frame(minHeight: OneDayMetrics.minTapTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
