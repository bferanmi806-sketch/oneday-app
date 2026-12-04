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
/// 直播状态文案微光（2026-12-05 照参照源码
/// ThinkingTextGradient 移植）：底文案恒在，一道
/// 弱色光带自左向右扫过——周期 2250ms、缓动
/// cubic-bezier(0.25, 0.1, 0.25, 1)、整程不回头
/// （repeat 不反向）；光带行程映射同源：缓动进
/// 度 0–0.18 与 0.82–1 两端停驻、0.18–0.82 扫
/// 过；带形为 3 倍文宽的渐变层（0.3 透明→0.45
/// 全→0.55 全→0.7 透明）。Reduce Motion 时只
/// 出底文案。字阶与底色由调用点环境注入（同头
/// 行口径），本件只定带色与运动
struct LiveShimmerText: View {
    let text: String
    /// 光带色（参照源码的 muted 一档）
    var bandColor: Color
    /// 行数上限（默认 1；活动行思考原文态给 2）
    var lineLimit: Int = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0

    /// 微光周期（秒，参照源码 withTiming 2250ms）
    private static let cycle: Double = 2.25

    var body: some View {
        Text(text)
            .lineLimit(lineLimit)
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { textWidth = proxy.size.width }
                        .onChange(of: proxy.size.width) { _, newValue in
                            textWidth = newValue
                        }
                }
            }
            .overlay {
                if textWidth > 0 && !reduceMotion {
                    TimelineView(
                        .periodic(from: .now, by: 1.0 / 30.0)
                    ) { context in
                        Text(text)
                            .lineLimit(lineLimit)
                            .foregroundStyle(bandColor)
                            .mask {
                                bandMask(at: context.date)
                            }
                    }
                }
            }
    }

    /// 光带罩：3 倍文宽渐变层，按源码行程映射平移
    private func bandMask(at date: Date) -> some View {
        let width = textWidth
        let raw = date.timeIntervalSinceReferenceDate
            .truncatingRemainder(dividingBy: Self.cycle) / Self.cycle
        let eased = Self.cubicBezierEase(raw)
        let travel: Double
        if eased <= 0.18 {
            travel = 0
        } else if eased >= 0.82 {
            travel = 1
        } else {
            travel = (eased - 0.18) / 0.64
        }
        return GeometryReader { proxy in
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.3),
                    .init(color: .black, location: 0.45),
                    .init(color: .black, location: 0.55),
                    .init(color: .clear, location: 0.7),
                ],
                startPoint: .leading, endPoint: .trailing
            )
            .frame(width: width * 3, height: proxy.size.height)
            .offset(x: -2 * width * (1 - travel))
        }
    }

    /// cubic-bezier(0.25, 0.1, 0.25, 1) 求值（参照
    /// 源码 Easing.bezier 同参）：牛顿迭代解 x(t)
    /// ＝x 后取 y(t)
    private static func cubicBezierEase(_ x: Double) -> Double {
        let x1 = 0.25, y1 = 0.1, x2 = 0.25, y2 = 1.0
        func sampleX(_ t: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * x1 + 3 * u * t * t * x2
                + t * t * t
        }
        func sampleY(_ t: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * y1 + 3 * u * t * t * y2
                + t * t * t
        }
        func sampleDX(_ t: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * x1 + 6 * u * t * (x2 - x1)
                + 3 * t * t * (1 - x2)
        }
        var t = x
        for _ in 0..<6 {
            let err = sampleX(t) - x
            if abs(err) < 1e-6 { break }
            let d = sampleDX(t)
            if abs(d) < 1e-6 { break }
            t -= err / d
        }
        return sampleY(min(max(t, 0), 1))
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
