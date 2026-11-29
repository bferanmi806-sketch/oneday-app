import OneDayCore
import OneDayDesign
import SwiftUI

/// 一级底栏第 4 格「资料」：100% 官方 Hermes 原生记忆与工作区文件中心（零服务端补丁）
/// - 长期记忆（原生 MemoryView：分层记忆、事实条目、学习图谱）
/// - 工作区文件（原生 FilesView：浏览/预览/下载/分享 AI 产出的代码、HTML、PDF、图片）
struct NativeKnowledgeTabView: View {
    enum Segment: String, CaseIterable, Identifiable {
        case memory = "长期记忆"
        case files = "工作区文件"

        var id: String { rawValue }
    }

    @State private var segment: Segment = .memory

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("资料切换", selection: $segment) {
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
                    case .memory:
                        MemoryView()
                    case .files:
                        FilesBrowserView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Palette.settingsBG)
            .navigationTitle("资料")
            .navigationBarTitleDisplayMode(.inline)
        }
        .fullscreenPopBridge()
    }
}
