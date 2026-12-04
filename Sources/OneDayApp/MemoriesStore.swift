import Foundation
import OneDayCore

/// 记忆条目数据中枢（纯原生 Hermes 模式）：
/// 直接通过官方 `/api/files/download` 与 `/api/files/upload` 读写工作区
/// `MEMORY.md`（长期记忆）与 `USER.md`（用户档案），不再调用已废除的
/// `/api/write-gate` 私有审批桥。
@MainActor
@Observable
final class MemoriesStore {
    enum LoadState: Equatable {
        case loading
        case notConnected(String)
        case sourceNotOpened(String)
        case failed(String)
        case ready
    }

    private(set) var loadState: LoadState = .loading
    private(set) var entries: [BridgeMemoryEntry] = []
    private(set) var details: [String: BridgeMemoryEntryDetail] = [:]
    private(set) var detailLoading: Set<String> = []
    private(set) var detailErrors: [String: String] = [:]
    private(set) var memoryGateEnabled: Bool? = true
    private(set) var proposals: [MemoryProposal] = []
    private(set) var externalPending: [WriteGateRecord] = []
    private(set) var pendingDigests: Set<String> = []
    private(set) var proposing = false
    private(set) var proposeError: String?
    private(set) var notesOnDelete: String?

    private var loadInFlight = false
    private var freshness = FreshnessGate(ttl: FreshnessGate.standardListTTL)

    func entry(id: String) -> BridgeMemoryEntry? {
        entries.first { $0.id == id }
    }

    func hasPendingOperation(_ entry: BridgeMemoryEntry) -> Bool {
        false
    }

    func groupedEntries(
        query: String
    ) -> [(target: MemoryTarget, entries: [BridgeMemoryEntry])] {
        MemoryEntryPresentation.groups(
            MemoryEntryPresentation.filtered(entries, query: query)
        )
    }

    var hasProposalRows: Bool {
        !proposals.isEmpty || !externalPending.isEmpty
    }

    // MARK: - 加载（官方 /api/files 读取 MEMORY.md 与 USER.md）

    private(set) var lastRefreshFailed = false
    private(set) var lastUpdatedAt: Date?

    func load(appState: AppState) async {
        await load(appState: appState, now: Date())
    }

    func load(appState: AppState, now: Date) async {
        await load(
            appState: appState, now: now,
            fetchEntries: { _ in
                try await self.fetchNativeEntries(appState: appState)
            }
        )
    }

    func loadIfNeeded(appState: AppState) async {
        await loadIfNeeded(appState: appState, now: Date())
    }

    func loadIfNeeded(appState: AppState, now: Date) async {
        await loadIfNeeded(appState: appState, now: now) { _ in
            try await self.fetchNativeEntries(appState: appState)
        }
    }

    func loadIfNeeded(
        appState: AppState, now: Date,
        fetchEntries: (ServerConfig) async throws -> [BridgeMemoryEntry]
    ) async {
        guard !freshness.isFresh(
            configKey: appState.config?.baseString, now: now
        ) else { return }
        await load(appState: appState, now: now, fetchEntries: fetchEntries)
    }

    func load(
        appState: AppState, now: Date,
        fetchEntries: (ServerConfig) async throws -> [BridgeMemoryEntry]
    ) async {
        guard !loadInFlight else { return }
        guard let config = appState.config else {
            loadState = .failed(L10n.string("尚未连接服务器。"))
            return
        }
        loadInFlight = true
        defer { loadInFlight = false }
        do {
            let fetched = try await fetchEntries(config)
            entries = fetched
            loadState = .ready
            lastRefreshFailed = false
            lastUpdatedAt = now
            freshness.stamp(configKey: config.baseString, now: now)
        } catch let error as WriteGateError {
            if loadState == .ready {
                lastRefreshFailed = true
                return
            }
            loadState = Self.state(for: error)
        } catch let error as HermesError {
            if loadState == .ready {
                lastRefreshFailed = true
                return
            }
            loadState = .failed(error.userMessage)
        } catch {
            if loadState == .ready {
                lastRefreshFailed = true
                return
            }
            loadState = .failed(L10n.string("记忆条目没读出来，可能是网络或服务暂时没响应"))
        }
    }

    private func fetchNativeEntries(appState: AppState) async throws -> [BridgeMemoryEntry] {
        var result: [BridgeMemoryEntry] = []
        let sources: [(path: String, target: MemoryTarget)] = [
            ("MEMORY.md", .memory),
            ("USER.md", .user),
        ]
        for source in sources {
            let text: String
            do {
                let data = try await appState.performAdmin { client, config in
                    try await client.fileData(config: config, path: source.path)
                }
                text = String(data: data, encoding: .utf8) ?? ""
            } catch let error as HermesError {
                if case .unexpectedStatus(_, let status) = error, status == 404 {
                    continue
                }
                throw error
            }
            let parsed = Self.parseMarkdownMemory(text: text, target: source.target)
            for item in parsed {
                result.append(item.entry)
                details[item.entry.id] = item.detail
            }
        }
        return result
    }

    private static func parseMarkdownMemory(
        text: String, target: MemoryTarget
    ) -> [(entry: BridgeMemoryEntry, detail: BridgeMemoryEntryDetail)] {
        var items: [(BridgeMemoryEntry, BridgeMemoryEntryDetail)] = []
        let lines = text.components(separatedBy: .newlines)
        var seen = Set<String>()
        for raw in lines {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), !trimmed.hasPrefix(">"),
                  !trimmed.hasPrefix("|"), !trimmed.hasPrefix("<!--"),
                  !trimmed.contains("（待填写"), !trimmed.hasSuffix("**："), !trimmed.hasSuffix("**:") else { continue }
            guard !MemoryEntryPresentation.isStructuralLine(trimmed) else { continue }
            var body = trimmed
            if body.hasPrefix("- ") || body.hasPrefix("* ") {
                body = String(body.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            }
            guard !body.isEmpty,
                  !MemoryEntryPresentation.isStructuralLine(body) else { continue }
            let cleaned = MemoryEntryPresentation.cleanedPlainText(body)
            guard !cleaned.isEmpty else { continue }
            let digest = MemoryDigest.sha256Hex(body)
            let id = MemoryDigest.entryID(forContent: body)
            guard seen.insert(id).inserted else { continue }
            let title = cleaned
            let summary = cleaned.count > 120
                ? String(cleaned.prefix(120)) + "…"
                : cleaned
            let entry = BridgeMemoryEntry(
                id: id,
                targetRaw: target.rawValue,
                title: title,
                summary: summary,
                updatedAt: 0,
                digest: digest
            )
            let detail = BridgeMemoryEntryDetail(
                id: id,
                targetRaw: target.rawValue,
                title: title,
                summary: summary,
                updatedAt: 0,
                digest: digest,
                content: body
            )
            items.append((entry, detail))
        }
        return items
    }

    static func note(for status: MemoryProposalStatus) -> String? {
        switch status {
        case .pending: return L10n.string("正在写入工作区记忆文件…")
        case .landed: return nil
        case .approvedUnconfirmed: return L10n.string("已写入，请下拉刷新核对。")
        case .rejected: return L10n.string("写入被拒绝，记忆保持原样。")
        case .unresolved: return L10n.string("写入状态未确认。")
        }
    }

    static func state(for error: WriteGateError) -> LoadState {
        switch error {
        case .noKey: return .notConnected(L10n.string("尚未连接服务器。"))
        case .unauthorized: return .notConnected(L10n.string("服务器拒绝了这次登录。"))
        case .bridgeMissing: return .sourceNotOpened(L10n.string("工作区暂无记忆文件。"))
        case .recordGone: return .failed(L10n.string("这条记忆已经不在了，请刷新后重试。"))
        case .conflict: return .failed(L10n.string("内容已经变化，请刷新后重试。"))
        case .failed(let message): return .failed(message)
        }
    }

    static func message(for error: WriteGateError) -> String {
        switch error {
        case .noKey: return L10n.string("还没连上你的服务。")
        case .unauthorized: return L10n.string("服务器拒绝了这次登录。")
        case .bridgeMissing: return L10n.string("工作区暂无记忆文件。")
        case .recordGone: return L10n.string("这条记忆已经不在了。")
        case .conflict: return L10n.string("内容已经变化，请刷新后重试。")
        case .failed(let message): return message
        }
    }

    // MARK: - 详情

    func loadDetail(appState: AppState, id: String) async {
        if details[id] != nil { return }
        if let match = entry(id: id) {
            details[id] = BridgeMemoryEntryDetail(
                id: match.id,
                targetRaw: match.targetRaw,
                title: match.title,
                summary: match.summary,
                updatedAt: match.updatedAt,
                digest: match.digest,
                content: match.summary
            )
        }
    }

    // MARK: - 原生读写工作区 MEMORY.md / USER.md

    func clearProposeError() {
        proposeError = nil
    }

    private func filePath(for target: MemoryTarget) -> String {
        target == .user ? "USER.md" : "MEMORY.md"
    }

    private func writeTargetFile(
        appState: AppState, target: MemoryTarget, content: String
    ) async throws {
        let path = filePath(for: target)
        let base64 = Data(content.utf8).base64EncodedString()
        let dataURL = "data:text/markdown;base64,\(base64)"
        try await appState.performAdmin { client, config in
            try await client.uploadFile(
                config: config, path: path, dataURL: dataURL, overwrite: true
            )
        }
    }

    func proposeCreate(
        appState: AppState, target: MemoryTarget, content: String
    ) async -> Bool {
        guard !proposing else { return false }
        if let problem = MemoryProposalValidation.problem(
            operation: .create, content: content
        ) {
            proposeError = problem
            return false
        }
        proposing = true
        proposeError = nil
        defer { proposing = false }
        do {
            let path = filePath(for: target)
            let existing: String
            if let data = try? await appState.performAdmin({ client, config in
                try await client.fileData(config: config, path: path)
            }), let text = String(data: data, encoding: .utf8) {
                existing = text
            } else {
                existing = target == .user ? "# USER\n\n" : "# MEMORY\n\n"
            }
            let clean = content.trimmingCharacters(in: .whitespacesAndNewlines)
            let sep = existing.hasSuffix("\n") ? "" : "\n"
            let updated = existing + sep + "- \(clean)\n"
            try await writeTargetFile(appState: appState, target: target, content: updated)
            await load(appState: appState)
            return true
        } catch {
            proposeError = (error as? HermesError)?.userMessage ?? L10n.string("写入记忆失败，请稍后再试。")
            return false
        }
    }

    func proposeUpdate(
        appState: AppState, entry: BridgeMemoryEntry,
        currentContent: String, newContent: String
    ) async -> Bool {
        guard !proposing else { return false }
        if let problem = MemoryProposalValidation.problem(
            operation: .update, content: newContent,
            originalContent: currentContent
        ) {
            proposeError = problem
            return false
        }
        proposing = true
        proposeError = nil
        defer { proposing = false }
        do {
            let path = filePath(for: entry.target)
            guard let data = try? await appState.performAdmin({ client, config in
                try await client.fileData(config: config, path: path)
            }), let text = String(data: data, encoding: .utf8) else {
                proposeError = L10n.string("读取原记忆文件失败。")
                return false
            }
            let cleanOld = currentContent.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanNew = newContent.trimmingCharacters(in: .whitespacesAndNewlines)
            let updated = text.replacingOccurrences(of: cleanOld, with: cleanNew)
            try await writeTargetFile(appState: appState, target: entry.target, content: updated)
            await load(appState: appState)
            return true
        } catch {
            proposeError = (error as? HermesError)?.userMessage ?? L10n.string("更新记忆失败，请稍后再试。")
            return false
        }
    }

    func proposeDelete(
        appState: AppState, entry: BridgeMemoryEntry
    ) async -> Bool {
        guard !proposing else { return false }
        proposing = true
        proposeError = nil
        defer { proposing = false }
        do {
            let path = filePath(for: entry.target)
            guard let data = try? await appState.performAdmin({ client, config in
                try await client.fileData(config: config, path: path)
            }), let text = String(data: data, encoding: .utf8) else {
                notesOnDelete = L10n.string("读取原记忆文件失败。")
                return false
            }
            let targetContent = (details[entry.id]?.content ?? entry.summary)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let remaining = text.components(separatedBy: .newlines).filter { line in
                let stripped = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "^[-*]\\s+", with: "", options: .regularExpression)
                return stripped != targetContent
            }.joined(separator: "\n")
            try await writeTargetFile(appState: appState, target: entry.target, content: remaining)
            await load(appState: appState)
            return true
        } catch {
            notesOnDelete = (error as? HermesError)?.userMessage ?? L10n.string("删除记忆失败，请稍后再试。")
            return false
        }
    }

    func clearDeleteNote() {
        notesOnDelete = nil
    }
}
