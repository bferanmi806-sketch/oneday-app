import Foundation
import Nuke

/// 全仓自定义图片 DataLoader（纯原生 Hermes 模式）：
/// 直接走 `originalLoader`（官方 `/api/files/download`），不再请求已废除的旧桥 rendition。
final class HermesImageDataLoader {
    static let shared = HermesImageDataLoader()

    private let fallback = DataLoader()

    private init() {}
}

extension HermesImageDataLoader: @unchecked Sendable {}

extension HermesImageDataLoader: DataLoading {
    func loadData(
        with request: URLRequest,
        didReceiveData: @escaping @Sendable (Data, URLResponse) -> Void,
        completion: @escaping @Sendable (Error?) -> Void
    ) -> any Cancellable {
        guard let url = request.url else {
            completion(URLError(.badURL))
            return CompletedCancellable()
        }
        if url.scheme == "localdata" {
            guard let key = RemoteImageRequestFactory.localKey(for: url),
                  let data = LocalImageDataRegistry.shared.data(for: key)
            else {
                completion(URLError(.fileDoesNotExist))
                return CompletedCancellable()
            }
            didReceiveData(data, Self.response(for: url))
            completion(nil)
            return CompletedCancellable()
        }
        if url.host == RemoteImageRequestFactory.routeHost {
            let task = Task { [self] in
                do {
                    let data = try await fetchRouted(url)
                    guard !Task.isCancelled else { return }
                    didReceiveData(data, Self.response(for: url))
                    completion(nil)
                } catch {
                    guard !Task.isCancelled else { return }
                    completion(error)
                }
            }
            return TaskCancellable(task: task)
        }
        return fallback.loadData(
            with: request,
            didReceiveData: didReceiveData,
            completion: completion
        )
    }

    private func fetchRouted(_ url: URL) async throws -> Data {
        guard let route = RemoteImageRequestFactory.route(for: url) else {
            throw URLError(.badURL)
        }
        let entry = RemoteImageRequestFactory.routeKey(for: url).flatMap {
            HermesImageRouting.shared.entry(forKey: $0)
        }
        switch route {
        case .rendition, .original:
            if let originalLoader = entry?.originalLoader,
               let data = await originalLoader() {
                return data
            }
            throw URLError(.resourceUnavailable)
        case .poster:
            if let renditionLoader = entry?.renditionLoader,
               let data = await renditionLoader("poster") {
                return data
            }
            if let originalLoader = entry?.originalLoader,
               let data = await originalLoader() {
                return data
            }
            throw URLError(.resourceUnavailable)
        }
    }

    private static func response(for url: URL) -> URLResponse {
        HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: nil, headerFields: nil
        ) ?? URLResponse(
            url: url, mimeType: nil, expectedContentLength: 0, textEncodingName: nil
        )
    }
}

private struct CompletedCancellable: Cancellable {
    func cancel() {}
}

private final class TaskCancellable: Cancellable, @unchecked Sendable {
    private let task: Task<Void, Never>

    init(task: Task<Void, Never>) {
        self.task = task
    }

    func cancel() {
        task.cancel()
    }
}
