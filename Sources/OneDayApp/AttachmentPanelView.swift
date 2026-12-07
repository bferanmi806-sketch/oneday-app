import OneDayCore
import OneDayDesign
import Photos
import SwiftUI
import UIKit

/// 附件面板始终提供相机、照片选择器、文件和视频入口。
/// 最近照片的缩略图遵循系统完整或有限照片授权。
struct AttachmentPanelView: View {
    /// 面板收起后打开相机。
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
    
    private var fittedHeight: CGFloat {
        AttachmentPanel.fittedSheetHeight(
            showsLibrary: true,
            hasSelection: !selectedIDs.isEmpty
        )
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            panelContent
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                panelContent
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("attachmentPanel.scroll")
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, bottomInset)
        .background(DesignTokens.sheetBackground)
        .task { loadStrip() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { loadStrip() }
        }
    }

    private var panelContent: some View {
        VStack(spacing: AttachmentPanel.Layout.sectionSpacing) {
            librarySection
            attachmentActions
            if let confirmTitle = AttachmentPanel.addSelectedTitle(count: selectedIDs.count) {
                confirmButton(title: confirmTitle)
            }
        }
        .padding(.horizontal, OneDayMetrics.pageGutter)
        .padding(.vertical, AttachmentPanel.Layout.verticalInset)
        .frame(maxWidth: 560)
        .modifier(AttachmentPanelHeightModifier(
            height: dynamicTypeSize >= .xxLarge ? nil : fittedHeight,
            animation: MotionTokens.resolved(
                MotionTokens.selectionSpring,
                reduceMotion: reduceMotion
            )
        ))
    }

    // MARK: - 照片

    private var librarySection: some View {
        let header = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: OneDayMetrics.spacingS))
            : AnyLayout(HStackLayout(spacing: OneDayMetrics.spacingSM))
        return VStack(alignment: .leading, spacing: AttachmentPanel.Layout.photoSpacing) {
            header {
                Text("照片")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(DesignTokens.primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Button(action: onViewAll) {
                    HStack(spacing: OneDayMetrics.spacingXS) {
                        Text("查看全部")
                            .font(.subheadline.weight(.semibold))
                        Image(systemName: "chevron.forward")
                            .font(.caption.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(DesignTokens.accent)
                    .padding(.leading, OneDayMetrics.spacingS)
                    .frame(minWidth: OneDayMetrics.minTapTarget, minHeight: OneDayMetrics.minTapTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.odPressable)
            }
            .frame(minHeight: AttachmentPanel.Layout.titleRowHeight)
            photoStrip
                .opacity(stripOpacity)
        }
    }

    @ViewBuilder
    private var photoStrip: some View {
        if photoAccess == .notDetermined {
            Button {
                Task {
                    _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
                    if !Task.isCancelled { loadStrip() }
                }
            } label: {
                photoPlaceholder(title: "显示最近照片", isAction: true)
            }
            .buttonStyle(.odPressable)
        } else if !showsLibrary {
            photoPlaceholder(title: "未开启照片访问")
        } else if photoIDs.isEmpty {
            photoPlaceholder(title: "暂无最近照片")
        } else {
            ScrollView(.horizontal) {
                LazyHStack(spacing: AttachmentPanel.Layout.photoSpacing) {
                    ForEach(photoIDs, id: \.self) { id in
                        photoCell(id: id)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(height: AttachmentPanel.Layout.cellSize)
        }
    }

    private func photoPlaceholder(title: LocalizedStringKey, isAction: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: OneDayMetrics.radiusPreview)
        return VStack(spacing: OneDayMetrics.spacingS) {
            Image(systemName: "photo.on.rectangle")
                .font(.title3)
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(isAction ? .semibold : .regular))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(isAction ? DesignTokens.accent : DesignTokens.secondaryText)
        .padding(OneDayMetrics.spacingSM)
        .frame(maxWidth: .infinity, minHeight: AttachmentPanel.Layout.cellSize)
        .background(DesignTokens.cardSurface, in: shape)
        .contentShape(shape)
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
                        DesignTokens.cardSurface
                    }
                }
                .frame(
                    width: AttachmentPanel.Layout.cellSize,
                    height: AttachmentPanel.Layout.cellSize
                )
                .clipShape(
                    RoundedRectangle(
                        cornerRadius: OneDayMetrics.radiusPreview
                    )
                )
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: FrameworkIcon.tabGlyphSize, weight: .semibold))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(DesignTokens.highlightWhite, DesignTokens.accent)
                        .padding(OneDayMetrics.spacingXS)
                        .shadow(radius: 2)
                }
            }
            .contentShape(
                RoundedRectangle(cornerRadius: OneDayMetrics.radiusPreview)
            )
        }
        .buttonStyle(.odPressable)
        .accessibilityLabel("照片")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: - 确认按钮（§152 多选、§461 底部大按钮）

    /// 「添加 N 个附件」确认按钮（§461）：§152 确认
    /// 行的同一动作挪到面板底部、改整宽大按钮——
    /// 饱和蓝底（DesignTokens.accent）＋白字，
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
                .foregroundStyle(DesignTokens.onAccent)
                .padding(.horizontal, OneDayMetrics.spacingSM)
                .padding(.vertical, OneDayMetrics.spacingS)
                .frame(maxWidth: .infinity, minHeight: AttachmentPanel.Layout.confirmButtonHeight)
                .background(
                    DesignTokens.accent,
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

    // MARK: - 附件入口

    private var attachmentActions: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: OneDayMetrics.spacingS))
            : AnyLayout(HStackLayout(alignment: .top, spacing: OneDayMetrics.spacingS))
        let cameraAvailable = UIImagePickerController.isSourceTypeAvailable(.camera)
        return layout {
            attachmentAction("拍照", icon: "camera", action: onCamera)
                .disabled(!cameraAvailable)
                .opacity(cameraAvailable ? 1 : 0.48)
            attachmentAction("添加文件", icon: "doc", highlighted: selectedIDs.isEmpty, action: onAddFile)
            attachmentAction("添加视频", icon: "video", action: onAddVideo)
        }
    }

    private func attachmentAction(
        _ title: LocalizedStringKey,
        icon: String,
        highlighted: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let largeText = dynamicTypeSize.isAccessibilitySize
        let layout = largeText
            ? AnyLayout(HStackLayout(spacing: OneDayMetrics.spacingSM))
            : AnyLayout(VStackLayout(spacing: OneDayMetrics.spacingS))
        let shape = RoundedRectangle(cornerRadius: OneDayMetrics.radiusPreview)
        return Button(action: action) {
            layout {
                Image(systemName: icon)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(highlighted ? DesignTokens.accent : DesignTokens.primaryText)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(DesignTokens.primaryText)
                    .multilineTextAlignment(largeText ? .leading : .center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, OneDayMetrics.spacingS)
            .padding(.vertical, OneDayMetrics.spacingSM)
            .frame(
                maxWidth: .infinity,
                minHeight: largeText ? 56 : AttachmentPanel.Layout.actionHeight,
                alignment: largeText ? .leading : .center
            )
            .background {
                shape.fill(DesignTokens.cardSurface)
                if highlighted { shape.fill(DesignTokens.accent.opacity(0.10)) }
            }
            .contentShape(shape)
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
        photoIDs = AttachmentPanel.recentPhotoIDs(ids)
        selectedIDs.formIntersection(photoIDs)
        let manager = PHImageManager.default()
        let thumbOptions = PHImageRequestOptions()
        thumbOptions.deliveryMode = .opportunistic
        thumbOptions.resizeMode = .fast
        let side = AttachmentPanel.Layout.cellSize * 2
        for id in photoIDs {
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
/// 2026-12-05（层级修复线）：本件的装配宿主由聊天
/// 页 .overlay 提升为窗口级（见文件末 Attachment-
/// PanelWindowHost 头注）——本件的呈现状态机与动
/// 画口径一字未动，只换被托管的窗口层级。
struct AttachmentPanelOverlay: View {
    @Binding var isPresented: Bool
    /// 相机入口（面板内透传，下同）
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
                    DesignTokens.scrimBlack
                        .opacity(0.23 * progress)
                        .ignoresSafeArea()
                        .onTapGesture { isPresented = false }
                    panel
                        .offset(
                            y: (1 - progress) * (panelHeight + 4)
                        )
                        .padding(.top, OneDayMetrics.minTapTarget)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        // 2026-12-05（底缘修复线）：根容器忽略底部安
        // 全区——不加此行时 GeometryReader 被宿主窗口
        // 底部安全区收顶（874 机型容器高 840），面板
        // 内部又按设计自垫 +34 盖指示条区，34 被重复
        // 计：面板底边停在物理屏底上方 34pt、只有压
        // 暗层盖到底。容器跨满全窗高（874）后，面板
        // 底边落在物理屏底，自垫带恰覆指示条区。
        // 只忽略底缘：顶缘与左右不动，宿主窗口装配
        // （AttachmentPanelWindowHost）一字未动。
        .ignoresSafeArea(edges: .bottom)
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
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: 32,
                topTrailingRadius: 32,
                style: .continuous
            )
        )
        .shadow(
            color: DesignTokens.scrimBlack.opacity(0.15 * progress),
            radius: 16, x: 0, y: -4
        )
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { isPresented = false }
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

// MARK: - 窗口级呈现宿主（2026-12-05 层级修复线）

/// 附件面板窗口级呈现宿主：把 AttachmentPanel-
/// Overlay 托管进一只独立 UIWindow（前台场景、层
/// 级 .normal＋1、透明底），使压暗与面板罩住全
/// 屏——含 TabView 原生底栏，面板底边直达屏底。
///
/// 定因（先生 305 包真机截图点名）：旧挂点是
/// chatScaffold 上的 .overlay（ChatView.swift）——
/// 覆盖层几何被聊天页帧封顶（本文件 Geometry-
/// Reader 取宿主尺寸、ZStack 底锚）；而底部导航
/// 栏是 ContentView TabView 的原生底栏，由
/// TabView 宿主在格内容层级之外渲染，页内
/// overlay 层级上够不到它：面板底锚落在底栏上
/// 方、压暗不到底栏，整条底栏未压暗地露在面板
/// 下方。参照（Muse）是压暗＋面板罩全屏、面板
/// 底边直达屏幕底缘。
///
/// 口径：
/// - 覆盖层本体（量测弹簧／压暗 0.23／顶角 40／
///   贴合高与长高跟随／五条动作接线／收起回调时
///   序）一字不动，本件只换宿主层级，不藏导航
///   栏、不改其状态——底栏在覆盖层之下被压暗；
/// - 窗在宿主（ChatView）首现时惰性安装、常驻可
///   见、触摸按面板在场态开关：覆盖层的开关动画
///   由其自身 onChange 驱动，须在呈现旗翻转前已
///   在活层级里——且隐藏窗口不跑其视图的更新循
///   环，装在隐藏窗里 onChange 永不点火、面板永
///   不升起（本线探针第一轮实证），故窗恒可见、
///   与旧 .overlay 挂点同条件；面板不在场时窗禁
///   触摸（install／收起完成点关、呈现边沿开），
///   透明窗不挡下层任何操作；
/// - 本窗从不 makeKey：主窗恒为 key——覆盖层读
///   keyWindow 底部安全区（34）的旧路径不变；键
///   盘窗口层级在本窗之上，触发侧「先收键盘再升
///   面板」的旧序不变；
/// - 收起真完成点（覆盖层 onDismissed）先藏窗、
///   再由宿主执行待登记动作：后续 sheet／选图器
///   在主窗呈现，不被本窗压住；藏后本窗不拦截触
///   摸、不压任何呈现；
/// - 外观三档由 AppearanceWindowStyle.apply 单源
///   写全部窗口：建窗后按当前档补调一次，新窗即
///   刻同档；之后的切换该函数遍历全部窗口、本窗
///   自动在列。
@MainActor
final class AttachmentPanelWindowHost {
    private var window: UIWindow?
    private var hostingController: UIHostingController<AnyView>?

    /// 安装（幂等）：已有窗时只换根视图——宿主重
    /// 建（如演示模式容器切换）后绑定与闭包须换
    /// 新，窗本体复用；覆盖层在呈现旗为假时换根无
    /// 可见变化（其在场态随旧根销毁、新根以收起态
    /// 起步，与呈现旗一致）
    func install(rootView: AnyView) {
        if let hostingController {
            hostingController.rootView = rootView
            window?.isHidden = false
            window?.isUserInteractionEnabled = false
            return
        }
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let scene = scenes.first {
            $0.activationState == .foregroundActive
        } ?? scenes.first
        guard let scene else { return }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        window.backgroundColor = .clear
        let hostingController = UIHostingController(
            rootView: rootView
        )
        hostingController.view.backgroundColor = .clear
        window.rootViewController = hostingController
        // 常驻可见（见头注：隐藏窗不点火 onChange）；
        // 面板不在场时禁触摸，透明窗不挡下层操作
        window.isUserInteractionEnabled = false
        window.isHidden = false
        self.window = window
        self.hostingController = hostingController
        // 外观补档：建窗晚于上次 apply 时新窗不在写
        // 入列，按当前档位重调单源 applier 补齐（该
        // 函数遍历全部窗口、主窗同值重写无副作用）
        AppearanceWindowStyle.apply(
            UserDefaults.standard.string(
                forKey: "appearanceMode"
            ) ?? AppearanceMode.system.rawValue
        )
    }

    /// 呈现边沿开窗触摸：覆盖层开场动画随呈现旗边
    /// 沿在窗内同拍起跑；窗恒可见（见头注），此处
    /// 只开触摸——压暗在场期间全屏触摸归面板（点
    /// 背景关闭的模态语义不变）
    func show() {
        window?.isHidden = false
        window?.isUserInteractionEnabled = true
    }

    /// 关窗触摸：收起真完成点与宿主消失兜底共用——
    /// 面板已撤出层级，此后透明窗不拦截任何触摸、
    /// 不压任何后续呈现；窗本体保持可见（覆盖层
    /// 状态机须留在活窗口里待下一次边沿）
    func hide() {
        window?.isUserInteractionEnabled = false
    }
}
