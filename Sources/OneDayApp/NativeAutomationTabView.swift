import OneDayCore
import OneDayDesign
import SwiftUI

/// 一级底栏第 3 格「定时」：100% 官方 Hermes 原生 Cron 定时自动化中心（零服务端补丁）
/// - 内置一键原生定时模板（每日早报 / 灵感周报 / 每日巡检），直接调用官方 `POST /api/jobs` 创建，
///   零补丁平替原来的「动态」与「点子」定时产出流；
/// - 下方直连官方原生 `CronView`，支持查看几点执行、运行状态、立即触发、暂停与删除。
struct NativeAutomationTabView: View {
    @Environment(AppState.self) private var appState
    @State private var creatingTemplateID: String?
    @State private var templateNotice: String?

    private struct NativeCronPreset: Identifiable {
        let id: String
        let title: String
        let scheduleLabel: String
        let scheduleExpr: String
        let symbol: String
        let tint: Color
        let prompt: String
    }

    private let presets: [NativeCronPreset] = [
        NativeCronPreset(
            id: "morning-brief",
            title: "每日早报",
            scheduleLabel: "每天 08:30",
            scheduleExpr: "30 8 * * *",
            symbol: "sun.horizon.fill",
            tint: Palette.tintOrangeInk,
            prompt: "请整理今日重要科技与行业动态、结合我最近的长期记忆生成一份简洁可读的每日早报。"
        ),
        NativeCronPreset(
            id: "idea-digest",
            title: "灵感沉淀",
            scheduleLabel: "每周五 18:00",
            scheduleExpr: "0 18 * * 5",
            symbol: "lightbulb.fill",
            tint: Palette.tintLavenderInk,
            prompt: "回顾本周对话与长期记忆，提炼 3-5 条值得推进的产品或工作点子，并写入记忆。"
        ),
        NativeCronPreset(
            id: "daily-review",
            title: "晚间复盘",
            scheduleLabel: "每天 21:30",
            scheduleExpr: "30 21 * * *",
            symbol: "checkmark.circle.fill",
            tint: Palette.tintGreenInk,
            prompt: "总结今天完成的事项、未闭环的待办和明天的 3 个最高优先级建议。"
        ),
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                quickTemplateStrip
                CronJobsView()
            }
            .background(Palette.settingsBG)
            .navigationTitle("定时")
            .navigationBarTitleDisplayMode(.inline)
        }
        .fullscreenPopBridge()
    }

    private var quickTemplateStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("一键开启原生自动化")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.inkSecondary)
                Spacer()
                if let templateNotice {
                    Text(templateNotice)
                        .font(.caption2)
                        .foregroundStyle(Palette.primary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, OneDayMetrics.pageGutter)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(presets) { preset in
                        let isBusy = creatingTemplateID == preset.id
                        Button {
                            Task { await createPresetJob(preset) }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: preset.symbol)
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(preset.tint)
                                    .frame(width: 28, height: 28)
                                    .background(preset.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(preset.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Palette.ink)
                                    Text(preset.scheduleLabel)
                                        .font(.caption2)
                                        .foregroundStyle(Palette.inkSecondary)
                                }
                                if isBusy {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(Palette.primary)
                                }
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 8)
                            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Palette.hairline, lineWidth: 0.75)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(isBusy)
                    }
                }
                .padding(.horizontal, OneDayMetrics.pageGutter)
            }
        }
        .padding(.vertical, 10)
        .background(Palette.settingsBG)
    }

    private func createPresetJob(_ preset: NativeCronPreset) async {
        creatingTemplateID = preset.id
        templateNotice = nil
        defer { creatingTemplateID = nil }
        do {
            _ = try await appState.performAdmin { client, config in
                try await client.createCronJob(
                    config: config,
                    name: preset.title,
                    prompt: preset.prompt,
                    schedule: preset.scheduleExpr,
                    deliver: nil
                )
            }
            Haptics.success()
            templateNotice = "已创建「\(preset.title)」（下拉刷新列表）"
        } catch {
            Haptics.error()
            templateNotice = (error as? HermesError)?.userMessage ?? "创建失败，请检查服务器连接"
        }
    }
}
