import Foundation
import OneDayCore

/// Hermes `/api/files` 的 `locked_root` 常锁在数据根（如 `/opt/data`），
/// 而 cron / 技能包实际读写的是其下的 `workspace/`（`briefings/`、`ideas/`、`goals/`）。
/// App 若只认 locked_root，会读到空模板或「Path not found」，动态/点子页一直空白。
enum HermesWorkspaceRoot {
    private static let markers: Set<String> = [
        "ideas",
        "goals",
        "briefings",
        "AGENTS.md",
        "MEMORY.md",
        "PROACTIVE_PREFERENCES.md",
    ]

    static func dataRoot(from listing: FilesListing) -> String {
        let raw = (listing.lockedRoot ?? listing.root ?? listing.path)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return raw.isEmpty ? "" : "/\(raw)"
    }

    /// 若 `<dataRoot>/workspace` 看起来像智能体工作区，优先返回它。
    static func resolve(dataRootListing: FilesListing, workspaceListing: FilesListing?) -> String {
        let dataRoot = Self.dataRoot(from: dataRootListing)
        guard let workspaceListing else { return dataRoot }
        let names = Set(workspaceListing.entries.map(\.name))
        guard !markers.isDisjoint(with: names) else { return dataRoot }
        let path = workspaceListing.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return path.isEmpty ? dataRoot : "/\(path)"
    }

    static func resolve(using hermes: HermesClientProtocol, config: ServerConfig, requireVerifiedRoot: Bool = false) async throws -> String {
        let listing = try await hermes.files(config: config, path: nil)
        let dataRoot = dataRoot(from: listing)
        guard !dataRoot.isEmpty else { return "" }
        let candidate = "\(dataRoot)/workspace"
        let workspaceListing: FilesListing?
        do { workspaceListing = try await hermes.files(config: config, path: candidate) }
        catch HermesError.unexpectedStatus(_, 404) { workspaceListing = nil }
        catch {
            if requireVerifiedRoot { throw error }
            workspaceListing = nil
        }
        return resolve(dataRootListing: listing, workspaceListing: workspaceListing)
    }
}
