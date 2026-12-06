import OneDayCore
import OneDayDesign
import SwiftUI

/// 内容页共同页头簇（动态／点子／目标／资源库）：
/// 与聊天页 `topBand` **同构同数**——顶对齐 ZStack、
/// 纵垫 `spacingS`、同一 `HubIdentityCapsule`（67 头像）。
/// 挂 `.safeAreaBar(edge: .top)` 时高度与主页视觉一致。
struct ContentPageHeader<Trailing: View>: View {
    @Environment(AppState.self) private var appState

    @Namespace private var hubZoomNamespace
    @Binding var showHub: Bool
    @ViewBuilder var trailing: Trailing

    var body: some View {
        // 对齐 ChatView+HeaderAndActions.topBand
        ZStack(alignment: .top) {
            HubIdentityCapsule(
                displayName: appState.agentDisplayName,
                avatar: appState.agentAvatarImage,
                characterPresetID: appState.agentCharacterPresetID,
                avatarRevision: appState.agentProfileStore.revision,
                liveActivityPhrase: appState.capsuleActivityPhrase,
                hubZoomNamespace: hubZoomNamespace,
                onOpenHub: { showHub = true }
            )
            .frame(maxWidth: .infinity, alignment: .center)
            .hubCover(isPresented: $showHub, namespace: hubZoomNamespace) {
                AgentHubView()
            }
            HStack(alignment: .top, spacing: 0) {
                PageHeaderCircleButton(
                    symbol: "line.3.horizontal",
                    label: appState.hasUnreadSideChats ? "会话列表，有未读回复" : "会话列表",
                    showUnreadDot: appState.hasUnreadSideChats
                ) {
                    appState.router.drawerPresented = true
                }
                Spacer(minLength: OneDayMetrics.spacingS)
                trailing
            }
            .padding(.horizontal, OneDayMetrics.pageGutter)
        }
        .padding(.vertical, OneDayMetrics.spacingS)
    }
}

/// 页头圆盘视觉（单源）：系统玻璃盘＋字形＋命中域
/// （与聊天顶栏左右钮同一 HeaderButtonSpec）
struct PageHeaderCircleGlyph: View {
    let symbol: String
    var showUnreadDot: Bool = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(systemName: symbol)
                .font(.system(
                    size: HeaderButtonSpec.glyphPointSize,
                    weight: .regular
                ))
                .foregroundStyle(DesignTokens.primaryText)
                .frame(
                    width: HeaderButtonSpec.diameter,
                    height: HeaderButtonSpec.diameter
                )
                .glassEffect(.regular, in: Circle())
            if showUnreadDot {
                Circle()
                    .fill(DesignTokens.accent)
                    .frame(width: 8, height: 8)
                    .overlay {
                        Circle()
                            .stroke(DesignTokens.pageBackground, lineWidth: 1.5)
                    }
                    .offset(x: -1, y: 1)
                    .accessibilityHidden(true)
            }
        }
        .frame(
            width: OneDayMetrics.minTapTarget,
            height: OneDayMetrics.minTapTarget
        )
        .contentShape(Rectangle())
    }
}

/// 页头圆钮
struct PageHeaderCircleButton: View {
    let symbol: String
    let label: String
    var showUnreadDot: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            PageHeaderCircleGlyph(symbol: symbol, showUnreadDot: showUnreadDot)
        }
        .buttonStyle(.odPressable)
        .accessibilityLabel(label)
    }
}
