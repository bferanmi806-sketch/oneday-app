import Nuke
import OneDayCore
import SwiftUI
import UIKit

/// 单图快看呈现载荷（Stringers B32 变形查看器）：图＋缩略图全局帧。
/// 多图仍走 ImageViewerSession 图库；只有单图点按才落这里。
struct ImageZoomItem {
    let image: UIImage
    /// 缩略图在窗口坐标系里的帧；nil＝自屏心长出。
    let sourceRect: CGRect?
    /// 无障碍标签（按条目来源给文件名）。
    let accessibilityLabel: String
}

/// 单图快看取图：只读缓存优先，缺失再取一档；取不到返回 nil，
/// 调用方回落原图库（不许出现「点了没反应」）。
enum ImageZoomResolver {
    static func resolve(
        item: ChatImageViewerItem, appState: AppState
    ) async -> UIImage? {
        switch item.source {
        case .data(let data):
            return UIImage(data: data)
        case .remotePath(let path):
            // 种子先行（内存高档→低档→磁盘 360，只读不发网络）；
            // 种子没有再取 viewer 档（1080，放大细看够用）。
            if let seed = await RemoteImagePipeline.shared.seedImage(
                path: path, mtime: item.mtime
            ) {
                return seed
            }
            return await RemoteImagePipeline.shared.image(
                path: path, mtime: item.mtime, tier: .viewer,
                config: appState.config
            ) {
                try? await appState.performAdmin { client, config in
                    try await client.fileData(config: config, path: path)
                }
            }
        case .publicURL(let url, _):
            let pipeline = OneDayImagePipelines.remote
            let request = RemoteImageRequestFactory.publicRequest(
                url: url,
                longEdgeCap: ImageRenditionTier.detail.longEdge
            )
            if let cached = pipeline.cache[request]?.image {
                return cached
            }
            return try? await pipeline.image(for: request)
        }
    }

    static func label(for item: ChatImageViewerItem) -> String {
        switch item.source {
        case .data:
            return A11yText.imageLabel(fileName: "图片")
        case .remotePath(let path):
            return A11yText.imageLabel(
                fileName: (path as NSString).lastPathComponent
            )
        case .publicURL(let url, _):
            return A11yText.imageLabel(fileName: url.lastPathComponent)
        }
    }
}
