import OneDayCore
import OneDayDesign
import SwiftUI

/// 一级底栏第 2 格「分身」：100% 官方 Hermes 原生能力聚合（零服务端补丁）
/// 统一采用 OneDay `ContentPageHeader` + 大标题 + 平滑胶囊切换栏，消除双导航栏割裂感。
struct NativeAgentsTabView: View {
    enum Segment: Hashable {
        case profiles
        case skills
        case plugins
        case toolsets
    }

    @Environment(AppState.self) private var appState
    @State private var segment: Segment = .profiles
    @State private var showHub = false

    private let items: [NativePillSegmentItem<Segment>] = [
        .init(id: .profiles, title: "档案", symbol: "person.2"),
        .init(id: .skills, title: "技能", symbol: "sparkles"),
        .init(id: .plugins, title: "插件", symbol: "puzzlepiece.extension"),
        .init(id: .toolsets, title: "工具", symbol: "wrench.and.screwdriver"),
    ]

    private var subtitleText: String {
        switch segment {
        case .profiles: return "管理多角色分身档案、独立人设与专属模型"
        case .skills: return "浏览与编排官方原生技能（SKILL.md）"
        case .plugins: return "查看已启用的 Hermes 原生插件扩展"
        case .toolsets: return "配置可用工具集与 MCP 能力边界"
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                NativeTabHeader(
                    title: "分身",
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
                    case .profiles:
                        ProfilesView()
                    case .skills:
                        SkillsView()
                    case .plugins:
                        AgentPluginsView()
                    case .toolsets:
                        ToolsetsSettingsView()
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
