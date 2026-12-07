import Nuke
import OneDayCore
import SwiftUI
import UIKit
import XCTest
@testable import OneDayApp

/// §418（#23 图片管线换底）钉测：
/// ① 构造器键等价差分——同 (path,mtime,tier) 输入新
///    键恒同、任一分量变新键必变（与旧 RemoteImageKey
///    的划分同构），且路由 URL 嵌旧键原文；
/// ② DataLoader 四路分发——变体（登记通道优先／桥口
///    径缺席时回落原图）／原图／海报／本地合成键，含
///    鉴权通道不串线断言（原图路不许碰变体通道、海
///    报路不许碰原图通道、无登记必失败不许猜）。
final class ImagePipelineSwapTests: XCTestCase {

    // MARK: - 夹具

    /// 1×1 PNG（解码必成）
    private func pngData() -> Data {
        Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwC"
            + "AAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII="
        )!
    }

    private final class CallBox: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var renditionKinds: [String] = []
        private(set) var originalCalls = 0

        func noteRendition(_ kind: String) {
            lock.lock()
            renditionKinds.append(kind)
            lock.unlock()
        }

        func noteOriginal() {
            lock.lock()
            originalCalls += 1
            lock.unlock()
        }
    }

    /// 每测一条新管线（无磁盘层、内存层独立），防串话
    private func makePipeline() -> ImagePipeline {
        var configuration = ImagePipeline.Configuration(
            dataLoader: HermesImageDataLoader.shared)
        configuration.dataCache = nil
        return ImagePipeline(configuration: configuration)
    }

    private func uniquePath() -> String {
        "/vault/swap-\(UUID().uuidString).jpg"
    }

    // MARK: - ① 键等价差分

    func testFactoryKeyPartitionMatchesLegacyKey() {
        let pipeline = OneDayImagePipelines.remote
        let path = "/vault/a b.jpg"
        let base = RemoteImageRequestFactory.tierRequest(
            path: path, mtime: 100, tier: .thumb)
        let baseKey = pipeline.cache.makeDataCacheKey(
            for: base)

        // 同输入恒同键
        let again = RemoteImageRequestFactory.tierRequest(
            path: path, mtime: 100, tier: .thumb)
        XCTAssertEqual(
            pipeline.cache.makeDataCacheKey(for: again),
            baseKey)

        // 任一分量变 → 键必变
        let otherPath = RemoteImageRequestFactory.tierRequest(
            path: "/vault/other.jpg", mtime: 100, tier: .thumb)
        XCTAssertNotEqual(
            pipeline.cache.makeDataCacheKey(for: otherPath),
            baseKey)
        let otherMtime = RemoteImageRequestFactory.tierRequest(
            path: path, mtime: 101, tier: .thumb)
        XCTAssertNotEqual(
            pipeline.cache.makeDataCacheKey(for: otherMtime),
            baseKey)
        let otherTier = RemoteImageRequestFactory.tierRequest(
            path: path, mtime: 100, tier: .viewer)
        XCTAssertNotEqual(
            pipeline.cache.makeDataCacheKey(for: otherTier),
            baseKey)
        let original = RemoteImageRequestFactory.tierRequest(
            path: path, mtime: 100, tier: .original)
        XCTAssertNotEqual(
            pipeline.cache.makeDataCacheKey(for: original),
            baseKey)

        // 路由 URL 嵌旧键原文（等价性的字面证据）
        XCTAssertTrue(
            base.url?.absoluteString.contains(
                RemoteImageRequestFactory.routeKey(
                    path: path, mtime: 100, tier: .thumb))
                ?? false)
        XCTAssertTrue(
            original.url?.absoluteString.contains(
                RemoteImageRequestFactory.routeKey(
                    path: path, mtime: 100, tier: .original))
                ?? false)
    }

    func testFactoryRouteParsingRoundTrip() {
        let path = "/vault/dir/pic one.jpg"
        let rendition = RemoteImageRequestFactory
            .renditionRequest(path: path, mtime: 7, tier: .detail)
        XCTAssertEqual(
            RemoteImageRequestFactory.route(
                for: rendition.url!),
            .rendition(path: path, width: 2048))
        let original = RemoteImageRequestFactory
            .originalRequest(path: path, mtime: 7)
        XCTAssertEqual(
            RemoteImageRequestFactory.route(
                for: original.url!),
            .original(path: path))
        let poster = RemoteImageRequestFactory
            .posterRequest(path: path, mtime: 7, pixelCap: 360)
        XCTAssertEqual(
            RemoteImageRequestFactory.route(
                for: poster.url!),
            .poster(path: path))
        // 公开 URL 不是路由
        XCTAssertNil(
            RemoteImageRequestFactory.route(
                for: URL(string: "https://example.com/a.jpg")!))
        // 本地键往返
        let entryID = UUID()
        let local = RemoteImageRequestFactory.localRequest(
            entryID: entryID, index: 2, byteCount: 42)
        XCTAssertEqual(
            RemoteImageRequestFactory.localKey(for: local.url!),
            RemoteImageRequestFactory.localKey(
                entryID: entryID, index: 2, byteCount: 42))
    }

    func testPublicRequestPassesURLThrough() {
        let url = URL(string: "https://example.com/feed/x.jpg")!
        let request = RemoteImageRequestFactory.publicRequest(
            url: url, longEdgeCap: 1200)
        XCTAssertEqual(request.url, url)
        XCTAssertFalse(request.processors.isEmpty)
    }

    @MainActor
    func testReopenedFeedCardUsesPortraitImageOnFirstLayout() throws {
        let url = try XCTUnwrap(URL(string: "https://feed.invalid/\(UUID()).png"))
        let request = RemoteImageRequestFactory.publicRequest(url: url, longEdgeCap: 1200)
        let cache = OneDayImagePipelines.remote.cache
        let portrait = UIGraphicsImageRenderer(size: CGSize(width: 30, height: 40)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 30, height: 40))
        }
        cache.storeCachedImage(ImageContainer(image: portrait), for: request, caches: .memory)
        defer { cache.removeCachedImage(for: request, caches: .memory) }

        for _ in 0..<2 {
            let host = UIHostingController(rootView: FeedPostImagePreview(
                url: url, longEdgeCap: 1200, cornerRadius: 0, onOpen: {}
            ))
            let size = host.sizeThatFits(in: CGSize(width: 240, height: 800))
            XCTAssertEqual(size.width, 240, accuracy: 1)
            XCTAssertEqual(size.height, 320, accuracy: 1)
        }
    }

    @MainActor
    func testFeedPreviewRecoversFromDiskWithNetworkForbidden() async throws {
        let url = try XCTUnwrap(URL(string: "https://feed.invalid/\(UUID()).png"))
        let pipeline = OneDayImagePipelines.remote
        let original = ImageRequest(url: url)
        var preview = RemoteImageRequestFactory.publicRequest(url: url, longEdgeCap: 1200)
        preview.options.insert(.returnCacheDataDontLoad)
        let cache = pipeline.cache
        defer {
            cache.removeCachedImage(for: preview)
            cache.removeCachedImage(for: original)
        }
        let portrait = UIGraphicsImageRenderer(size: CGSize(width: 30, height: 40)).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 30, height: 40))
        }
        cache.storeCachedData(portrait, for: original)
        let disk = try XCTUnwrap(pipeline.configuration.dataCache as? DataCache)
        disk.flush(for: cache.makeDataCacheKey(for: original))
        XCTAssertNil(cache.cachedImage(for: preview, caches: .memory))
        XCTAssertNil(cache.cachedImage(for: original, caches: .memory))
        let image = try await pipeline.image(for: preview)
        XCTAssertEqual(image.size.width / image.size.height, 0.75, accuracy: 0.001)
        XCTAssertNotNil(cache.cachedImage(for: preview, caches: .memory))
    }

    // MARK: - ② 四路分发

    /// 清扫改钉（2026-11-30 归因亲验）：纯原生模式下
    /// rendition 路由已改直走原图通道（官方 /api/files/
    /// download），旧桥 rendition 整路废除——Hermes-
    /// ImageDataLoader 头注明文；变体 loader 仅 poster
    /// 路由还用。下两测按新契约改钉（方法随之改名）
    func testRenditionRouteUsesOriginalChannelDirectly()
        async throws {
        let path = uniquePath()
        let box = CallBox()
        let data = pngData()
        HermesImageRouting.shared.register(
            key: RemoteImageRequestFactory.routeKey(
                path: path, mtime: 3, tier: .thumb),
            config: nil,
            originalLoader: {
                box.noteOriginal()
                return data
            },
            renditionLoader: { kind in
                box.noteRendition(kind)
                return data
            })
        let pipeline = makePipeline()
        let image = try await pipeline.image(
            for: RemoteImageRequestFactory.renditionRequest(
                path: path, mtime: 3, tier: .thumb))
        XCTAssertGreaterThan(image.size.width, 0)
        XCTAssertEqual(box.renditionKinds, [])
        XCTAssertEqual(box.originalCalls, 1)
    }

    func testRenditionRouteIgnoresRenditionLoader()
        async throws {
        let path = uniquePath()
        let box = CallBox()
        let data = pngData()
        HermesImageRouting.shared.register(
            key: RemoteImageRequestFactory.routeKey(
                path: path, mtime: 3, tier: .viewer),
            config: nil,
            originalLoader: {
                box.noteOriginal()
                return data
            },
            renditionLoader: { kind in
                box.noteRendition(kind)
                return nil
            })
        let pipeline = makePipeline()
        _ = try await pipeline.image(
            for: RemoteImageRequestFactory.renditionRequest(
                path: path, mtime: 3, tier: .viewer))
        XCTAssertEqual(box.renditionKinds, [])
        XCTAssertEqual(box.originalCalls, 1)
    }

    func testOriginalRouteNeverTouchesRenditionChannel()
        async throws {
        let path = uniquePath()
        let box = CallBox()
        let data = pngData()
        HermesImageRouting.shared.register(
            key: RemoteImageRequestFactory.routeKey(
                path: path, mtime: 3, tier: .original),
            config: nil,
            originalLoader: {
                box.noteOriginal()
                return data
            },
            renditionLoader: { kind in
                box.noteRendition(kind)
                return data
            })
        let pipeline = makePipeline()
        _ = try await pipeline.image(
            for: RemoteImageRequestFactory.originalRequest(
                path: path, mtime: 3))
        XCTAssertEqual(box.originalCalls, 1)
        XCTAssertTrue(box.renditionKinds.isEmpty)
    }

    func testPosterRouteUsesPosterKindAndNoOriginal()
        async throws {
        let path = uniquePath()
        let box = CallBox()
        let data = pngData()
        HermesImageRouting.shared.register(
            key: RemoteImageRequestFactory.posterKey(
                path: path, mtime: 3),
            config: nil,
            originalLoader: {
                box.noteOriginal()
                return data
            },
            renditionLoader: { kind in
                box.noteRendition(kind)
                return data
            })
        let pipeline = makePipeline()
        _ = try await pipeline.image(
            for: RemoteImageRequestFactory.posterRequest(
                path: path, mtime: 3, pixelCap: 360))
        XCTAssertEqual(box.renditionKinds, ["poster"])
        XCTAssertEqual(box.originalCalls, 0)
    }

    func testUnregisteredRoutedPathFailsWithoutGuessing()
        async {
        let path = uniquePath()
        let pipeline = makePipeline()
        do {
            _ = try await pipeline.image(
                for: RemoteImageRequestFactory.renditionRequest(
                    path: path, mtime: 3, tier: .thumb))
            XCTFail("无登记的鉴权路由不许猜通道、必须失败")
        } catch {
            // 预期失败
        }
    }

    func testLocalDataRouteResolvesInjectedData() async throws {
        let entryID = UUID()
        let data = pngData()
        let key = RemoteImageRequestFactory.localKey(
            entryID: entryID, index: 0,
            byteCount: data.count)
        LocalImageDataRegistry.shared.register(
            key: key, data: data)
        let pipeline = makePipeline()
        let image = try await pipeline.image(
            for: RemoteImageRequestFactory.localRequest(
                entryID: entryID, index: 0,
                byteCount: data.count))
        XCTAssertGreaterThan(image.size.width, 0)
    }

    func testLocalDataRouteFailsWhenNotInjected() async {
        let pipeline = makePipeline()
        do {
            _ = try await pipeline.image(
                for: RemoteImageRequestFactory.localRequest(
                    entryID: UUID(), index: 0, byteCount: 9))
            XCTFail("未注入的本地键必须失败")
        } catch {
            // 预期失败
        }
    }
}


/// §418 门面对账：RemoteImagePipeline 换底后既有契约
/// 不变——种子内存命中直出、种子未命中不发网络、取图
/// 变体缺席时回落原图通道且同键二取走内存、预取落
/// 缓存。门面为 @MainActor，本套同隔离。
@MainActor
final class ImagePipelineFacadeSwapTests: XCTestCase {

    private func pngData() -> Data {
        Data(base64Encoded:
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwC"
            + "AAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII="
        )!
    }

    private func uniquePath() -> String {
        "/vault/facade-\(UUID().uuidString).jpg"
    }

    func testStoreMemoryThenMemoryImageAndSeedHit() async {
        let facade = RemoteImagePipeline.shared
        let path = uniquePath()
        let image = UIImage(data: pngData())!
        facade.storeMemory(
            image, path: path, mtime: 5, tier: .thumb)
        XCTAssertTrue(
            facade.memoryImage(
                path: path, mtime: 5, tier: .thumb) === image)
        let seed = await facade.seedImage(path: path, mtime: 5)
        XCTAssertTrue(seed === image)
        // 异 mtime 不命中（键含 mtime）
        XCTAssertNil(
            facade.memoryImage(path: path, mtime: 6, tier: .thumb))
    }

    func testSeedMissDoesNotFetch() async {
        let facade = RemoteImagePipeline.shared
        let seed = await facade.seedImage(
            path: uniquePath(), mtime: 1)
        XCTAssertNil(seed)
    }

    func testImageFallsBackToOriginalAndCaches() async {
        let facade = RemoteImagePipeline.shared
        let path = uniquePath()
        let data = pngData()
        var originalCalls = 0
        let loader: () async -> Data? = {
            originalCalls += 1
            return data
        }
        let first = await facade.image(
            path: path, mtime: 9, tier: .thumb,
            config: nil, originalLoader: loader)
        XCTAssertNotNil(first)
        XCTAssertEqual(originalCalls, 1)
        // 同键二取：内存命中、通道不再被调用
        let second = await facade.image(
            path: path, mtime: 9, tier: .thumb,
            config: nil, originalLoader: loader)
        XCTAssertNotNil(second)
        XCTAssertEqual(originalCalls, 1)
    }

    /// 性能对账口径存续：换底后管线整图解码仍回读
    /// ChatLagProbe（ProbeImageDecoder 包装注册表解码
    /// 器），解码计数不断链——修后同口径复测可比
    func testPipelineDecodeFeedsLagProbe() async {
        ChatLagProbe.reset()
        let facade = RemoteImagePipeline.shared
        let path = uniquePath()
        let data = pngData()
        let image = await facade.image(
            path: path, mtime: 11, tier: .thumb,
            config: nil, originalLoader: { data })
        XCTAssertNotNil(image)
        let line = ChatLagProbe.summaryLine()
        guard let marker = line.range(of: "解码 ") else {
            XCTFail("摘要行缺解码段：\(line)")
            return
        }
        var digits = ""
        for ch in line[marker.upperBound...] {
            if ch.isNumber { digits.append(ch) } else { break }
        }
        XCTAssertGreaterThanOrEqual(
            Int(digits) ?? 0, 1,
            "新管线整图解码应至少回读 1 次：\(line)")
    }

    func testPrefetchLandsInMemoryCache() async {
        let facade = RemoteImagePipeline.shared
        let path = uniquePath()
        let data = pngData()
        facade.prefetch(
            path: path, mtime: 9, tier: .viewer,
            config: nil,
            originalLoader: { data })
        var hit: UIImage?
        for _ in 0..<50 {
            if let image = facade.memoryImage(
                path: path, mtime: 9, tier: .viewer) {
                hit = image
                break
            }
            try? await Task.sleep(
                for: .milliseconds(100))
        }
        XCTAssertNotNil(hit, "预取应在限时内落内存缓存")
    }
}
