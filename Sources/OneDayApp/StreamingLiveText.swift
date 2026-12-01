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
    }
}

/// §494 流式正文块级呈现：已闭合块走落定同路
/// MarkdownText；尾块散文学 OpenBot——词级 reveal
/// （尖端淡入、积压 >10 词 skip），结构/Markdown
/// 尾块仍整块 MarkdownText。
struct StreamingLiveText: View {
    let text: String
    /// 入场计划（首批／Reduce Motion＝直显全量）
    let entrancePlan: StreamingEntrance.Plan
    /// 发布代次：变化即门控又推了一截目标正文
    let publishGeneration: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reveal = StreamWordReveal()
    /// 已稳定墨色前缀（不含正在淡入的词）
    @State private var stablePrefix = ""
    @State private var fadingWord = ""
    @State private var fadeOpacity: Double = 1
    @State private var revealTask: Task<Void, Never>?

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
        .onAppear { syncRevealTarget(tail) }
        .onChange(of: publishGeneration) { _, _ in
            syncRevealTarget(tail)
        }
        .onChange(of: text) { _, _ in
            syncRevealTarget(tail)
        }
        .onDisappear {
            revealTask?.cancel()
            revealTask = nil
        }
    }

    @ViewBuilder
    private func tailView(for tail: String) -> some View {
        if usesWordReveal(tail) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(stablePrefix)
                    .foregroundStyle(Palette.bodyInk)
                Text(fadingWord)
                    .foregroundStyle(Palette.bodyInk.opacity(fadeOpacity))
            }
            .font(.body)
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            MarkdownText(tail)
        }
    }

    /// 散文尾块且未开 Reduce Motion 时走词级揭示
    private func usesWordReveal(_ tail: String) -> Bool {
        !reduceMotion && Self.isPlainProse(tail)
    }

    private func syncRevealTarget(_ tail: String) {
        guard usesWordReveal(tail) else {
            revealTask?.cancel()
            revealTask = nil
            reveal.reset()
            stablePrefix = ""
            fadingWord = ""
            fadeOpacity = 1
            return
        }
        reveal.setTarget(tail)
        // 首批／instant：整段直显，不排队淡入
        if entrancePlan == .instant {
            reveal.flush()
            stablePrefix = reveal.revealed
            fadingWord = ""
            fadeOpacity = 1
            revealTask?.cancel()
            revealTask = nil
            return
        }
        // 已追上目标：只对齐稳定前缀
        if !reveal.hasPending {
            stablePrefix = reveal.revealed
            fadingWord = ""
            fadeOpacity = 1
            return
        }
        ensureRevealLoop()
    }

    private func ensureRevealLoop() {
        guard revealTask == nil else { return }
        revealTask = Task { @MainActor in
            while !Task.isCancelled {
                if !reveal.hasPending {
                    stablePrefix = reveal.revealed
                    fadingWord = ""
                    fadeOpacity = 1
                    try? await Task.sleep(
                        for: .milliseconds(StreamWordReveal.intervalMs)
                    )
                    continue
                }
                let before = reveal.revealed
                guard reveal.tick() else {
                    try? await Task.sleep(
                        for: .milliseconds(StreamWordReveal.intervalMs)
                    )
                    continue
                }
                let advanced = String(
                    reveal.revealed.dropFirst(before.count)
                )
                if advanced.isEmpty {
                    stablePrefix = reveal.revealed
                    continue
                }
                // 大跳（skip 积压多词）：不淡入，直接稳住
                if advanced.count > 4 {
                    stablePrefix = reveal.revealed
                    fadingWord = ""
                    fadeOpacity = 1
                } else {
                    stablePrefix = before
                    fadingWord = advanced
                    fadeOpacity = 0.05
                    withAnimation(
                        .timingCurve(0.23, 1, 0.32, 1, duration: 0.15)
                    ) {
                        fadeOpacity = 1
                    }
                    try? await Task.sleep(for: .milliseconds(150))
                    if Task.isCancelled { break }
                    stablePrefix = reveal.revealed
                    fadingWord = ""
                }
                try? await Task.sleep(
                    for: .milliseconds(StreamWordReveal.intervalMs)
                )
            }
            revealTask = nil
        }
    }

    private static func isPlainProse(_ text: String) -> Bool {
        let markdownSpecials = CharacterSet(charactersIn: "*_`[]#|>")
        return text.unicodeScalars.allSatisfy { !markdownSpecials.contains($0) }
    }

    // MARK: - 行高／块几何（流式全宽口径）

    /// 估算宽口径注（2026-12-02 气泡限宽包）：落
    /// 定正文量测已按消息分类二分（纯正文限宽、
    /// 宽类全宽），但流式直播卡按用户亲令维持现
    /// 行全宽呈现、本包不许动流式——估算若随落
    /// 定限宽类走窄宽会与直播卡实宽分家，故本口
    /// 恒走合成器全宽口径（markdownHeightFull-
    /// Width），与直播卡呈现逐值同宽；落定换装
    /// 后行高由落定口径接管
    static func estimatedHeight(
        for text: String,
        composer: ChatNativeRowHeightComposer
    ) -> CGFloat {
        let blocks = StreamingBlockSegmenter.blocks(for: text)
        let parts = closedParts(of: blocks)
        let tail = StreamingBlockSegmenter.tailSource(of: blocks)
        let tailKind = tail.isEmpty
            ? nil
            : blocks.last(where: { $0.isTail })?.kind
        var total: CGFloat = 0
        for (index, part) in parts.enumerated() {
            total += composer.markdownHeightFullWidth(part.source)
            total += index == parts.count - 1 && tail.isEmpty
                ? 0
                : gapAfter(
                    index: index, parts: parts,
                    tailKind: tailKind
                )
        }
        if !tail.isEmpty {
            total += composer.markdownHeightFullWidth(tail)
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
