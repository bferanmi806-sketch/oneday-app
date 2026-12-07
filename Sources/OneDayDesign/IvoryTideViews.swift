import OneDayCore
import SwiftUI

// MARK: - Ivory Tide 组件（DESIGN.md §4 原文落值）
// 潮汐是唯一色彩，且 hue 即状态；内容层只有衬线句子，
// 不许卡片／气泡／分组列表。本文件组件只做 Ivory 形态，
// 不接业务数据——状态与动作由宿主传入。

// MARK: - 胶囊（三钮主控）

/// 语音面主胶囊：半透明白壳＋三枚 66pt 圆钮（白＋／墨色实心主钮／白×），
/// 18pt 在 home indicator 安全区之上、水平居中。整屏只许一个墨色实心圆——主钮即该圆。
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
    public let onPlus: () -> Void
    public let onCenter: () -> Void
    public let onClose: () -> Void

    public init(
        centerKind: CenterKind,
        onPlus: @escaping () -> Void,
        onCenter: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.centerKind = centerKind
        self.onPlus = onPlus
        self.onCenter = onCenter
        self.onClose = onClose
    }

    public var body: some View {
        HStack(spacing: DesignTokens.capsuleGap) {
                capsuleSideButton(systemName: "plus", label: "添加", action: onPlus)
                Button(action: onCenter) {
                    ZStack {
                        Circle()
                            .fill(DesignTokens.primaryText)
                            .frame(
                                width: DesignTokens.capsuleButtonDiameter,
                                height: DesignTokens.capsuleButtonDiameter
                            )
                        Image(systemName: centerGlyph)
                            .font(DesignTokens.bodyText.weight(.medium))
                            .foregroundStyle(DesignTokens.pageBackground)
                    }
                }
                .buttonStyle(IvoryPressButtonStyle())
                .accessibilityLabel(centerLabel)
                capsuleSideButton(systemName: "xmark", label: "关闭", action: onClose)
            }
            .padding(DesignTokens.capsuleInset)
            .background(
                Capsule()
                    .fill(DesignTokens.cardSurface)
                    .overlay(
                        Capsule()
                            .stroke(DesignTokens.highlightWhite.opacity(0.7), lineWidth: 1)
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
                    .fill(DesignTokens.fieldFill)
                    .frame(
                        width: DesignTokens.capsuleButtonDiameter,
                        height: DesignTokens.capsuleButtonDiameter
                    )
                    .shadow(color: DesignTokens.shadowBase.opacity(0.05), radius: 3, x: 0, y: 1)
                Image(systemName: systemName)
                    .font(DesignTokens.sectionTitle.weight(.light))
                    .foregroundStyle(DesignTokens.primaryText)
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
            .opacity(configuration.isPressed ? DesignTokens.pressedOpacity : 1)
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
                        .font(DesignTokens.barTitle)
                        .foregroundStyle(DesignTokens.primaryText)
                    if let centerTimer {
                        Text(centerTimer)
                            .font(DesignTokens.captionText)
                            .monospacedDigit()
                            .foregroundStyle(DesignTokens.secondaryText)
                    }
                }
            }
            Spacer()
            topBarButton(systemName: rightSystemName, label: rightLabel, action: onRight)
        }
        .frame(height: DesignTokens.topBarHeight)
        .padding(.horizontal, DesignTokens.pageMargin)
    }

    private func topBarButton(
        systemName: String, label: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: DesignTokens.iconTopBar, weight: .regular))
                .foregroundStyle(DesignTokens.tertiaryText)
                .frame(
                    width: DesignTokens.topBarHitArea,
                    height: DesignTokens.topBarHitArea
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
                .font(DesignTokens.largeTitleBase)
                .foregroundStyle(DesignTokens.primaryText)
            if let meta {
                Text(meta)
                    .font(DesignTokens.listRowDetail)
                    .foregroundStyle(DesignTokens.secondaryText)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignTokens.pageMargin)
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
                        .font(DesignTokens.listRowDetail)
                        .fontWeight(active ? .semibold : .regular)
                        .foregroundStyle(
                            active ? DesignTokens.primaryText : DesignTokens.secondaryText
                        )
                        .overlay(alignment: .bottom) {
                            if active {
                                DesignTokens.primaryText
                                    .frame(height: 1.5)
                                    .offset(y: 4)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DesignTokens.pageMargin)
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
                    .font(DesignTokens.listRowTitle)
                    .foregroundStyle(DesignTokens.primaryText)
                    .lineLimit(2)
                if let meta {
                    Text(meta)
                        .font(DesignTokens.meta)
                        .monospacedDigit()
                        .foregroundStyle(DesignTokens.secondaryText)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, DesignTokens.rowPad)
        .padding(.horizontal, DesignTokens.pageMargin)
        .overlay(alignment: .bottom) {
            DesignTokens.separator
                .frame(height: 1)
                .padding(.horizontal, DesignTokens.pageMargin)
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
                        .font(DesignTokens.captionText)
                        .fontWeight(current ? .semibold : .regular)
                        .monospacedDigit()
                        .foregroundStyle(
                            current ? DesignTokens.primaryText : DesignTokens.tertiaryText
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
                        .font(DesignTokens.captionText)
                        .fontWeight(current ? .semibold : .regular)
                        .foregroundStyle(
                            current ? DesignTokens.primaryText : DesignTokens.tertiaryText
                        )
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - 潮汐态

/// 潮汐三态：聆听／说话／静止（原 IvoryTideTokens.swift:114，随令牌统一删除、323 接回；值走 DesignTokens 潮汐色）。
public enum IvoryTideState: Equatable {
    case listening
    case speaking
    case idle

    /// 潮顶色（crest，透明渐变起点）。
    public var crest: Color {
        switch self {
        case .listening: return DesignTokens.tideListeningCrest
        case .speaking: return DesignTokens.tideSpeakingCrest
        case .idle: return DesignTokens.tideIdleCrest
        }
    }

    /// 潮底色（旧档 base 即 crest，原样保留）。
    public var base: Color { crest }

    /// 深色 swell（blurred elliptical swell）。
    public var deep: Color {
        switch self {
        case .listening: return DesignTokens.tideListeningDeep
        case .speaking: return DesignTokens.tideSpeakingDeep
        case .idle: return DesignTokens.tideIdleDeep
        }
    }
}
