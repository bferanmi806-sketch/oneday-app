import OneDayDesign
import SwiftUI

/// Hermes v0.23.0 原生斜杠命令与 `!shell` 快捷指令目录（对齐 `hermes_cli/commands.py` 与 `bang_shell.py`）
struct HermesSlashCommand: Identifiable, Equatable {
    enum Category: String {
        case session = "会话"
        case mode = "模式"
        case skill = "技能"
        case terminal = "终端"
    }

    let id: String
    let command: String
    let insertText: String
    let title: String
    let subtitle: String
    let symbol: String
    let category: Category

    static let catalog: [HermesSlashCommand] = [
        HermesSlashCommand(
            id: "close",
            command: "/close",
            insertText: "/close ",
            title: "关闭常驻分身",
            subtitle: "输入 /close @分身名 或 /close all 关闭常驻分身",
            symbol: "person.crop.circle.badge.xmark",
            category: .mode
        ),
        HermesSlashCommand(
            id: "compress",
            command: "/compress",
            insertText: "/compress",
            title: "压缩上下文",
            subtitle: "总结历史对话释放 Token 空间",
            symbol: "arrow.down.right.and.arrow.up.left",
            category: .session
        ),
        HermesSlashCommand(
            id: "context",
            command: "/context",
            insertText: "/context",
            title: "查看上下文占用",
            subtitle: "查看当前 Token、记忆与工具挂载情况",
            symbol: "gauge.with.dots.needle.33percent",
            category: .session
        ),
        HermesSlashCommand(
            id: "rewind",
            command: "/rewind",
            insertText: "/rewind",
            title: "回溯对话节点",
            subtitle: "撤销最近一轮并回到之前状态",
            symbol: "arrow.uturn.backward.circle",
            category: .session
        ),
        HermesSlashCommand(
            id: "retry",
            command: "/retry",
            insertText: "/retry",
            title: "重新生成回答",
            subtitle: "重新生成上一轮回答",
            symbol: "arrow.clockwise",
            category: .session
        ),
        HermesSlashCommand(
            id: "branch",
            command: "/branch",
            insertText: "/branch ",
            title: "创建对话分支",
            subtitle: "从当前节点分叉出独立探索分支",
            symbol: "arrow.triangle.branch",
            category: .session
        ),
        HermesSlashCommand(
            id: "yolo",
            command: "/yolo",
            insertText: "/yolo",
            title: "切换自动审批模式",
            subtitle: "开启或关闭免确认自动执行工具",
            symbol: "bolt.shield",
            category: .mode
        ),
        HermesSlashCommand(
            id: "learn",
            command: "/learn",
            insertText: "/learn",
            title: "沉淀为新技能",
            subtitle: "将当前对话流程提炼为可复用 Skill",
            symbol: "sparkles",
            category: .skill
        ),
        HermesSlashCommand(
            id: "rollback",
            command: "/rollback",
            insertText: "",
            title: "文件检查点与回滚",
            subtitle: "查看本会话文件变更彩色 Diff 并一键回滚",
            symbol: "clock.arrow.trianglehead.counterclockwise.rotate.90",
            category: .session
        ),
        HermesSlashCommand(
            id: "export",
            command: "/export",
            insertText: "",
            title: "脱敏导出与跨端 Handoff",
            subtitle: "导出脱敏 MD/HTML/JSON 或转交其他渠道",
            symbol: "square.and.arrow.up",
            category: .session
        ),
        HermesSlashCommand(
            id: "handoff",
            command: "/handoff",
            insertText: "",
            title: "跨端转交会话",
            subtitle: "将当前会话无缝交接给 Telegram/Slack/Web/CLI",
            symbol: "arrow.triangle.swap",
            category: .session
        ),
        HermesSlashCommand(
            id: "preview",
            command: "/preview",
            insertText: "",
            title: "交互预览与画布批注",
            subtitle: "打开网页预览，可批注",
            symbol: "rectangle.and.pencil.and.ellipsis",
            category: .mode
        ),
        HermesSlashCommand(
            id: "bang",
            command: "!",
            insertText: "! ",
            title: "直跑终端命令（!shell）",
            subtitle: "直接跑命令，不消耗额度",
            symbol: "terminal.fill",
            category: .terminal
        ),
    ]

    /// 服务端动态发现的扩展命令（由技能目录 / 插件接口注入，自动与内置客户端指令合并去重）
    @MainActor
    private(set) static var dynamicCatalog: [HermesSlashCommand] = []

    /// 注册服务端动态扩展命令（Hermes 新增技能或斜杠指令时直接生效，无需修改客户端代码）
    @MainActor
    static func registerDynamicCommands(_ commands: [HermesSlashCommand]) {
        dynamicCatalog = commands
    }

    /// 合并后的完整指令表（内置客户端指令优先，动态扩展指令按 command 去重追加）
    @MainActor
    static var allCommands: [HermesSlashCommand] {
        var seen = Set(catalog.map { $0.command.lowercased() })
        var merged = catalog
        for item in dynamicCatalog {
            if seen.insert(item.command.lowercased()).inserted {
                merged.append(item)
            }
        }
        return merged
    }

    @MainActor
    static func matching(for rawInput: String) -> [HermesSlashCommand] {
        let source = allCommands
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if trimmed == "!" {
            return source.filter { $0.id == "bang" }
        }
        guard trimmed.hasPrefix("/"), !trimmed.contains("\n") else { return [] }
        let token = trimmed.split(separator: " ", maxSplits: 1).first.map(String.init) ?? trimmed
        if trimmed.contains(" ") {
            return []
        }
        if token == "/" {
            return source
        }
        let needle = token.lowercased()
        return source.filter {
            $0.command.lowercased().hasPrefix(needle)
                || $0.title.lowercased().contains(needle.dropFirst())
        }
    }
}

/// 聊天输入框上方斜杠命令补全浮层（大厂原生卡片形态）
struct ChatSlashCommandPaletteView: View {
    let commands: [HermesSlashCommand]
    let onSelect: (HermesSlashCommand) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "command")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DesignTokens.accent)
                Text("Hermes 快捷指令")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DesignTokens.secondaryText)
                Spacer()
                Text("点击填入")
                    .font(.caption2)
                    .foregroundStyle(DesignTokens.secondaryText)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 6)

            Divider()
                .overlay(DesignTokens.separator)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(commands) { item in
                        Button {
                            Haptics.selection()
                            onSelect(item)
                        } label: {
                            HStack(spacing: OneDayMetrics.spacingSM) {
                                Image(systemName: item.symbol)
                                    .font(DesignTokens.listRowDetail.weight(.semibold))
                                    .symbolRenderingMode(.hierarchical)
                                    .foregroundStyle(DesignTokens.accent)
                                    .frame(width: 28, height: 28)
                                    .background(
                                        DesignTokens.cardSurface,
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(item.command)
                                            .font(.subheadline.monospaced().weight(.semibold))
                                            .foregroundStyle(DesignTokens.primaryText)
                                        Text(item.title)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(DesignTokens.secondaryText)
                                    }
                                    Text(item.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(DesignTokens.secondaryText)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 4)

                                Text(item.category.rawValue)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(DesignTokens.secondaryText)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(DesignTokens.cardSurface, in: Capsule())
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.odPressable)
                    }
                }
            }
            .frame(maxHeight: 220)
        }
        .background(
            DesignTokens.pageBackground,
            in: RoundedRectangle(cornerRadius: OneDayMetrics.radiusCard, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OneDayMetrics.radiusCard, style: .continuous)
                .strokeBorder(DesignTokens.separator, lineWidth: 1)
        )
        .shadow(color: DesignTokens.shadowBase.opacity(0.08), radius: 12, y: 4)
        .padding(.horizontal, OneDayMetrics.spacingSM)
    }
}
