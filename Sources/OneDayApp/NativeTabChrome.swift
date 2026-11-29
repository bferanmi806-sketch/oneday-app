import OneDayCore
import OneDayDesign
import SwiftUI

/// 一级纯原生页面统一顶栏与大标题组件（对齐 OneDay 旗舰「纸墨为体，玻璃为用」规范）
/// - 顶行复用 `ContentPageHeader`（40pt Liquid Glass 抽屉圆钮 + 中央 `HubIdentityCapsule` + 右侧 40pt Liquid Glass 动作圆钮）
/// - 次行左对齐 `.largeTitle.weight(.bold)` 大标题与单行克制副标题
struct NativeTabHeader<Trailing: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let title: String
    let subtitle: String
    @Binding var showHub: Bool
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ContentPageHeader(
                onOpenHub: {
                    HubCoverPresenter.present($showHub, reduceMotion: reduceMotion)
                }
            ) {
                trailing
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(Palette.ink)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, OneDayMetrics.pageGutter)
            .padding(.top, OneDayMetrics.spacingXS)
            .padding(.bottom, OneDayMetrics.spacingSM)
        }
        .background(Palette.pageBG)
    }
}

/// 大厂级平滑胶囊分段切换栏（纸墨平面 + matchedGeometryEffect 零回弹滑移）
struct NativePillSegmentItem<ID: Hashable>: Identifiable {
    let id: ID
    let title: String
    let symbol: String
}

struct NativePillSegmentBar<ID: Hashable>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pillNamespace

    let items: [NativePillSegmentItem<ID>]
    @Binding var selection: ID

    var body: some View {
        HStack(spacing: 4) {
            ForEach(items) { item in
                let isSelected = selection == item.id
                Button {
                    guard selection != item.id else { return }
                    withAnimation(MotionTokens.resolved(MotionTokens.selectionSpring, reduceMotion: reduceMotion)) {
                        selection = item.id
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                        Text(item.title)
                            .font(.subheadline.weight(isSelected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? Palette.ink : Palette.inkSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(Palette.surface)
                                .shadow(
                                    color: Palette.shadowBase.opacity(ElevationTokens.floatingOpacity),
                                    radius: ElevationTokens.floatingRadius,
                                    y: ElevationTokens.floatingY
                                )
                                .matchedGeometryEffect(id: "nativeSegmentPill", in: pillNamespace)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Palette.fillQuaternary, in: Capsule())
        .padding(.horizontal, OneDayMetrics.pageGutter)
        .padding(.bottom, OneDayMetrics.spacingSM)
        .background(Palette.pageBG)
        .sensoryFeedback(.selection, trigger: selection)
    }
}
