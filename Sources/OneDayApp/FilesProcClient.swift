import Foundation
import OneDayCore

/// 纯原生 Hermes 媒体读取适配（零 `/api/fileproc-bridge` 404）：
/// 直接通过官方原生 `GET /api/files/download?path=` 读取原图字节，
/// 缩放与降采样交由客户端 `AsyncImageDecoder` / `FileThumbnailStore` 本地完成。
final class FilesProcClient: @unchecked Sendable {
    private let hermes = HermesClient()

    func rendition(
        config: ServerConfig, path: String,
        width: Int, kind: String = "image"
    ) async throws -> Data {
        guard kind == "image" else {
            throw HermesError.unexpectedStatus(
                endpoint: L10n.string("图片预览"),
                status: 415
            )
        }
        return try await hermes.fileData(config: config, path: path)
    }
}
