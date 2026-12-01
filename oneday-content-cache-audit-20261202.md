# 内容面缓存与「未开启」误报审计（2026-12-02）

基线：main @ 20d066b6。只审计、未改代码。用户实遇：动态、点子、目标在网络不好时显示「未开启」。

## 总结论

1. **三面正文全部零落盘属实**：动态帖子、点子、目标的正文只活在 Store 的内存数组里，进程一杀全没；全仓没有任何一处把正文写进 UserDefaults／文件／SwiftData。唯一落盘的是动态的**标记**（已读／点赞的时间戳、删过的种子帖 id），不是内容。
2. **「网络失败 → 显示未开启／从未生产」有确切代码路径，且不止一条**：现行原生数据层把「读失败」吞成「读到空」返回成功（下文路径甲），列表于是以「就绪＋空」进空态；而「开没开启」的真值（定时任务列表）只存内存、拉不到就按「没这回事」算（路径乙）。两条在弱网下经常同时触发，用户看到的就是「未开启／还没有动态／还没有点子／创建目标」。
3. 抛错型的失败反而是诚实的（全屏「没读出来」错误页）；**真正的误报来自不抛错的那一半**——被 `try?` 吞掉的那些读。

## 共用机制（三面同构，先看这一节）

- 三个 Store 都是 `@Observable` 内存态＋四档 `LoadState`（loading／notConnected／failed／ready，`GoalsStore.swift:15-21`，Feed／Ideas 经 typealias 共用：`FeedStore.swift:18`、`IdeasStore.swift:18`）。
- 内容源都是 `NativeWorkspaceBridgeClient`（纯原生 Hermes，读面板 `/api/files` 的工作区 Markdown）：动态读 `briefings/` 目录＋逐文件读（`NativeWorkspaceBridgeClient.swift:79-141`）、点子读 `ideas/INBOX.md`（`:312-319`）、目标读 `goals/INDEX.md`（`:453-460`）。
- **吞错点在客户端一层**：`readText` 用 `try?` 把任何失败（超时、断网、404、解码外）一律收敛成 nil（`NativeWorkspaceBridgeClient.swift:38-43`）；三个集合读拿到 nil 就 `return []`——当作「文件不存在＝内容为空」返回**成功**。动态更甚：连目录列表失败也是 `try?` 后 `return []`（`:82-84`）。
- 工作区根解析是唯一会抛错的关口：`HermesWorkspaceRoot.resolve`（`HermesWorkspaceRoot.swift:39-45`）第一笔 `hermes.files(path: nil)` 失败才抛错 → 经 `mapError`（`NativeWorkspaceBridgeClient.swift:66-73`）成 `.failed` → Store 落 `.failed` 全屏错误页。**根解析过了、后续读挂了，就全程无声变空。**
- 新鲜度门只是内存计时器：`FreshnessGate.standardListTTL = 60` 秒（`FreshnessGate.swift:19`），三个 Store 各持一份内存实例（`FeedStore.swift:43-45`、`IdeasStore.swift:51-54`、`GoalsStore.swift:79-82`），不落盘、冷启动恒过期必重拉。
- 已就绪后刷新**抛错**时三面都守得住：catch 里 `if loadState == .ready { return }`，保留旧内容不翻态（`FeedStore.swift:190-196`、`IdeasStore.swift:190-196`、`GoalsStore.swift:142-148`；目标看板路同守，`GoalsStore.swift:178-183`）。**但守不住吞错型的「假成功空表」**：`installLoadedPosts／installLoadedIdeas／installLoadedGoals` 对成功返回无条件整表替换（`FeedStore.swift:326-328`、`IdeasStore.swift:341-344`、`GoalsStore.swift:138`），弱网刷新读到假空 → 屏上已有内容被清空变空态，连一句错误都不留。

## 一、动态 Feed

| 问 | 结论 |
|---|---|
| 1 内容落盘 | **没有。** `posts: [BridgeFeedPost]` 纯内存（`FeedStore.swift:20`）。落盘的只有标记：种子帖删除 id 集合（`FeedStore.swift:53-56、72-74`，键 `feed.seed.deletedIDs.v1`）、逐帖已读／点赞时间戳（客户端组装帖子时从 UserDefaults 读 `native.feed.read.<id>`／`native.feed.liked.<id>`，`NativeWorkspaceBridgeClient.swift:117-120`）。无容量上限，服务器会话消失时整批清（`FeedStore.swift:78-88`）。`FeedListSnapshot.swift` 与 `FeedView.swift:110` 的 `FeedSnapshotCache` 都是内存派生（过滤／排序备忘），不落盘。 |
| 2 「未开启」谁定 | 动态面本身没有开关渲染；「开启态」指每日主动动态的定时任务，真值在 `ProactiveAutomationStore`（见第三节路径乙）：`isEnabled(.feed) = 乐观覆盖 ?? feedJob?.enabled == true`（`ProactiveSettingsView.swift:243-248`），job 来自服务端 cron 列表且**只存内存**（`:198-199`）。拉取失败时默认 false。渲染落点：空态主按钮「开启每日主动动态」（`FeedView.swift:538-619` 的 else 分支）与主动设置页状态行「未开启」（`ProactiveSettingsView.swift:593`）。 |
| 3 失败时内容 | 已就绪后抛错刷新：保留旧帖（`FeedStore.swift:190-196`）。吞错假空刷新：**整表清空**（见共用机制）。冷启动无网：配置在 → 根解析抛错 → `.failed` 全屏「动态没读出来，可能是网络或服务暂时没响应」（`FeedView.swift:152-164`）；根解析过、后续读挂 → `.ready`＋空 → 种
...[truncated 7892 chars]