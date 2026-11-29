import OneDayCore
import OneDayDesign
import SwiftUI

/// 一级底栏第 3 格「定时」：100% 官方 Hermes 原生 Cron 定时自动化中心（零服务端补丁）
/// - 「运行中」直连官方 `CronJobsView`；
/// - 「场景库」采用大厂卡片流提供 5 个纯中文原生自动化场景（每日早报、晚间收口、夜间静默记忆整理、
///   周目标与灵感复盘、周记忆与人脉养护），支持自动查重防重复创建，一键调用官方 `POST /api/jobs`。
struct NativeAutomationTabView: View {
    enum Segment: Hashable {
        case running
        case gallery
    }

    private struct AutomationPreset: Identifiable {
        let id: String
        let title: String
        let summary: String
        let scheduleLabel: String
        let scheduleExpr: String
        let silent: Bool
        let symbol: String
        let tint: Color
        let tintBackground: Color
        let prompt: String
    }

    @Environment(AppState.self) private var appState
    @State private var segment: Segment = .running
    @State private var showHub = false
    @State private var showCreateSheet = false
    @State private var creatingID: String?
    @State private var toastMessage: String?

    private var cronStore: CronStore { appState.sharedCronStore() }

    private let segmentItems: [NativePillSegmentItem<Segment>] = [
        .init(id: .running, title: "运行中", symbol: "clock"),
        .init(id: .gallery, title: "场景库", symbol: "square.grid.2x2"),
    ]

    private let presets: [AutomationPreset] = [
        AutomationPreset(
            id: "daily-briefing",
            title: "每日早报",
            summary: "工作日自动检索 3 条一手行业动态并附原始链接，结合今日重点归档到 briefings/。",
            scheduleLabel: "工作日 08:30",
            scheduleExpr: "30 8 * * 1-5",
            silent: false,
            symbol: "sun.horizon",
            tint: Palette.tintOrangeInk,
            tintBackground: Palette.tintOrange,
            prompt: "请按 daily-briefing 技能和工作区 PROACTIVE_PREFERENCES.md 中的关注主题与噪音预算，联网检索过去 24 小时最值得关注的 3 条一手动态（附原始链接），结合近期日志未完事项与 goals/INDEX.md 提醒我今天最重要的 1–2 件事，并归档到 briefings/ 目录。"
        ),
        AutomationPreset(
            id: "evening-wrap",
            title: "晚间收口与明日优先",
            summary: "回顾当天推进的事项与待办，梳理明天最优先的 3 件事并提示沉淀灵感。",
            scheduleLabel: "每天 21:30",
            scheduleExpr: "30 21 * * *",
            silent: false,
            symbol: "moon.stars",
            tint: Palette.tintSkyInk,
            tintBackground: Palette.tintSky,
            prompt: "请帮我做一次简短的晚间复盘：回顾今天对话里推进的事项与待办，整理出明天最优先的 3 件事；如有值得记录的新想法或目标进度变化，询问我是否记入 ideas/INBOX.md 或更新 goals/INDEX.md。用自然中文回复，不播报内部文件名。"
        ),
        AutomationPreset(
            id: "nightly-memory",
            title: "夜间对齐与记忆整理",
            summary: "深夜静默整理当日日志与纠偏记录，已确认事实入库、不确定推断暂存 INBOX 待确认。",
            scheduleLabel: "每天 23:30",
            scheduleExpr: "30 23 * * *",
            silent: true,
            symbol: "sparkles.rectangle.stack",
            tint: Palette.tintLavenderInk,
            tintBackground: Palette.tintLavender,
            prompt: "静默执行每日记忆整理（严格遵守安静时段，不主动推送打扰消息）：1）更新 memory/YYYY-MM-DD.md，把用户纠偏与状态变更置顶写清取代了哪条旧说法；2）将今日用户已明确确认的新事实提炼到对应 memory/scenes/*.md 或 memory/people/*.md；3）将自行推断但未经用户确认的事项仅写入 INBOX.md 的待确认区，严禁直接改写 MEMORY.md 核心。"
        ),
        AutomationPreset(
            id: "weekly-goals-review",
            title: "每周目标与灵感复盘",
            summary: "盘点本周长期目标进展与卡点，挑出 1–2 个最值得推进的灵感给出下周最小行动。",
            scheduleLabel: "每周日 20:00",
            scheduleExpr: "0 20 * * 0",
            silent: false,
            symbol: "target",
            tint: Palette.tintGreenInk,
            tintBackground: Palette.tintGreen,
            prompt: "请按 goals-tracker 和 idea-capture 技能，读取 goals/INDEX.md 与 ideas/INBOX.md，总结本周各目标的真实进展、卡点与下周最小行动清单，并挑出 1–2 个最值得推进的灵感建议。"
        ),
        AutomationPreset(
            id: "weekly-memory-upkeep",
            title: "每周记忆与人脉养护",
            summary: "精简核心记忆长度、清理超期未确认推测，核查人脉档案证据来源完整性。",
            scheduleLabel: "每周日 20:30",
            scheduleExpr: "30 20 * * 0",
            silent: true,
            symbol: "person.text.rectangle",
            tint: Palette.tintSkyInk,
            tintBackground: Palette.tintSky,
            prompt: "执行每周记忆与人脉养护：1）检查 MEMORY.md 第一层是否超过 30 行，把细节迁入 memory/scenes/*.md 保持核心精简；2）清理 INBOX.md 中超过 14 天未确认的过期推测；3）检查 memory/people/INDEX.md 与各人物档案，确保每条事实都有证据来源与日期。"
        ),
    ]

    private var subtitleText: String {
        let enabledCount = cronStore.jobs.filter(\.enabled).count
        if segment == .running {
            return enabledCount > 0 ? "当前运行中 \(enabledCount) 项官方原生定时任务" : "由官方 Cron 驱动的早报、复盘与静默整理"
        }
        return "一键启用中文原生自动化场景，零服务端补丁"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                NativeTabHeader(
                    title: "定时",
                    subtitle: subtitleText,
                    showHub: $showHub
                ) {
                    PageHeaderCircleButton(
                        symbol: "plus",
                        label: "新建定时任务"
                    ) {
                        showCreateSheet = true
                    }
                }

                NativePillSegmentBar(items: segmentItems, selection: $segment)

                Group {
                    switch segment {
                    case .running:
                        CronJobsView()
                    case .gallery:
                        presetsGalleryView
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .scrollEdgeEffectStyle(.soft, for: .bottom)
            }
            .background(Palette.pageBG.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .hubCover(isPresented: $showHub)
            .sheet(isPresented: $showCreateSheet) {
                CronJobFormView(job: nil) {
                    Task { await cronStore.refresh() }
                }
            }
            .task { await cronStore.loadIfNeeded() }
        }
        .fullscreenPopBridge()
    }

    private var presetsGalleryView: some View {
        ScrollView {
            LazyVStack(spacing: OneDayMetrics.spacingSM) {
                if let toastMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Palette.successText)
                        Text(toastMessage)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Palette.ink)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Palette.hairline, lineWidth: 0.5)
                    )
                }

                ForEach(presets) { preset in
                    presetCard(preset)
                }
            }
            .padding(.horizontal, OneDayMetrics.pageGutter)
            .padding(.top, OneDayMetrics.spacingXS)
            .padding(.bottom, OneDayMetrics.spacingXL)
        }
        .background(Palette.pageBG)
    }

    private func isInstalled(_ preset: AutomationPreset) -> Bool {
        cronStore.jobs.contains { job in
            let existing = job.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return existing == preset.title || existing.contains(preset.title)
        }
    }

    private func presetCard(_ preset: AutomationPreset) -> some View {
        let installed = isInstalled(preset)
        let isBusy = creatingID == preset.id

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: preset.symbol)
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(preset.tint)
                    .frame(width: 44, height: 44)
                    .background(preset.tintBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(preset.title)
                            .font(.headline)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        if preset.silent {
                            Text("静默")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Palette.inkSecondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Palette.fillTertiary, in: Capsule())
                        }
                    }

                    Text(preset.scheduleLabel)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Palette.inkSecondary)
                }

                Spacer(minLength: 8)

                Button {
                    Task { await enablePreset(preset) }
                } label: {
                    Group {
                        if isBusy {
                            ProgressView()
                                .controlSize(.small)
                                .frame(width: 56, height: 30)
                        } else if installed {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark")
                                    .font(.caption2.weight(.bold))
                                Text("已开启")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundStyle(Palette.successText)
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(Palette.tintGreen, in: Capsule())
                        } else {
                            Text("开启")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Palette.ink)
                                .padding(.horizontal, 14)
                                .frame(height: 30)
                                .background(Palette.selectionFill, in: Capsule())
                        }
                    }
                }
                .buttonStyle(.odPressable)
                .disabled(isBusy || installed)
            }

            Text(preset.summary)
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Palette.hairline, lineWidth: 0.5)
        )
    }

    private func enablePreset(_ preset: AutomationPreset) async {
        creatingID = preset.id
        toastMessage = nil
        defer { creatingID = nil }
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
            await cronStore.refresh()
            Haptics.success()
            toastMessage = "已开启「\(preset.title)」，可在「运行中」随时调整时间或手动触发。"
        } catch {
            Haptics.error()
            toastMessage = (error as? HermesError)?.userMessage ?? "开启失败，请检查服务器连接。"
        }
    }
}
