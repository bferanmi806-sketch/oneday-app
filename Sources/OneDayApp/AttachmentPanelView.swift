import OneDayCore
import OneDayDesign
import Photos
import SwiftUI
import UIKit

/// 附件面板始终提供相机、照片选择器、文件和视频入口。
/// 最近照片的缩略图遵循系统完整或有限照片授权。
struct AttachmentPanelView: View {
    /// 相机格点选（宿主收面板后开相机）
    let onCamera: () -> Void
    /// 确认批量入条（入参资产 localIdentifier 数组，
    /// 按照片条呈现序——Core orderedSelection 收口）
    let onConfirmPhotos: ([String]) -> Void
    /// 「查看全部」（宿主收面板后开全量选图器）
    let onViewAll: () -> Void
    /// 「添加文件」（宿主收面板后开文件选择器，
    /// §317 起走 DocumentPickerView 状态旗呈现）
    let onAddFile: () -> Void
    /// 「添加视频」（宿主收面板后开视频选图器）
    let onAddVideo: () -> Void

    @State private var photoIDs: [String] = []
    @State private var thumbnails: [String: UIImage] = [:]
    /// 照片条多选选中集（§152）：面板本地态，关面
    /// 板即弃——入条只认确认动作，不留半截选择
    @State private var selectedIDs: Set<String> = []
    /// 照片条取数代次（§303／A-24 顺带）：每次
    /// loadStrip 自增；PHImageManager 回调无取消
    /// 句柄，迟到回写按代次丢弃——面板快速开关/
    /// 重载后旧代的低清图不许覆写新代结果
    @State private var stripLoadGeneration = 0
    
    /// 底部安全区留白（2026-12-05 动画线）：覆盖层
    /// 呈现下系统 sheet 不再代垫底部安全区，由宿主
    /// 按窗口实值传入（指示条机型 34、无指示条 0）；
    /// 独立呈现（装配测试等）默认 0
    var bottomInset: CGFloat = 0

    /// 照片条淡入进度（2026-12-05 动画线）：呈现宿
    /// 主以与面板升起同一条弹簧的进度驱动——录屏量
    /// 测照片条透明度与面板位移同曲线并发（α 过半
    /// ≈+0.12s、0.9 ≈+0.25s、满 ≈+0.33s）；独立呈
    /// 现默认 1＝不淡
    var stripOpacity: CGFloat = 1

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    /// 同步读现态（不在此发任何授权请求）
    private var photoAccess: AttachmentPanel.PhotoAccess {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized: return .authorized
        case .limited: return .limited
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .denied
        }
    }

    private var showsLibrary: Bool {
        AttachmentPanel.showsLibrary(access: photoAccess)
    }
    
    /// 贴合高（2026-12-05 动画线）：覆盖层呈现下面
    /// 板高度由本视图自持——Core 纯函数按内容态算
    /// 高，与原 D5 贴合档同一调用（showsLibrary 恒
    /// true：库区恒在版面内、未授权时区内换授权钮）；
    /// 确认行增减（±72pt）经 body 的 .animation 以
    /// 呈现弹簧跟随长高/收回（量测：参照选中长高
    /// 同弹簧、≈0.3s 落定）
    private var fittedHeight: CGFloat {
        AttachmentPanel.fittedSheetHeight(
            showsLibrary: true,
            hasSelection: !selectedIDs.isEmpty
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: OneDayMetrics.spacingM) {
            librarySection
            actionRows
                .padding(.horizontal, OneDayMetrics.spacingM)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: OneDayMetrics.radiusCard))
            if let confirmTitle = AttachmentPanel.addSelectedTitle(
                count: selectedIDs.count
            ) {
                confirmButton(title: confirmTitle)
            }
        }
        .padding(OneDayMetrics.spacingM)
        // 2026-12-05（动画线）：高度自持——标准字阶
        // 钉 Core 贴合高、内容顶锚（确认行增减时高经
        // .animation 随呈现弹簧跟随，见 fittedHeight）；
        // AX 大字体行高随字阶长、纯算不可靠，不钉高
        // 任其自然尺寸、宿主实测高驱动位移（原 D5 的
        // AX 回落 [.medium, .large] 语义以此承接）
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .modifier(AttachmentPanelHeightModifier(
            height: dynamicTypeSize.isAccessibilitySize
                ? nil : fittedHeight,
            animation: MotionTokens.resolved(
                MotionTokens.selectionSpring,
                reduceMotion: reduceMotion
            )
        ))
        // 底部安全区留白（原 sheet 时代系统代垫）：底
        // 色须盖满留白带，故背景在垫后施加、盖全高
        .padding(.bottom, bottomInset)
        .background(Color(uiColor: .secondarySystemBackground))
        .task {
            loadStrip()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { loadStrip() }
        }
    }

    // MARK: - 资源库区

    private var librarySection: some View {
        VStack(alignment: .leading, spacing: OneDayMetrics.spacingSM) {
            HStack {
                Text("资源库")
                    .font(.headline)
                    .foregroundStyle(Palette.ink)
                Spacer()
                Button("查看全部") { onViewAll() }
                    .font(.body)
                    .foregroundStyle(Palette.primary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: OneDayMetrics.spacingS) {
                    if photoAccess == .notDetermined {
                        Button {
                            Task {
                                _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
                                if !Task.isCancelled { loadStrip() }
                            }
                        } label: {
                            Label("显示最近照片", systemImage: "photo.on.rectangle")
                                .font(.subheadline)
                                .frame(minHeight: 44)
                        }
                    }
                    ForEach(
                        AttachmentPanel.stripCells(photoIDs: photoIDs),
                        id: \.self
                    ) { cell in
                        switch cell {
                        case .camera:
                            cameraCell
                        case .photo(let id):
                            photoCell(id: id)
                        }
                    }
                }
            }
            // 2026-12-05（动画线）：照片条淡入——录屏
            // 量测其透明度与面板升起同弹簧同进度并发
            // （宿主以呈现进度注入 stripOpacity）；标
            // 题行与动作行量测为刚性随面板、不淡
            .opacity(stripOpacity)
        }
    }

    private var cameraCell: some View {
        Button {
            onCamera()
        } label: {
            Image(systemName: "camera")
                .font(.system(size: FrameworkIcon.attachmentGlyphSize, weight: .regular))
                .foregroundStyle(Palette.ink)
                .frame(
                    width: AttachmentPanel.Layout.cellSize,
                    height: AttachmentPanel.Layout.cellSize
                )
                .background(
                    Palette.bubbleFill,
                    in: RoundedRectangle(
                        cornerRadius: OneDayMetrics.radiusCard
                    )
                )
                .contentShape(
                    RoundedRectangle(
                        cornerRadius: OneDayMetrics.radiusCard
                    )
                )
        }
        .buttonStyle(.odPressable)
        .disabled(
            !UIImagePickerController.isSourceTypeAvailable(.camera)
        )
        .accessibilityLabel("拍照")
    }

    private func photoCell(id: String) -> some View {
        let selected = selectedIDs.contains(id)
        return Button {
            selectedIDs = AttachmentPanel.toggledSelection(
                selectedIDs, id: id
            )
        } label: {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let image = thumbnails[id] {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Palette.bubbleFill
                    }
                }
                .frame(
                    width: AttachmentPanel.Layout.cellSize,
                    height: AttachmentPanel.Layout.cellSize
                )
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: OneDayMetrics.radiusCard
                    )
                )
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: FrameworkIcon.tabGlyphSize, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Palette.primary)
                        .padding(OneDayMetrics.spacingXS)
                        .shadow(radius: 2)
                }
            }
            .contentShape(
                RoundedRectangle(cornerRadius: OneDayMetrics.radiusCard)
            )
        }
        .buttonStyle(.odPressable)
        .accessibilityLabel("照片")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - 确认按钮（§152 多选、§461 底部大按钮）

    /// 「添加 N 个附件」确认按钮（§461）：§152 确认
    /// 行的同一动作挪到面板底部、改整宽大按钮——
    /// 饱和蓝底（Palette.primarySaturated）＋白字，
    /// 标题带实时已选计数；点之按条内呈现序批量入
    /// 条（Core 收口，与旧行接线逐字相同）
    private func confirmButton(title: String) -> some View {
        Button {
            onConfirmPhotos(
                AttachmentPanel.orderedSelection(
                    selected: selectedIDs, stripOrder: photoIDs
                )
            )
        } label: {
            Text(title)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(
                    height: AttachmentPanel.Layout.confirmButtonHeight
                )
                .background(
                    Palette.primarySaturated,
                    in: RoundedRectangle(
                        cornerRadius: OneDayMetrics.radiusPreview
                    )
                )
                .contentShape(
                    RoundedRectangle(
                        cornerRadius: OneDayMetrics.radiusPreview
                    )
                )
        }
        .buttonStyle(.odPressable)
    }

    // MARK: - 动作行

    private var actionRows: some View {
        VStack(spacing: 0) {
            actionRow(icon: "paperclip", title: "添加文件") {
                onAddFile()
            }
            Divider()
                .overlay(Palette.separator)
            actionRow(icon: "play.circle", title: "添加视频") {
                onAddVideo()
            }
        }
    }

    private func actionRow(
        icon: String, title: LocalizedStringKey,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: OneDayMetrics.spacingSM) {
                Image(systemName: icon)
                    .font(.system(size: FrameworkIcon.rowGlyphSize, weight: .regular))
                    .foregroundStyle(Palette.ink)
                    .frame(width: 28)
                Text(title)
                    .font(.body)
                    .foregroundStyle(Palette.ink)
                Spacer()
            }
            .frame(minHeight: AttachmentPanel.Layout.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.odPressable)
    }

    // MARK: - 照片条取数

    /// 取最近照片 id（创建时间倒序、上限 Core 定版）
    /// ＋逐格缩略图：fetch 在有限授权下只回已授权子
    /// 集（系统收敛）；缩略图走 PHImageManager 机
    /// 会式交付、先低清后高清同格替换
    private func loadStrip() {
        stripLoadGeneration += 1
        guard showsLibrary else {
            photoIDs = []; selectedIDs = []; thumbnails = [:]
            return
        }
        let generation = stripLoadGeneration
        let options = PHFetchOptions()
        options.sortDescriptors = [
            NSSortDescriptor(key: "creationDate", ascending: false)
        ]
        options.fetchLimit = AttachmentPanel.stripPhotoLimit
        let result = PHAsset.fetchAssets(with: .image, options: options)
        var ids: [String] = []
        var assets: [String: PHAsset] = [:]
        result.enumerateObjects { asset, _, _ in
            ids.append(asset.localIdentifier)
            assets[asset.localIdentifier] = asset
        }
        photoIDs = ids
        selectedIDs.formIntersection(ids)
        let manager = PHImageManager.default()
        let thumbOptions = PHImageRequestOptions()
        thumbOptions.deliveryMode = .opportunistic
        thumbOptions.resizeMode = .fast
        let side = AttachmentPanel.Layout.cellSize * 2
        for id in ids {
            guard let asset = assets[id] else { continue }
            manager.requestImage(
                for: asset,
                targetSize: CGSize(width: side, height: side),
                contentMode: .aspectFill,
                options: thumbOptions
            ) { image, _ in
                guard let image else { return }
                Task { @MainActor in
                    // A-24：代次已过（重载/快速开关后
                    // 旧请求迟到）一律丢弃，不覆写新代
                    guard generation == stripLoadGeneration
                    else { return }
                    thumbnails[id] = image
                }
            }
        }
    }
}

/// 贴合高钉高修饰（2026-12-05 动画线）：height 为
/// nil（AX 大字体）时不钉高、内容自然尺寸；非 nil
/// 时钉高＋顶锚，高度变化经 animation 跟随（确认
/// 行增减的长高/收回动画走本口，曲线＝呈现弹簧）
private struct AttachmentPanelHeightModifier: ViewModifier {
    let height: CGFloat?
    let animation: Animation?

    func body(content: Content) -> some View {
        if let height {
            content
                .frame(height: height, alignment: .top)
                .animation(animation, value: height)
        } else {
            content
        }
    }
}

// MARK: - 覆盖层呈现宿主（2026-12-05 动画线）

/// 附件面板覆盖层呈现宿主：取代系统 sheet。参照
/// （Muse）附件面板的出现动画经 2026-12-05 录屏
/// 逐帧量测（30fps、顶边轨迹逐帧拟合）为：刚性卡
/// 片自屏幕底边升起、弹簧 response 0.35／ζ 1.0 临
/// 界阻尼、零过冲（顶边单调逼近、从未越过落点）、
/// ≈0.45s 内收进 2px；同曲线同步压暗（黑罩峰值
/// α≈0.23，参照气泡亮度 208→160 换算）与照片条
/// 淡入（α 过半 ≈+0.12s、满 ≈+0.33s）；标题行/
/// 动作行刚性随面板、无淡入无 stagger。系统 sheet
/// 的呈现曲线不可定制，故换自有覆盖层（呈现组件
/// 组合属 TopAnchoredPanel §487 同族做法）；量测
/// 弹簧与 MotionTokens.selectionSpring 逐值相同，
/// 全程只用该令牌——一支进度同驱三件（面板位移、
/// 背景压暗、照片条淡入），与量测的同步关系一致。
/// 关闭同弹簧逆向（录屏的关闭段与发送动作混杂、
/// 不可作曲线样本，按开场对称处理；与令牌册「弹
/// 簧面开合共用同一弹簧」纪律同）。收起真完成点
/// 经 withAnimation 完成回调承接原 sheet onDismiss
/// 的职责（宿主登记的待办动作执行点），不睡时猜
/// 拍（§317 定案口径不变）。随本换代退役的两件旧
/// 能力（有意为之、非遗漏）：sheet 的上拉 .large
/// 档与下滑关闭——前者与照片条横滚手势冲突、后
/// 者由点背景关闭＋动作行/确认钮承接。
struct AttachmentPanelOverlay: View {
    @Binding var isPresented: Bool
    /// 相机格点选（面板内透传，下同）
    let onCamera: () -> Void
    /// 确认批量入条
    let onConfirmPhotos: ([String]) -> Void
    /// 「查看全部」
    let onViewAll: () -> Void
    /// 「添加文件」
    let onAddFile: () -> Void
    /// 「添加视频」
    let onAddVideo: () -> Void
    /// 收起动画真完成后回调一次（原 sheet onDismiss
    /// 的落点：宿主在此执行待登记动作并重解析锚）
    let onDismissed: () -> Void

    /// 在场：收起动画完成才撤出层级——面板 @State
    /// 随撤出销毁（「关面板即弃选择」旧语义不变）
    @State private var inHierarchy = false
    /// 呈现进度（0 藏／1 全开）：单源同驱位移、压
    /// 暗与照片条淡入
    @State private var progress: CGFloat = 0
    /// 面板实高：开场播种＝无选贴合高＋底部安全区
    /// （开场恒无选——面板每次入场新建、选择态已
    /// 随上次撤出销毁，播种与首帧实测同值防闪位）；
    /// 入场后由实测回写（选中长高/AX 自然高同口）
    @State private var panelHeight: CGFloat = 0

    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion

    private var spring: Animation? {
        MotionTokens.resolved(
            MotionTokens.selectionSpring,
            reduceMotion: reduceMotion
        )
    }

    /// 窗口底部安全区（播种高与面板底部留白同源）
    private var windowBottomInset: CGFloat {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let scene = scenes.first {
            $0.activationState == .foregroundActive
        } ?? scenes.first
        return scene?.keyWindow?.safeAreaInsets.bottom ?? 0
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottom) {
                if inHierarchy {
                    Color.black
                        .opacity(0.23 * progress)
                        .ignoresSafeArea()
                        .onTapGesture { isPresented = false }
                    panel
                        .offset(
                            y: (1 - progress) * (panelHeight + 4)
                        )
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .onChange(of: isPresented) { _, presented in
            if presented { openPanel() } else { closePanel() }
        }
    }

    private var panel: some View {
        AttachmentPanelView(
            onCamera: onCamera,
            onConfirmPhotos: onConfirmPhotos,
            onViewAll: onViewAll,
            onAddFile: onAddFile,
            onAddVideo: onAddVideo,
            bottomInset: windowBottomInset,
            stripOpacity: progress
        )
        .background {
            // 实高回写：入场后以实测为准（播种只保首
            // 帧）；收起位移按当下实高整段滑出
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        panelHeight = proxy.size.height
                    }
                    .onChange(of: proxy.size.height) { _, h in
                        panelHeight = h
                    }
            }
        }
        // 顶角：录屏量测参照面板顶角 ≈115px ≈ 42pt
        // （连续圆角、与系统 sheet 当代形态同量级），
        // 取 40
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: 40,
                topTrailingRadius: 40,
                style: .continuous
            )
        )
        .shadow(
            color: .black.opacity(0.15 * progress),
            radius: 16, x: 0, y: -4
        )
        .accessibilityAddTraits(.isModal)
    }

    private func openPanel() {
        // 播种与面板 fittedHeight 同一调用（showsLibrary
        // 恒 true、无选态）＋底部安全区：标准字阶下与
        // 首帧实测同值；AX 自然高未知、由实测回写在一
        // 帧内校正（且位移在 progress=1 时恒为 0）
        panelHeight = AttachmentPanel.fittedSheetHeight(
            showsLibrary: true,
            hasSelection: false
        ) + windowBottomInset
        inHierarchy = true
        if let spring {
            withAnimation(spring) { progress = 1 }
        } else {
            progress = 1
        }
    }

    private func closePanel() {
        guard inHierarchy else { return }
        let finish = {
            // 收起途中被重新打开则不撤出、不回调
            guard !isPresented else { return }
            inHierarchy = false
            onDismissed()
        }
        if let spring {
            withAnimation(
                spring,
                completionCriteria: .logicallyComplete
            ) {
                progress = 0
            } completion: {
                finish()
            }
        } else {
            progress = 0
            finish()
        }
    }
}
