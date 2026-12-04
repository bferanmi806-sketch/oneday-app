import OneDayDesign
import SwiftUI
import UIKit

/// 备用图标选项（nil＝主图标）：iconName 须与
/// appiconset 名、Project.swift 的
/// ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES
/// 清单逐字同名；thumbAsset 为目录内的缩略图 imageset
struct AppIconOption: Identifiable {
    let iconName: String?
    let displayName: String
    let thumbAsset: String
    var id: String { iconName ?? "__default" }

    static let all: [AppIconOption] = [
        .init(iconName: nil, displayName: "默认", thumbAsset: "IconThumb-Default"),
        .init(iconName: "AppIcon-MorningBlue", displayName: "晨蓝", thumbAsset: "IconThumb-MorningBlue"),
        .init(iconName: "AppIcon-SunriseOrange", displayName: "旭橙", thumbAsset: "IconThumb-SunriseOrange"),
        .init(iconName: "AppIcon-NightGold", displayName: "夜金", thumbAsset: "IconThumb-NightGold"),
        .init(iconName: "AppIcon-InkBlack", displayName: "墨黑", thumbAsset: "IconThumb-InkBlack"),
        .init(iconName: "AppIcon-PaperCream", displayName: "纸米", thumbAsset: "IconThumb-PaperCream"),
        .init(iconName: "AppIcon-ForestGreen", displayName: "森绿", thumbAsset: "IconThumb-ForestGreen"),
        .init(iconName: "AppIcon-DuskPurple", displayName: "暮紫", thumbAsset: "IconThumb-DuskPurple"),
        .init(iconName: "AppIcon-SakuraPink", displayName: "樱粉", thumbAsset: "IconThumb-SakuraPink"),
    ]

    static func option(forIconName name: String?) -> AppIconOption {
        all.first(where: { $0.iconName == name }) ?? all[0]
    }
}

/// App 图标选择页（外观页图标行的下钻页，OpenBot
/// /settings/app-icon 同位）：网格陈列全部图标，点选
/// 即真调 setAlternateIconName 切换，选中态回读系统
/// 真值。触感对位 OpenBot 图标页：点选（＝它的提交
/// 动作）发 impact(soft)（app-icon-settings-screen
/// .tsx:229），失败发 notification error（同文件
/// :232，本仓 Haptics.error 同型）。
///
/// 与 OpenBot 的形态差异（如实记账）：它的图标页是
/// Skia 3D 旋转木马（拖拽吸附弹簧 400ms/阻尼 0.8、
/// 按距离旋转 0.28rad/缩放 0.34/模糊 5pt），选的是
/// 同一 Logo 的颜色变体；OneDay 是 9 个独立整图图标，
/// 按施工简报用网格页——木马的连续拖拽量纲在此无
/// 对应物，只对齐点选/失败两处触感与「当前」态呈现。
struct AppIconPickerView: View {
    @State private var currentIconName: String? = UIApplication.shared.alternateIconName

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: OneDayMetrics.spacingM),
        count: 3
    )

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: OneDayMetrics.spacingL) {
                ForEach(AppIconOption.all) { option in
                    iconCell(option)
                }
            }
            .padding(.horizontal, OneDayMetrics.pageGutter)
            .padding(.top, OneDayMetrics.spacingL)

            Text("点选即更换主屏幕上的 App 图标。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
                .padding(.top, OneDayMetrics.spacingL)
        }
        .background(Palette.settingsBG)
        .navigationTitle("App 图标")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            currentIconName = UIApplication.shared.alternateIconName
        }
    }

    private func iconCell(_ option: AppIconOption) -> some View {
        let selected = currentIconName == option.iconName
        return Button {
            guard UIApplication.shared.supportsAlternateIcons,
                  !selected
            else { return }
            Haptics.impact(.soft)
            UIApplication.shared.setAlternateIconName(option.iconName) { error in
                if error != nil {
                    Haptics.error()
                    return
                }
                Task { @MainActor in
                    // 回读系统真值，不拿点选意图冒充结果
                    currentIconName = UIApplication.shared.alternateIconName
                }
            }
        } label: {
            VStack(spacing: OneDayMetrics.spacingS) {
                Image(option.thumbAsset)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 72, height: 72)
                    .clipShape(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(
                                selected ? Palette.primary : Palette.hairline,
                                lineWidth: selected ? 2.2 : 1
                            )
                    }
                    .overlay(alignment: .topTrailing) {
                        if selected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(Palette.primary)
                                .background(Palette.surface, in: Circle())
                                .offset(x: 5, y: -5)
                        }
                    }
                Text(option.displayName)
                    .font(.subheadline)
                    .foregroundStyle(selected ? Palette.primary : Palette.ink)
                if selected {
                    Text("当前")
                        .font(.caption2)
                        .foregroundStyle(Palette.inkSecondary)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(AppearanceCardPressStyle())
        .accessibilityLabel(
            option.displayName + (selected ? "，当前图标" : "")
        )
    }
}
