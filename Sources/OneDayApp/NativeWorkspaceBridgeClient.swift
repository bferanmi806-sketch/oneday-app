import Foundation
import OneDayCore

/// 纯原生 Hermes 工作区适配层（实现 OneDayBridgeClientProtocol，零服务端补丁）：
/// 直接通过官方原生 `/api/files`、`fileData`、`uploadFile` 读写工作区标准 Markdown 文件，
/// 让原版大厂级「动态 / 点子 / 目标」UI 100% 运行在官方原生 Hermes 上，并与中文技能包双向互通：
/// - 动态早报：`briefings/*.md`（只读渲染）+ `PROACTIVE_PREFERENCES.md`（简报偏好读写）
/// - 点子仓：`ideas/INBOX.md`（Markdown 清单双向解析与写回）
/// - 目标仓：`goals/INDEX.md`（Markdown 表格双向解析与写回）+ `goals/<id>.md`（进展条目）
final class NativeWorkspaceBridgeClient: OneDayBridgeClientProtocol, @unchecked Sendable {
    private let hermes: HermesClient

    init(hermes: HermesClient = HermesClient()) {
        self.hermes = hermes
    }

    // MARK: - 公共工作区读写工具

    private func workspaceRoot(config: ServerConfig) async throws -> String {
        do {
            return try await HermesWorkspaceRoot.resolve(using: hermes, config: config)
        } catch let err as HermesError {
            throw mapError(err)
        } catch {
            throw OneDayBridgeError.failed(error.localizedDescription)
        }
    }

    private func fullPath(root: String, relative: String) -> String {
        let clean = relative.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return root.isEmpty ? clean : "\(root)/\(clean)"
    }

    private func readText(config: ServerConfig, path: String) async -> String? {
        guard let data = try? await hermes.fileData(config: config, path: path) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    /// 文件读三态（路径甲修复，2026-12-02）：旧 readText
    /// 以 try? 把超时／断网／404 全收敛成 nil，集合读
    /// 拿 nil 当「文件不存在＝空」回成功——弱网下三面
    /// 被假空整表覆写、空态还误判「从未生产」。集合
    /// 读一律走本口分清三态：服务端明确 404 才是真
    /// 不存在，其余失败必须抛错给 Store 保旧内容
    private enum WorkspaceTextRead {
        case found(String)
        /// 服务端明确回 404：文件真不存在
        case missing
        /// 网络／超时／其它状态码：读失败
        case failed
    }

    private func readTextOutcome(
        config: ServerConfig, path: String
    ) async -> WorkspaceTextRead {
        do {
            let data = try await hermes.fileData(
                config: config, path: path
            )
            guard let text = String(data: data, encoding: .utf8) else { return .failed }
            return .found(text)
        } catch let error as HermesError {
            if case .unexpectedStatus(_, let status) = error,
               status == 404 {
                return .missing
            }
            return .failed
        } catch {
            return .failed
        }
    }

    private func writeText(config: ServerConfig, relativePath: String, content: String) async throws {
        let root = try await workspaceRoot(config: config)
        let path = fullPath(root: root, relative: relativePath)
        let data = Data(content.utf8)
        let base64 = data.base64EncodedString()
        let dataURL = "data:text/markdown;base64,\(base64)"
        do {
            try await hermes.uploadFile(
                config: config,
                path: path,
                dataURL: dataURL,
                overwrite: true
            )
        } catch let err as HermesError {
            throw mapError(err)
        } catch {
            throw OneDayBridgeError.failed(error.localizedDescription)
        }
    }

    private func mapError(_ error: HermesError) -> OneDayBridgeError {
        switch error {
        case .apiKeyRejected, .sessionExpired:
            return .unauthorized
        default:
            return .failed(error.userMessage)
        }
    }

    private static func todayString() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }

    // MARK: - 动态（briefings/*.md + PROACTIVE_PREFERENCES.md）

    func feedPosts(config: ServerConfig) async throws -> [BridgeFeedPost] {
        // 口味待发箱搭车补投：进动态面/下拉刷新先把积压
        // 信号投一轮（fire-and-forget，不拖读路径、不污染
        // 其成败）；投递环本体见 flushTasteSignalOutbox
        Task { await flushTasteSignalOutbox(config: config) }
        let root = try await workspaceRoot(config: config)
        let dir = fullPath(root: root, relative: "briefings")
        // 路径甲：目录列表读失败必须抛错（Store 据此
        // 保旧内容）；只有服务端明确 404（目录真不存
        // 在）才算真空。旧口径 try? 吞错回 [] 是弱网
        // 假空覆写的源头
        let listing: FilesListing
        do {
            listing = try await hermes.files(
                config: config, path: dir
            )
        } catch let error as HermesError {
            if case .unexpectedStatus(_, let status) = error,
               status == 404 {
                return []
            }
            throw mapError(error)
        } catch {
            throw OneDayBridgeError.failed(
                error.localizedDescription
            )
        }
        let mdFiles = listing.entries
            .filter { !$0.isDirectory && $0.name.lowercased().hasSuffix(".md") }
            .sorted { ($0.mtime ?? 0) > ($1.mtime ?? 0) }
            .prefix(30)

        var posts: [BridgeFeedPost] = []
        for entry in mdFiles {
            // 逐文件三态：列表后被删（404）跳过；读失
            // 败整轮抛错——不许拿半份名单冒充全量
            // （Store 会保留旧内容＋标新鲜度）
            let text: String
            switch await readTextOutcome(
                config: config, path: entry.path
            ) {
            case .found(let content):
                text = content
            case .missing:
                continue
            case .failed:
                throw OneDayBridgeError.failed(
                    L10n.string("动态没读出来，可能是网络或服务暂时没响应")
                )
            }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let lines = trimmed.components(separatedBy: .newlines)
            let fileTitle = lines.first(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("#") })?
                .trimmingCharacters(in: CharacterSet(charactersIn: "# \t"))
                ?? (entry.name as NSString).deletingPathExtension
            let ts = entry.mtime ?? Date().timeIntervalSince1970
            let frontmatterCategory = Self.extractBriefingFrontmatterCategory(trimmed)
            // 大厂口径：一天一份早报拆成「一条一个」短帖，全文完整显示、不截断、不重复标题、卡面剥离链接行
            let items = Self.splitBriefingItems(
                markdown: trimmed, fallbackTitle: fileTitle
            )
            for (index, item) in items.enumerated() {
                let id = items.count == 1
                    ? entry.path
                    : "\(entry.path)#\(index)"
                // 按条目 id 读取已读/点赞态（ScopedUserDefaults 按服务器隔离）
                let itemRead = ScopedUserDefaults.shared.double(forKey: "native.feed.read.\(id)")
                let legacyRead = items.count == 1 ? ScopedUserDefaults.shared.double(forKey: "native.feed.read.\(entry.path)") : 0
                let readMark = itemRead > 0 ? itemRead : legacyRead
                let itemLiked = ScopedUserDefaults.shared.double(forKey: "native.feed.liked.\(id)")
                let legacyLiked = items.count == 1 ? ScopedUserDefaults.shared.double(forKey: "native.feed.liked.\(entry.path)") : 0
                let likedMark = itemLiked > 0 ? itemLiked : legacyLiked
                let resolvedCategory = item.category ?? frontmatterCategory ?? "每日早报"
                posts.append(BridgeFeedPost(
                    id: id,
                    kind: .morning,
                    title: item.title,
                    body: item.body,
                    refs: [],
                    links: item.links,
                    why: "来自 Hermes 原生工作区 briefings/\(entry.name)",
                    images: item.images,
                    sourceCard: nil,
                    direction: resolvedCategory,
                    createdAt: ts - Double(items.count - index) * 0.001,
                    expiresAt: nil,
                    readAt: readMark > 0 ? readMark : nil,
                    emoji: item.images.isEmpty ? "🌅" : "🖼️",
                    likedAt: likedMark > 0 ? likedMark : nil,
                    category: resolvedCategory,
                    usefulness: nil,
                    eventKind: nil
                ))
            }
        }
        return posts
    }

    func feedGeneration(config: ServerConfig) async throws -> BridgeFeedGeneration {
        // S2 账面诚实化：上次生成只认 briefings/ 里最新
        // 文件的真实 mtime；没有文件就没有账面（nil），
        // 不再拿当前时刻冒充刚生成过
        let root = try await workspaceRoot(config: config)
        let dir = fullPath(root: root, relative: "briefings")
        // 路径甲：账面同口径——列表读失败抛错（Store
        // try? 降级保留旧账面）；404（目录真不存在）
        // 才回「没有账面」。旧 try? 吞错会把失败冒充
        // 「从未生产」、覆写掉已拉到的真账面
        let listing: FilesListing?
        do {
            listing = try await hermes.files(
                config: config, path: dir
            )
        } catch let error as HermesError {
            if case .unexpectedStatus(_, let status) = error,
               status == 404 {
                listing = nil
            } else {
                throw mapError(error)
            }
        } catch {
            throw OneDayBridgeError.failed(
                error.localizedDescription
            )
        }
        let lastRunAt = listing?.entries
            .filter { !$0.isDirectory && $0.name.lowercased().hasSuffix(".md") }
            .compactMap { $0.mtime }
            .max()
        return BridgeFeedGeneration(
            assembly: BridgeFeedAssembly(
                date: Self.todayString(),
                digestPostId: nil,
                eventsToday: 0,
                lastAssemblyAt: lastRunAt,
                kanbanNote: nil,
                approvalTotal: nil,
                approvalsNote: nil
            ),
            morning: BridgeGenerationInfo(
                lastRunAt: lastRunAt,
                nextRunAt: nil,
                running: false,
                history: []
            ),
            research: nil,
            unread: 0
        )
    }

    func feedBrief(config: ServerConfig) async throws -> BridgeBriefDoc {
        let root = try await workspaceRoot(config: config)
        let path = fullPath(root: root, relative: "FEED_BRIEF.md")
        // 路径甲：读失败抛错（loadBrief 据此保留存量
        // 全文）；只有文件真不存在（404）才是空简报。
        // 旧 ?? "" 会把弱网失败冒充空简报整替编辑器
        // 存量
        let content: String
        switch await readTextOutcome(
            config: config, path: path
        ) {
        case .found(let text):
            content = text
        case .missing:
            let legacy = fullPath(root: root, relative: "PROACTIVE_PREFERENCES.md")
            switch await readTextOutcome(config: config, path: legacy) {
            case .found(let text): content = Self.legacyFeedTopics(text)
            case .missing: content = ""
            case .failed: throw OneDayBridgeError.failed("旧版关注主题未能读取，请稍后重试。")
            }
        case .failed:
            throw OneDayBridgeError.failed(
                L10n.string("简报没读出来，可能是网络或服务暂时没响应")
            )
        }
        return BridgeBriefDoc(
            brief: content,
            interest: content,
            briefUpdatedAt: Date().timeIntervalSince1970,
            interestUpdatedAt: Date().timeIntervalSince1970,
            expanding: false,
            expandError: nil,
            expandStarted: false,
            text: content,
            polished: false,
            polishStateRaw: "idle"
        )
    }

    static func legacyFeedTopics(_ text: String) -> String {
        // Freeform legacy briefs and generated templates both exist. Only
        // expose recognisable content sections from mixed policy documents.
        let lines = text.components(separatedBy: .newlines)
        guard lines.contains(where: { $0.hasPrefix("## ") }) else { return text }
        var include = false
        var topics: [String] = []
        for line in lines {
            if line.hasPrefix("## ") {
                include = ["关注的主题", "关注主题", "禁忌与过滤", "输出与沟通风格"].contains(where: line.contains)
            }
            if include { topics.append(line) }
        }
        return topics.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func generateFeed(config: ServerConfig) async throws {
        try await triggerScheduledGeneration(.feed, config: config)
    }

    private func triggerScheduledGeneration(_ kind: ProactiveFeatureKind, config: ServerConfig) async throws {
        do {
            let jobs = try await hermes.cronJobs(config: config)
            guard let job = kind.scheduledJob(in: jobs) else {
                throw OneDayBridgeError.failed("未找到唯一的「\(kind.title)」计划，请在主动提醒中检查。")
            }
            try await hermes.triggerCronJob(config: config, id: job.id)
        } catch let error as HermesError {
            throw mapError(error)
        }
    }

    func saveFeedText(config: ServerConfig, text: String) async throws -> BridgeBriefDoc {
        try await writeText(config: config, relativePath: "FEED_BRIEF.md", content: text)
        return BridgeBriefDoc(
            brief: text,
            interest: text,
            briefUpdatedAt: Date().timeIntervalSince1970,
            interestUpdatedAt: Date().timeIntervalSince1970,
            expanding: false,
            expandError: nil,
            expandStarted: false,
            text: text,
            polished: false,
            polishStateRaw: "done"
        )
    }

    func markFeedPostRead(config: ServerConfig, id: String) async throws -> BridgeFeedPost {
        let now = Date().timeIntervalSince1970
        ScopedUserDefaults.shared.set(now, forKey: "native.feed.read.\(id)")
        let all = try await feedPosts(config: config)
        if let hit = all.first(where: { $0.id == id }) {
            return hit.markedRead(at: now)
        }
        return BridgeFeedPost(id: id, kind: .morning, title: "", body: "", createdAt: now, readAt: now)
    }

    func setFeedPostLiked(config: ServerConfig, id: String, liked: Bool) async throws -> BridgeFeedPost {
        let now = Date().timeIntervalSince1970
        if liked {
            ScopedUserDefaults.shared.set(now, forKey: "native.feed.liked.\(id)")
        } else {
            ScopedUserDefaults.shared.removeObject(forKey: "native.feed.liked.\(id)")
        }
        let all = try await feedPosts(config: config)
        let hit = all.first(where: { $0.id == id })
        // C4 口味回路：点赞/取消同步落工作区口味账 taste/signals.md
        // （生成技能每轮先读）；信号先入待发箱再投递（2026-12-02
        // 可靠性治理），投递失败留箱重试、不挡点赞主流程、不静默丢
        await appendTasteSignal(
            config: config, action: liked ? "点赞" : "取消点赞",
            post: hit, fallbackID: id, note: nil
        )
        if let hit {
            return hit.withLikedAt(liked ? now : nil)
        }
        return BridgeFeedPost(id: id, kind: .morning, title: "", body: "", createdAt: now, likedAt: liked ? now : nil)
    }

    // MARK: - 口味回路（C4：taste/signals.md）

    /// 口味账路径（工作区相对路径）：点赞/取消/讨论的落账处，
    /// 生成技能（简报＋点子）每轮开头先读它调整选题
    private static let tasteSignalsPath = "taste/signals.md"

    /// 追加一条口味信号，一行一条、人可读：
    /// `- [YYYY-MM-DD HH:mm] <动作> ｜ 主题：<主题> ｜ 帖子：<标题> ｜ 出处：<简报文件>[ ｜ 用户原话：<note>]`
    /// 可靠性口径（2026-12-02，审计 7c 治理）：信号先落本地
    /// 待发箱（TasteSignalOutboxStore）再触发投递，呈现照旧
    /// 乐观；投递失败留箱重试、绝不静默丢——旧形态整文件
    /// 读-改-写末端 try? 吞错，点赞看着成功、信号可能从未
    /// 落账（假成功）。本函数只渲染＋入箱＋即投，永不抛错、
    /// 不挡点赞主流程
    private func appendTasteSignal(
        config: ServerConfig,
        action: String,
        post: BridgeFeedPost?,
        fallbackID: String,
        note: String?
    ) async {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        f.locale = Locale(identifier: "en_US_POSIX")
        let stamp = f.string(from: Date())
        let topic = post?.category ?? post?.direction ?? "每日早报"
        let title = post?.title ?? ""
        let source = fallbackID.components(separatedBy: "#").first ?? fallbackID
        var line = "- [\(stamp)] \(action) ｜ 主题：\(topic) ｜ 帖子：\(title) ｜ 出处：\(source)"
        if let note, !note.isEmpty {
            line += " ｜ 用户原话：\(note)"
        }
        TasteSignalOutboxStore.shared.enqueue(TasteSignalEntry(
            id: UUID().uuidString,
            serverKey: config.baseString,
            line: line,
            createdAt: Date().timeIntervalSince1970
        ))
        await flushTasteSignalOutbox(config: config)
    }

    /// 待发箱投递（全局协调器串行化，永不抛错）：触发点＝
    /// 入箱即投、进动态面（feedPosts 搭车）、回前台/冷启
    /// （AppState.flushTasteSignalOutboxIfNeeded）。投递按
    /// 信号 id 在文件内去重（标记收敛），写失败留箱等下个
    /// 触发点，失败只进诊断留痕、不弹窗
    func flushTasteSignalOutbox(config: ServerConfig) async {
        await TasteSignalFlushCoordinator.shared.requestFlush {
            await TasteSignalDelivery.drain(
                store: TasteSignalOutboxStore.shared,
                serverKey: config.baseString,
                read: {
                    try await self.readTasteSignalsFile(config: config)
                },
                write: { content in
                    try await self.writeText(
                        config: config,
                        relativePath: Self.tasteSignalsPath,
                        content: content
                    )
                }
            )
        }
    }

    /// 投递专用读：404 → nil（文件确不存在，投递环据此从
    /// 表头新建）；其余失败一律抛错——读失败绝不当空文件
    /// 处理，否则写回会盖掉账上已有信号（与缓存审计路径
    /// 甲同戒）。与 readText 的吞错口径分开，只供投递环用
    private func readTasteSignalsFile(
        config: ServerConfig
    ) async throws -> String? {
        let root = try await workspaceRoot(config: config)
        let path = fullPath(root: root, relative: Self.tasteSignalsPath)
        do {
            let data = try await hermes.fileData(config: config, path: path)
            return String(data: data, encoding: .utf8) ?? ""
        } catch let err as HermesError {
            if case .unexpectedStatus(_, let status) = err, status == 404 {
                return nil
            }
            throw mapError(err)
        } catch {
            throw OneDayBridgeError.failed(error.localizedDescription)
        }
    }

    /// 讨论信号（C4 写端）：老桥走 POST /feed/{id}/signal，
    /// 纯原生下改落工作区口味账，与点赞同账同口径
    func sendFeedDiscussSignal(
        config: ServerConfig, id: String, note: String?
    ) async throws {
        let all = try await feedPosts(config: config)
        let hit = all.first(where: { $0.id == id })
        await appendTasteSignal(
            config: config, action: "讨论",
            post: hit, fallbackID: id, note: note
        )
    }

    // MARK: - 点子标记格式单源（render 写／parse 读共用）

    /// 分节标题＝状态的唯一承载（点子落在哪一节＝
    /// 什么状态）：render 按此拼文件，parse 先按此
    /// 精确对位，外来文件（技能包手写节名）再回落
    /// 既有子串启发
    private static let pendingSectionTitle = "## 待评估灵感"
    private static let adoptedSectionTitle = "## 已转为调研或目标"
    private static let dismissedSectionTitle = "## 已归档 / 暂不推进"
    /// 「已转」标记键段：taskId 是「已转任务」的服务
    /// 端真源（BridgeIdea.taskId 契约），此前 render
    /// 不写、parse 不读——转任务回读拿到的 taskId 恒
    /// 为 nil、「已转」标记回写后没确认上每次必亮
    /// （2026-12-02 修复：与「形态：」同式的键段扩展，
    /// 老解析器只会把它当说明文本、无害）
    private static let taskSegmentPrefix = "任务："

    // MARK: - 点子（ideas/INBOX.md 双向解析与写回）

    func ideas(config: ServerConfig) async throws -> [BridgeIdea] {
        let root = try await workspaceRoot(config: config)
        let path = fullPath(root: root, relative: "ideas/INBOX.md")
        // 路径甲：读失败抛错、404 才回真空（见
        // readTextOutcome 口径）
        switch await readTextOutcome(
            config: config, path: path
        ) {
        case .found(let content):
            return Self.parseIdeasMarkdown(content)
        case .missing:
            return []
        case .failed:
            throw OneDayBridgeError.failed(
                L10n.string("点子没读出来，可能是网络或服务暂时没响应")
            )
        }
    }

    func generateIdeas(config: ServerConfig) async throws {
        try await triggerScheduledGeneration(.ideas, config: config)
    }

    func createIdea(
        config: ServerConfig, request body: BridgeIdeaCreateRequest
    ) async throws -> BridgeIdea {
        var list = try await ideas(config: config)
        let now = Date().timeIntervalSince1970
        let id = "idea-\(Int(now * 1000))"
        let category = body.category ?? "efficiency"
        let created = BridgeIdea(
            id: id,
            title: body.title,
            detail: body.detail ?? "",
            goalId: body.goalId,
            createdAt: now,
            source: .manual,
            status: .pending,
            emoji: "💡",
            category: category,
            domain: nil,
            categoryLabel: IdeaCategory.resolve(category)?.title,
            kind: .chat
        )
        list.insert(created, at: 0)
        try await writeText(
            config: config,
            relativePath: "ideas/INBOX.md",
            content: Self.renderIdeasMarkdown(list)
        )
        return created
    }

    func deleteIdea(config: ServerConfig, id: String) async throws {
        var list = try await ideas(config: config)
        list.removeAll { $0.id == id }
        try await writeText(
            config: config,
            relativePath: "ideas/INBOX.md",
            content: Self.renderIdeasMarkdown(list)
        )
    }

    func patchIdea(
        config: ServerConfig, id: String,
        request body: BridgeIdeaPatchRequest
    ) async throws -> BridgeIdea {
        var list = try await ideas(config: config)
        guard let idx = list.firstIndex(where: { $0.id == id }) else {
            throw OneDayBridgeError.recordGone
        }
        let old = list[idx]
        let newStatus = body.status ?? (body.taskId != nil ? .adopted : old.status)
        let updated = BridgeIdea(
            id: old.id,
            title: old.title,
            detail: old.detail,
            goalId: old.goalId,
            createdAt: old.createdAt,
            source: old.source,
            evidence: old.evidence,
            evidenceRef: old.evidenceRef,
            anchorId: old.anchorId,
            dismissReason: body.dismissReason ?? old.dismissReason,
            status: newStatus,
            taskId: body.taskId ?? old.taskId, resultGoalID: body.resultGoalID ?? old.resultGoalID,
            resultBoard: body.resultBoard ?? old.resultBoard,
            expiresAt: old.expiresAt,
            emoji: old.emoji,
            category: old.category,
            deliverables: old.deliverables,
            domain: old.domain,
            categoryLabel: old.categoryLabel,
            kind: old.kind
        )
        list[idx] = updated
        try await writeText(
            config: config,
            relativePath: "ideas/INBOX.md",
            content: Self.renderIdeasMarkdown(list)
        )
        return updated
    }

    func generationInfo(config: ServerConfig) async throws -> BridgeGenerationInfo {
        // S2 账面诚实化：上次生成取 INBOX.md 里点子行
        // 的最新 [YYYY-MM-DD] 日期（生成轮落字的真实
        // 日期）；文件缺失或一行日期都没有则 nil——
        // 页脚据此不显「上次生成」，不拿当前时刻冒充
        let root = try await workspaceRoot(config: config)
        let path = fullPath(root: root, relative: "ideas/INBOX.md")
        var lastRunAt: Double? = nil
        // 路径甲：账面读失败抛错（Store try? 保留旧
        // 账面）；404／无日期行才回「没有账面」
        let content: String?
        switch await readTextOutcome(
            config: config, path: path
        ) {
        case .found(let text):
            content = text
        case .missing:
            content = nil
        case .failed:
            throw OneDayBridgeError.failed(
                L10n.string("点子没读出来，可能是网络或服务暂时没响应")
            )
        }
        if let content,
           let regex = try? NSRegularExpression(
               pattern: #"\[(\d{4}-\d{2}-\d{2})\]"#
           ) {
            let ns = content as NSString
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd"
            f.locale = Locale(identifier: "en_US_POSIX")
            for match in regex.matches(
                in: content,
                range: NSRange(location: 0, length: ns.length)
            ) {
                let dateStr = ns.substring(with: match.range(at: 1))
                if let d = f.date(from: dateStr) {
                    lastRunAt = max(lastRunAt ?? 0, d.timeIntervalSince1970)
                }
            }
        }
        return BridgeGenerationInfo(
            lastRunAt: lastRunAt, nextRunAt: nil, running: false, history: []
        )
    }

    // MARK: - 目标（goals/INDEX.md 双向解析与写回）

    func goals(config: ServerConfig) async throws -> [BridgeGoal] {
        let root = try await workspaceRoot(config: config)
        let path = fullPath(root: root, relative: "goals/INDEX.md")
        // 路径甲：读失败抛错、404 才回真空（见
        // readTextOutcome 口径）
        switch await readTextOutcome(
            config: config, path: path
        ) {
        case .found(let content):
            return Self.parseGoalsMarkdown(content)
        case .missing:
            return []
        case .failed:
            throw OneDayBridgeError.failed(
                L10n.string("目标没读出来，可能是网络或服务暂时没响应")
            )
        }
    }

    func createGoal(
        config: ServerConfig, request body: BridgeGoalCreateRequest
    ) async throws -> BridgeGoal {
        var list = try await goals(config: config)
        let now = Date().timeIntervalSince1970
        let id = "goal-" + (body.idempotencyKey.map(GoalPlacement.fileKey) ?? UUID().uuidString)
        if let existing = list.first(where: { $0.id == id }) { return existing }
        let created = BridgeGoal(
            id: id,
            title: body.title,
            note: body.note ?? "",
            entriesFingerprint: String(Int(now)),
            createdAt: now,
            updatedAt: now,
            status: .active,
            completedAt: nil,
            parentId: body.parentId,
            source: body.source ?? .manual,
            category: body.category
        )
        list.insert(created, at: 0)
        try await writeText(
            config: config,
            relativePath: "goals/INDEX.md",
            content: Self.renderGoalsMarkdown(list)
        )
        return created
    }

    func patchGoal(
        config: ServerConfig, id: String,
        request body: BridgeGoalPatchRequest
    ) async throws -> BridgeGoal {
        var list = try await goals(config: config)
        guard let idx = list.firstIndex(where: { $0.id == id }) else {
            throw OneDayBridgeError.recordGone
        }
        let old = list[idx]
        let now = Date().timeIntervalSince1970
        let updated = BridgeGoal(
            id: old.id,
            title: body.title,
            note: body.note,
            entriesFingerprint: String(Int(now)),
            createdAt: old.createdAt,
            updatedAt: now,
            status: old.status,
            completedAt: old.completedAt,
            parentId: old.parentId,
            source: old.source,
            category: old.category,
            latestEntry: old.latestEntry,
            activity: old.activity
        )
        list[idx] = updated
        try await writeText(
            config: config,
            relativePath: "goals/INDEX.md",
            content: Self.renderGoalsMarkdown(list)
        )
        return updated
    }

    func deleteGoal(config: ServerConfig, id: String) async throws {
        var list = try await goals(config: config)
        list.removeAll { $0.id == id }
        try await writeText(
            config: config,
            relativePath: "goals/INDEX.md",
            content: Self.renderGoalsMarkdown(list)
        )
    }

    func patchGoalStatus(
        config: ServerConfig, id: String, status: GoalStatus
    ) async throws -> BridgeGoal {
        var list = try await goals(config: config)
        guard let idx = list.firstIndex(where: { $0.id == id }) else {
            throw OneDayBridgeError.recordGone
        }
        let now = Date().timeIntervalSince1970
        let updated = list[idx].withStatus(status, completedAt: status == .completed ? now : nil)
        list[idx] = updated
        try await writeText(
            config: config,
            relativePath: "goals/INDEX.md",
            content: Self.renderGoalsMarkdown(list)
        )
        return updated
    }

    func patchGoalCategory(
        config: ServerConfig, id: String, category: GoalCategory?
    ) async throws -> BridgeGoal {
        var list = try await goals(config: config)
        guard let idx = list.firstIndex(where: { $0.id == id }) else {
            throw OneDayBridgeError.recordGone
        }
        let old = list[idx]
        let updated = BridgeGoal(
            id: old.id,
            title: old.title,
            note: old.note,
            entriesFingerprint: old.entriesFingerprint,
            createdAt: old.createdAt,
            updatedAt: Date().timeIntervalSince1970,
            status: old.status,
            completedAt: old.completedAt,
            parentId: old.parentId,
            source: old.source,
            category: category,
            latestEntry: old.latestEntry,
            activity: old.activity
        )
        list[idx] = updated
        try await writeText(
            config: config,
            relativePath: "goals/INDEX.md",
            content: Self.renderGoalsMarkdown(list)
        )
        return updated
    }

    func goalEntries(config: ServerConfig, goalID: String) async throws -> [BridgeGoalEntry] {
        let root = try await workspaceRoot(config: config)
        let path = fullPath(root: root, relative: "goals/\(goalID).md")
        switch await readTextOutcome(config: config, path: path) {
        case .found(let text): return Self.parseGoalEntriesMarkdown(text, goalID: goalID).reversed()
        case .missing: return []
        case .failed: throw OneDayBridgeError.failed("目标记录未能读取，请稍后重试。")
        }
    }

    func createGoalEntry(
        config: ServerConfig, goalID: String,
        request body: BridgeGoalEntryCreateRequest
    ) async throws -> BridgeGoalEntry {
        let relPath = "goals/\(goalID).md"
        var entries = try await goalEntries(config: config, goalID: goalID)
        let now = Date().timeIntervalSince1970
        let created = BridgeGoalEntry(
            id: UUID().uuidString,
            goalId: goalID,
            body: body.body,
            source: body.source ?? .user,
            createdAt: now
        )
        entries.append(created)
        try await writeText(
            config: config,
            relativePath: relPath,
            content: Self.renderGoalEntriesMarkdown(entries.reversed())
        )
        return created
    }

    func deleteGoalEntry(
        config: ServerConfig, goalID: String, entryID: String
    ) async throws {
        let relPath = "goals/\(goalID).md"
        var entries = try await goalEntries(config: config, goalID: goalID)
        entries.removeAll { $0.id == entryID }
        try await writeText(
            config: config,
            relativePath: relPath,
            content: Self.renderGoalEntriesMarkdown(entries.reversed())
        )
    }

    func goalBriefings(config: ServerConfig, goalID: String) async throws -> [BridgeBriefing] { [] }

    func markBriefingOpened(
        config: ServerConfig, goalID: String, briefingID: String
    ) async throws -> BridgeBriefing {
        BridgeBriefing(
            id: briefingID, goalId: goalID, period: Self.todayString(),
            title: "", body: "", createdAt: Date().timeIntervalSince1970,
            lastOpenedAt: Date().timeIntervalSince1970
        )
    }

    func goalTasks(config: ServerConfig, goalID: String) async throws -> [BridgeGoalTask] { [] }

    func ungroupedTasks(config: ServerConfig) async throws -> BridgeUngroupedTasksResponse {
        BridgeUngroupedTasksResponse(items: [], polledAt: Date().timeIntervalSince1970)
    }

    func delegateGoalTask(
        config: ServerConfig, goalID: String,
        request body: BridgeGoalDelegateRequest
    ) async throws -> BridgeGoalDelegateResponse {
        _ = try await createGoalEntry(
            config: config,
            goalID: goalID,
            request: .userNote("计划行动：\(body.title)")
        )
        return BridgeGoalDelegateResponse(
            taskId: "native-\(Int(Date().timeIntervalSince1970))",
            goalId: goalID,
            assignedAt: Date().timeIntervalSince1970,
            title: body.title
        )
    }

    func setTaskGoal(
        config: ServerConfig, taskID: String,
        request body: BridgeTaskGoalWrite
    ) async throws -> BridgeTaskGoalAssignment {
        BridgeTaskGoalAssignment(taskId: taskID, goalId: body.goalId, assignedAt: Date().timeIntervalSince1970)
    }

    func delivery(config: ServerConfig, id: String) async throws -> BridgeDelivery {
        throw OneDayBridgeError.recordGone
    }

    // MARK: - Markdown 解析与渲染（与中文技能包 100% 互通）

    private static let markdownLinkRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\[([^\]]+)\]\((https?://[^\)]+)\)"#
    )
    private static let bareURLRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"https?://[^\s\)\]>\"'，。；！？、]+"#
    )
    private static let markdownImageRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"!\[[^\]]*\]\((https?://[^\s\)]+|/[^\s\)]+)\)"#
    )
    /// 简报中应从卡面正文剥离的独立链接行前缀（链接本身会提前提取进 post.links，只在详情页呈现）
    private static let sourceLinkLineRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^(?:[-*>•]\s*)?(?:\*\*)?(?:原始链接|原文链接|来源链接|参考链接|原文|来源|链接)(?:\*\*)?\s*[：:]\s*.*$"#
    )

    private static func extractMarkdownLinks(from text: String) -> [BridgeFeedLink] {
        let ns = text as NSString
        var seen = Set<String>()
        var result: [BridgeFeedLink] = []
        if let regex = Self.markdownLinkRegex {
            let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            for m in matches {
                guard m.numberOfRanges >= 3 else { continue }
                let title = ns.substring(with: m.range(at: 1))
                let url = ns.substring(with: m.range(at: 2))
                if seen.insert(url).inserted {
                    result.append(BridgeFeedLink(title: title, url: url))
                }
            }
        }
        // 补齐裸 URL 提取（例如「原始链接：https://...」），确保剥离正文后详情页链接区完整可用
        if let bareRegex = Self.bareURLRegex {
            let matches = bareRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            for m in matches {
                let url = ns.substring(with: m.range)
                guard !url.isEmpty, seen.insert(url).inserted else { continue }
                let host = URL(string: url)?.host(percentEncoded: false) ?? url
                let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
                result.append(BridgeFeedLink(title: cleanHost, url: url))
            }
        }
        return result
    }

    /// 从正文中剥离「原始链接：https://…」等独立链接行及纯 URL 行，保证动态列表卡面无链接噪声
    private static func stripSourceLinkLines(from body: String) -> String {
        let lines = body.components(separatedBy: .newlines)
        let kept = lines.filter { rawLine in
            let t = rawLine.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { return true }
            if let regex = Self.sourceLinkLineRegex {
                let ns = t as NSString
                if regex.firstMatch(in: t, range: NSRange(location: 0, length: ns.length)) != nil {
                    return false
                }
            }
            // 纯裸 URL 独占一行也一并剥离（链接已收进 post.links）
            if t.hasPrefix("http://") || t.hasPrefix("https://"), !t.contains(" ") {
                return false
            }
            return true
        }
        return kept.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 从 YAML frontmatter 提取动态分类（如 category / topic / direction），无则回落 nil
    private static func extractBriefingFrontmatterCategory(_ markdown: String) -> String? {
        let text = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("---") else { return nil }
        let lines = text.components(separatedBy: .newlines)
        guard lines.count > 2,
              lines[0].trimmingCharacters(in: .whitespaces) == "---",
              let close = lines.dropFirst().firstIndex(where: {
                  $0.trimmingCharacters(in: .whitespaces) == "---"
              }) else { return nil }
        for raw in lines[1..<close] {
            let t = raw.trimmingCharacters(in: .whitespaces)
            for key in ["category:", "topic:", "direction:"] {
                if t.lowercased().hasPrefix(key) {
                    let val = String(t.dropFirst(key.count))
                        .trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'"))
                    if !val.isEmpty { return val }
                }
            }
        }
        return nil
    }

    private static func extractMarkdownImages(from text: String) -> [BridgeFeedImage] {
        guard let regex = Self.markdownImageRegex else { return [] }
        let ns = text as NSString
        let matches = regex.matches(
            in: text, range: NSRange(location: 0, length: ns.length)
        )
        var seen = Set<String>()
        var result: [BridgeFeedImage] = []
        for m in matches {
            guard m.numberOfRanges >= 2 else { continue }
            let url = ns.substring(with: m.range(at: 1))
            if seen.insert(url).inserted {
                result.append(BridgeFeedImage(url: url, sourceUrl: url))
            }
        }
        return result
    }

    struct BriefingItem {
        let title: String
        let body: String
        let links: [BridgeFeedLink]
        let images: [BridgeFeedImage]
        let category: String?
    }

    /// 把早报 Markdown 拆成短帖：优先 ## 小节，其次
    /// 编号条（1. / 1、）与段落式条目，再次 --- 分隔；
    /// 拆不开则整篇一条。
    /// 简报账目关键词：命中标题的段是元信息、不是帖子
    private static let briefingMetaKeywords = [
        "归档信息", "生成信息", "元信息", "数据源", "检索窗口",
        // 「备注」是简报的口径说明段（纳入标准之类），
        // 属元信息、不成帖（2026-12-02 真机实证）
        "备注",
    ]

    /// 剥离简报元信息：①文件头 YAML frontmatter（--- 包裹段）
    /// ②尾部账目段（标题行含账目关键词的大节起、直到文件尾）
    private static func stripBriefingMetadata(_ markdown: String) -> String {
        var text = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("---") {
            let lines = text.components(separatedBy: .newlines)
            if lines.count > 2,
               lines[0].trimmingCharacters(in: .whitespaces) == "---",
               let close = lines.dropFirst().firstIndex(where: {
                   $0.trimmingCharacters(in: .whitespaces) == "---"
               }) {
                text = lines[(close + 1)...]
                    .joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        var kept: [String] = []
        for line in text.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("#"),
               briefingMetaKeywords.contains(where: { t.contains($0) }) {
                break
            }
            kept.append(line)
        }
        return kept.joined(separator: "\n")
    }

    static func splitBriefingItems(
        markdown: String, fallbackTitle: String
    ) -> [BriefingItem] {
        // 元信息隔离：frontmatter 与尾部归档段先整段剥离，永不成为帖子
        let cleaned = Self.stripBriefingMetadata(markdown)
        // 一帖一条：先按 ## 大节切，再把大节内的编号条目逐条切开
        // （新格式一条一个 ## 小节天然成立；旧格式「一节多条」靠二级切分兼容）
        var chunks = splitMarkdownChunks(
            cleaned, pattern: #"(?m)^##\s+.+$"#
        )
        if chunks.count < 2 { chunks = [cleaned] }
        var fineChunks: [String] = []
        for chunk in chunks {
            let subs = splitMarkdownChunks(
                chunk, pattern: #"(?m)^\d+[\.、]\s+\S"#
            )
            // 编号二级切分只适用于「一条多行」的旧格式：
            // 每条除首行外还得有正文才拆。若条目都是一
            // 行话（如跟进提醒），拆开只会得到一排只有
            // 标题、没有正文的碎卡（2026-12-02 真机实
            // 证）——整节保留成一条，编号行留作正文。
            let everyItemHasBody = subs.count >= 2 && subs.allSatisfy {
                !$0.components(separatedBy: .newlines)
                    .dropFirst()
                    .joined(separator: "\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .isEmpty
            }
            if everyItemHasBody {
                fineChunks.append(contentsOf: subs)
            } else if let blocks = paragraphChunks(of: chunk) {
                fineChunks.append(contentsOf: blocks)
            } else {
                fineChunks.append(chunk)
            }
        }
        if fineChunks.count < 2 {
            let byRule = cleaned
                .components(separatedBy: "\n---")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if byRule.count >= 2 { fineChunks = byRule }
        }
        chunks = fineChunks

        return chunks.enumerated().compactMap { index, raw in
            var body = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { return nil }
            let lines = body.components(separatedBy: .newlines)
            var title = fallbackTitle
            if let first = lines.first {
                let trimmed = first.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("## ") {
                    title = String(trimmed.dropFirst(3))
                        .trimmingCharacters(in: .whitespaces)
                    body = lines.dropFirst()
                        .joined(separator: "\n")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                } else if let match = trimmed.range(
                    of: #"^\d+[\.、]\s+"#,
                    options: .regularExpression
                ) {
                    // 编号分支：首行独占标题，正文直接从第二行起，不再把标题拼回正文首行
                    title = FeedBriefBoard.displayText(
                        String(trimmed[match.upperBound...])
                            .trimmingCharacters(in: .whitespaces)
                    )
                    body = lines.dropFirst()
                        .joined(separator: "\n")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                } else if chunks.count > 1, index == 0,
                          trimmed.hasPrefix("# ") {
                    // 文件总标题段若无实质正文，跳过
                    let rest = lines.dropFirst()
                        .joined(separator: "\n")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if rest.isEmpty { return nil }
                    title = String(trimmed.dropFirst(2))
                        .trimmingCharacters(in: .whitespaces)
                    body = rest
                }
            }
            // 标题与胶囊同口径剥标记（** 等装饰符号不许上屏）
            title = FeedBriefBoard.displayText(title)
            if title.isEmpty { title = fallbackTitle }
            // 归档/元信息段兜底拦截：标题命中账目关键词的段不成帖
            if Self.briefingMetaKeywords.contains(where: { title.contains($0) }) {
                return nil
            }
            // 先从完整段落提取链接与图片（含裸链「原始链接：https://…」），再从正文剥离链接行
            let links = extractMarkdownLinks(from: body)
            let images = extractMarkdownImages(from: body)
            let cleanBody = stripSourceLinkLines(from: body)
            // 全文保留，彻底退役 280 字截断
            return BriefingItem(
                title: title,
                body: cleanBody,
                links: links,
                images: images,
                category: nil
            )
        }
    }

    /// 段落式切分（第四种格式，2026-12-02 真机实证）：
    /// 大节内多条、无编号、空行分段——每条＝标题行＋
    /// 正文段（可含原始链接行）。编号切分未命中时才
    /// 走：按空行切块，切出 ≥2 块且每块至少两行（标
    /// 题＋正文）才逐块成帖；任一条件不满足回 nil、
    /// 整节保留（防碎卡，与编号切分的保守口径一致）。
    /// 成帖的块以「## 首行」形回注切分链，复用既有
    /// 标题/正文提取口径；节名本身不成帖。含 ---
    /// 分隔行的大块不归本路（让既有 --- 兜底口径先
    /// 行，行为不变）。
    private static func paragraphChunks(
        of chunk: String
    ) -> [String]? {
        var lines = chunk.components(separatedBy: .newlines)
        // 首行若是文件总标题（#）或节头（##），先摘
        // 掉——两者都不成帖
        if let first = lines.first {
            let t = first.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("## ") || t.hasPrefix("# ") {
                lines.removeFirst()
            }
        }
        // --- 是既有兜底切分的地盘，本路不抢
        if lines.contains(where: {
            $0.trimmingCharacters(in: .whitespaces) == "---"
        }) {
            return nil
        }
        // 按空行分块（块内为连续非空行）
        var blocks: [[String]] = []
        var current: [String] = []
        for line in lines {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                if !current.isEmpty {
                    blocks.append(current)
                    current = []
                }
            } else {
                current.append(line)
            }
        }
        if !current.isEmpty { blocks.append(current) }
        // 独占一行的节头块（如整篇单节时节头混进大
        // 块）是节名、不成帖，摘掉
        blocks.removeAll {
            $0.count == 1
                && $0[0].trimmingCharacters(in: .whitespaces)
                    .hasPrefix("## ")
        }
        guard blocks.count >= 2,
              blocks.allSatisfy({ block in
                  block.count >= 2
                      && !block[0].trimmingCharacters(
                          in: .whitespaces
                      ).hasPrefix("#")
              })
        else { return nil }
        return blocks.map { block in
            let title = block[0].trimmingCharacters(in: .whitespaces)
            let rest = block.dropFirst().joined(separator: "\n")
            return "## \(title)\n\(rest)"
        }
    }

    private static func splitMarkdownChunks(
        _ markdown: String, pattern: String
    ) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return [markdown]
        }
        let ns = markdown as NSString
        let matches = regex.matches(
            in: markdown, range: NSRange(location: 0, length: ns.length)
        )
        guard matches.count >= 2 else { return [markdown] }
        var chunks: [String] = []
        for (i, match) in matches.enumerated() {
            let start = match.range.location
            let end = i + 1 < matches.count
                ? matches[i + 1].range.location
                : ns.length
            let chunk = ns.substring(
                with: NSRange(location: start, length: end - start)
            )
            .trimmingCharacters(in: .whitespacesAndNewlines)
            if !chunk.isEmpty { chunks.append(chunk) }
        }
        // 标题前的导语若有实质内容，单独成一条
        if let first = matches.first, first.range.location > 0 {
            let lead = ns.substring(
                with: NSRange(location: 0, length: first.range.location)
            )
            .trimmingCharacters(in: .whitespacesAndNewlines)
            let leadLines = lead.components(separatedBy: .newlines)
                .filter {
                    let t = $0.trimmingCharacters(in: .whitespaces)
                    return !t.isEmpty && !t.hasPrefix("#")
                }
            if leadLines.count >= 2 {
                chunks.insert(lead, at: 0)
            }
        }
        return chunks
    }

    static func parseIdeasMarkdown(_ content: String) -> [BridgeIdea] {
        var result: [BridgeIdea] = []
        var seenIDs: Set<String> = []
        var currentStatus: IdeaStatus = .pending
        let now = Date().timeIntervalSince1970
        let lines = content.components(separatedBy: .newlines)

        for (index, rawLine) in lines.enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") {
                if line == Self.adoptedSectionTitle {
                    currentStatus = .adopted
                } else if line == Self.dismissedSectionTitle {
                    currentStatus = .dismissed
                } else if line == Self.pendingSectionTitle {
                    currentStatus = .pending
                } else if line.contains("已转") || line.contains("采纳") {
                    currentStatus = .adopted
                } else if line.contains("归档") || line.contains("暂不") || line.contains("忽略") {
                    currentStatus = .dismissed
                } else {
                    currentStatus = .pending
                }
                continue
            }
            guard line.hasPrefix("- ") else { continue }
            var body = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            if body.isEmpty || body.contains("（暂无）") || body.hasPrefix("[示例]") { continue }

            // 提取隐藏 id 标记 <!-- id:xxx -->
            var itemID = "idea-line-\(index)"
            if let range = body.range(of: #"<!--\s*id:([^\s>]+)\s*-->"#, options: .regularExpression) {
                let tag = String(body[range])
                itemID = tag.replacingOccurrences(of: "<!--", with: "")
                    .replacingOccurrences(of: "-->", with: "")
                    .replacingOccurrences(of: "id:", with: "")
                    .trimmingCharacters(in: .whitespaces)
                body.removeSubrange(range)
                body = body.trimmingCharacters(in: .whitespaces)
            }

            // 提取日期前缀 [YYYY-MM-DD]
            var createdAt = now - Double(index) * 60
            if body.hasPrefix("["), let close = body.firstIndex(of: "]") {
                let dateStr = String(body[body.index(after: body.startIndex)..<close])
                let f = DateFormatter()
                f.dateFormat = "yyyy-MM-dd"
                if let d = f.date(from: dateStr) {
                    createdAt = d.timeIntervalSince1970 - Double(index)
                }
                body = String(body[body.index(after: close)...]).trimmingCharacters(in: .whitespaces)
            }

            // 提取 #分类标签
            var category = "efficiency"
            if body.hasPrefix("#") {
                let parts = body.split(separator: " ", maxSplits: 1)
                if let first = parts.first {
                    category = String(first.dropFirst())
                    body = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""
                }
            }

            // v2 行格式（向后兼容旧一行式）：
            // [日期] #分类键 [emoji] 标题 ｜ 说明 ｜ 标签：短语 ｜ 依据：一句话
            //   ｜ 依据编号：编号 ｜ 交付物：名（说明）、名2 ｜ 形态：chat|routine|goal
            // 说明之后全是可选键段；不认的段回填说明。旧行只有标题＋说明，是其子集。
            let segments = body.components(separatedBy: "｜")
                .map { $0.trimmingCharacters(in: .whitespaces) }
            var titleSegment = segments.first ?? ""
            var detailParts: [String] = []
            var cardEmoji: String? = nil
            var labelOverride: String? = nil
            var evidence = ""
            var evidenceRef: String? = nil
            var deliverables: [BridgeIdeaDeliverable] = []
            var kind: IdeaKind = .chat
            var goalID: String?
            var resultID: String?
            var resultBoard: String?
            var anchor: String?
            var taskID: String? = nil

            // 标题段首个令牌若纯由符号/emoji 组成（无字母数字），即卡片自带 emoji
            if let sp = titleSegment.firstIndex(of: " ") {
                let token = String(titleSegment[..<sp])
                let isEmojiToken = !token.isEmpty && token.unicodeScalars.allSatisfy {
                    !CharacterSet.letters.contains($0)
                        && !CharacterSet.decimalDigits.contains($0)
                }
                if isEmojiToken {
                    cardEmoji = token
                    titleSegment = String(titleSegment[titleSegment.index(after: sp)...])
                        .trimmingCharacters(in: .whitespaces)
                }
            }
            let title = titleSegment
            guard !title.isEmpty else { continue }

            for segment in segments.dropFirst() where !segment.isEmpty {
                if segment.hasPrefix("标签：") {
                    labelOverride = String(segment.dropFirst(3))
                        .trimmingCharacters(in: .whitespaces)
                } else if segment.hasPrefix("依据编号：") {
                    evidenceRef = String(segment.dropFirst(5))
                        .trimmingCharacters(in: .whitespaces)
                } else if segment.hasPrefix("依据：") {
                    evidence = String(segment.dropFirst(3))
                        .trimmingCharacters(in: .whitespaces)
                } else if segment.hasPrefix("交付物：") {
                    let listText = String(segment.dropFirst(4))
                    deliverables = listText.components(separatedBy: "、")
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                        .map { item in
                            if let open = item.firstIndex(of: "（"), item.hasSuffix("）") {
                                let name = String(item[..<open])
                                    .trimmingCharacters(in: .whitespaces)
                                let summary = String(item[item.index(after: open)..<item.index(before: item.endIndex)])
                                    .trimmingCharacters(in: .whitespaces)
                                return BridgeIdeaDeliverable(name: name, summary: summary)
                            }
                            return BridgeIdeaDeliverable(name: item)
                        }
                } else if segment.hasPrefix("关联目标：") {
                    goalID = String(segment.dropFirst(5))
                } else if segment.hasPrefix("新建目标：") {
                    resultID = String(segment.dropFirst(5))
                } else if segment.hasPrefix("目标看板：") {
                    resultBoard = String(segment.dropFirst(5))
                } else if segment.hasPrefix("依据锚点：") {
                    anchor = String(segment.dropFirst(5))
                } else if segment.hasPrefix(Self.taskSegmentPrefix) {
                    let value = String(
                        segment.dropFirst(Self.taskSegmentPrefix.count)
                    ).trimmingCharacters(in: .whitespaces)
                    taskID = value.isEmpty ? nil : value
                } else if segment.hasPrefix("形态：") {
                    kind = IdeaKind.from(String(segment.dropFirst(3))
                        .trimmingCharacters(in: .whitespaces))
                } else {
                    detailParts.append(segment)
                }
            }
            let detail = detailParts.joined(separator: "｜")

            // id 唯一性兜底：显式 id 与行号回退 id 会相撞（真实数据：
            // 存量显式 idea-line-7 与新行回退 idea-line-7），撞车时
            // 后来者按行号加后缀定版、首 occurrence 保原 id，与清扫侧
            // 保首口径一致；id 重复会让下游 uniqueKeysWithValues 断言闪退
            if seenIDs.contains(itemID) {
                var candidate = "\(itemID)-\(index)"
                var suffix = 2
                while seenIDs.contains(candidate) {
                    candidate = "\(itemID)-\(index)-\(suffix)"
                    suffix += 1
                }
                itemID = candidate
            }
            seenIDs.insert(itemID)

            result.append(BridgeIdea(
                id: itemID,
                title: title,
                detail: detail,
                goalId: goalID,
                createdAt: createdAt,
                // 带依据段的行判生成卡：依据是生成侧交账字段，手记不产；
                // 详情页据此出依据节（IdeasView 依据节门 source==.generated）
                source: evidence.isEmpty ? .manual : .generated,
                evidence: evidence,
                evidenceRef: evidenceRef, anchorId: anchor,
                status: currentStatus,
                taskId: taskID, resultGoalID: resultID, resultBoard: resultBoard,
                emoji: cardEmoji,
                category: category,
                deliverables: deliverables,
                domain: nil,
                categoryLabel: labelOverride
                    ?? IdeaCategory.resolve(category)?.title ?? category,
                kind: kind
            ))
        }
        return result
    }

    static func renderIdeasMarkdown(_ ideas: [BridgeIdea]) -> String {
        func formatRow(_ idea: BridgeIdea) -> String {
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd"
            let dateStr = f.string(from: Date(timeIntervalSince1970: idea.createdAt))
            // 分类段写键（中文名归一回键）；未知分类原样保留
            let catToken: String = {
                if let c = idea.category?.trimmingCharacters(in: .whitespaces), !c.isEmpty {
                    if IdeaCategory.pickerOptions.contains(where: { $0.key == c }) { return c }
                    if let opt = IdeaCategory.pickerOptions.first(where: { $0.title == c }) {
                        return opt.key
                    }
                    return c
                }
                return "efficiency"
            }()
            var row = "- [\(dateStr)] #\(catToken)"
            if let emoji = idea.emoji?.trimmingCharacters(in: .whitespaces), !emoji.isEmpty {
                row += " \(emoji)"
            }
            row += " \(idea.title)"
            let flatDetail = idea.detail.replacingOccurrences(of: "\n", with: " ")
            if !flatDetail.isEmpty { row += " ｜ \(flatDetail)" }
            // 标签段只在与分类中文名不同（真短语）时写，避免噪声
            if let label = idea.categoryLabel?.trimmingCharacters(in: .whitespaces),
               !label.isEmpty,
               label != IdeaCategory.resolve(catToken)?.title {
                row += " ｜ 标签：\(label)"
            }
            if !idea.evidence.isEmpty { row += " ｜ 依据：\(idea.evidence)" }
            if let ref = idea.evidenceRef, !ref.isEmpty { row += " ｜ 依据编号：\(ref)" }
            let named = idea.deliverables.filter { !$0.name.isEmpty }
            if !named.isEmpty {
                let listText = named.map { d in
                    d.summary.isEmpty ? d.name : "\(d.name)（\(d.summary)）"
                }.joined(separator: "、")
                row += " ｜ 交付物：\(listText)"
            }
            if idea.kind != .chat { row += " ｜ 形态：\(idea.kind.rawValue)" }
            if let id = idea.goalId { row += " ｜ 关联目标：\(id)" }
            if let id = idea.resultGoalID { row += " ｜ 新建目标：\(id)" }
            if let board = idea.resultBoard { row += " ｜ 目标看板：\(board)" }
            if let anchor = idea.anchorId { row += " ｜ 依据锚点：\(anchor)" }
            if let taskId = idea.taskId, !taskId.isEmpty {
                row += " ｜ \(Self.taskSegmentPrefix)\(taskId)"
            }
            row += " <!-- id:\(idea.id) -->"
            return row
        }

        let pending = ideas.filter { $0.status == .pending }
        let adopted = ideas.filter { $0.status == .adopted }
        let dismissed = ideas.filter { $0.status == .dismissed || $0.status == .expired }

        var out = "# 灵感收集箱（ideas/INBOX.md）\n\n"
        out += "\(Self.pendingSectionTitle)\n"
        out += pending.isEmpty ? "- （暂无）\n" : pending.map(formatRow).joined(separator: "\n") + "\n"
        out += "\n\(Self.adoptedSectionTitle)\n"
        out += adopted.isEmpty ? "- （暂无）\n" : adopted.map(formatRow).joined(separator: "\n") + "\n"
        out += "\n\(Self.dismissedSectionTitle)\n"
        out += dismissed.isEmpty ? "- （暂无）\n" : dismissed.map(formatRow).joined(separator: "\n") + "\n"
        return out
    }

    private static func parseGoalsMarkdown(_ content: String) -> [BridgeGoal] {
        var goals: [BridgeGoal] = []
        let now = Date().timeIntervalSince1970
        let lines = content.components(separatedBy: .newlines)
        for (index, raw) in lines.enumerated() {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("|"), line.hasSuffix("|") else { continue }
            let cols = line.split(separator: "|", omittingEmptySubsequences: false)
                .dropFirst().dropLast()
                .map { String($0).trimmingCharacters(in: .whitespaces) }
            guard cols.count >= 4 else { continue }
            let rawTitle = cols[0]
            if rawTitle.isEmpty || rawTitle == "目标名称" || rawTitle.hasPrefix(":") || rawTitle.hasPrefix("-") || rawTitle.hasPrefix("（示例）") {
                continue
            }
            let domainCol = cols[1]
            let statusCol = cols[2]
            let noteCol = cols[3]
            let detailCol = cols.count >= 6 ? cols[5] : ""

            let id: String
            if detailCol.contains("goals/") && detailCol.contains(".md") {
                let cleaned = detailCol.replacingOccurrences(of: "`", with: "")
                id = ((cleaned as NSString).lastPathComponent as NSString).deletingPathExtension
            } else {
                id = "goal-row-\(index)"
            }

            let status: GoalStatus = statusCol.contains("完成") ? .completed : .active
            let category = GoalCategory.from(Self.goalCategoryKey(from: domainCol))
            goals.append(BridgeGoal(
                id: id,
                title: rawTitle,
                note: noteCol,
                entriesFingerprint: String(index),
                createdAt: now - Double(index) * 60,
                updatedAt: now - Double(index) * 60,
                status: status,
                completedAt: status == .completed ? now : nil,
                parentId: cols.count > 6 && !cols[6].isEmpty ? cols[6] : nil,
                source: .manual,
                category: category
            ))
        }
        return goals
    }

    private static func renderGoalsMarkdown(_ goals: [BridgeGoal]) -> String {
        var out = "# 长期目标总览（goals/INDEX.md）\n\n"
        out += "| 目标名称 | 所属领域 | 当前阶段 | 本周最小行动 | 目标截止日 | 详情文件 | 上级目标 |\n"
        out += "| :--- | :--- | :--- | :--- | :--- | :--- | :--- |\n"
        for g in goals {
            let domain = g.category?.title ?? "其他"
            let stage = g.status == .completed ? "已完成" : "进行中"
            let note = g.note.replacingOccurrences(of: "|", with: "｜").replacingOccurrences(of: "\n", with: " ")
            out += "| \(g.title.replacingOccurrences(of: "|", with: "｜")) | \(domain) | \(stage) | \(note) | 长期 | `goals/\(g.id).md` | \(g.parentId ?? "") |\n"
        }
        return out
    }

    private static func goalCategoryKey(from chineseOrKey: String) -> String {
        switch chineseOrKey.trimmingCharacters(in: .whitespaces) {
        case "健康", "health": return "health"
        case "人际关系", "relationships": return "relationships"
        case "财务", "finance": return "finance"
        case "事业", "工作", "career": return "career"
        case "兴趣", "interest": return "interest"
        case "效率提升", "效率", "efficiency": return "efficiency"
        default: return "other"
        }
    }

    // Legacy rows are single Markdown bullets. New rows retain their readable
    // text and carry a stable ID, timestamp and author for cross-device reads.
    static func parseGoalEntriesMarkdown(_ content: String, goalID: String) -> [BridgeGoalEntry] {
        var entries: [BridgeGoalEntry] = []
        var body: [String] = []
        var id = ""
        var createdAt: Double = 0
        var source = GoalEntrySource.user
        func appendRow() {
            guard !body.isEmpty else { return }
            entries.append(BridgeGoalEntry(id: id, goalId: goalID, body: body.joined(separator: "\n"),
                                           source: source, createdAt: createdAt))
        }
        for (index, line) in content.components(separatedBy: "\n").enumerated() {
            if line.hasPrefix("- ") {
                appendRow()
                id = "entry-\(index)"
                createdAt = 0
                source = .user
                body = [String(line.dropFirst(2))]
            } else if !body.isEmpty && line.hasPrefix("    ") {
                body.append(String(line.dropFirst(4)))
            } else if !body.isEmpty && line.hasPrefix("  <!-- od-entry ") && line.hasSuffix(" -->") {
                let fields = line.dropFirst("  <!-- od-entry ".count).dropLast(4).split(separator: " ")
                if fields.count == 3, let time = Double(fields[1]), time.isFinite,
                   let author = GoalEntrySource(rawValue: String(fields[2])) {
                    id = String(fields[0])
                    createdAt = time
                    source = author
                }
            }
        }
        appendRow()
        return entries
    }

    static func renderGoalEntriesMarkdown(_ entries: [BridgeGoalEntry]) -> String {
        var out = "# 目标进展记录\n\n"
        for entry in entries {
            out += "- " + entry.body.replacingOccurrences(of: "\n", with: "\n    ") + "\n"
            out += "  <!-- od-entry \(entry.id) \(entry.createdAt) \(entry.source.rawValue) -->\n"
        }
        return out
    }
}
