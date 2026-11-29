import OneDayCore
import OneDayDesign
import SwiftUI

/// 一级底栏第 2 格「分身」：100% 官方 Hermes 原生能力聚合（零服务端补丁）
/// - 专家分身（原生 `/api/profiles` + 人设/提示词 + 专属模型）
/// - 技能库（原生 `/api/skills` + Skills Hub）
/// - 插件与工具（原生 `/api/plugins` + `/v1/toolsets` + MCP 连接器）
struct NativeAgentsTabView: View {
    enum Segment: String, CaseIterable, Identifiable {
        case profiles = "分身档案"
        case skills = "技能库"
        case plugins = "插件"
        case toolsets = "工具集"

        var id: String { rawValue }
    }

    @State private var segment: Segment = .profiles

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("分身管理维度", selection: $segment) {
                    ForEach(Segment.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, OneDayMetrics.pageGutter)
                .padding(.top, 8)
                .padding(.bottom, 10)
                .background(Palette.settingsBG)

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
            }
            .background(Palette.settingsBG)
            .navigationTitle("分身")
            .navigationBarTitleDisplayMode(.inline)
        }
        .fullscreenPopBridge()
    }
}
