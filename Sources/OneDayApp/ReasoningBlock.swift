import OneDayCore
import OneDayDesign
import SwiftUI

/// 思考（reasoning）折叠单元（0.5.1 立，DESIGN-V4 §32；
/// 0.20.0 按用户 2026-11-09 23:36 硬规格重做呈现层）：
///
/// - **有界容器**：正文区限高 ReasoningPresentation
///   .maxBodyHeight（240pt，约视高三分之一），区内独
///   立滚动；思考再长也不许把答案与输入舱顶出屏外、
///   不许整屏霸占（旧形态纯 Text 无界平铺、长思考整
///   屏铺开且透到输入舱之下，用户斥为低级错误）。
/// - **相位默认态**（Core ReasoningPresentation
///   .defaultExpanded 把守）：纯思考期默认展开（流式
///   跟随最新一行：bottom 锚＋顶部渐隐）；正文起流
///   后自动收起；本轮结束/落盘/历史载入恒默认收起
///   为一行「已思考 · 约 Ns」＋chevron。
/// - **两态可点**：标题恒为按钮，用户点按随时展开/
///   收起，覆盖态优先于相位默认、本视图生命周期内
///   保持（旧形态流式期标题非按钮、点不动）。
/// - 排版：footnote 小一号＋次级色（Palette
///   .inkSecondary），与工具卡的折叠同为「头行＋点按
///   展开」一族；左界与气泡正文对齐
///   （bubblePaddingH），左竖线沿容器高。
/// - 动效（0.25.0 专包收编）：展开/收起原走
///   withAnimation(.default) 裸动画、且相位自动收展
///   （正文起流）无动画硬切——统一改容器级
///   .animation(resolved(swap), value: expanded)：
///   点按与相位两条触发路径同曲线同出口，Reduce
///   Motion 时瞬时；chevron 上下翻转走 symbolEffect
///   形变（与复制钮/发送键同语言）。
/// - 流式打字 blur 渐显纪律（§14 条 4）在正文泡侧、
///   不在本单元：思考原文是草稿文本、走纯 Text 不进
///   Markdown 解析（0.5.1 口径沿用）。
/// 思考行（2026-12-04，OpenBot 对齐，用户亲点）：气泡内
/// 只占**一行**——「思考中 · N 秒」／「已思考 · N 秒」，
/// 点开进独立页看全过程。原先泡内展开的 ReasoningBlock
/// 不再挂在消息行上，本行直播期与落定期共用同一组件。
struct ThinkingRow: View {
    /// 进行中（灰点跳动）／已结束（静点）
    var isStreaming: Bool
    /// 已结束时的实测秒数
    var seconds: Double? = nil
    /// 进行中计时起点
    var startedAt: Date? = nil
    /// 非思考类活动行（正在获取位置…）直接给文案，
    /// 为 nil 时按思考相位自出「思考中／已思考」
    var label: String? = nil
    /// 有原文才给箭头；无原文整行不可点
    var onOpen: (() -> Void)? = nil
    /// 行左侧留白（泡内为 0，列表行为气泡正文缩进）
    var leadingInset: CGFloat = 0

    var body: some View {
        Group {
            if let onOpen {
                Button(action: onOpen) { content }
                    .buttonStyle(.plain)
            } else {
                content
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var content: some View {
        HStack(spacing: OneDayMetrics.spacingS) {
            ActivityDots(running: isStreaming)
                .accessibilityHidden(true)
            Group {
                if let label {
                    Text(label)
                } else if isStreaming {
                    TimelineView(
                        .periodic(from: startedAt ?? Date(), by: 0.5)
                    ) { context in
                        Text(ReasoningPresentation.header(
                            isStreaming: true,
                            seconds: nil,
                            elapsed: startedAt.map {
                                context.date.timeIntervalSince($0)
                            }
                        ))
                    }
                } else {
                    Text(ReasoningPresentation.header(
                        isStreaming: false,
                        seconds: seconds,
                        elapsed: nil
                    ))
                }
            }
            .font(.subheadline)
            .foregroundStyle(Palette.inkSecondary)
            if onOpen != nil {
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, leadingInset)
        .frame(minHeight: OneDayMetrics.minTapTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// 三个小圆点：进行中依次呼吸，结束后静止——大厂活动
/// 行的统一指示器（claude／chatgpt 同式），全仓只此一处
struct ActivityDots: View {
    var running: Bool

    var body: some View {
        if running {
            TimelineView(.periodic(from: .now, by: 1.0 / 3.0)) { context in
                let phase = Int(
                    context.date.timeIntervalSinceReferenceDate * 3
                ) % 3
                dots(highlight: phase)
            }
        } else {
            dots(highlight: nil)
        }
    }

    private func dots(highlight: Int?) -> some View {
        HStack(spacing: 2.5) {
            ForEach(0..<3, id: \.self) { index in
                Circle()
                    .fill(Palette.inkSecondary)
                    .frame(width: 4, height: 4)
                    .opacity(highlight == index ? 1 : 0.3)
            }
        }
        .frame(width: 18, alignment: .leading)
    }
}

/// 思考行点开后的载荷
struct ThinkingDetailPayload: Identifiable {
    let id = UUID()
    let title: String
    let text: String
}

/// 思考全过程页：只读全文，可选中复制
struct ThinkingDetailView: View {
    let title: String
    let text: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text.isEmpty ? "本轮还没有思考原文" : text)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
