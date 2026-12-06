import OneDayCore
import OneDayDesign
import SwiftUI

/// 语言设置（iOS 26 极简标准：原生分组列表 + 即时生效 + 触感反馈）
struct LanguageSettingsView: View {
    @AppStorage(LanguageStorageKeys.appLanguage)
    private var appLanguageRaw = AppLanguagePreference.system.rawValue

    var body: some View {
        List {
            Section {
                Picker(selection: $appLanguageRaw) {
                    ForEach(AppLanguagePreference.allCases) { language in
                        Text(L10n.string(language.displayKey))
                            .tag(language.rawValue)
                    }
                } label: {
                    Label(L10n.string("应用语言"), systemImage: "globe")
                        .font(.body)
                        .foregroundStyle(DesignTokens.primaryText)
                }
                .pickerStyle(.menu)
                .accessibilityLabel(L10n.string("应用语言"))
            } footer: {
                Text(L10n.string("更改后会立即应用到 有天。"))
            }
            .listRowBackground(DesignTokens.rowBackground)
        }
        .odSensoryFeedback(.selection, trigger: appLanguageRaw)
        .settingsListLayout()
        .navigationTitle(L10n.string("语言"))
        .modifier(SettingsDetailTitle())
    }
}
