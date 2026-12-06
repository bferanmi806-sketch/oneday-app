import ActivityKit
import OneDayCore
import OneDayDesign
import SwiftUI
import WidgetKit

/// OneDay 扩展入口：只承载实时活动呈现面
/// （锁屏＋灵动岛），不放桌面小组件。视觉守
/// 自家定版：晨蓝、浅色面、几何环标（圆环缺口
/// ＋右上一点，矢量绘制不依赖资产目录）。
/// 机制对位大厂/OpenBot：等待态徽标、终态
/// 收尾、整轮已用时、点按深链回 App。
@main
struct OneDayWidgets: WidgetBundle {
    var body: some Widget {
        RunLiveActivityWidget()
    }
}

/// 晨蓝环标：蓝底圆角＋白粗环留缺口＋右上一点
/// （与 App 图标同构，扩展内矢量重绘）
struct RingMark: View {
    var size: CGFloat = 28
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(DesignTokens.accent)
            Circle()
                .trim(from: 0.08, to: 0.92)
                .stroke(DesignTokens.highlightWhite, style: StrokeStyle(
                    lineWidth: size * 0.14, lineCap: .round
                ))
                .rotationEffect(.degrees(-38))
                .frame(width: size * 0.58, height: size * 0.58)
            Circle()
                .fill(DesignTokens.highlightWhite)
                .frame(width: size * 0.16, height: size * 0.16)
                .offset(x: size * 0.24, y: -size * 0.24)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct RunLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(
            for: RunLiveActivityAttributes.self
        ) { context in
            // 锁屏面：浅色底＋环标＋任务名＋状态＋整轮计时
            HStack(spacing: 10) {
                ZStack(alignment: .topTrailing) {
                    RingMark(size: 36)
                    if context.state.phase == .approval {
                        Circle()
                            .fill(DesignTokens.warning)
                            .frame(width: 10, height: 10)
                            .overlay(Circle().stroke(DesignTokens.highlightWhite, lineWidth: 1.5))
                            .offset(x: 3, y: -3)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.taskName)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(context.state.displayStatus)
                        .font(.caption)
                        .foregroundStyle(
                            context.state.phase == .failed
                                ? DesignTokens.danger : Color.secondary
                        )
                        .lineLimit(1)
                }
                Spacer()
                if context.state.phase.isTerminal {
                    Image(systemName: context.state.phase == .failed
                        ? "exclamationmark.circle.fill"
                        : "checkmark.circle.fill")
                        .foregroundStyle(
                            context.state.phase == .failed
                                ? DesignTokens.danger : DesignTokens.accent
                        )
                } else {
                    Text(context.state.startedAt, style: .timer)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            .activityBackgroundTint(DesignTokens.highlightWhite.opacity(0.92))
            .activitySystemActionForegroundColor(
                DesignTokens.accent
            )
            .widgetURL(URL(string: context.state.phase == .approval
                ? "oneday://approvals" : "oneday://chat"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ZStack(alignment: .topTrailing) {
                        RingMark(size: 30)
                        if context.state.phase == .approval {
                            Circle()
                                .fill(DesignTokens.warning)
                                .frame(width: 9, height: 9)
                                .offset(x: 2, y: -2)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.phase.isTerminal {
                        Image(systemName: context.state.phase == .failed
                            ? "exclamationmark.circle.fill"
                            : "checkmark.circle.fill")
                            .foregroundStyle(
                                context.state.phase == .failed
                                    ? DesignTokens.danger
                                    : DesignTokens.accent
                            )
                    } else {
                        Text(context.state.startedAt, style: .timer)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.attributes.taskName)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(context.state.displayStatus)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                RingMark(size: 20)
            } compactTrailing: {
                if context.state.phase == .approval {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(.orange)
                } else if context.state.phase.isTerminal {
                    Image(systemName: context.state.phase == .failed
                        ? "xmark.circle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(
                            context.state.phase == .failed
                                ? DesignTokens.danger
                                : DesignTokens.accent
                        )
                } else {
                    Text(context.state.startedAt, style: .timer)
                        .font(.caption2.monospacedDigit())
                        .frame(maxWidth: 44)
                }
            } minimal: {
                RingMark(size: 18)
            }
            .widgetURL(URL(string: context.state.phase == .approval
                ? "oneday://approvals" : "oneday://chat"))
            .keylineTint(DesignTokens.accent)
        }
    }
}
