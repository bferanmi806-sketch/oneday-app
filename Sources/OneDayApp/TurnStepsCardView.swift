import OneDayCore
import OneDayDesign
import SwiftUI

/// 本轮后台步骤折叠卡（P0-2 / 大厂口径）：
/// 默认一行「已执行 N 步」，展开后是短标题列表，
/// 不铺 CLI/代码全文——过程可见、对话不脏。
struct TurnStepsCardView: View {
    let cards: [ToolCard]
    var accent: Color = Palette.tintSkyInk
    /// 嵌在直播舱内时去掉外层纸面，避免玻璃/卡叠卡
    var embedded: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false

    private var activeCount: Int {
        cards.filter { $0.result == nil }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(
                    MotionTokens.resolved(
                        MotionTokens.swap, reduceMotion: reduceMotion
                    )
                ) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: OneDayMetrics.spacingS) {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(accent)
                    Text(headerText)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .contentTransition(.opacity)
                    Spacer(minLength: 4)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Palette.inkMuted)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(headerText)
            .accessibilityHint(expanded ? "收起步骤" : "展开步骤")

            if expanded {
                Divider().overlay(Palette.hairline)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                        stepRow(card)
                        if index < cards.count - 1 {
                            Divider().overlay(Palette.hairline.opacity(0.6))
                        }
                    }
                }
                .transition(
                    reduceMotion
                        ? .opacity
                        : .asymmetric(
                            insertion: .opacity.combined(with: .move(edge: .top)),
                            removal: .opacity
                        )
                )
            }
        }
        .background {
            if !embedded {
                RoundedRectangle(cornerRadius: OneDayMetrics.radiusCard, style: .continuous)
                    .fill(Palette.surface)
            }
        }
        .overlay {
            if !embedded {
                RoundedRectangle(cornerRadius: OneDayMetrics.radiusCard, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
            }
        }
        .padding(.horizontal, embedded ? 0 : OneDayMetrics.spacingSM)
    }

    private var headerText: String {
        if activeCount > 0 {
            return "进行中 \(activeCount)/\(cards.count) 步"
        }
        return "已执行 \(cards.count) 步"
    }

    private func stepRow(_ card: ToolCard) -> some View {
        let running = card.result == nil
        let label = ToolCardClassifier.capsuleStatusPhrase(
            forToolName: card.toolName
        )
        return HStack(spacing: OneDayMetrics.spacingS) {
            Circle()
                .fill(running ? accent : (card.resultFailed ? Palette.danger : Palette.success))
                .frame(width: 7, height: 7)
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(Palette.ink)
            Spacer(minLength: 0)
            Text(running ? "…" : (card.resultFailed ? "失败" : "完成"))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(
                    running ? accent
                        : (card.resultFailed ? Palette.danger : Palette.successText)
                )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
