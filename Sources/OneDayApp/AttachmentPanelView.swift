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
    
    /// D5：选档状态——初值回贴合档，内容态变化时
    /// 仅当停在贴合档才跟随（确认行 ±68pt），手动
    /// 拉到 .large 后保持、不拽回
    @State private var selectedDetent: PresentationDetent = .medium
    /// D5：用户是否已手动拉到 .large（开局重置、
    /// 手动拉大后置真，用于判断内容变化时是否跟随）
    @State private var userSelectedLarge = false
    
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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
    
    /// D5：贴合档位（按当前内容态算高）
    private var fittedDetent: PresentationDetent {
        let height = AttachmentPanel.fittedSheetHeight(
            showsLibrary: true,
            hasSelection: !selectedIDs.isEmpty
        )
        return .height(height)
    }
    
    /// D5：档位集（AX 大字体回落 [.medium, .large]、
    /// 标准字阶用 [fitted, .large]）
    private var detents: Set<PresentationDetent> {
        if dynamicTypeSize.isAccessibilitySize {
            return [.medium, .large]
        } else {
            return [fittedDetent, .large]
        }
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
        // D5：系统 detent 贴合档下内容恰满（不再留大
        // 片空白），仍需顶锚防内容漂浮（.large 档下
        // sheet 高仍大于内容）
        .frame(
            maxWidth: .infinity, maxHeight: .infinity,
            alignment: .topLeading
        )
        .presentationDetents(
            detents,
            selection: Binding(
                get: { selectedDetent },
                set: { newValue in
                    selectedDetent = newValue
                    // D5：追踪用户是否手动拉到 .large
                    userSelectedLarge = (newValue == .large)
                }
            )
        )
        .presentationDragIndicator(.hidden)
        .presentationBackground(Color(uiColor: .secondarySystemBackground))
        .task {
            loadStrip()
            // D5：开局回贴合档
            userSelectedLarge = false
            selectedDetent = dynamicTypeSize.isAccessibilitySize ? .medium : fittedDetent
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { loadStrip() }
        }
        .onChange(of: selectedIDs.isEmpty) { _, _ in
            // D5：确认按钮增减时，仅当用户停在贴合档才
            // 跟随新高度（±72pt 系统动画过渡）；已拉到 .large
            // 不拽回；AX 档不自动跟随（回落 .medium 固定高）
            if !userSelectedLarge && !dynamicTypeSize.isAccessibilitySize {
                selectedDetent = fittedDetent
            }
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

extension View {
    /// 附件面板呈现口径单源（D5 起弃用）——D5 起
    /// presentation modifiers 在 AttachmentPanelView
    /// 本体内施加（需访问视图状态算 fitted 档），
    /// ChatView 呈现点只需 .sheet() 本体、不再调本
    /// 方法。本方法保留供装配测试引用旧口径
    func attachmentPanelPresentation() -> some View {
        self
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
    }
}
