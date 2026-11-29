import SwiftUI

/// 思考过程折叠卡片
/// 参考 Mobile 项目的 ChatTurnStepsRow
/// 默认折叠显示摘要，点击展开查看完整推理
struct ReasoningCard: View {
    let reasoning: String
    let seconds: Double?

    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 折叠头部
            Button(action: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "brain")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)

                    Text(summaryText)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)

                    Spacer()

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(8)
            }
            .buttonStyle(.plain)

            // 展开内容
            if isExpanded {
                Text(reasoning)
                    .font(.system(.body, design: .monospaced))
                    .foregroundColor(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.secondary.opacity(0.04))
                    .cornerRadius(8)
                    .padding(.top, 4)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityHint(isExpanded ? "双击折叠" : "双击展开查看详情")
    }

    private var summaryText: String {
        if let seconds = seconds {
            return String(format: "思考完成 · 耗时 %.1f 秒", seconds)
        }
        return "正在思考..."
    }

    private var accessibilityText: String {
        if let seconds = seconds {
            return String(format: "思考完成，耗时 %.1f 秒。%@", seconds, isExpanded ? reasoning : "双击展开查看详情")
        }
        return "正在思考"
    }
}

/// 工具调用折叠卡片
/// 显示工具调用摘要，折叠技术细节
struct ToolCallCard: View {
    let tools: [ToolCallInfo]

    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 折叠头部
            Button(action: {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isExpanded.toggle()
                }
            }) {
                HStack(spacing: 8) {
                    Image(systemName: "wrench.and.screwdriver")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)

                    Text("\(tools.count) 个工具调用")
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)

                    Spacer()

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.secondary.opacity(0.08))
                .cornerRadius(8)
            }
            .buttonStyle(.plain)

            // 展开内容
            if isExpanded {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(tools) { tool in
                        ToolDetailRow(tool: tool)
                    }
                }
                .padding(12)
                .background(Color.secondary.opacity(0.04))
                .cornerRadius(8)
                .padding(.top, 4)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(tools.count) 个工具调用")
        .accessibilityHint(isExpanded ? "双击折叠" : "双击展开查看详情")
    }
}

/// 单个工具调用详情
private struct ToolDetailRow: View {
    let tool: ToolCallInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(tool.name)
                    .font(.system(.body, design: .monospaced))
                    .fontWeight(.semibold)

                Spacer()

                if let status = tool.status {
                    Text(status)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            if let input = tool.input {
                Text(input)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(.secondary)
                    .lineLimit(3)
            }

            if let output = tool.output {
                Text(output)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundColor(.green)
                    .lineLimit(3)
            }
        }
        .padding(8)
        .background(Color.secondary.opacity(0.06))
        .cornerRadius(6)
    }
}

/// 工具调用信息数据模型
struct ToolCallInfo: Identifiable {
    let id: String
    let name: String
    let input: String?
    let output: String?
    let status: String?
}

/// 活动指示器（简化版）
/// 正在思考或执行工具时显示
struct ActivityIndicator: View {
    let text: String

    @State private var isAnimating = false

    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
                .scaleEffect(0.8)

            Text(text)
                .font(.system(size: 14))
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(8)
    }
}

// MARK: - 预览

#Preview("思考卡片") {
    VStack(spacing: 16) {
        ReasoningCard(
            reasoning: "首先分析用户的需求，这是一个关于流式渲染优化的问题。需要考虑以下几个方面：\n1. 视觉流畅度\n2. 性能开销\n3. 用户体验\n\n综合考虑后，建议采用词级渐进式渲染策略...",
            seconds: 3.5
        )

        ReasoningCard(
            reasoning: "正在思考中...",
            seconds: nil
        )
    }
    .padding()
}

#Preview("工具调用卡片") {
    ToolCallCard(tools: [
        ToolCallInfo(
            id: "1",
            name: "Read",
            input: "file_path: Sources/OneDayCore/StreamingPublishGate.swift",
            output: "读取成功，文件大小 4.2KB",
            status: "完成"
        ),
        ToolCallInfo(
            id: "2",
            name: "Edit",
            input: "修改流式参数...",
            output: nil,
            status: "执行中"
        ),
        ToolCallInfo(
            id: "3",
            name: "Bash",
            input: "xcodebuild build",
            output: "BUILD SUCCEEDED",
            status: "完成"
        )
    ])
    .padding()
}

#Preview("活动指示器") {
    VStack(spacing: 16) {
        ActivityIndicator(text: "正在思考...")
        ActivityIndicator(text: "正在执行工具...")
        ActivityIndicator(text: "正在生成回复...")
    }
    .padding()
}
