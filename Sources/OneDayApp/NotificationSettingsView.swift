import OneDayCore
import OneDayDesign
import SwiftUI

/// 通知设置面（大厂级 iOS 26 标准：顶部 Hero 摘要卡 + 分级提醒语义图标与标签 + 实时活动卡片）
struct NotificationSettingsView: View {
    // 键与 NotificationTier.Category.preferenceKey 逐字一致
    @AppStorage("notify.category.approval.enabled")
    private var approvalEnabled = true
    @AppStorage("notify.category.runCompleted.enabled")
    private var runCompletedEnabled = true
    @AppStorage("notify.category.failure.enabled")
    private var failureEnabled = true
    @AppStorage("notify.category.system.enabled")
    private var systemEnabled = true
    @AppStorage(RunLiveActivityCenter.enabledKey)
    private var liveActivityEnabled = true

    private var enabledCategoryCount: Int {
        [approvalEnabled, failureEnabled, runCompletedEnabled, systemEnabled].filter { $0 }.count
    }

    var body: some View {
        List {
            SettingsHeroCard(
                symbol: "bell.badge.fill",
                tint: Color(hex: 0xFF3B30),
                title: "通知与实时活动",
                subtitle: "按重要级别精准控制审批、任务完成、异常告警与灵动岛进度推送。",
                statusText: "已开 \(enabledCategoryCount)/4 项",
                statusTone: enabledCategoryCount > 0 ? .healthy : .neutral
            )

            Section {
                categoryToggle(
                    category: .approval,
                    symbol: "checkmark.shield.fill",
                    color: Color(hex: 0xFF9500),
                    subtitle: "工具写入或敏感操作需要你审批时立即推送",
                    isOn: $approvalEnabled
                )
                categoryToggle(
                    category: .failure,
                    symbol: "exclamationmark.triangle.fill",
                    color: Color(hex: 0xFF3B30),
                    subtitle: "后台任务报错或连接中断时发出告警",
                    isOn: $failureEnabled
                )
                categoryToggle(
                    category: .runCompleted,
                    symbol: "checkmark.circle.fill",
                    color: Color(hex: 0x34C759),
                    subtitle: "长耗时分析或定时任务完成后提醒查看",
                    isOn: $runCompletedEnabled
                )
                categoryToggle(
                    category: .system,
                    symbol: "gearshape.fill",
                    color: Color(hex: 0x007AFF),
                    subtitle: "服务器状态变更与系统维护公告",
                    isOn: $systemEnabled
                )
            } header: {
                SettingsSectionHeader("分类提醒")
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            Section {
                Toggle(isOn: $liveActivityEnabled) {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsGradientBadge(
                            symbol: "platter.filled.top.iphone",
                            tint: Color(hex: 0x5856D6),
                            size: 30
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text("实时活动")
                                .font(.rowTitleL)
                                .foregroundStyle(Palette.ink)
                            Text("锁屏与灵动岛实时展示进度")
                                .font(.caption)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                }
                .frame(minHeight: 54)
            } header: {
                SettingsSectionHeader("进行中任务")
            } footer: {
                Text("生成进行时在锁屏与灵动岛展示会话名和进度阶段（不暴露回复内容），完成后自动收起。")
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle("通知")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: approvalEnabled)
        .sensoryFeedback(.selection, trigger: failureEnabled)
        .sensoryFeedback(.selection, trigger: runCompletedEnabled)
        .sensoryFeedback(.selection, trigger: systemEnabled)
        .sensoryFeedback(.selection, trigger: liveActivityEnabled)
    }

    private func categoryToggle(
        category: NotificationTier.Category,
        symbol: String,
        color: Color,
        subtitle: String,
        isOn: Binding<Bool>
    ) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: OneDayMetrics.spacingSM) {
                SettingsGradientBadge(symbol: symbol, tint: color, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(category.label())
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Text(NotificationTier.tier(for: category).label())
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Palette.inkSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Palette.fillTertiary, in: Capsule())
                    }
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(.vertical, 4)
        .frame(minHeight: 56)
    }
}
