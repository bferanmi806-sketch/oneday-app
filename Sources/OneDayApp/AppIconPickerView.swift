import OneDayDesign
import SwiftUI
import UIKit

/// 备用图标选项（nil＝主图标）：iconName 须与
/// appiconset 名、Project.swift 的
/// ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES
/// 清单逐字同名；thumbAsset 为目录内的缩略图
/// imageset（2026-12-05 性能正掉：已换成 504px
/// 静态 PNG @3x 的真缩略图——此前 Default 是
/// 1024 PNG、其余 8 张是保矢量 SVG，首屏现场光
/// 栅化＋大图层每帧模糊致卡顿与入口迟滞；备用图
/// 标本体 appiconset 的 1024 原图不动）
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

/// App 图标选择页（2026-12-05 轮播轮）：全屏轮播，
/// 形态与参数照参照源码 app-icon-settings-screen
/// .tsx 原实现——顶部滚动数字计数、图标沿斜率
/// SLOPE 0.42 的斜行排布、按距变换（旋转 0.28rad/
/// 缩放 0.34/模糊 5pt/1.5 距外渐隐）、拖拽橡皮筋
/// 0.35、松手以速度预判落点（velocity×0.15）＋
/// SNAP 弹簧（400ms／阻尼比 0.8）吸附、跨档发
/// selection 震、底部按钮点按才真切换（impact
/// soft；失败 notification error；当前项禁用显
/// 「当前图标」）。图标本体换咱们 9 个真实图标
/// （主图标＋8 备用），名字用咱们的。此前「轮播
/// 不适配咱们」的判断经先生 2026-12-05 口径作废。
struct AppIconPickerView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var currentIconName: String? = UIApplication.shared.alternateIconName
    /// 轮播连续进度（源码 progress 同义：整数位＝当前
    /// 图标，拖拽期为小数）
    @State private var progress: Double = 0
    @State private var dragStart: Double?
    @State private var errorText: String?

    private static let last = Double(AppIconOption.all.count - 1)
    /// SNAP 弹簧（源码原值：duration 400ms、damping-
    /// Ratio 0.8 → SwiftUI spring(duration:bounce:)
    /// 的 bounce 0.2）
    private var snapAnimation: Animation {
        reduceMotion
            ? .easeOut(duration: 0.2)
            : .spring(duration: 0.4, bounce: 0.2)
    }

    private var index: Int {
        min(AppIconOption.all.count - 1, max(0, Int(progress.rounded())))
    }

    private var selectedOption: AppIconOption {
        AppIconOption.all[index]
    }

    private var isCurrentSelected: Bool {
        selectedOption.iconName == currentIconName
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let size = min(width * 0.4, 168)
            let spacing = width * 0.4
            let canvasHeight = spacing * 0.42 * 2 + size * 0.95
            VStack(spacing: OneDayMetrics.spacingL) {
                counter
                    .padding(.top, OneDayMetrics.spacingS)
                carousel(width: width, size: size, spacing: spacing)
                    .frame(height: canvasHeight)
                VStack(spacing: OneDayMetrics.spacingS) {
                    Text(selectedOption.displayName)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .id(index)
                        .transition(.opacity)
                    Text("在主屏幕上以所选图标呈现 OneDay，点按下方按钮生效。")
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, OneDayMetrics.pageGutter)
                }
                .animation(
                    .timingCurve(0.23, 1, 0.32, 1, duration: 0.2),
                    value: index
                )
                applyButton
                    .padding(.horizontal, OneDayMetrics.pageGutter)
                if let errorText {
                    Text(errorText)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, OneDayMetrics.pageGutter)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
        }
        .background(Palette.settingsBG)
        .navigationTitle("App 图标")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            currentIconName = UIApplication.shared.alternateIconName
            let start = AppIconOption.all.firstIndex(
                where: { $0.iconName == currentIconName }
            ) ?? 0
            progress = Double(start)
        }
        .onChange(of: index) { _, _ in
            // 跨档即发 selection 震（源码 useAnimated-
            // Reaction → step 的 haptics.selection 同位）
            Haptics.selection()
        }
    }

    // MARK: 计数（滚动数字，DIGIT_SPRING 350ms/0.9）

    /// 计数器（参照源码 Counter 原形态：两位滚动数字
    /// ＋小字后缀——后缀 13pt medium、次级色、底对齐
    /// 并下沉 4pt、左距 4pt；旧版把后缀做成与数字同
    /// 号的 28pt，形态不对，一并正掉）
    private var counter: some View {
        HStack(alignment: .bottom, spacing: 0) {
            RollingDigit(digit: (index + 1) / 10)
            RollingDigit(digit: (index + 1) % 10)
            Text("/ 09")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Palette.inkSecondary)
                .padding(.leading, 4)
                .padding(.bottom, 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("第 \(index + 1) 个，共 9 个")
    }

    // MARK: 轮播

    private func carousel(width: CGFloat, size: CGFloat, spacing: CGFloat) -> some View {
        ZStack {
            ForEach(Array(AppIconOption.all.enumerated()), id: \.element.id) { offset, option in
                let distance = Double(offset) - progress
                let offsetX = distance * spacing
                Image(option.thumbAsset)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
                    .clipShape(
                        RoundedRectangle(
                            cornerRadius: size * 0.225,
                            style: .continuous
                        )
                    )
                    .shadow(
                        color: .black.opacity(0.12),
                        radius: 12, y: 6
                    )
                    .rotationEffect(
                        .radians(
                            reduceMotion
                                ? 0
                                : min(2, max(-2, distance)) * 0.28
                        )
                    )
                    .scaleEffect(1 - min(abs(distance), 1.6) * 0.34)
                    .modifier(IconCarouselBlur(
                        radius: reduceMotion
                            ? 0
                            : min(abs(distance), 2) * 5
                    ))
                    .opacity(
                        1 - min(1, max(0, (abs(distance) - 1.5) / 0.6))
                    )
                    .offset(x: offsetX, y: -offsetX * 0.42)
                    .zIndex(10 - abs(distance))
            }
        }
        .frame(width: width)
        .contentShape(Rectangle())
        .gesture(dragGesture(spacing: spacing))
        .simultaneousGesture(tapGesture(width: width, size: size))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("App 图标")
        .accessibilityValue("\(selectedOption.displayName)，第 \(index + 1) 个，共 9 个")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: moveTo(index + 1)
            case .decrement: moveTo(index - 1)
            @unknown default: break
            }
        }
    }

    private func dragGesture(spacing: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                if dragStart == nil { dragStart = progress }
                let raw = (dragStart ?? progress)
                    - Double(value.translation.width) / spacing
                progress = rubberBand(raw)
            }
            .onEnded { value in
                dragStart = nil
                // 落点预判（源码原式：round(progress ＋
                // velocity/spacing × 0.15)）
                let velocity = -Double(value.velocity.width) / spacing
                let target = min(
                    Self.last,
                    max(0, (progress + velocity * 0.15).rounded())
                )
                withAnimation(snapAnimation) {
                    progress = target
                }
            }
    }

    private func tapGesture(width: CGFloat, size: CGFloat) -> some Gesture {
        SpatialTapGesture()
            .onEnded { value in
                let offset = Double(value.location.x) - Double(width) / 2
                guard abs(offset) > Double(size) / 2 else { return }
                moveTo(index + (offset > 0 ? 1 : -1))
            }
    }

    private func moveTo(_ target: Int) {
        let clamped = min(AppIconOption.all.count - 1, max(0, target))
        withAnimation(snapAnimation) {
            progress = Double(clamped)
        }
    }

    /// 橡皮筋（源码 rubberBand 同式：越界段 ×0.35）
    private func rubberBand(_ value: Double) -> Double {
        if value < 0 { return value * 0.35 }
        if value > Self.last { return Self.last + (value - Self.last) * 0.35 }
        return value
    }

    // MARK: 生效按钮

    private var applyButton: some View {
        Button {
            applySelected()
        } label: {
            Text(isCurrentSelected ? "当前图标" : "使用此图标")
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, OneDayMetrics.spacingSM + 2)
                .background {
                    Capsule().fill(
                        isCurrentSelected ? Palette.surface : Palette.primary
                    )
                }
                .foregroundStyle(
                    isCurrentSelected ? Palette.inkSecondary : Color.white
                )
        }
        .disabled(isCurrentSelected || !UIApplication.shared.supportsAlternateIcons)
        .animation(
            .timingCurve(0.23, 1, 0.32, 1, duration: 0.2),
            value: isCurrentSelected
        )
        .accessibilityLabel(
            isCurrentSelected ? "当前图标" : "使用 \(selectedOption.displayName) 图标"
        )
    }

    private func applySelected() {
        let option = selectedOption
        guard UIApplication.shared.supportsAlternateIcons,
              option.iconName != currentIconName
        else { return }
        errorText = nil
        Haptics.impact(.soft)
        UIApplication.shared.setAlternateIconName(option.iconName) { error in
            if error != nil {
                Haptics.error()
                Task { @MainActor in
                    errorText = "更换失败，请稍后再试。"
                }
                return
            }
            Task { @MainActor in
                // 回读系统真值，不拿点选意图冒充结果
                currentIconName = UIApplication.shared.alternateIconName
            }
        }
    }
}

/// 滚动数字（源码 Counter 的 DIGIT_SPRING 原值：
/// duration 350ms、dampingRatio 0.9 → bounce 0.1；
/// 位高 DIGIT_HEIGHT 34）
/// 修复（2026-12-05 真机报障）：旧写法先 offset 再
/// 以默认 center 对齐套 frame(height: 34)——340 高的
/// 数字列被居中进 34 高的窗，可见窗恒落在当前数字
/// 之外约 4.5 位处，露出上下两个半截数字的残影。
/// 正掉：frame 先以 .top 对齐把数字列顶锚定在窗顶
/// （布局高 34、内容向下溢出），再 offset 上移、
/// 最后 clipped 裁窗，与源码「固定高窗＋内列平移」
/// 的结构逐项同构。
private struct RollingDigit: View {
    let digit: Int

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0...9, id: \.self) { value in
                Text("\(value)")
                    .font(.system(size: 28, weight: .medium))
                    .monospacedDigit()
                    .frame(height: 34)
            }
        }
        .frame(height: 34, alignment: .top)
        .offset(y: -CGFloat(digit) * 34)
        .clipped()
        .animation(.spring(duration: 0.35, bounce: 0.1), value: digit)
    }
}

/// 轮播模糊（性能正掉，2026-12-05）：半径近零时不
/// 挂模糊——居中图标免掉一遍全图离屏滤镜；半径为
/// 正时才建滤镜。配合缩略图资产预缩放（IconThumb
/// 已由 1024 原图换成 504px 静态 PNG），模糊只作
/// 用于小图层
private struct IconCarouselBlur: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        if radius > 0.05 {
            content.blur(radius: radius)
        } else {
            content
        }
    }
}
