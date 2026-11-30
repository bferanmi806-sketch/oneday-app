import OneDayCore
import OneDayDesign
import SwiftUI

/// 语言页（大厂级 iOS 26 标准：顶部 Hero 摘要卡 + 清晰单选卡片列表，即时生效不重启）
struct LanguageSettingsView: View {
    @AppStorage(LanguageStorageKeys.appLanguage)
    private var appLanguageRaw = AppLanguagePreference.system.rawValue

    private var languagePreference: AppLanguagePreference {
        AppLanguagePreference(rawValue: appLanguageRaw) ?? .system
    }

    var body: some View {
        List {
            SettingsHeroCard(
                symbol: "globe",
                tint: Color(hex: 0x007AFF),
                title: L10n.string("应用语言"),
                subtitle: L10n.string("切换界面与智能体默认回复语言，选择后立即生效。"),
                statusText: L10n.string(languagePreference.displayKey),
                statusTone: .healthy
            )

            Section {
                ForEach(AppLanguagePreference.allCases) { item in
                    let selected = item == languagePreference
                    Button {
                        appLanguageRaw = item.rawValue
                    } label: {
                        HStack(spacing: OneDayMetrics.spacingSM) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.string(item.displayKey))
                                    .font(.rowTitleL)
                                    .foregroundStyle(Palette.ink)
                                if let hint = subtitle(for: item) {
                                    Text(hint)
                                        .font(.caption)
                                        .foregroundStyle(Palette.inkSecondary)
                                }
                            }
                            Spacer()
                            if selected {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundStyle(Palette.primary)
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.odPressable)
                    .accessibilityLabel(
                        L10n.string(item.displayKey)
                            + (selected ? "，已选" : "")
                    )
                }
            } header: {
                SettingsSectionHeader(L10n.string("选择语言"))
            } footer: {
                Text(L10n.string("系统弹窗与分享界面等由系统显示的部分，仍跟随系统语言。"))
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)
            .sensoryFeedback(.selection, trigger: appLanguageRaw)
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle(L10n.string("语言"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func subtitle(for item: AppLanguagePreference) -> String? {
        switch item {
        case .system: return L10n.string("自动匹配 iPhone 系统语言")
        default: return nil
        }
    }
}
