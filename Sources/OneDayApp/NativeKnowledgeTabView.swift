import OneDayCore
import OneDayDesign
import SwiftUI

/// 一级底栏第 4 格「资料」：100% 官方 Hermes 原生记忆与工作区文件中心（零服务端补丁）
/// 统一采用 OneDay `ContentPageHeader` + 大标题 + 平滑胶囊切换栏。
struct NativeKnowledgeTabView: View {
    enum Segment: Hashable {
        case memory
        case files
    }

    @Environment(AppState.self) private var appState
    @State private var segment: Segment = .memory
    @State private var showHub = false

    private let items: [NativePillSegmentItem<Segment>] = [
        .init(id: .memory, title: "长期记忆", symbol: "brain"),
        .init(id: .files, title: "工作区文件", symbol: "folder"),
    ]

    private var subtitleText: String {
        switch segment {
        case .memory: return "查看与管理四层长期记忆、事实条目与历史版本"
        case .files: return "直接浏览工作区中的早报、目标、灵感与交付物"
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                NativeTabHeader(
                    title: "资料",
                    subtitle: subtitleText,
                    showHub: $showHub
                ) {
                    PageHeaderCircleButton(
                        symbol: "gearshape",
                        label: "设置"
                    ) {
                        appState.router.settingsSheetRequested = true
                    }
                }

                NativePillSegmentBar(items: items, selection: $segment)

                Group {
                    switch segment {
                    case .memory:
                        MemoryView()
                    case .files:
                        FilesBrowserView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scrollEdgeEffectStyle(.soft, for: .bottom)
            }
            .background(Palette.pageBG.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .hubCover(isPresented: $showHub)
        }
        .fullscreenPopBridge()
    }
}
