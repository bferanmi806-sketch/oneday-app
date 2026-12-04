import Observation
import OneDayCore
import OneDayDesign
import SwiftUI

/// 流式正文细粒度隔离存储（治本改造）：
/// 32ms/50ms 高频流式增量直接写入本 @Observable 容器，由尾行 StreamingLiveStoreView 局部订阅刷新，
/// 彻底避免每次流式 tick 重算 11,000+ 行 ChatView.body 与全表 nativeRows()。
@Observable
@MainActor
final class ChatLiveStreamStore {
    var text: String = ""
    var generation: Int = 0
    var isFirstBatch: Bool = true

    func publish(_ snapshot: String, isFirstBatch: Bool) {
        self.text = snapshot
        self.isFirstBatch = isFirstBatch
        self.generation += 1
    }

    func reset() {
        text = ""
        generation = 0
        isFirstBatch = true
    }
}

/// 尾行局部观察壳：只在尾行 Cell 内订阅 ChatLiveStreamStore，父级 ChatView 不因逐字增量失效。
struct StreamingLiveStoreView: View {
    let store: ChatLiveStreamStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        StreamingLiveText(
            text: store.text,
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
                ChatDiagTrace.record("live-reply-view batch=\(generation) chars=\(store.text.count)")
            }
        }
        #endif
    }
}

/// §494 流式正文块级呈现：已闭合块走落定同路
/// MarkdownText；尾块散文走纯文本＋尖端淡入
/// （纯装饰——2026-12-02 换代：pacing 已收敛
/// 到 Core 匀速队列单点，旧词级 reveal 状态机
/// 整件退役），结构/Markdown 尾块仍整块
/// MarkdownText。
struct StreamingLiveText: View {
    let text: String
    /// 入场计划（首批／Reduce Motion＝直显全量）
    let entrancePlan: StreamingEntrance.Plan
    /// 发布代次：变化即队列又推了一截目标正文
    let publishGeneration: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 上一拍的尾块原文（新增后缀淡入的比对基线）
    @State private var prevTail = ""
    /// 已稳定墨色前缀（不含正在淡入的后缀）
    @State private var stablePrefix = ""
    @State private var fadingWord = ""
    @State private var fadeOpacity: Double = 1
    @State private var fadeTask: Task<Void, Never>?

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
        .onAppear { syncTailFade(tail) }
        .onChange(of: publishGeneration) { _, _ in
            syncTailFade(tail)
        }
        .onDisappear {
            fadeTask?.cancel()
            fadeTask = nil
        }
    }

    @ViewBuilder
    private func tailView(for tail: String) -> some View {
        if usesTipFade(tail) {
            let prefix = Text(verbatim: prevTail.isEmpty ? tail : stablePrefix).foregroundStyle(Palette.bodyInk)
            let tip = Text(verbatim: fadingWord).foregroundStyle(Palette.bodyInk.opacity(fadeOpacity))
            Text("\(prefix)\(tip)")
            .font(.body)
            .multilineTextAlignment(.leading)
        } else {
            MarkdownText(tail)
        }
    }

    /// 散文尾块且未开 Reduce Motion 时走尖端淡入
    private func usesTipFade(_ tail: String) -> Bool {
        !reduceMotion && Self.isPlainProse(tail)
    }

    /// 尖端淡入同步（2026-12-02 换代）：尾块相对
    /// 上一拍仅前缀生长、且新增后缀 ≤12 字时，
    /// 后缀走 150ms 淡入、余皆稳墨；首现/换段/
    /// 整段直显/大跳一律全量稳住不淡。淡入在此
    /// 只是装饰——推进速率由 Core 匀速队列单点
    /// 裁定，本视图不再持有任何 pacing 状态机
    private func syncTailFade(_ tail: String) {
        fadeTask?.cancel()
        let previous = prevTail
        prevTail = tail
        guard usesTipFade(tail),
              entrancePlan != .instant,
              tail != previous,
              !previous.isEmpty,
              tail.hasPrefix(previous)
        else {
            stablePrefix = tail
            fadingWord = ""
            fadeOpacity = 1
            fadeTask?.cancel()
            fadeTask = nil
            return
        }
        let suffix = String(tail.dropFirst(previous.count))
        guard !suffix.isEmpty, suffix.count <= 12 else {
            stablePrefix = tail
            fadingWord = ""
            fadeOpacity = 1
            return
        }
        stablePrefix = previous
        fadingWord = suffix
        fadeOpacity = 0.05
        withAnimation(
            .timingCurve(0.23, 1, 0.32, 1, duration: 0.15)
        ) {
            fadeOpacity = 1
        }
        fadeTask?.cancel()
        fadeTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            if Task.isCancelled { return }
            stablePrefix = tail
            fadingWord = ""
        }
    }

    private static func isPlainProse(_ text: String) -> Bool {
        let markdownSpecials = CharacterSet(charactersIn: "*_`[]#|>")
        return text.unicodeScalars.allSatisfy { !markdownSpecials.contains($0) }
    }

    // MARK: - 行高／块几何（流式分类口径）

    /// 估算宽口径注（2026-12-02 流式限宽包，用
    /// 户亲令流式同限宽）：整段在飞文本单判分类
    /// （LayoutProductPlan.hasWideSegments，与
    /// 落定 bubble()／流式呈现 liveStreaming-
    /// Content 同一函数同一文本口径）——宽类全
    /// 宽、限宽类走气泡封顶 80% 后的内文宽；闭
    /// 合块与尾块的段片量测一律以此 wide 钉死
    /// （composer.markdownHeight(_:wide:)），不
    /// 许按段片自身分类（纯正文段片混在宽类消
    /// 息里仍按全宽渲染、反之亦然）。呈现与估
    /// 算同读已发布快照、同拍翻转，落定换装后
    /// 行高由落定 markdownHeight 接管、同判同
    /// 宽不跳变。前身恒全宽口径（markdown-
    /// HeightFullWidth）同包删除
    static func estimatedHeight(
        for text: String,
        composer: ChatNativeRowHeightComposer
    ) -> CGFloat {
        let wide = LayoutProductPlan.hasWideSegments(
            forAssistantText: text
        )
        let blocks = StreamingBlockSegmenter.blocks(for: text)
        let parts = closedParts(of: blocks)
        let tail = StreamingBlockSegmenter.tailSource(of: blocks)
        let tailKind = tail.isEmpty
            ? nil
            : blocks.last(where: { $0.isTail })?.kind
        var total: CGFloat = 0
        for (index, part) in parts.enumerated() {
            total += composer.markdownHeight(
                part.source, wide: wide
            )
            total += index == parts.count - 1 && tail.isEmpty
                ? 0
                : gapAfter(
                    index: index, parts: parts,
                    tailKind: tailKind
                )
        }
        if !tail.isEmpty {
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
