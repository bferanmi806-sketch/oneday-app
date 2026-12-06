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

/// 过程折叠 chevron（2026-12-06）：单一「›」随展开
/// 旋转 90° 朝下，与 iOS 原生 DisclosureGroup／ChatGPT
/// 同式——旧形态在 chevron.right／chevron.down 两个
/// 符号间硬切，展开收起时箭头瞬跳、不跟行高动画
struct ProcessDisclosureChevron: View {
    let expanded: Bool

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(DesignTokens.tertiaryText)
            .rotationEffect(.degrees(expanded ? 90 : 0))
            .animation(MotionTokens.disclosure, value: expanded)
            .accessibilityHidden(true)
    }
}

/// 过程一步：思考段、工具步或旁白段。直播与落定
/// 同从有序部件派生（2026-12-05 有序部件重构）——
/// 322：正文段永不进折叠，旁白段各成一泡；折叠
/// 只放服务端摘要（思考原文移出）＋工具步。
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
    /// 工具步小图标（按工具类别；思考/旁白为 nil）
    var symbol: String? = nil

    /// 工具类别 → SF Symbol（DeepSeek「搜索到 N 个网页」
    /// 放大镜、「已浏览」文档同式）
    static func symbol(forToolName name: String?) -> String {
        switch ToolCardClassifier.category(forToolName: name ?? "") {
        case .search: return "magnifyingglass"
        case .browser: return "doc.text"
        case .file: return "doc"
        case .terminal: return "terminal"
        case .memory: return "bookmark"
        case .vision: return "eye"
        case .desktop: return "desktopcomputer"
        default: return "puzzlepiece.extension"
        }
    }

    /// 直播部件 → 过程步：思考／工具按到达序。
    /// 322：旁白不进过程区（正文段是气泡，已在
    /// 流内另行呈现，不在此重复）；思考步仍取，
    /// 流式期只出占位行（保行位与步序、不露原文）
    static func liveSteps(
        from parts: [TurnPart]
    ) -> [ProcessInlineStep] {
        steps(
            from: parts, includeNarration: false,
            includeThought: true
        )
    }

    /// 落定折叠部件 → 过程步（322）：只取工具步。
    /// 思考原文移出（折叠只放服务端摘要）、旁白
    /// 不进折叠（正文段各成一泡）
    static func foldSteps(
        from parts: [TurnPart]
    ) -> [ProcessInlineStep] {
        steps(
            from: parts, includeNarration: false,
            includeThought: false
        )
    }

    private static func steps(
        from parts: [TurnPart], includeNarration: Bool,
        includeThought: Bool
    ) -> [ProcessInlineStep] {
        parts.compactMap { part in
            switch part.kind {
            case .thinking:
                guard includeThought else { return nil }
                let text = part.text.trimmingCharacters(
                    in: .whitespacesAndNewlines
                )
                // 整轮常驻：思考步原文未到也出步——
                // 占位行先占住行位与步序，渲染端只出
                // 占位、不露原文（步块按形态选渲染）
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
                    ),
                    symbol: symbol(forToolName: part.toolName)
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
            case .final, .interactive, .file:
                return nil
            }
        }
    }
}

/// 原地展开区：左竖引用线＋灰字分段（先生 2026-12-05
/// 给图定版，DeepSeek 式）。摘要就绪时节数组替思考
/// 原文，工具步仍同列在后；其余状态不显原文（占位
/// 或空文案由调用方定，322）。
struct ProcessInlineContentView: View {
    let steps: [ProcessInlineStep]
    let summarySections: [ThinkingSummarySection]?
    let emptyText: String
    /// 直播态才自动跟随最新行（落定展开态内容静
    /// 止、打开即从头看，不跟随）
    var followLive: Bool = false

    /// 思考块可见高上限（2026-12-06 照参考 App 逐
    /// 帧实测：内容区约 150pt，超了块内滚动、不顶页）
    static let maxVisibleHeight: CGFloat = 150
    /// 底部淡出带高（参考帧末行淡出约一行）
    private static let fadeHeight: CGFloat = 20
    /// 贴底判定容差
    private static let bottomTolerance: CGFloat = 8
    /// 跟随滚动缓动（参考帧新行平滑跟进）
    private static let followAnimation =
        Animation.easeOut(duration: 0.25)

    private static let scrollSpace = "thinking-content-scroll"
    private static let bottomID = "thinking-content-bottom"

    /// 块内滚动偏好键：底锚在滚动坐标系里的 maxY
    /// 与可见高，两数定贴底/可滚动。
    private struct ThinkingScrollBottomKey: PreferenceKey {
        static var defaultValue: CGFloat { 0 }
        static func reduce(
            value: inout CGFloat, nextValue: () -> CGFloat
        ) {
            value = nextValue()
        }
    }

    private struct ThinkingScrollHeightKey: PreferenceKey {
        static var defaultValue: CGFloat { 0 }
        static func reduce(
            value: inout CGFloat, nextValue: () -> CGFloat
        ) {
            value = nextValue()
        }
    }

    /// 手动上滑即停跟随、滑回底部即恢复（先生
    /// 2026-12-06 补点；行托管换 rootView 不换根，
    /// @State 随行键留存，行复用不串）
    @State private var followEnabled = true
    /// H4：减弱动效开启时跟随滚动无动画直达底部。
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAtBottom = true
    @State private var isScrollable = false
    @State private var scrollPhase: ScrollPhase = .idle
    @State private var scrollHeight: CGFloat = 0
    @State private var bottomMaxY: CGFloat = 0

    /// 内容代次：步数＋各步字数，思考原文流内
    /// 增长即抬，跟随据此触发。
    private var contentSignature: Int {
        var total = steps.count * 997
        for step in steps {
            total += step.text.count
                + (step.detail?.count ?? 0)
        }
        if let summarySections {
            total += summarySections.count * 991
            for section in summarySections {
                total += section.title.count
                    + section.body.count
            }
        }
        return total
    }
    /// H3：流式期隐藏思考原文。true 时思考步只出
    /// 占位行（保留行位与步序、不露原文）；工具步
    /// 照常（旁白段已不进过程区）。落定行默认
    /// false——用户主动点开且摘要缺失时才显原文。
    var hideThoughtText: Bool = false

    /// 摘要分支专用：摘要即思考的呈现，工具步仍
    /// 同列原序（旁白段已不进过程区），思考步不
    /// 在此重复出
    private var progressSteps: [ProcessInlineStep] {
        steps.filter { $0.kind != .thought }
    }

    /// 可见步：全步同列——思考步在直播态由步块渲
    /// 染成占位行，不再整段过滤（整轮常驻口径：
    /// 行位不许随相位消失）
    private var visibleSteps: [ProcessInlineStep] {
        steps
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                contentStack
                Color.clear
                    .frame(height: 0)
                    .id(Self.bottomID)
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(
                                key: ThinkingScrollBottomKey.self,
                                value: geo.frame(
                                    in: .named(Self.scrollSpace)
                                ).maxY
                            )
                        }
                    )
            }
            .coordinateSpace(name: Self.scrollSpace)
            .frame(maxHeight: Self.maxVisibleHeight)
            .background(
                GeometryReader { geo in
                    Color.clear.preference(
                        key: ThinkingScrollHeightKey.self,
                        value: geo.size.height
                    )
                }
            )
            .mask { fadeMask }
            .onPreferenceChange(
                ThinkingScrollBottomKey.self
            ) { maxY in
                bottomMaxY = maxY
                updateScrollState()
            }
            .onPreferenceChange(
                ThinkingScrollHeightKey.self
            ) { height in
                scrollHeight = height
                updateScrollState()
            }
            .onScrollPhaseChange { _, phase in
                scrollPhase = phase
                if phase == .idle {
                    followEnabled = isAtBottom
                }
            }
            .onChange(of: contentSignature) {
                followLatest(using: proxy)
            }
            .onAppear {
                followLatest(using: proxy, animated: false)
            }
        }
        .padding(.leading, OneDayMetrics.spacingSM + 1)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(DesignTokens.separator)
                .frame(width: 1)
        }
        .padding(.leading, OneDayMetrics.bubblePaddingH)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    /// 展开区本体（文案、折叠形态一律不动，只加
    /// 块内滚动）：原 Group 内容原样下移至此。
    private var contentStack: some View {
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
            } else if visibleSteps.isEmpty {
                Text(emptyText)
                    .font(.subheadline)
                    .foregroundStyle(DesignTokens.secondaryText)
            } else {
                VStack(
                    alignment: .leading,
                    spacing: OneDayMetrics.spacingM
                ) {
                    ForEach(visibleSteps) { step in
                        ProcessInlineStepBlock(
                            step: step,
                            thoughtAsPlaceholder: hideThoughtText
                        )
                    }
                }
            }
        }
    }

    /// 底部淡出罩：仅内容可滚动时淡出末行（参考帧
    /// 末行淡出约一行高），内容短时不遮字。
    private var fadeMask: some View {
        Group {
            if isScrollable, scrollHeight > 0 {
                let start = max(
                    0, 1 - Self.fadeHeight / scrollHeight
                )
                LinearGradient(
                    stops: [
                        .init(color: DesignTokens.scrimBlack, location: 0),
                        .init(color: DesignTokens.scrimBlack, location: start),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            } else {
                Rectangle()
            }
        }
    }

    /// 滚动位置结算：贴底与否＋是否可滚动；只有
    /// 用户手在滑（interacting/decelerating）时
    /// 才动跟随开关，程序跟随滚动不反写。
    private func updateScrollState() {
        let atBottom = bottomMaxY - scrollHeight
            <= Self.bottomTolerance
        isAtBottom = atBottom
        isScrollable = bottomMaxY
            > scrollHeight + Self.bottomTolerance
        if scrollPhase == .interacting
            || scrollPhase == .decelerating {
            followEnabled = atBottom
        }
    }

    /// 跟随到最新行：直播态＋跟随开时才动；手动
    /// 上滑已停跟随的不打扰，滑回底部再恢复。
    private func followLatest(
        using proxy: ScrollViewProxy, animated: Bool = true
    ) {
        guard followLive, followEnabled else { return }
        // H4：减弱动效开启时无动画直达底部，不走 0.25s easeOut。
        if animated, !reduceMotion {
            withAnimation(Self.followAnimation) {
                proxy.scrollTo(Self.bottomID, anchor: .bottom)
            }
        } else {
            proxy.scrollTo(Self.bottomID, anchor: .bottom)
        }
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
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(DesignTokens.secondaryText)
            ForEach(
                Array(
                    ProcessInlineStepBlock.paragraphs(section.body)
                        .enumerated()
                ),
                id: \.offset
            ) { _, paragraph in
                Text(paragraph)
                    .font(.subheadline)
                    .foregroundStyle(DesignTokens.secondaryText)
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
    /// 直播占位形态：思考步只出一行占位（保行位、
    /// 不露原文）；落定/原文形态为 false
    var thoughtAsPlaceholder: Bool = false

    static func paragraphs(_ text: String) -> [String] {
        text.components(separatedBy: "\n\n")
            .map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        switch step.kind {
        case .thought:
            if thoughtAsPlaceholder {
                // 直播占位行：圆点＋「思考中」一行——
                // 行位与步序在，原文不露（H3 口径）
                HStack(
                    alignment: .firstTextBaseline,
                    spacing: Self.bulletSpacing
                ) {
                    Text(verbatim: "•")
                        .font(.subheadline)
                        .foregroundStyle(DesignTokens.secondaryText)
                        .frame(width: Self.bulletWidth)
                        .accessibilityHidden(true)
                    Text(L10n.string("思考中"))
                        .font(.subheadline)
                        .foregroundStyle(DesignTokens.secondaryText)
                }
            } else {
                // 思考段前置圆点（DeepSeek 同式），段内多段落共用一点
                HStack(
                    alignment: .firstTextBaseline,
                    spacing: Self.bulletSpacing
                ) {
                    Text(verbatim: "•")
                        .font(.subheadline)
                        .foregroundStyle(DesignTokens.secondaryText)
                        .frame(width: Self.bulletWidth)
                        .accessibilityHidden(true)
                    paragraphsView
                }
            }
        case .narration:
            paragraphsView
        case .progress:
            HStack(
                alignment: .top,
                spacing: OneDayMetrics.spacingS
            ) {
                Image(systemName: step.symbol ?? "puzzlepiece.extension")
                    .font(.caption2)
                    .foregroundStyle(DesignTokens.tertiaryText)
                    .frame(width: 12)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(step.text)
                        .font(.subheadline)
                        .foregroundStyle(DesignTokens.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail = step.detail, !detail.isEmpty {
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(DesignTokens.secondaryText)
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

    /// 圆点列宽与间距（行高合成同口径扣宽）
    static let bulletWidth: CGFloat = 6
    static let bulletSpacing: CGFloat = 6

    private var paragraphsView: some View {
            VStack(
                alignment: .leading,
                spacing: OneDayMetrics.spacingS
            ) {
                ForEach(
                    Array(Self.paragraphs(step.text).enumerated()),
                    id: \.offset
                ) { _, paragraph in
                    Text(paragraph)
                        .font(.subheadline)
                        // 旁白是说出口的话、思考是心里的话：
                        // 同列灰字区内以墨色深浅分开
                        .foregroundStyle(
                            step.kind == .narration
                                ? DesignTokens.primaryText
                                : DesignTokens.secondaryText
                        )
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 落定态过程行（2026-12-06 对齐 ChatGPT／Claude／
/// DeepSeek）：灰字头「思考了 X 秒」＋摘要首行
/// 预览＋随展开旋转的 chevron，点按原地展开/收起，
/// 不弹 sheet；「· N 步」计数退役。
/// 摘要获取改为落定时即取（行一出现就取一次，不依
/// 赖用户点开展开；展开态轮询保留作补位）。摘要未
/// 就绪显「正在整理…」占位，永不直接摊原文；摘要
/// 失败给「查看原文」二级入口（默认不展）。
struct ProcessInlineRowView: View {
    /// generating 轮询间隔：仅展开期间问，整理稿
    /// 就绪后最坏约一秒换稿（原两秒）
    static let summaryPollInterval: Duration = .seconds(1)

    let label: String
    /// 收起态标题行摘要首行预览（Cherry 同式；
    /// 无摘要不显示，展开态不显示）
    let preview: String?
    let expanded: Bool
    let steps: [ProcessInlineStep]
    let summarySections: [ThinkingSummarySection]?
    /// 摘要取数相位（nil＝尚未取过）
    let summaryPhase: ThinkingSummaryState.Phase?
    /// 思考原文（仅摘要失败时供「查看原文」用）
    let rawThoughtText: String?
    /// 是否已点开「查看原文」（账本态，行高同源）
    let showRawText: Bool
    /// 空内容占位文案（调用方定：摘要待取「正在
    /// 整理…」，否则「暂无过程记录」）
    let emptyText: String
    let onToggle: () -> Void
    let onToggleRawText: (() -> Void)?
    let onExpanded: () async -> Bool

    /// 摘要失败（无整理稿可取）：失败／取数失败／
    /// 豁免／缺席四态皆无摘要，原文只走二级入口
    private var summaryFailed: Bool {
        guard let summaryPhase else { return false }
        switch summaryPhase {
        case .failed, .unavailable, .notApplicable, .absent:
            return true
        case .loading, .ready, .generating:
            return false
        }
    }

    private var canShowRawText: Bool {
        summaryFailed
            && !(rawThoughtText ?? "").trimmingCharacters(
                in: .whitespacesAndNewlines
            ).isEmpty
    }

    var body: some View {
        VStack(
            alignment: .leading,
            spacing: expanded ? OneDayMetrics.spacingXS : 0
        ) {
            Button(action: onToggle) {
                HStack(spacing: OneDayMetrics.spacingXS) {
                    Text(label)
                        .font(.subheadline)
                        .foregroundStyle(DesignTokens.secondaryText)
                    if !expanded, let preview, !preview.isEmpty {
                        Text(preview)
                            .font(.subheadline)
                            .foregroundStyle(DesignTokens.tertiaryText)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                    ProcessDisclosureChevron(expanded: expanded)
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
            .accessibilityLabel(label)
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
                    emptyText: emptyText
                )
                .transition(.opacity)
                if canShowRawText {
                    Button(action: { onToggleRawText?() }) {
                        Text(L10n.string(
                            showRawText ? "收起原文" : "查看思考原文"
                        ))
                            .font(.subheadline)
                            .foregroundStyle(DesignTokens.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .padding(
                        .leading, OneDayMetrics.bubblePaddingH
                    )
                    .frame(
                        minHeight: OneDayMetrics.minTapTarget,
                        alignment: .leading
                    )
                }
            }
        }
        .task {
            // 322：落定时即取——行一出现就取一次摘要，
            // 不等用户点开展开；账本已有终态时 load 侧
            // 直接返回，不重复取
            if summaryPhase == nil {
                _ = await onExpanded()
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

/// 智能体活动行（直播态，2026-12-06 对齐 DeepSeek）：
/// 思考中默认展开、实时出思考原文与工具步骤（限高
/// 区内自动贴底）；正文一开流即默认收起、表头换成
/// 「思考了 X 秒」。表头文案在思考期走微光
/// （思考标题／工具短语／「思考中」），点按原地切换
/// 展开，用户点过的状态沿账本、不再自动收。
struct LiveActivityRowView: View {
    /// 文案派生结果（行构建拍定行高、行内定文案共用）
    enum Label: Equatable {
        /// 正文已在流：不成行（文本部件即尾元素，
        /// 行构建按 activity.rendersAsRow 判），
        /// 保留标签供修订口径；309 过程头形态退役
        case replying
        case tool(String)
        case title(String)
        /// 思考中但没有服务端标题：只报「思考中」，
        /// 不把思考原文尾巴搬上表头（大厂口径）
        case thinking
        case phase

        /// 行修订标签（模式切换即换修订、驱动行高更新）
        var revisionTag: String {
            switch self {
            case .replying: return "replying"
            case .tool: return "tool"
            case .title: return "title"
            case .thinking: return "thinking"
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
    /// 是否展开（行构建拍快照：账本覆盖 ∨ 默认口径）
    let expanded: Bool
    /// 过程区高度（行构建已限高，与行高同口径）
    let contentHeight: CGFloat
    /// 过程区是否被限高截断（顶部渐隐暗示还有内容）
    let contentClipped: Bool
    /// 点按切换展开（无过程段时行内自关）
    let onToggle: (() -> Void)?

    /// 文案派生：活动状态由有序部件单源派生
    /// （Core `OrderedTurnParts.activity`：工具短
    /// 语只在无思考步时上表头、正文在流 replying、滚动标题替思考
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
            // 整轮常驻：工具运行不再整行替换表头——
            // 思考在场时表头保留思考形态（正文已出则
            // 回落「已思考」），工具的运行状态看步列
            // 表里那一行；纯工具轮（无思考步）才沿用
            // 工具短语表头
            if parts.contains(where: { $0.kind == .thinking }) {
                if !publishedTextEmpty { return .replying }
                if let liveTitle, !liveTitle.isEmpty {
                    return .title(liveTitle)
                }
                return .thinking
            }
            let tool = parts.first { $0.id == partID }
            return .tool(
                ToolCardClassifier.capsuleStatusPhrase(
                    forToolName: tool?.toolName ?? "",
                    preview: tool?.toolSummary ?? ""
                )
            )
        case .thinking(let title):
            if let title, !title.isEmpty, title == liveTitle {
                return .title(title)
            }
            return .thinking
        }
    }

    private var hasProcess: Bool {
        // 过程代次触碰：思考原文增长只抬它，展开区
        // 据此重绘（部件本体不进观察面）
        _ = store.processGeneration
        // 322：旁白不再是过程件——正文段是气泡，
        // 不进折叠；纯正文轮次无过程区
        return store.structureParts.contains {
            $0.kind == .thinking || $0.kind == .tool
        }
    }

    /// 2026-12-06 DeepSeek 同式：思考中过程区展开在
    /// 表头下、实时出工具步骤，思考原文流式期只显
    /// 占位（H3）；不再有「点开才看得到」的折叠门
    /// 槛。正文一开流由行构建把默认翻成收起，表头
    /// 同步换成落定同款「已思考」。
    var body: some View {
        let showsContent = expanded && hasProcess
        VStack(
            alignment: .leading,
            spacing: showsContent ? OneDayMetrics.spacingXS : 0
        ) {
            header
            if showsContent {
                LiveProcessScrollView(
                    steps: ProcessInlineStep.liveSteps(
                        from: store.structureParts
                    ),
                    height: contentHeight,
                    clipped: contentClipped
                )
                .transition(.opacity)
            }
        }
    }

    /// 表头：思考期为微光文案，正文开流后换「已思考
    /// （用时 X）」；有过程可点时带 chevron，整行点按
    /// 原地切换展开。
    private var header: some View {
        let label = Self.derive(
            parts: store.structureParts,
            publishedTextEmpty: store.publishedText.isEmpty,
            liveTitle: store.liveTitle
        )
        return Group {
            if let onToggle, hasProcess {
                Button(action: onToggle) {
                    content(label, showsChevron: true)
                }
                .buttonStyle(.plain)
                .accessibilityValue(
                    L10n.string(expanded ? "已展开" : "已收起")
                )
                .accessibilityHint(
                    L10n.string(
                        expanded
                            ? "点按收起思考过程" : "点按展开思考过程"
                    )
                )
            } else {
                content(label, showsChevron: false)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 正文开流后的表头（322）：直播期不挂秒数——
    /// 计时只用落盘链 B（reasoningSeconds），落定
    /// 后冻结在折叠头行；直播行无秒数回落「已思考」
    private var settledLabel: String {
        L10n.string("已思考")
    }

    @ViewBuilder
    private func content(
        _ label: Label, showsChevron: Bool
    ) -> some View {
        HStack(spacing: OneDayMetrics.spacingXS) {
            Group {
                switch label {
                case .replying:
                    // 正文已开：过程自动收起，表头换落定
                    // 同款「思考了 X 秒」，不再报
                    // 「正在回复」（回复正文本身就在下面）
                    Text(settledLabel)
                case .tool(let phrase):
                    LiveShimmerText(
                        text: phrase, bandColor: DesignTokens.tertiaryText
                    )
                case .title(let title):
                    // 动态标题微光表进行中（开源通行口径），
                    // 换题淡入淡出不跳字（swap 档）
                    LiveShimmerText(
                        text: title, bandColor: DesignTokens.tertiaryText
                    )
                    .id(title)
                    .transition(.opacity)
                    .animation(MotionTokens.swap, value: title)
                case .thinking:
                    LiveShimmerText(
                        text: L10n.string("思考中"),
                        bandColor: DesignTokens.tertiaryText
                    )
                case .phase:
                    if phaseShimmers {
                        LiveShimmerText(
                            text: phaseLabel, bandColor: DesignTokens.tertiaryText
                        )
                    } else {
                        Text(phaseLabel)
                    }
                }
            }
            .font(.subheadline)
            .foregroundStyle(DesignTokens.secondaryText)
            if showsChevron {
                ProcessDisclosureChevron(expanded: expanded)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, OneDayMetrics.bubblePaddingH)
        .frame(minHeight: OneDayMetrics.minTapTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// 直播过程区（DeepSeek 同式）：固定限高，只跟随最
/// 新一步纵向贴底；内容超限时顶部渐隐，暗示上面还
/// 有已划过的思考。高度由行构建与行高同口径传入，
/// 区内不自行量高（原生行高是预排的）。
private struct LiveProcessScrollView: View {
    let steps: [ProcessInlineStep]
    let height: CGFloat
    let clipped: Bool

    private static let bottomAnchor = "live-process-bottom"
    /// 顶部渐隐带高（pt）
    private static let topFade: CGFloat = 14

    /// 增长指纹：任一部件文本或细节变化即贴底
    private var token: String {
        steps.map {
            "\($0.id)#\($0.text.count)#\($0.detail?.count ?? 0)"
        }.joined(separator: "|")
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // H3：直播区思考原文流式期不显，思
                    // 考步只出占位行（保行位）＋工具步。
                    ProcessInlineContentView(
                        steps: steps,
                        summarySections: nil,
                        emptyText: L10n.string("思考中"),
                        hideThoughtText: true
                    )
                    Color.clear
                        .frame(height: 1)
                        .id(Self.bottomAnchor)
                }
            }
            .frame(height: height)
            // 直播中不接手动滚动：始终贴最新一步，
            // 避免流式增长与手势互相抢位
            .scrollDisabled(true)
            .mask(alignment: .top) {
                LinearGradient(
                    stops: clipped
                        ? [
                            .init(color: .clear, location: 0),
                            .init(
                                color: DesignTokens.scrimBlack,
                                location: min(
                                    0.4, Self.topFade / max(height, 1)
                                )
                            ),
                            .init(color: DesignTokens.scrimBlack, location: 1)
                        ]
                        : [
                            .init(color: DesignTokens.scrimBlack, location: 0),
                            .init(color: DesignTokens.scrimBlack, location: 1)
                        ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .onAppear {
                proxy.scrollTo(Self.bottomAnchor, anchor: .bottom)
            }
            .onChange(of: token) { _, _ in
                withAnimation(.easeOut(duration: 0.18)) {
                    proxy.scrollTo(Self.bottomAnchor, anchor: .bottom)
                }
            }
        }
    }
}
