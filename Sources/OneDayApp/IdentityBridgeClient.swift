import CryptoKit
import Foundation
import OneDayCore

/// 身份与头像同步错误（纯原生工作区文件模式）
enum IdentityBridgeError: Error, Sendable, Equatable {
    case noKey
    case unauthorized
    case bridgeMissing
    case failed(String)
}

/// 头像仓状态（跨 iPhone / Mac 同步，持久化于 Hermes 原生工作区 `oneday/avatar_state.json`）
struct IdentityAvatarState: Codable, Sendable {
    struct Item: Codable, Sendable {
        let id: String
        let kind: String
        let presetId: String?
        let contentType: String?
        let bytes: Int?
        let sha256: String?
        var current: Bool
        let createdAt: Double?
        let source: String?

        var createdAtDate: Date? {
            createdAt.map { Date(timeIntervalSince1970: $0) }
        }
    }

    var currentId: String?
    var items: [Item]
    var currentUpdatedAt: Double?
    var currentSource: String?

    var currentItem: Item? {
        items.first(where: { $0.id == currentId })
            ?? items.first(where: { $0.current })
    }

    mutating func select(_ item: Item) {
        var selected = item
        selected.current = true
        var seen = Set([item.id])
        let history = items.filter { seen.insert($0.id).inserted }.prefix(19)
        items = [selected] + history.map { previous in
            var inactive = previous
            inactive.current = false
            return inactive
        }
        currentId = item.id
        currentUpdatedAt = item.createdAt
        currentSource = item.source
    }

    var currentUpdatedAtDate: Date? {
        if let currentUpdatedAt {
            return Date(timeIntervalSince1970: currentUpdatedAt)
        }
        return currentItem?.createdAtDate
    }
}

/// 纯原生 Hermes 身份与头像同步客户端（零 `/api/identity-bridge` 404）：
/// 直接通过官方原生 `/api/files` 读写工作区 `oneday/avatar_state.json` 与 `oneday/avatars/<id>.jpg`，
/// 实现多端头像与预置身份的零伴生桥同步。
final class IdentityBridgeClient: @unchecked Sendable {
    private let hermes: HermesClient

    private static let stateRelativePath = "oneday/avatar_state.json"
    private static let avatarDirRelativePath = "oneday/avatars"

    init(hermes: HermesClient = HermesClient()) {
        self.hermes = hermes
    }

    private func workspaceRoot(config: ServerConfig) async throws -> String {
        do {
            return try await HermesWorkspaceRoot.resolve(using: hermes, config: config)
        } catch let err as HermesError {
            throw mapError(err)
        } catch {
            throw IdentityBridgeError.failed(error.localizedDescription)
        }
    }

    private func fullPath(root: String, relative: String) -> String {
        let clean = relative.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return root.isEmpty ? clean : "\(root)/\(clean)"
    }

    private func mapError(_ error: HermesError) -> IdentityBridgeError {
        switch error {
        case .apiKeyRejected, .sessionExpired:
            return .unauthorized
        default:
            return .failed(error.userMessage)
        }
    }

    func avatarState(config: ServerConfig) async throws -> IdentityAvatarState {
        let root = try await workspaceRoot(config: config)
        let path = fullPath(root: root, relative: Self.stateRelativePath)
        let data = try await hermes.fileData(config: config, path: path, revalidate: true)
        return try JSONDecoder().decode(IdentityAvatarState.self, from: data)
    }

    private func stateForWriting(config: ServerConfig) async throws -> IdentityAvatarState {
        do {
            return try await avatarState(config: config)
        } catch HermesError.unexpectedStatus(_, 404) {
            return IdentityAvatarState(currentId: nil, items: [], currentUpdatedAt: nil, currentSource: nil)
        }
    }

    func avatarImage(config: ServerConfig, id: String) async throws -> Data {
        let root = try await workspaceRoot(config: config)
        let path = fullPath(root: root, relative: "\(Self.avatarDirRelativePath)/\(id).jpg")
        do {
            return try await hermes.fileData(config: config, path: path, revalidate: true)
        } catch let err as HermesError {
            throw mapError(err)
        } catch {
            throw IdentityBridgeError.failed(error.localizedDescription)
        }
    }

    func addAvatarPreset(
        config: ServerConfig, presetID: String
    ) async throws -> IdentityAvatarState {
        var state = try await stateForWriting(config: config)
        if let current = state.currentItem, current.kind == "preset", current.presetId == presetID {
            return state
        }
        let now = Date().timeIntervalSince1970
        let newID = "preset-\(presetID)-\(Int(now * 1000))"
        let item = IdentityAvatarState.Item(
            id: newID,
            kind: "preset",
            presetId: presetID,
            contentType: nil,
            bytes: nil,
            sha256: nil,
            current: true,
            createdAt: now,
            source: "app-user"
        )
        state.select(item)
        try await saveState(config: config, state: state)
        return state
    }

    func addAvatarImage(
        config: ServerConfig, imageData: Data
    ) async throws -> IdentityAvatarState {
        let root = try await workspaceRoot(config: config)
        let now = Date().timeIntervalSince1970
        let digest = SHA256.hash(data: imageData)
        let shaHex = digest.compactMap { String(format: "%02x", $0) }.joined()
        let newID = "img-\(shaHex.prefix(12))"

        let imgPath = fullPath(root: root, relative: "\(Self.avatarDirRelativePath)/\(newID).jpg")
        let dataURL = "data:image/jpeg;base64,\(imageData.base64EncodedString())"
        do {
            try await hermes.uploadFile(
                config: config, path: imgPath, dataURL: dataURL, overwrite: true
            )
        } catch let err as HermesError {
            throw mapError(err)
        }

        var state = try await stateForWriting(config: config)
        if let current = state.currentItem, current.id == newID, current.sha256 == shaHex {
            return state
        }
        let item = IdentityAvatarState.Item(
            id: newID,
            kind: "image",
            presetId: nil,
            contentType: "image/jpeg",
            bytes: imageData.count,
            sha256: shaHex,
            current: true,
            createdAt: now,
            source: "app-user"
        )
        state.select(item)
        try await saveState(config: config, state: state)
        return state
    }

    private func saveState(
        config: ServerConfig, state: IdentityAvatarState
    ) async throws {
        let root = try await workspaceRoot(config: config)
        let path = fullPath(root: root, relative: Self.stateRelativePath)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(state)
        let dataURL = "data:application/json;base64,\(data.base64EncodedString())"
        do {
            try await hermes.uploadFile(
                config: config, path: path, dataURL: dataURL, overwrite: true
            )
        } catch let err as HermesError {
            throw mapError(err)
        }
    }
}
