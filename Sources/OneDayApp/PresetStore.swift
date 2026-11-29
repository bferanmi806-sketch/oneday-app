import Foundation
import OneDayCore

/// 预设本地存储：预设定义完全保存在 App 本地 UserDefaults JSON 文档中，
/// 不再请求已废除的旧伴生桥 `/api/oneday-bridge/meta/model-combos`。
@MainActor
@Observable
final class PresetStore {
    private(set) var document: ModelComboDocument
    private(set) var migrated: Bool
    private(set) var migrationReport: String?

    private let defaults: UserDefaults

    private enum Key {
        static let document = "presets.document"
        static let migrated = "presets.migrated"
        static let migrationReport = "presets.migrationReport"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        migrated = true
        migrationReport = defaults.string(forKey: Key.migrationReport)
        if let data = defaults.data(forKey: Key.document),
           let decoded = try? JSONDecoder().decode(
               ModelComboDocument.self, from: data
           ) {
            document = decoded
        } else {
            document = .empty
        }
    }

    func replace(_ document: ModelComboDocument) {
        self.document = document
        if let data = try? JSONEncoder().encode(document) {
            defaults.set(data, forKey: Key.document)
        }
    }

    func completeMigration(
        _ document: ModelComboDocument, report: String
    ) {
        replace(document)
        migrated = true
        migrationReport = report
        defaults.set(true, forKey: Key.migrated)
        defaults.set(report, forKey: Key.migrationReport)
    }
}

/// 纯原生模式占位实现：旧伴生桥已废除，不再发起网络请求。
final class LegacyComboReader: @unchecked Sendable {
    init() {}

    func loadDocument(
        config: ServerConfig
    ) async throws -> ModelComboDocument {
        throw OneDayBridgeError.bridgeMissing
    }
}
