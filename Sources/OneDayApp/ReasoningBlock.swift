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
/// 思考行（2026-12-04，OpenBot 对齐）：气泡内只占**一行**
/// ——「思考中 · N 秒」／「已思考 · N 秒」。2026-12-05
/// 第 4 问后本行只承载非思考类活动行（等待/同步/发件箱
/// 状态）；思考本体改回 ReasoningBlock 原位展开形态
/// （见文件末）：2026-12-04 的「一行＋点开独立页」被
/// 用户判为不符合大厂标准（ChatGPT／Claude／DeepSeek
/// 均为正文之前原位展开折叠），独立页跳转自此退役。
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

/// 思考折叠块（2026-12-05 第 4 问恢复挂载）：大厂通行
/// 形态——思考块位于该回合正文**之前**（行组装处思考
/// 行恒排在正文条目行之前），原位展开/折叠：直播纯思
/// 考期默认展开跟随最新、正文起流后默认收起为一行摘
/// 要、落定恒默认收起；用户点按覆盖在本回合内保持
/// （账本 ChatRowStateLedger 按回合键存覆盖，行高合
/// 成同读本账）。本结构体即 899ed837 删除前的原实现
/// （有界 240pt＋相位默认＋账本覆盖），按原文恢复，
/// 头行/正文/动效口径与文件头注一致。
struct ReasoningBlock: View {
    /// 思考原文（已发布快照或落盘全文）
    let text: String
    /// 落盘实测思考耗时（秒）；流式期传 nil
    let seconds: Double?
    /// 是否正在流式生成
    let isStreaming: Bool
    /// 流式开始时刻（计时现算用）；落盘态不用
    var startedAt: Date? = nil
    /// 正文（或工具卡）是否已开始产出（0.20.0 相位入
    /// 参）：流式行由 ChatView 按已发布正文/工具卡现
    /// 算；落盘条目恒 false（相位由 isStreaming 决定）
    var contentStarted: Bool = false

    /// 用户点按覆盖（nil＝跟相位默认）：一旦点按，本
    /// 轮内不再被相位自动收/展覆盖
    @State private var userOverride: Bool?
    /// §329 行状态账本（聊天列表面传入）：展开覆盖
    /// 改存账本——行高合成器须看得见展开态（.abso-
    /// lute 回喂）；无账本环境（其他表面）回落本地
    /// @State、行为不变。键由调用点经 ChatRowState-
    /// Keys 派生
    var expansionKey: String? = nil
    var ledger: ChatRowStateLedger? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var phase: ReasoningPhase {
        guard isStreaming else { return .finished }
        return contentStarted ? .contentStarted : .streaming
    }

    private var overrideValue: Bool? {
        if let ledger, let expansionKey {
            return ledger.expansionOverride(
                for: expansionKey
            )
        }
        return userOverride
    }

    private var expanded: Bool {
        overrideValue
            ?? ReasoningPresentation.defaultExpanded(phase: phase)
    }

    private func toggleExpanded() {
        if let ledger, let expansionKey {
            ledger.setExpansion(
                !expanded, for: expansionKey
            )
        } else {
            userOverride = !expanded
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OneDayMetrics.spacingXS) {
            header
            if expanded, !text.isEmpty {
                bodyRegion
            }
        }
        .padding(.leading, OneDayMetrics.bubblePaddingH)
        // 0.25.0：展开态变化（点按/相位自动）统一经此
        // 动画——swap 令牌＋resolved 出口；动画值驱动
        // 的过渡可中途重定向（流式中点按不跳）
        .animation(
            MotionTokens.resolved(
                MotionTokens.swap, reduceMotion: reduceMotion
            ),
            value: expanded
        )
    }

    /// 有界正文区：限高＋区内滚动（系统 ScrollView）；
    /// 流式期 bottom 锚跟随最新一行＋顶部渐隐罩（内容
    /// 在罩下化开、不硬切），落盘展开 top 锚从头读
    private var bodyRegion: some View {
        HStack(alignment: .top, spacing: OneDayMetrics.spacingS) {
            Rectangle()
                .fill(Palette.hairline)
                .frame(width: 2)
            ScrollView {
                Text(text)
                    .font(.captionText)
                    .foregroundStyle(Palette.inkSecondary)
                    .textSelection(.disabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(
                maxHeight: CGFloat(
                    ReasoningPresentation.maxBodyHeight
                )
            )
            .defaultScrollAnchor(isStreaming ? .bottom : .top)
            .overlay(alignment: .top) {
                if isStreaming {
                    LinearGradient(
                        colors: [
                            Palette.chatSurface,
                            Palette.chatSurface.opacity(0),
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: 18)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
        }
    }

    /// 标题行（0.20.0 起两态恒为按钮）：流式期实时计
    /// 时（TimelineView 现算）；点按只翻转覆盖态，动
    /// 画由 body 的容器级 .animation(value: expanded)
    /// 统一驱动（0.25.0 收编，原 withAnimation(.default)）
    private var header: some View {
        Button {
            toggleExpanded()
        } label: {
            if isStreaming {
                TimelineView(
                    .periodic(from: startedAt ?? Date(), by: 0.5)
                ) { context in
                    headerLabel(
                        title: ReasoningPresentation.header(
                            isStreaming: true,
                            seconds: nil,
                            elapsed: startedAt.map {
                                context.date.timeIntervalSince($0)
                            }
                        ),
                        chevron: expanded ? "chevron.up" : "chevron.down"
                    )
                }
            } else {
                headerLabel(
                    title: ReasoningPresentation.header(
                        isStreaming: false,
                        seconds: seconds,
                        elapsed: nil
                    ),
                    chevron: expanded ? "chevron.up" : "chevron.down"
                )
            }
        }
        .buttonStyle(.odPressable)
        .accessibilityLabel(
            expanded ? "收起思考过程" : "展开思考过程"
        )
    }

    private func headerLabel(title: String, chevron: String?) -> some View {
        HStack(spacing: OneDayMetrics.spacingXS) {
            Image(systemName: "brain")
                .font(.footnote)
                .accessibilityHidden(true)
            Text(title)
                // 0.23.0：思考正文/头行走字阶角色
                // captionText（footnote 同值，审计 G2）
                .font(.captionText)
                .foregroundStyle(Palette.inkSecondary)
            if let chevron {
                Image(systemName: chevron)
                    .font(.caption2)
                    .foregroundStyle(Palette.inkMuted)
                    // 0.25.0：上下 chevron 形变切换（原硬切）
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
            }
        }
        // 0.23.0（审计 C2）：头行实高仅 footnote 行高
        // （约 16pt）远低于 44 最小命中——纵向补到
        // minHeight 44，视觉行高与字形不变、命中域外
        // 扩（工具卡展开钮同批同改）
        .frame(minHeight: OneDayMetrics.minTapTarget)
        .contentShape(Rectangle())
    }
}
