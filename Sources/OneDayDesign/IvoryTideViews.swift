import OneDayCore
import SwiftUI

// MARK: - Ivory Tide 组件（DESIGN.md §4 原文落值）
// 潮汐是唯一色彩，且 hue 即状态；内容层只有衬线句子，
// 不许卡片／气泡／分组列表。本文件组件只做 Ivory 形态，
// 不接业务数据——状态与动作由宿主传入。

// MARK: - 潮汐底

/// 底部潮汐：自底缘升起的柔和垂直渐变（潮顶透明→底部全饱和），
/// 下方一枚模糊深色椭圆 swell（blur 20），颜色即状态。
/// 会话面高 ~45%，浏览面 12–20%；暗态 α0.7 由令牌层承担（IvoryTideColors 潮汐色），本视图不再叠加 opacity。
/// 换色 0.6s ease-in-out，永不硬切。
public struct TideBackgroundView: View {
    public let state: IvoryTideState
    /// 潮高占屏高比例（0–0.5，原文禁令：不许爬过一半）。
    public let heightFraction: CGFloat

    /// H4：减弱动效开启时潮汐换色直接切色，不走 0.6s 渐变。
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(state: IvoryTideState, heightFraction: CGFloat) {
        self.state = state
        self.heightFraction = min(max(heightFraction, 0), 0.5)
    }

    public var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height * heightFraction
            ZStack(alignment: .bottom) {
                LinearGradient(
                    colors: [
                        state.crest.opacity(0),
                        state.crest.opacity(0.55),
                        state.base,
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                Ellipse()
                    .fill(state.deep)
                    .blur(radius: 20)
                    .frame(
                        width: proxy.size.width * 1.2,
                        height: height * 0.55
                    )
                    .offset(y: height * 0.28)
            }
            .frame(height: height, alignment: .bottom)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
			.animation(reduceMotion ? nil : IvoryTideMotion.tideHue, value: state)
        }
    }
}

// MARK: - 胶囊（三钮主控）

/// 语音面主胶囊：半透明白壳＋三枚 66pt 圆钮（白＋／墨色实心主钮／白×），
/// 18pt 在 home indicator 安全区之上、水平居中；上方 18pt 处一句
/// 状态文案。整屏只许一个墨色实心圆——主钮即该圆。
public struct IvoryCapsule: View {
    public enum CenterKind {
        /// 发送箭头。
        case send
        /// 停止方块。
        case stop
        /// 波形（开始）。
        case waveform
    }

    public let centerKind: CenterKind
    public let caption: String
    public let onPlus: () -> Void
    public let onCenter: () -> Void
    public let onClose: () -> Void

    public init(
        centerKind: CenterKind,
        caption: String,
        onPlus: @escaping () -> Void,
        onCenter: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.centerKind = centerKind
        self.caption = caption
        self.onPlus = onPlus
        self.onCenter = onCenter
        self.onClose = onClose
    }

    public var body: some View {
        VStack(spacing: IvoryTideSpacing.captionToCapsule) {
            Text(caption)
                .font(.ivoryStatusCaption)
                .foregroundStyle(IvoryTideColors.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: IvoryTideSpacing.capsuleGap) {
                capsuleSideButton(systemName: "plus", label: "添加", action: onPlus)
                Button(action: onCenter) {
                    ZStack {
                        Circle()
                            .fill(IvoryTideColors.ink)
                            .frame(
                                width: IvoryTideSpacing.capsuleButton,
                                height: IvoryTideSpacing.capsuleButton
                            )
                        Image(systemName: centerGlyph)
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(IvoryTideColors.paper)
                    }
                }
                .buttonStyle(IvoryPressButtonStyle())
                .accessibilityLabel(centerLabel)
                capsuleSideButton(systemName: "xmark", label: "关闭", action: onClose)
            }
            .padding(IvoryTideSpacing.capsuleInset)
            .background(
                Capsule()
                    .fill(IvoryTideColors.capsuleShell)
                    .overlay(
                        Capsule()
                            .stroke(Color.white.opacity(0.7), lineWidth: 1)
                    )
                    .shadow(
                        color: Color(
                            red: Double(0x3A) / 255,
                            green: Double(0x42) / 255,
                            blue: Double(0x50) / 255
                        )
                        .opacity(0.10),
                        radius: 18, x: 0, y: 8
                    )
            )
        }
    }

    private var centerGlyph: String {
        switch centerKind {
        case .send: return "arrow.up"
        case .stop: return "stop.fill"
        case .waveform: return "waveform"
        }
    }

    private var centerLabel: String {
        switch centerKind {
        case .send: return "发送"
        case .stop: return "停止"
        case .waveform: return "开始"
        }
    }

    private func capsuleSideButton(
        systemName: String, label: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(IvoryTideColors.capsuleButton)
                    .frame(
                        width: IvoryTideSpacing.capsuleButton,
                        height: IvoryTideSpacing.capsuleButton
                    )
                    .shadow(color: .black.opacity(0.05), radius: 3, x: 0, y: 1)
                Image(systemName: systemName)
                    .font(.system(size: 21, weight: .light))
                    .foregroundStyle(IvoryTideColors.ink)
            }
        }
        .buttonStyle(IvoryPressButtonStyle())
        .accessibilityLabel(label)
    }
}

/// Ivory 按压：透明度 0.6，无缩放弹跳（DESIGN.md §6）。
public struct IvoryPressButtonStyle: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? IvoryTideMotion.pressedOpacity : 1)
    }
}

// MARK: - 顶栏

/// 顶栏：48pt 高、无底色，两枚 19pt 常规线形字（44pt 命中域），
/// 外缘落在页边距；可选居中标题＋计时。
public struct IvoryTopBar: View {
    public let leftSystemName: String
    public let leftLabel: String
    public let onLeft: () -> Void
    public let rightSystemName: String
    public let rightLabel: String
    public let onRight: () -> Void
    public let centerTitle: String?
    public let centerTimer: String?

    public init(
        leftSystemName: String,
        leftLabel: String,
        onLeft: @escaping () -> Void,
        rightSystemName: String,
        rightLabel: String,
        onRight: @escaping () -> Void,
        centerTitle: String? = nil,
        centerTimer: String? = nil
    ) {
        self.leftSystemName = leftSystemName
        self.leftLabel = leftLabel
        self.onLeft = onLeft
        self.rightSystemName = rightSystemName
        self.rightLabel = rightLabel
        self.onRight = onRight
        self.centerTitle = centerTitle
        self.centerTimer = centerTimer
    }

    public var body: some View {
        HStack {
            topBarButton(systemName: leftSystemName, label: leftLabel, action: onLeft)
            Spacer()
            if let centerTitle {
                VStack(spacing: 2) {
                    Text(centerTitle)
                        .font(.ivoryBarTitle)
                        .foregroundStyle(IvoryTideColors.ink)
                    if let centerTimer {
                        Text(centerTimer)
                            .font(.ivoryChartLabel)
                            .monospacedDigit()
                            .foregroundStyle(IvoryTideColors.secondary)
                    }
                }
            }
            Spacer()
            topBarButton(systemName: rightSystemName, label: rightLabel, action: onRight)
        }
        .frame(height: IvoryTideSpacing.topBarHeight)
        .padding(.horizontal, IvoryTideSpacing.pageMargin)
    }

    private func topBarButton(
        systemName: String, label: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: IvoryTideSpacing.topBarGlyphSize, weight: .regular))
                .foregroundStyle(IvoryTideColors.glyph)
                .frame(
                    width: IvoryTideSpacing.topBarHitArea,
                    height: IvoryTideSpacing.topBarHitArea
                )
        }
        .buttonStyle(IvoryPressButtonStyle())
        .accessibilityLabel(label)
    }
}

// MARK: - 浏览面页头／过滤词／会话行

/// 浏览面页头：32pt 衬线标题＋可选 SF meta 行。
public struct IvoryPageHeader: View {
    public let title: String
    public let meta: String?

    public init(title: String, meta: String? = nil) {
        self.title = title
        self.meta = meta
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.ivoryPageTitle)
                .foregroundStyle(IvoryTideColors.ink)
            if let meta {
                Text(meta)
                    .font(.ivoryLabel)
                    .foregroundStyle(IvoryTideColors.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, IvoryTideSpacing.pageMargin)
    }
}

/// 过滤行：素词横排 22pt 间距；选中＝semibold 墨色＋1.5pt 墨下划线，
/// 未选＝regular 次级灰。无药丸、无分段控件。
public struct IvoryFilterRow<Selection: Hashable>: View {
    public let options: [(title: String, value: Selection)]
    @Binding public var selection: Selection

    public init(
        options: [(title: String, value: Selection)],
        selection: Binding<Selection>
    ) {
        self.options = options
        self._selection = selection
    }

    public var body: some View {
        HStack(spacing: 22) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let active = option.value == selection
                Button {
                    selection = option.value
                } label: {
                    Text(option.title)
                        .font(.ivoryLabel)
                        .fontWeight(active ? .semibold : .regular)
                        .foregroundStyle(
                            active ? IvoryTideColors.ink : IvoryTideColors.secondary
                        )
                        .overlay(alignment: .bottom) {
                            if active {
                                IvoryTideColors.ink
                                    .frame(height: 1.5)
                                    .offset(y: 4)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, IvoryTideSpacing.pageMargin)
    }
}

/// 会话行：左 3pt 潮汐色条（crest→deep 垂直渐变）＋ 14pt 间距，
/// 19pt 衬线行（至多 2 行）＋ 13.5pt meta（`今天 · 6 分钟 · 计划`），
/// 纵向内距 18pt，底部 1pt 发丝线，全宽点按、无 chevron。
public struct IvoryConversationRow: View {
    public let title: String
    public let meta: String?
    public let outcome: IvoryTideState

    public init(title: String, meta: String? = nil, outcome: IvoryTideState = .listening) {
        self.title = title
        self.meta = meta
        self.outcome = outcome
    }

    public var body: some View {
        HStack(spacing: 14) {
            LinearGradient(
                colors: [outcome.crest, outcome.deep],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(width: 3)
            .clipShape(Capsule())
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.ivoryListLine)
                    .foregroundStyle(IvoryTideColors.ink)
                    .lineLimit(2)
                if let meta {
                    Text(meta)
                        .font(.ivoryMeta)
                        .monospacedDigit()
                        .foregroundStyle(IvoryTideColors.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, IvoryTideSpacing.rowPad)
        .padding(.horizontal, IvoryTideSpacing.pageMargin)
        .overlay(alignment: .bottom) {
            IvoryTideColors.hairline
                .frame(height: 1)
                .padding(.horizontal, IvoryTideSpacing.pageMargin)
        }
    }
}

// MARK: - 潮汐柱（摘要面）

/// 潮汐柱：七根圆角（10pt continuous）柱，12pt 间距，柱内垂直
/// 潮汐渐变（crest 25% → deep 90%）；当日走陶土、其余走聆听蓝。
/// 柱上 12pt 等宽三级灰数值、柱下日字母；当日两处 semibold 墨色。
public struct IvoryTideBars: View {
    public let values: [Int]
    public let dayLetters: [String]
    public let currentIndex: Int

    public init(values: [Int], dayLetters: [String], currentIndex: Int) {
        self.values = values
        self.dayLetters = dayLetters
        self.currentIndex = currentIndex
    }

    public var body: some View {
        let maxValue = max(values.max() ?? 1, 1)
        HStack(alignment: .bottom, spacing: 12) {
            ForEach(values.indices, id: \.self) { index in
                let current = index == currentIndex
                let state: IvoryTideState = current ? .speaking : .listening
                VStack(spacing: 6) {
                    Text("\(values[index])")
                        .font(.ivoryChartLabel)
                        .fontWeight(current ? .semibold : .regular)
                        .monospacedDigit()
                        .foregroundStyle(
                            current ? IvoryTideColors.ink : IvoryTideColors.tertiary
                        )
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [
                                    state.crest.opacity(0.25),
                                    state.deep.opacity(0.9),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(height: max(24, 120 * CGFloat(values[index]) / CGFloat(maxValue)))
                    Text(dayLetters[index])
                        .font(.ivoryChartLabel)
                        .fontWeight(current ? .semibold : .regular)
                        .foregroundStyle(
                            current ? IvoryTideColors.ink : IvoryTideColors.tertiary
                        )
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}
