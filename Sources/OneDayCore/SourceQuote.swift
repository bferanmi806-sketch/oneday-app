import Foundation

/// 点子引用（§219，点子「开始吧/打开对话」引用化）：
/// 把点子带进对话的载体——值快照，与 FeedPostQuote
/// 同哲学：不持原点子对象引用，点子被删/过期引用
/// 不悬挂。引用是发送舱的临时态、不是草稿：永不
/// 进 drafts 落盘，点 ✕ 即清、切线程作废、杀进程
/// 不恢复；发送后随消息行快照字段落盘（ChatEntry
/// 的 ideaQuote* 三字段），回放拼装经本文件收口。
/// §219 前旧形是 IdeaChatPrefill 预填经 setDraft 直
/// 写草稿账（与亲笔同形、被防丢稿保活永久保护），
/// 与动态讨论同病，本包同型收口
public struct IdeaQuote: Equatable, Sendable {
    /// 点子 id（回跳锚＋失效判定，必填）
    public let ideaID: String
    /// 点子标题快照
    public let title: String
    /// 上下文载荷快照（说明／依据／包含的内容，
    /// 组装收口 IdeaChatContext.body；可为空串——
    /// 只有标题的点子引用块只剩题头）
    public let body: String
    /// 行首标识（点子的呈现 emoji 快照，口径
    /// IdeaEmoji.resolve；落盘不存、回放组装为空）
    public let mark: String

    public init(
        ideaID: String, title: String, body: String,
        mark: String = ""
    ) {
        self.ideaID = ideaID
        self.title = title
        self.body = body
        self.mark = mark
    }

    /// 自桥点子组装：字段全走 BridgeIdea 现成来
    /// 源，载荷组装与旧预填共用 IdeaChatContext
    /// 一口、不另立第二套拼装
    public init(
        idea: BridgeIdea, locale: Locale = AppLocale.uiLocale
    ) {
        self.init(
            ideaID: idea.id,
            title: idea.title,
            body: IdeaChatContext.body(idea: idea, locale: locale),
            mark: IdeaEmoji.resolve(emoji: idea.emoji)
        )
    }

    /// 一行摘要（呈现用）：与 FeedPostQuote.summary
    /// 同口径（经 MessageQuote.summary 收口）
    public func summary(maxLength: Int = 60) -> String {
        MessageQuote(role: "", content: body)
            .summary(maxLength: maxLength)
    }

    /// 组装一条带点子引用的消息发往服务端的
    /// content：引用块在前（块头＋载荷全文）、用
    /// 户亲笔正文独立在后——身份分开，不再冒充
    /// 用户口吻（旧预填的题头句「我们来聊聊这个
    /// 点子」是系统代笔的第一人称，本块头只作标
    /// 识、不带口吻）；不新增 API 字段、走既有无
    /// 状态重放链，分发收口在 MessageQuote 的来
    /// 源引用变体
    public static func outgoingContent(
        userText: String, ideaQuote: IdeaQuote?
    ) -> String {
        guard let ideaQuote else { return userText }
        var block = "[引用点子：《\(ideaQuote.title)》]"
        let body = ideaQuote.body.trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        if !body.isEmpty {
            block += "\n" + ideaQuote.body
        }
        guard !userText.isEmpty else { return block }
        return block + "\n\n" + userText
    }
}

/// 文件引用（§219，文件打开失败「让智能体重新发」
/// 引用化）：把打不开的文件带回对话的载体——值
/// 快照（文件名＋服务端原路径），与 FeedPostQuote
/// 同哲学。引用生命周期同族：发送舱临时态、永不
/// 进 drafts、✕ 即清、切线程作废、杀进程不恢复；
/// 发送后随消息行快照字段落盘（ChatEntry 的
/// fileQuote* 两字段）。§219 前旧形两路都是机器
/// 文直落亲笔面：无宿主路经 setDraft 直写草稿账、
/// 聊天宿主路直写输入舱 input（切线程时又被回存
/// 进草稿账）——同病两口，本包一并收口
public struct FileQuote: Equatable, Sendable {
    /// 文件名快照（呈现与块头）
    public let name: String
    /// 服务端原路径快照（智能体对账与重发的唯一
    /// 定位凭据；呈现只作次行小字）
    public let path: String

    public init(name: String, path: String) {
        self.name = name
        self.path = path
    }

    /// 自文件打开目标组装（FileOpenView 的现成入
    /// 口类型，不另立第二套文件标识）
    public init(target: FileOpenTarget) {
        self.init(name: target.name, path: target.path)
    }

    /// 回跳落点：引用块点按直接以本目标重开文件
    /// 页（ChatView 既有 fileOpenTarget 通道）
    public var target: FileOpenTarget {
        FileOpenTarget(name: name, path: path)
    }

    /// 一行摘要（呈现用）：路径折叠截断，与
    /// MessageQuote.summary 同口径收口
    public func summary(maxLength: Int = 60) -> String {
        MessageQuote(role: "", content: path)
            .summary(maxLength: maxLength)
    }

    /// 组装一条带文件引用的消息发往服务端的
    /// content：引用块在前——块头＋重发话术全文
    /// （FileResendPrefill 三要点逐字承接：哪个
    /// 文件打不开／原路径单独成行／确认存在后重
    /// 发，语义零丢失）、用户亲笔正文独立在后；
    /// 不新增 API 字段、走既有无状态重放链
    public static func outgoingContent(
        userText: String, fileQuote: FileQuote?
    ) -> String {
        guard let fileQuote else { return userText }
        var block = "[引用文件：《\(fileQuote.name)》]"
        block += "\n" + FileResendPrefill.make(
            name: fileQuote.name, path: fileQuote.path
        )
        guard !userText.isEmpty else { return block }
        return block + "\n\n" + userText
    }
}

/// 目标创建引用（GA-1/GA-2，§238）：把「定一个新
/// 目标」带进对话的载体——值快照只有分类一维：目标
/// 本体尚不存在（在对话里聊定后由智能体经伴生
/// goals_create 门面落桥、source=chat），引用不虚构
/// 标题与内容。生命周期与同族一致：发送舱临时态、
/// 永不进 drafts、点 ✕ 即清、切线程作废、杀进程不
/// 恢复；发送后随消息行快照字段落盘（ChatEntry 的
/// goalQuoteCategory 一字段——分类即可完全重组本
/// 引用，无第二份快照）
public struct GoalQuote: Equatable, Sendable {
    public let category: GoalCategory

    public init(category: GoalCategory) {
        self.category = category
    }

    /// 条首行/块头题：新建目标＋类名
    public var title: String {
        title(locale: AppLocale.uiLocale)
    }

    public func title(locale: Locale) -> String {
        L10n.format(
            "新建目标：%@", locale: locale,
            category.title(locale: locale)
        )
    }

    /// 一行摘要（呈现用）：介绍卡首句，条次行与已发送
    /// 块次行共用（与其他族同口径走 MessageQuote）
    public func summary(maxLength: Int = 60) -> String {
        MessageQuote(role: "", content: category.introLead)
            .summary(maxLength: maxLength)
    }

    /// 发往智能体的上下文正文：分类事实＋访谈约定＋
    /// 单一真源落盘约定（对齐原生 Hermes 看板插件或工作区 `goals/INDEX.md`，
    /// 彻底移除已废弃的 `goals_create` 工具调用）
    public func contextBody(
        locale: Locale = AppLocale.uiLocale
    ) -> String {
        L10n.format(
            "我想定一个「%@」方面的目标（分类：%@）。请在对话里陪我把这个目标聊定：想达成什么、怎么衡量、本周最小行动是什么。聊定之后，如果当前环境已开启看板插件请直接建为看板任务，否则请同步写入工作区 goals/INDEX.md 表格中（所属领域填「%@」）。",
            locale: locale,
            category.title(locale: locale), category.rawValue,
            category.title(locale: locale)
        )
    }

    /// 组装一条带目标引用的消息发往服务端的 content：
    /// 引用块在前（块头＋上下文全文）、用户亲笔正文
    /// 独立在后；不新增 API 字段、走既有无状态重放链
    public static func outgoingContent(
        userText: String, goalQuote: GoalQuote?
    ) -> String {
        guard let goalQuote else { return userText }
        var block = "[\(goalQuote.title)]"
        block += "\n" + goalQuote.contextBody()
        guard !userText.isEmpty else { return block }
        return block + "\n\n" + userText
    }
}

/// 来源引用（§219）：发送舱引用槽位的统一载荷——
/// 一条用户消息至多带一种来源引用（动态／点子／
/// 文件／目标创建），与消息引用（MessageQuote）同
/// 槽互斥。§208 的动态引用是第一族；本枚举把槽位
/// 从 feed 专用推广为共用（§238 增目标族）。投递走
/// 按线程寻址直写（与 §210 feed 族同型，§219 适配
/// 定形）：feed 族沿 AppState.pendingFeedQuotesBy-
/// Thread、其余各族走 AppState.pendingSourceQuotes-
/// ByThread，ChatView 一律按 currentThreadID 派生呈
/// 现——不经任何种子消费；新增来源族时只扩本枚举
/// 与呈现变体，不再新开平行状态
public enum SourceQuote: Equatable, Sendable {
    case feed(FeedPostQuote)
    case idea(IdeaQuote)
    case file(FileQuote)
    case goal(GoalQuote)

    /// 本族的服务端 content 拼装（引用块在前、
    /// 亲笔在后，各族收口在其值类型上）
    public func outgoingContent(userText: String) -> String {
        switch self {
        case .feed(let quote):
            return FeedPostQuote.outgoingContent(
                userText: userText, feedQuote: quote
            )
        case .idea(let quote):
            return IdeaQuote.outgoingContent(
                userText: userText, ideaQuote: quote
            )
        case .file(let quote):
            return FileQuote.outgoingContent(
                userText: userText, fileQuote: quote
            )
        case .goal(let quote):
            return GoalQuote.outgoingContent(
                userText: userText, goalQuote: quote
            )
        }
    }
}

extension SourceQuote {
    /// 解回候选语言集：发送侧组装的目标头与文件重
    /// 发话术随发送时界面语言，解回逐一试匹配（与
    /// FeedDiscussDraftCleanup 的存量判定同口径）
    private static var parseCandidateLocales: [Locale] {
        var locales = [AppLocale.uiLocale]
        for locale in FeedDiscussDraftCleanup.candidateLocales
        where !locales.contains(where: {
            $0.identifier == locale.identifier
        }) {
            locales.append(locale)
        }
        return locales
    }

    /// outgoingContent 的逆运算（可见漏出审计 L2，
    /// 2026-12-02）：把线格式「引用块＋\n\n＋正文」
    /// 拆回（来源引用，正文）；纯引用块形（正文为
    /// 空的发送）拆得正文为空串。历史导入/回补靠本
    /// 函数把落进服务端历史的来源引用块还原成槽位
    /// （见 SessionHistoryImport.normalizedUser-
    /// Content），不再让整块载荷当用户原话直进气
    /// 泡、也不再因配对不上被 heal 补成重复条目。
    ///
    /// 线格式不带引用 id：动态/点子的 id 无从复原，
    /// 槽位以空 id 组装（呈现只需标题＋正文，与
    /// ChatEntry 落盘组装同口径——回跳锚失效，但
    /// 不虚构假 id）；文件路径从重发话术的原路径
    /// 行按候选语言逐一试提取，提取不到为空串；
    /// 目标分类由块头题按候选语言逐一试匹配。
    ///
    /// 切分歧义（与 MessageQuote.parse 同性质）：
    /// 引用载荷与正文都可含空行。动态族有块尾标
    /// 记（来源行恒为块的最后一行）时，优先取「块
    /// 尾恰为来源行」的切法中最长的一条（真切法必
    /// 比帖正文内部的伪来源行切法块更长）；目标族
    /// 上下文正文是确定性组装、逐语言再生前缀命中
    /// 定切点；其余沿 MessageQuote 口径取最后一个
    /// 空行界（长载荷保全优先）。
    public static func parse(
        wireContent: String
    ) -> (quote: SourceQuote, body: String)? {
        // 无换行：只可能是裸块头（点子/动态空载荷
        // 的纯引用发送），整段即块头
        guard let firstNewline = wireContent.firstIndex(of: "\n")
        else { return bareHeaderParse(wireContent) }
        let header = String(wireContent[..<firstNewline])
        let payload = String(
            wireContent[wireContent.index(after: firstNewline)...]
        )
        if let title = bracketTitle(
            header, prefix: "[引用动态：《"
        ) {
            return feedParse(title: title, payload: payload)
        }
        if let title = bracketTitle(
            header, prefix: "[引用点子：《"
        ) {
            let (block, body) = splitBlockAndBody(payload)
            return (.idea(IdeaQuote(
                ideaID: "", title: title, body: block
            )), body)
        }
        if let name = bracketTitle(
            header, prefix: "[引用文件：《"
        ) {
            return fileParse(name: name, payload: payload)
        }
        if let category = goalCategory(forHeader: header) {
            return goalParse(category: category, payload: payload)
        }
        return nil
    }

    /// 裸块头（无载荷、无正文的纯引用发送）
    private static func bareHeaderParse(
        _ content: String
    ) -> (quote: SourceQuote, body: String)? {
        if let title = bracketTitle(
            content, prefix: "[引用动态：《"
        ) {
            return (.feed(FeedPostQuote(
                postID: "", title: title, body: "",
                sourceLine: ""
            )), "")
        }
        if let title = bracketTitle(
            content, prefix: "[引用点子：《"
        ) {
            return (.idea(IdeaQuote(
                ideaID: "", title: title, body: ""
            )), "")
        }
        return nil
    }

    /// 块头题提取：「[引用X：《题》]」→ 题；题非空
    /// 才算命中（空题头不是发送侧会产出的形态）
    private static func bracketTitle(
        _ header: String, prefix: String
    ) -> String? {
        let suffix = "》]"
        guard header.hasPrefix(prefix),
              header.hasSuffix(suffix),
              header.count > prefix.count + suffix.count
        else { return nil }
        return String(
            header.dropFirst(prefix.count)
                .dropLast(suffix.count)
        )
    }

    /// 全部空行界切法（按出现序，块长递增）
    private static func blockSplits(
        _ payload: String
    ) -> [(block: String, body: String)] {
        var splits: [(block: String, body: String)] = []
        var searchStart = payload.startIndex
        while let range = payload.range(
            of: "\n\n", range: searchStart..<payload.endIndex
        ) {
            splits.append((
                block: String(payload[..<range.lowerBound]),
                body: String(payload[range.upperBound...])
            ))
            searchStart = range.upperBound
        }
        return splits
    }

    /// 缺省切法（MessageQuote 口径）：最后一个空
    /// 行界；无空行界时整段是块、正文为空
    private static func splitBlockAndBody(
        _ payload: String
    ) -> (block: String, body: String) {
        blockSplits(payload).last ?? (payload, "")
    }

    /// 动态族解回：块尾来源行标记在场时取最长成
    /// 立切法（候选集含「不切」整段——纯引用发送
    /// 的块尾来源行即真源行），否则缺省切法；块
    /// 尾来源行摘回 sourceLine 槽位
    private static func feedParse(
        title: String, payload: String
    ) -> (quote: SourceQuote, body: String) {
        let splits = blockSplits(payload)
        let marked = (splits + [(block: payload, body: "")])
            .filter { sourceLineTail(of: $0.block) != nil }
        let picked: (block: String, body: String)
        if let best = marked.max(by: {
            $0.block.count < $1.block.count
        }) {
            picked = best
        } else if let last = splits.last {
            picked = last
        } else {
            picked = (block: payload, body: "")
        }
        var quoteBody = picked.block
        var sourceLine = ""
        if let tail = sourceLineTail(of: quoteBody) {
            sourceLine = tail.source
            quoteBody = tail.rest
        }
        return (.feed(FeedPostQuote(
            postID: "", title: title, body: quoteBody,
            sourceLine: sourceLine
        )), picked.body)
    }

    /// 块尾来源行（动态块组装口径：来源行恒为块
    /// 的最后一行「（来源：X）」）：命中返回（来
    /// 源，摘掉来源行后的块）；块只剩来源行时块
    /// 为空串
    private static func sourceLineTail(
        of block: String
    ) -> (source: String, rest: String)? {
        let lastLine: String
        let rest: String
        if let lastNewline = block.lastIndex(of: "\n") {
            lastLine = String(
                block[block.index(after: lastNewline)...]
            )
            rest = String(block[..<lastNewline])
        } else {
            lastLine = block
            rest = ""
        }
        let prefix = "（来源："
        guard lastLine.hasPrefix(prefix),
              lastLine.hasSuffix("）"),
              lastLine.count > prefix.count + "）".count
        else { return nil }
        return (
            String(lastLine.dropFirst(prefix.count)
                .dropLast("）".count)),
            rest
        )
    }

    /// 文件族解回：载荷恒为重发话术三行（File-
    /// ResendPrefill.make 的组装口径）＋可选的
    /// 「\n\n＋用户正文」；不足三行不是发送侧会产
    /// 出的形态、不拆（回 nil 保守处理）。原路径
    /// 按候选语言再生话术逐一试提取
    private static func fileParse(
        name: String, payload: String
    ) -> (quote: SourceQuote, body: String)? {
        let lines = payload.components(separatedBy: "\n")
        guard lines.count >= 3 else { return nil }
        let prefillLines = Array(lines.prefix(3))
        var path = ""
        for locale in parseCandidateLocales {
            let generated = FileResendPrefill.make(
                name: name, path: "", locale: locale
            ).components(separatedBy: "\n")
            guard generated.count == 3,
                  generated[0] == prefillLines[0],
                  generated[2] == prefillLines[2],
                  prefillLines[1].hasPrefix(generated[1])
            else { continue }
            path = String(
                prefillLines[1].dropFirst(generated[1].count)
            )
            break
        }
        let prefillText = prefillLines.joined(separator: "\n")
        let remainder = String(
            payload.dropFirst(prefillText.count)
        )
        let body: String
        if remainder.hasPrefix("\n\n") {
            body = String(remainder.dropFirst(2))
        } else if remainder.hasPrefix("\n") {
            body = String(remainder.dropFirst(1))
        } else {
            body = remainder
        }
        return (.file(FileQuote(name: name, path: path)), body)
    }

    /// 目标族块头匹配：块头题随发送时界面语言，
    /// 按候选语言逐一再生比对
    private static func goalCategory(
        forHeader header: String
    ) -> GoalCategory? {
        for category in GoalCategory.allCases {
            for locale in parseCandidateLocales {
                let title = GoalQuote(category: category)
                    .title(locale: locale)
                if header == "[\(title)]" { return category }
            }
        }
        return nil
    }

    /// 目标族解回：上下文正文是确定性组装——按候
    /// 选语言逐一再生、整段相等或「正文＋\n\n」前
    /// 缀命中即定切点；再生全不命中（组装口径漂
    /// 移）退回空行界缺省切法（分类槽位已由块头
    /// 定死，不受切法影响）
    private static func goalParse(
        category: GoalCategory, payload: String
    ) -> (quote: SourceQuote, body: String) {
        let quote = GoalQuote(category: category)
        for locale in parseCandidateLocales {
            let context = quote.contextBody(locale: locale)
            if payload == context {
                return (.goal(quote), "")
            }
            if payload.hasPrefix(context + "\n\n") {
                return (.goal(quote), String(
                    payload.dropFirst(context.count + 2)
                ))
            }
        }
        let (_, body) = splitBlockAndBody(payload)
        return (.goal(quote), body)
    }
}
