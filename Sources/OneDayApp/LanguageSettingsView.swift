import OneDayCore
import OneDayDesign
import SwiftUI

/// 语言设置（iOS 26 极简标准：原生分组列表 + 即时生效 + 触感反馈）
struct LanguageSettingsView: View {
    @AppStorage(LanguageStorageKeys.appLanguage)
    private var appLanguageRaw = AppLanguagePreference.system.rawValue

    private var languagePreference: AppLanguagePreference {
        AppLanguagePreference(rawValue: appLanguageRaw) ?? .system
    }

    var body: some View {
        List {
            Section {
                ForEach(AppLanguagePreference.allCases) { item in
                    let selected = item == languagePreference
                    Button {
                        appLanguageRaw = item.rawValue
                    } label: {
                        HStack(spacing: OneDayMetrics.spacingSM) {
                            Text(L10n.string(item.displayKey))
                                .font(.rowTitleL)
                                .foregroundStyle(Palette.ink)
                            Spacer()
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(Palette.primary)
                                    .transition(.scale.combined(with: .opacity))
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(minHeight: OneDayMetrics.settingsRowHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.odPressable)
                    .animation(.snappy(duration: 0.2), value: selected)
                    .accessibilityLabel(
                        L10n.string(item.displayKey)
                            + (selected ? "，已选" : "")
                    )
                }
            } header: {
                SettingsSectionHeader(L10n.string("应用语言"))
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
}
