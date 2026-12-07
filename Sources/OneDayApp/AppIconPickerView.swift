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
        .init(iconName: nil, displayName: "品牌蓝", thumbAsset: "IconThumb-Default"),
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

/// Read the installed icon at launch. During this process UIKit's successful
/// completion is authoritative, even if alternateIconName still reads its old value.
@MainActor @Observable
final class AppIconSelection {
    static let shared = AppIconSelection()
    private(set) var currentName = UIApplication.shared.alternateIconName
    private(set) var isApplying = false

    func apply(_ name: String?) async throws {
        guard !isApplying, name != currentName else { return }
        isApplying = true
        defer { isApplying = false }
        try await UIApplication.shared.setAlternateIconName(name)
        currentName = name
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
/// 「当前图标」）。图标本体换咱们 8 个真实图标
/// （主图标＋7 备用），名字用咱们的。此前「轮播
/// 不适配咱们」的判断经先生 2026-12-05 口径作废。
struct AppIconPickerView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let selection = AppIconSelection.shared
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
            : .spring(response: 0.42, dampingFraction: 0.82)
    }


    private var index: Int {
        min(AppIconOption.all.count - 1, max(0, Int(progress.rounded())))
    }

    private var selectedOption: AppIconOption {
        AppIconOption.all[index]
    }

    private var isCurrentSelected: Bool {
        selectedOption.iconName == selection.currentName
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            // 尺寸同时受屏宽与屏高约束：小屏（SE 类）上按宽度取的
            // 0.4 会让整页（计数＋画布＋文案＋按钮）竖向撑爆
            let size = min(width * 0.4, geo.size.height * 0.22, 168)
            let geometry = ArcFanGeometry(width: width, size: size)
            VStack(spacing: OneDayMetrics.spacingL) {
                counter
                    .padding(.top, OneDayMetrics.spacingS)
                carousel(width: width, size: size, geometry: geometry)
                    .frame(height: geometry.canvasHeight)
                VStack(spacing: OneDayMetrics.spacingS) {
                    Text(selectedOption.displayName)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(DesignTokens.primaryText)
                        .id(index)
                        .transition(.opacity)
                    Text("在主屏幕上以所选图标呈现 有天，点按下方按钮生效。")
                        .font(.subheadline)
                        .foregroundStyle(DesignTokens.secondaryText)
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
                        .foregroundStyle(DesignTokens.danger)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, OneDayMetrics.pageGutter)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
        }
        .background(DesignTokens.pageBackground)
        .navigationTitle("App 图标")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            let start = AppIconOption.all.firstIndex(
                where: { $0.iconName == selection.currentName }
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
            Text(verbatim: String(format: "/ %02d", AppIconOption.all.count))
                .font(DesignTokens.meta.weight(.medium))
                .foregroundStyle(DesignTokens.secondaryText)
                .padding(.leading, 4)
                .padding(.bottom, 4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("第 \(index + 1) 个，共 \(AppIconOption.all.count) 个")
    }

    // MARK: 轮播

    /// 弧形扇面（2026-12-06 取代直线轮播，形态照参考
    /// Arc Card Deck Fan Picker）：全部图标排在一段大圆弧上，
    /// 当前档位在弧顶并弹起，两侧邻卡自然分开让出缺口。
    /// 每张卡的弹起由 ArcFanGeometry.placement 逐帧驱动，松手
    /// 后按速度投射落点并弹性吸附。
    private func carousel(
        width: CGFloat, size: CGFloat, geometry: ArcFanGeometry
    ) -> some View {
        ZStack {
            ForEach(Array(AppIconOption.all.enumerated()), id: \.element.id) { offset, option in
                let pos = ArcFanGeometry.placement(
                    index: offset, progress: progress, geometry: geometry
                )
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
                    .shadow(color: DesignTokens.shadowBase.opacity(0.14), radius: 10, y: 5)
                    .scaleEffect(pos.scale)
                    .rotationEffect(.radians(reduceMotion ? 0 : pos.angle))
                    .position(x: pos.center.x, y: pos.center.y)
                    .opacity(pos.opacity)
                    .zIndex(pos.z)
            }
        }
        .frame(width: width, height: geometry.canvasHeight)
        // 画布自裁：邻卡下半身允许延出画布，但不许压到上方计数
        .clipped()
        .contentShape(Rectangle())
        .gesture(dragGesture(spacing: geometry.stepWidth))
        .simultaneousGesture(tapGesture(width: width, size: size, geometry: geometry))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("App 图标")
        .accessibilityValue("\(selectedOption.displayName)，第 \(index + 1) 个，共 \(AppIconOption.all.count) 个")
        .accessibilityIdentifier("appearance.iconCarousel")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: moveTo(index + 1)
            case .decrement: moveTo(index - 1)
            @unknown default: break
            }
        }
    }

    /// 点按：命中哪张卡就把该档吸附到弧顶
    private func tapGesture(
        width: CGFloat, size: CGFloat, geometry: ArcFanGeometry
    ) -> some Gesture {
        SpatialTapGesture()
            .onEnded { value in
                guard let hit = ArcFanGeometry.hitIndex(
                    at: value.location, progress: progress,
                    geometry: geometry, size: size
                ) else { return }
                moveTo(hit)
            }
    }

    /// 档位吸附（点按与无障碍增减共用）
    private func moveTo(_ target: Int) {
        let clamped = min(AppIconOption.all.count - 1, max(0, target))
        withAnimation(snapAnimation) {
            progress = Double(clamped)
        }
    }

    private func dragGesture(spacing: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragStart == nil { dragStart = progress }
                let raw = (dragStart ?? progress)
                    - Double(value.translation.width) / spacing
                progress = rubberBand(raw)
            }
            .onEnded { value in
                dragStart = nil
                // 参考：松手沿预测甩动投射（×0.75）后取整到最近档
                let extra = Double(value.predictedEndTranslation.width - value.translation.width) / spacing
                let proj = progress - extra * ArcFanMotion.projectionFactor
                let target = min(Self.last, max(0, proj.rounded()))
                withAnimation(snapAnimation) {
                    progress = target
                }
            }
    }

    /// 橡皮筋（参考 rubber：越界段 1.6 曲线）
    private func rubberBand(_ value: Double) -> Double {
        // 参考 rubber(x) = 1.6(1 − 1/(x·0.55/1.6 + 1))，越界才作用
        func rubber(_ x: Double) -> Double { 1.6 * (1 - 1 / (x * 0.55 / 1.6 + 1)) }
        if value < 0 { return -rubber(-value) }
        if value > Self.last { return Self.last + rubber(value - Self.last) }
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
                        isCurrentSelected ? DesignTokens.pageBackground : DesignTokens.accent
                    )
                }
                .foregroundStyle(
                    isCurrentSelected ? DesignTokens.secondaryText : DesignTokens.highlightWhite
                )
        }
        .disabled(isCurrentSelected || selection.isApplying || !UIApplication.shared.supportsAlternateIcons)
        .accessibilityIdentifier("appearance.applyIcon")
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
              !selection.isApplying, option.iconName != selection.currentName
        else { return }
        errorText = nil
        Haptics.impact(.soft)
        Task { @MainActor in
            do {
                try await selection.apply(option.iconName)
            } catch {
                Haptics.error()
                errorText = "更换失败，请稍后再试。"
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
                    .font(DesignTokens.titleText.weight(.medium))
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
