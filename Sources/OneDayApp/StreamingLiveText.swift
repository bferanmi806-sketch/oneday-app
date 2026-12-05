import Observation
import OneDayCore
import OneDayDesign
import SwiftUI

/// 直播轮唯一容器（2026-12-04 三合一）。
///
/// 此前直播期三套并存：`liveStreamStore`（正文逐字）、
/// `liveTurn`（行结构）、`liveOrder`（落定序标记）。同一
/// 件事记三处，谁都能写、谁都不负责清——「正在同步」卡
/// 住、正文没有行，都是这个结构的下游症状。
///
/// 现合为一个容器，三个出口：
/// - `timeline`        行结构与思考/工具状态（气泡订阅）
/// - `publishedText`   打开段已发布正文（只有文字视图订阅）
/// - `orderItems(...)` 落定序，由时间线派生，不再单独记账
///
/// 之所以仍保得住细粒度：`@Observable` 按**属性**追踪。
/// 正文逐字增长只让读 `publishedText` 的视图重绘，不惊动
/// 读 `timeline` 的气泡，更不惊动外层列表。
@Observable
@MainActor
final class ChatLiveTurnStore {
    // MARK: 观察面

    private(set) var timeline = LiveTurnTimeline()
    /// 打开段已发布正文（逐字快照）
    private(set) var publishedText = ""
    /// 发布代次（StreamingLiveText 入场计划用）
    private(set) var generation = 0
    private(set) var isFirstBatch = true

    /// 结构代次：行的增删与开闭。外层 body 只观察它
    private(set) var structureGeneration = 0

    /// 滚动标题（直播期思考的一行动态标题）：轮询
    /// 写入、活动行订阅。nil＝无标题，活动行回落
    /// 微光推理尾巴
    private(set) var liveTitle: String?

    // MARK: 非观察面

    /// 结构快照：行高估算与修订键的输入，只在结构变化时
    /// 整体拷贝一次，正文增长不碰
    @ObservationIgnored private(set) var structureParts: [LiveTurnPart] = []
    @ObservationIgnored private var lastToken = ""
    /// 已上屏标题的 seq：只增不减，不增不换
    @ObservationIgnored private var liveTitleSeq = 0

    func reset() {
        timeline.reset()
        publishedText = ""
        generation = 0
        isFirstBatch = true
        structureParts = []
        lastToken = ""
        liveTitle = nil
        liveTitleSeq = 0
        structureGeneration += 1
    }

    /// 滚动标题落账：只收带标题且 seq 递增的响应；
    /// generating 的空标题、absent/failed、重复 seq
    /// 一律不写——已上屏标题不因空响应消失、不回退。
    /// resettingSeq＝门认领到新一轮：先清旧轮标题与
    /// seq 基线（旧标题不许在新轮赖着），再按守卫
    /// 收本响应
    func applyLiveTitle(
        _ response: ThinkingLiveTitleResponse,
        resettingSeq: Bool = false
    ) {
        if resettingSeq {
            liveTitleSeq = 0
            liveTitle = nil
        }
        guard let title = response.title, !title.isEmpty,
              response.seq > liveTitleSeq
        else { return }
        liveTitleSeq = response.seq
        liveTitle = title
    }

    /// 正文快照上屏：只动 `publishedText`／`generation`，
    /// 不碰结构——读时间线的视图不会因逐字而重绘
    func publishText(_ snapshot: String, isFirstBatch: Bool) {
        guard snapshot != publishedText
                || isFirstBatch != self.isFirstBatch
        else { return }
        publishedText = snapshot
        self.isFirstBatch = isFirstBatch
        generation += 1
    }

    /// 指纹变了才刷新快照并抬代次——正文增长不进这里
    private func syncStructure() {
        let token = timeline.structureToken
        guard token != lastToken else { return }
        lastToken = token
        structureParts = timeline.parts
        structureGeneration += 1
    }

    func appendReasoning(_ delta: String, now: TimeInterval) {
        timeline.appendReasoning(delta, now: now)
        syncStructure()
    }

    func openTextSegment(index: Int, now: TimeInterval) {
        // 已在同一段打开：**不写容器**。写 `timeline`
        // 会让气泡重绘，而正文逐字本就走 `publishedText`
        // 独立通道——这里是每增量一次的调用点，必须
        // 在无结构变化时彻底静默
        if let last = timeline.parts.last,
           last.kind == .text, last.isOpen,
           last.segmentIndex == index {
            return
        }
        timeline.openTextSegment(index: index, now: now)
        syncStructure()
    }

    func appendTool(
        id: String, name: String,
        title: String, summary: String,
        now: TimeInterval
    ) {
        timeline.appendTool(
            id: id, name: name, title: title,
            summary: summary, now: now
        )
        syncStructure()
    }

    func completeTool(
        id: String, failed: Bool, now: TimeInterval
    ) {
        timeline.completeTool(
            id: id, failed: failed, now: now
        )
        syncStructure()
    }

    func closeAll(now: TimeInterval) {
        timeline.closeAll(now: now)
        syncStructure()
    }

    func dropReasoningParts() {
        timeline.dropReasoningParts()
        syncStructure()
    }

    /// 断线恢复/续屏回填：整轮事件序一次性重建行
    func restore(
        _ items: [LiveTurnRestoreItem], now: TimeInterval
    ) {
        timeline.restore(items, now: now)
        structureParts = timeline.parts
        lastToken = timeline.structureToken
        structureGeneration += 1
    }

    /// 落定序标记（原 `liveOrder`）：从时间线派生。
    /// 口径与原记账一致——思考只记一次、打开段记
    /// `.text`、封存段按段号记 `.sealedText`、工具按
    /// 到达序
    func orderItems(
        sealedCount: Int
    ) -> [StreamSegmentAssembler.OrderItem] {
        var items: [StreamSegmentAssembler.OrderItem] = []
        var hasReasoning = false
        var hasOpenText = false
        for part in timeline.parts {
            switch part.kind {
            case .reasoning:
                guard !hasReasoning else { continue }
                hasReasoning = true
                items.append(.reasoning)
            case .tool:
                guard let id = part.toolID else { continue }
                items.append(.tool(id))
            case .text:
                let index = part.segmentIndex ?? Int.max
                if index >= sealedCount {
                    guard !hasOpenText else { continue }
                    hasOpenText = true
                    items.append(.text)
                } else if !items.contains(.sealedText(index)) {
                    items.append(.sealedText(index))
                }
            }
        }
        return items
    }
}

/// 尾行局部观察壳：只订阅 `publishedText`，父级 ChatView
/// 不因逐字增量失效
struct StreamingLiveStoreView: View {
    let store: ChatLiveTurnStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        StreamingLiveText(
            text: store.publishedText,
            entrancePlan: StreamingEntrance.plan(
                typewriterEnabled: true,
                reduceMotion: reduceMotion,
                isFirstBatchOfGeneration: store.isFirstBatch
            ),
            publishGeneration: store.generation
        )
        #if DEBUG
        .onChange(of: store.generation, initial: true) { _, generation in
            if generation > 0, generation <= 8,
               ProcessInfo.processInfo.arguments.contains("-odLiveReplyProbe") {
                ChatDiagTrace.record("live-reply-view batch=\(generation) chars=\(store.publishedText.count)")
            }
        }
        #endif
    }
}

/// §494 流式正文块级呈现：已闭合块走落定同路
/// MarkdownText；尾块 2026-12-05 起同走
/// MarkdownText（落定不抖收口：旧散文尾块走纯
/// 文本 Text(verbatim:)＋尖端淡入，与落定渲染
/// 两套度量、接缝必跳；尖端淡入依赖纯文本拼
/// 接、与 MarkdownText 冲突，随之整支退役——
/// 其曲线 150ms／bezier(0.23, 1, 0.32, 1) 与
/// 参照源码 REVEAL_TIMING 同值，退役只因载体
/// 冲突、非参数之误）。
struct StreamingLiveText: View {
    let text: String
    /// 入场计划（首批／Reduce Motion＝直显全量）；
    /// 2026-12-05 尖端淡入退役后本视图不再消费，
    /// 仅留作调用方契约（组装侧仍按其口径备参）
    let entrancePlan: StreamingEntrance.Plan
    /// 发布代次：变化即队列又推了一截目标正文
    let publishGeneration: Int

    var body: some View {
        let blocks = StreamingBlockSegmenter.blocks(for: text)
        let parts = Self.closedParts(of: blocks)
        let tail = StreamingBlockSegmenter.tailSource(of: blocks)
        let tailKind = tail.isEmpty
            ? nil
            : blocks.last(where: { $0.isTail })?.kind
        VStack(alignment: .leading, spacing: 0) {
            ForEach(
                Array(parts.enumerated()),
                id: \.element.block.index
            ) { pair in
                MarkdownText(pair.element.source)
                    .padding(
                        .bottom,
                        pair.offset == parts.count - 1
                            && tail.isEmpty
                            ? 0
                            : Self.gapAfter(
                                index: pair.offset,
                                parts: parts,
                                tailKind: tailKind
                            )
                    )
            }
            if !tail.isEmpty {
                tailView(for: tail)
            }
        }
    }

    /// 尾块呈现（2026-12-05 落定不抖收口）：散文
    /// 尾块改走 MarkdownText——与落定同渲染器同
    /// 度量，流式结束只是停住、无换装。旧纯文本
    /// Text(verbatim:)＋尖端淡入支整支退役（见
    /// 文件头注）
    private func tailView(for tail: String) -> some View {
        MarkdownText(tail)
    }

    // MARK: - 行高／块几何（流式分类口径）

    /// 估算宽口径注（2026-12-04 气泡限宽统一，
    /// 用户亲点）：取消「宽类」二分——整段在飞
    /// 文本与落定同走气泡封顶
    /// （bubbleMaxWidthFraction）后的内文宽，段
    /// 片量测一律以 wide＝false 钉死
    /// （composer.markdownHeight(_:wide:)）。呈现
    /// 与估算同读已发布快照、同拍翻转，落定换装
    /// 后行高由落定 markdownHeight 接管、同宽不
    /// 跳变。前身恒全宽口径（markdownHeightFull-
    /// Width）已于 2026-12-02 删除，勿复活
    static func estimatedHeight(
        for text: String,
        composer: ChatNativeRowHeightComposer
    ) -> CGFloat {
        let wide = false
        let blocks = StreamingBlockSegmenter.blocks(for: text)
        let parts = closedParts(of: blocks)
        let tail = StreamingBlockSegmenter.tailSource(of: blocks)
        let tailKind = tail.isEmpty
            ? nil
            : blocks.last(where: { $0.isTail })?.kind
        // 尾块同源化（2026-12-05 落定不抖收口）：
        // 尾块与前一闭合块同属散文并段集时，落定
        // 量测（markdownHeight 整段口径）会把两者
        // 并成一段量——紧排段（列表项等）的段距在
        // 装配层走 tight 口径、不是本函数的
        // paragraphSpacing，分开量再加段距必与落
        // 定差一截、接缝跳。故此界改合并量测（两
        // 源以空行连接、与闭合前缀同形态），界距
        // 不再另加；noteSeamHeight 桥保留兜底不变
        let tailMergesWithLastPart = !tail.isEmpty
            && tailKind?.isProseMergeable == true
            && parts.last?.block.kind.isProseMergeable == true
        var total: CGFloat = 0
        for (index, part) in parts.enumerated() {
            let isLast = index == parts.count - 1
            if isLast && tailMergesWithLastPart {
                total += composer.markdownHeight(
                    part.source + "\n\n" + tail, wide: wide
                )
            } else {
                total += composer.markdownHeight(
                    part.source, wide: wide
                )
            }
            total += isLast
                    && (tail.isEmpty || tailMergesWithLastPart)
                ? 0
                : gapAfter(
                    index: index, parts: parts,
                    tailKind: tailKind
                )
        }
        if !tail.isEmpty && !tailMergesWithLastPart {
            total += composer.markdownHeight(tail, wide: wide)
        }
        return total
    }

    static func closedParts(
        of blocks: [StreamingBlock]
    ) -> [(block: StreamingBlock, source: String)] {
        blocks.compactMap { block in
            guard !block.isTail else { return nil }
            let source = StreamingBlockSegmenter
                .closedPrefix(of: [block])
            return source.isEmpty
                ? nil : (block: block, source: source)
        }
    }

    static func gapAfter(
        index: Int,
        parts: [(block: StreamingBlock, source: String)],
        tailKind: StreamingBlockKind? = nil
    ) -> CGFloat {
        guard index < parts.count - 1 else {
            if let tailKind,
               parts[index].block.kind.isProseMergeable,
               tailKind.isProseMergeable {
                return OneDayMetrics.paragraphSpacing
            }
            return OneDayMetrics.spacingSM
        }
        let here = parts[index].block.kind
        let next = parts[index + 1].block.kind
        return here.isProseMergeable && next.isProseMergeable
            ? OneDayMetrics.paragraphSpacing
            : OneDayMetrics.spacingSM
    }
}


/// 气泡先取内容自然宽度，再按行宽上限折行。背景与长按区域共用最终尺寸。
struct AssistantProseLayout: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let width = min(maxWidth, proposal.width ?? maxWidth, ceil(content.sizeThatFits(.unspecified).width))
        let fitted = content.sizeThatFits(ProposedViewSize(width: width, height: nil))
        return CGSize(width: width, height: fitted.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading,
                              proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}
