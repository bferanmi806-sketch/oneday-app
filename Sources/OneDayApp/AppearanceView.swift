import OneDayCore
import OneDayDesign
import SwiftUI
import UIKit

/// 外观模式三档：跟随系统／浅色／深色。
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return L10n.string("跟随系统")
        case .light: return L10n.string("浅色")
        case .dark: return L10n.string("深色")
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

extension ChatTextSizeTier {
    var fixedDynamicTypeSize: DynamicTypeSize? {
        switch self {
        case .system: return nil
        case .small: return .small
        case .standard: return .large
        case .large: return .xLarge
        case .xlarge: return .xxLarge
        }
    }
}

/// 可调色目标（颜色页签双目标四组＋背景一组）：
/// 存储键、预设与默认色口径的单一出处，组视图与
/// 取色弹窗共用。2026-12-05 双目标口径：用户与
/// 助手的气泡色、字体色各自独立成键——aiTextColor
/// 为本轮新键，textColor 自此只管用户字体色

struct AppearanceView: View {
    var body: some View {
        List {
            AppearanceModeSection()
            AppearanceThemePackSection()
            AppearanceMessageColorSection()
            AppearanceTextSizeSection()
            AppearanceAppIconRowSection()
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(DesignTokens.pageBackground)
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .navigationTitle("外观")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct AppearanceModeSection: View {
    @AppStorage(AppearanceStorageKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue

    private var mode: AppearanceMode {
        AppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    private func shortLabel(_ item: AppearanceMode) -> String {
        switch item {
        case .light: return L10n.string("浅色")
        case .dark: return L10n.string("深色")
        case .system: return L10n.string("系统")
        }
    }

    /// 模式图标（2026-12-06 主题简化：截图同款三档图标分段——
    /// 浅色太阳／深色月亮／系统显示器，文字只留无障碍标签）
    private func modeIcon(_ item: AppearanceMode) -> some View {
        let name: String = {
            switch item {
            case .light: return "sun.max.fill"
            case .dark: return "moon.fill"
            case .system: return "display"
            }
        }()
        return Image(systemName: name)
            .accessibilityLabel(shortLabel(item))
    }

    var body: some View {
        Section {
            // 大厂口径（2026-12-06）：模式是两三个互斥枚举，
            // 用系统分段控件一眼选完——旧的三张示意图卡占掉
            // 半屏、每个卡内再套单选圈，自造控件且与系统设置
            // 页的交互预期不一致。
            Picker(L10n.string("外观模式"), selection: $appearanceModeRaw) {
                ForEach([AppearanceMode.light, .dark, .system]) { item in
                    modeIcon(item).tag(item.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .listRowInsets(EdgeInsets(
                top: 10, leading: 16, bottom: 10, trailing: 16
            ))
        } header: {
            SettingsSectionHeader(L10n.string("外观模式"))
        } footer: {
            Text("“系统”会跟随设备外观。")
                .font(.footnote)
                .foregroundStyle(DesignTokens.secondaryText)
        }
        .listRowBackground(DesignTokens.rowBackground)
        .onChange(of: appearanceModeRaw) { _, raw in
            AppearanceWindowStyle.apply(raw)
            Haptics.selection()
        }
    }
}

// MARK: - 主题色圆点排（Muse 主题页签同形态）

/// 主题色圆点排（2026-12-06 主题简化）：圆点只留色点不挂名；
/// 首颗是自定义点——点开取色器写强调色覆盖。点选整包主题
/// 仍清掉全部单项覆盖（旧口径不变）。

private struct AppearanceTextSizeSection: View {
    @Environment(\.dynamicTypeSize) private var systemTypeSize

    @AppStorage(AppearanceStorageKeys.chatTextSize)
    private var chatTextSizeRaw = ChatTextSizeTier.system.rawValue

    @State private var lastIndex = 0

    private var tier: ChatTextSizeTier {
        ChatTextSizeTier(rawValue: chatTextSizeRaw) ?? .system
    }

    private var percent: Int {
        Self.percent(for: tier.fixedDynamicTypeSize ?? systemTypeSize)
    }

    static func percent(for size: DynamicTypeSize) -> Int {
        switch size {
        case .xSmall: return 82
        case .small: return 88
        case .medium: return 94
        case .large: return 100
        case .xLarge: return 112
        case .xxLarge: return 124
        case .xxxLarge: return 135
        case .accessibility1: return 165
        case .accessibility2: return 194
        case .accessibility3: return 235
        case .accessibility4: return 276
        case .accessibility5: return 312
        @unknown default: return 100
        }
    }

    private var indexBinding: Binding<Double> {
        Binding(
            get: {
                Double(ChatTextSizeTier.allCases.firstIndex(of: tier) ?? 0)
            },
            set: { newValue in
                let index = min(
                    ChatTextSizeTier.allCases.count - 1,
                    max(0, Int(newValue.rounded()))
                )
                guard index != lastIndex else { return }
                lastIndex = index
                Haptics.selection()
                chatTextSizeRaw = ChatTextSizeTier.allCases[index].rawValue
            }
        )
    }

    var body: some View {
        Section {
            // iOS「显示与亮度 › 文字大小」同形：两端小 A／
            // 大 A 夹滑杆，当前百分比放节头右侧
            Slider(
                value: indexBinding,
                in: 0...Double(ChatTextSizeTier.allCases.count - 1),
                step: 1
            ) {
                Text("文字大小")
            } minimumValueLabel: {
                Text(verbatim: "A")
                    .font(.footnote)
                    .foregroundStyle(DesignTokens.secondaryText)
            } maximumValueLabel: {
                Text(verbatim: "A")
                    .font(.title3)
                    .foregroundStyle(DesignTokens.secondaryText)
            }
            .accessibilityLabel("文字大小")
            .accessibilityValue("\(tier.displayName)，\(percent)%")
            .listRowInsets(EdgeInsets(
                top: OneDayMetrics.spacingSM, leading: OneDayMetrics.spacingM,
                bottom: OneDayMetrics.spacingSM, trailing: OneDayMetrics.spacingM
            ))
        } header: {
            HStack {
                SettingsSectionHeader(L10n.string("文字大小"))
                Spacer()
                Text("\(percent)%")
                    .font(.footnote)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .monospacedDigit()
            }
        } footer: {
            Text("只影响聊天消息，不改系统字号。")
                .font(.footnote)
                .foregroundStyle(DesignTokens.secondaryText)
        }
        .listRowBackground(DesignTokens.rowBackground)
        .onAppear {
            lastIndex = ChatTextSizeTier.allCases.firstIndex(of: tier) ?? 0
        }
    }
}

// MARK: - App 图标行（OpenBot AppIconSection 同位）

/// 图标行：左当前图标缩略图＋「App 图标」＋右当前
/// 图标名＋箭头，点进独立选择页（app-icon-row.tsx
/// 的藏法：一行入口、选择页另开）。行按压发
/// impact(soft)（settings-content.tsx:218 的
/// SettingsRow 口径；触感与呈页同在 Button action（急修口径）

private struct AppearanceAppIconRowSection: View {
    @State private var currentIconName: String? = UIApplication.shared.alternateIconName
    @State private var showPicker = false

    var body: some View {
        Section {
            Button {
                Haptics.impact(.soft)
                showPicker = true
            } label: {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    Image(AppIconOption.option(forIconName: currentIconName).thumbAsset)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 32, height: 32)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text("App 图标")
                        .font(.body)
                        .foregroundStyle(DesignTokens.primaryText)
                    Spacer()
                    Text(AppIconOption.option(forIconName: currentIconName).displayName)
                        .font(.body)
                        .foregroundStyle(DesignTokens.secondaryText)
                    DisclosureChevron(font: .footnote.weight(.semibold))
                }
                .frame(minHeight: OneDayMetrics.minTapTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.settingsRow)
            .navigationDestination(isPresented: $showPicker) {
                AppIconPickerView()
            }
            .onAppear {
                // 进页回读系统真值（与 OpenBot 行的
                // loadAppIcon 同口径，不自存第二份状态）
                currentIconName = UIApplication.shared.alternateIconName
            }
        } header: {
            SettingsSectionHeader(L10n.string("其他"))
        }
        .listRowBackground(DesignTokens.rowBackground)
    }
}

// MARK: - 主题色（323 接回：9 套主题，点选即换整包、清掉全部单项覆盖）

/// hex 亮度判断（浅色回 true；WCAG 相对亮度口径）。
private func appearanceHexIsLight(_ hex: UInt32) -> Bool {
    func lin(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    let r = Double((hex >> 16) & 0xFF) / 255
    let g = Double((hex >> 8) & 0xFF) / 255
    let b = Double(hex & 0xFF) / 255
    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b) > 0.5
}

/// hex 整数合法性（-1/越界＝无覆盖）。
private func appearanceHexValid(_ raw: Int) -> UInt32? {
    (0...0xFFFFFF).contains(raw) ? UInt32(raw) : nil
}

/// Color → hex 整数（取色器写盘用；取不到分量回 nil）。
private func appearanceHex(of color: Color) -> UInt32? {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    guard UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a) else {
        return nil
    }
    return (UInt32(r * 255) << 16) | (UInt32(g * 255) << 8) | UInt32(b * 255)
}

/// 主题色圆点排：圆点只留色点＋名（点内色＝主题强调色）；点选整包主题并清掉全部单项覆盖。
private struct AppearanceThemePackSection: View {
    @Environment(\.colorScheme) private var systemScheme

    @AppStorage(AppearanceStorageKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue
    @AppStorage(AppearanceStorageKeys.chatTheme)
    private var chatThemeID = ChatThemes.defaultID
    @AppStorage(AppearanceStorageKeys.chatAIBubbleOverride)
    private var aiBubbleOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatUserBubbleOverride)
    private var userBubbleOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatBackgroundColorOverride)
    private var bgColorOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatTextColorOverride)
    private var textColorOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatAITextColorOverride)
    private var aiTextColorOverrideRaw = -1

    private var isDark: Bool {
        switch AppearanceMode(rawValue: appearanceModeRaw) ?? .system {
        case .light: return false
        case .dark: return true
        case .system: return systemScheme == .dark
        }
    }

    private var hasAnyCustomOverride: Bool {
        aiBubbleOverrideRaw >= 0
            || userBubbleOverrideRaw >= 0
            || bgColorOverrideRaw >= 0
            || textColorOverrideRaw >= 0
            || aiTextColorOverrideRaw >= 0
    }

    var body: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: OneDayMetrics.spacingSM) {
                    ForEach(ChatThemes.all) { item in
                        themeDot(item)
                    }
                }
                .padding(.vertical, OneDayMetrics.spacingXS)
            }
            .listRowInsets(EdgeInsets(
                top: 8, leading: 20, bottom: 8, trailing: 20
            ))
        } header: {
            SettingsSectionHeader(L10n.string("主题色"))
        } footer: {
            Text("点选主题即换整包颜色，并清除下方的自定义颜色。")
                .font(.footnote)
                .foregroundStyle(DesignTokens.secondaryText)
        }
        .listRowBackground(DesignTokens.rowBackground)
    }

    private func themeDot(_ item: ChatTheme) -> some View {
        let selected = item.id == chatThemeID && !hasAnyCustomOverride
        let hex = isDark ? item.accentDark : item.accentLight
        return Button {
            Haptics.selection()
            chatThemeID = item.id
            resetAllCustomizations()
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    Circle()
                        .fill(Color(hex: hex))
                        .frame(width: 44, height: 44)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: FrameworkIcon.cardGlyphSize, weight: .bold))
                            .foregroundStyle(
                                appearanceHexIsLight(hex)
                                    ? DesignTokens.scrimBlack
                                    : DesignTokens.highlightWhite
                            )
                    }
                }
                .overlay {
                    Circle()
                        .stroke(
                            selected
                                ? DesignTokens.accent : DesignTokens.separator,
                            lineWidth: selected ? 2.4 : 1
                        )
                        .frame(width: 44, height: 44)
                }
                Text(item.displayName)
                    .font(.caption2)
                    .foregroundStyle(DesignTokens.secondaryText)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            item.displayName + (selected ? L10n.string("，已选") : "")
        )
    }

    private func resetAllCustomizations() {
        aiBubbleOverrideRaw = -1
        userBubbleOverrideRaw = -1
        bgColorOverrideRaw = -1
        textColorOverrideRaw = -1
        aiTextColorOverrideRaw = -1
    }
}

// MARK: - 消息颜色（323 接回：用户泡／AI 泡／背景／字色自定义覆盖）

/// 消息颜色段：每行＝名＋系统取色器＋「跟随主题」复位；自定义色优先于主题。
private struct AppearanceMessageColorSection: View {
    @Environment(\.colorScheme) private var systemScheme

    @AppStorage(AppearanceStorageKeys.appearanceMode)
    private var appearanceModeRaw = AppearanceMode.system.rawValue
    @AppStorage(AppearanceStorageKeys.chatTheme)
    private var chatThemeID = ChatThemes.defaultID
    @AppStorage(AppearanceStorageKeys.chatUserBubbleOverride)
    private var userBubbleOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatAIBubbleOverride)
    private var aiBubbleOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatBackgroundColorOverride)
    private var bgColorOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatTextColorOverride)
    private var textColorOverrideRaw = -1
    @AppStorage(AppearanceStorageKeys.chatAITextColorOverride)
    private var aiTextColorOverrideRaw = -1

    private var isDark: Bool {
        switch AppearanceMode(rawValue: appearanceModeRaw) ?? .system {
        case .light: return false
        case .dark: return true
        case .system: return systemScheme == .dark
        }
    }

    private var theme: ChatTheme {
        ChatThemes.theme(forID: chatThemeID)
    }

    var body: some View {
        Section {
            colorRow(
                title: "用户气泡",
                raw: $userBubbleOverrideRaw,
                fallbackHex: isDark ? theme.bubbleDark : theme.bubbleLight
            )
            colorRow(
                title: "AI 气泡",
                raw: $aiBubbleOverrideRaw,
                fallbackHex: isDark ? theme.aiCardDark : theme.aiCardLight
            )
            colorRow(
                title: "聊天背景",
                raw: $bgColorOverrideRaw,
                fallbackHex: isDark ? theme.backgroundDark : theme.backgroundLight
            )
            colorRow(
                title: "用户文字",
                raw: $textColorOverrideRaw,
                fallbackHex: isDark ? theme.bubbleTextDark : theme.bubbleTextLight
            )
            colorRow(
                title: "AI 文字",
                raw: $aiTextColorOverrideRaw,
                // AI 文字无覆盖时跟随系统主色 label（深色白、浅色黑）——
                // 由系统色实算，不写死 hex。
                fallbackHex: appearanceHex(of: Color(UIColor.label.resolvedColor(
                    with: UITraitCollection(userInterfaceStyle: isDark ? .dark : .light)
                ))) ?? 0
            )
        } header: {
            SettingsSectionHeader(L10n.string("消息颜色"))
        } footer: {
            Text("自定义颜色优先于主题；点“跟随主题”清除单项，回到当前主题色。文字颜色会自动调整，保持清晰可读。")
                .font(.footnote)
                .foregroundStyle(DesignTokens.secondaryText)
        }
        .listRowBackground(DesignTokens.rowBackground)
    }

    private func colorRow(
        title: String, raw: Binding<Int>, fallbackHex: UInt32
    ) -> some View {
        HStack {
            Text(title)
                .font(.body)
                .foregroundStyle(DesignTokens.primaryText)
            Spacer()
            if raw.wrappedValue >= 0 {
                Button(L10n.string("跟随主题")) {
                    Haptics.selection()
                    raw.wrappedValue = -1
                }
                .font(.subheadline)
                .foregroundStyle(DesignTokens.accent)
            }
            ColorPicker(
                "",
                selection: pickerBinding(raw: raw, fallbackHex: fallbackHex)
            )
            .labelsHidden()
        }
    }

    private func pickerBinding(
        raw: Binding<Int>, fallbackHex: UInt32
    ) -> Binding<Color> {
        Binding(
            get: {
                Color(hex: appearanceHexValid(raw.wrappedValue) ?? fallbackHex)
            },
            set: { newValue in
                if let hex = appearanceHex(of: newValue) {
                    raw.wrappedValue = Int(hex)
                }
            }
        )
    }
}
