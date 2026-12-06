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


// MARK: - 色点组件（颜色页签各段共用）

/// 预设色点（参照色点行原几何：32pt 圆点、选中对
/// 勾 14pt bold 用底色可读墨、未选按下 opacity
/// 0.6；不设选中描边环——浅色点仅留 1pt 发丝描边
/// 兜可见性，与参照背景段点阵的带描边口径同）
