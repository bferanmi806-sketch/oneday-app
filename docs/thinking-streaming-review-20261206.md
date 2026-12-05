# 思考过程与流式回复评审（2026-12-06）

范围：直播轮的「思考 → 工具 → 旁白 → 终条」呈现链，以及回复期间界面卡顿。只做了静态代码审阅，没有在真机上跑 Instruments，所以文中关于「卡顿主因」的判断属于代码层面的推断，最后一节给出验证方法。

## 一、结论

**交互形态（UX）基本达到主流水平。** 直播期显示「思考中 · 已用时 · 滚动标题」，落定后折成「已思考（用时 X）/ 已处理 · N 步」，点开看服务端整理的摘要，正文与过程分离、终条始终在折叠外。这和 ChatGPT（Thought for Xs + 摘要）、Claude（可展开的 thinking 摘要）、DeepSeek（已深度思考 + 折叠）的做法一致。12-05 的有序部件重构（`OrderedTurnParts`）方向也是对的：一轮一个有序部件数组作为唯一真源，对应 Anthropic Messages 的 content blocks、OpenAI Responses 的 output items、Vercel AI SDK 的 `UIMessage.parts`。

**工程实现还没达到大厂水准，卡顿是直接后果。** 主要问题是逐字刷新绕过了设计好的观察隔离，整个 ChatView 每 32ms 重算一次；另外，热路径上还有同步 I/O 和全文重复解析。架构层面，事件处理、状态和视图耦合在两个上万行的 View 文件里，性能也没有回归门禁。

## 二、卡顿根因（按影响排序）

### 1. 逐字刷新击穿了观察隔离，整页 body 每帧重算（主因）

`ChatLiveTurnStore` 的设计意图写得很清楚（`StreamingLiveText.swift` 文件头、`StreamingLiveStoreView` 注释）：只让尾行文字视图订阅 `publishedText`，外层 body 只观察 `structureGeneration`。

实际代码不是这样。`ChatView.nativeListSurface` 在 body 求值期间同步调用 `nativeRows()`（ChatView.swift:2884），而 `nativeRows()` 及其调用链直接读了 `liveTurnStore.publishedText`：

| 位置 | 读取 |
|---|---|
| ChatView.swift:3173 | `nativeRows()` 里 `liveInput` 判空 |
| ChatView.swift:4536 | `liveStreamingRow()` 判空 |
| ChatView.swift:5094 | `liveTurnEstimatedHeight()` 用全文估高 |
| ChatView.swift:5385 | `livePlaceholderRow()` 判空 |

`@Observable` 会追踪 body 求值期间的所有属性读取，所以 `publishedText` 每变一次，整个 `ChatView.body` 都会失效。`startPublishTicker()`（ChatView+SendAndOutbox.swift:1967）以 32ms 节拍调用 `tickStreamPublish → noteStreamPublish → publishText`，平滑队列速率约 60 字/秒，几乎每拍都有新快照。结果就是流式期间每秒约 30 次：

- 重算一个 10,406 行、152 个 `@State` 的 View 的 body 和整条修饰链；
- `nativeRows()` 对整个会话重新组装行（`renderPlan` 的缓存键要先 `thread.entries.map` 遍历全部 SwiftData 条目，`hasPersistedOpenAssistantPartial` 也会遍历 entries）；
- `ChatNativeListView.updateUIViewController` 把行数组交给控制器 `apply/applyChanges` 做 diff。

这和 `@State livePublishedBucket`（每 8 字变一次、会抬行修订触发 reconfigure）叠加：本应约 7Hz 的布局同步，实际变成了约 30Hz 的整页重算。

**修法（小改动、收益最大）：** body 路径上一律不读 `publishedText`。可以在 store 里加一个只翻转一次的观察量 `hasPublishedText: Bool`（Swift 6.2 起 `@Observable` 对 Equatable 同值赋值不发通知），估高改读一个 `@ObservationIgnored` 的快照副本，布局同步仍只由 `livePublishedBucket` 驱动。改完用下文第五节的方法确认：流式期间 `ChatView.body` 求值频率应从约 30Hz 降到个位数。

### 2. 每个 SSE 增量都同步写一次 UserDefaults（明确的性能 bug）

ChatView+SendAndOutbox.swift:2097，每个 `contentDelta` 都会调用 `ChatDiagTrace.record("delta n=…")`。`record` 在主线程上依次做了三件事：`print`、读取 UserDefaults 数组、写回 UserDefaults（ChatDiagTrace.swift:17–29）。这段没有用 `#if DEBUG` 包住，Release 包里也会执行。模型吐字快时每秒有几十次 plist 序列化和 cfprefsd 通信。全仓共有 99 处 `ChatDiagTrace.record`，热路径上的都要处理。

**修法：** 热路径上的诊断改用 `os_signpost` / `Logger`（本身开销很低）。需要留存的诊断写进内存环形缓冲，在后台或进入非活跃状态时再落盘。`print` 只在 DEBUG 下保留。

### 3. 每拍在主线程整文重解析 Markdown，复杂度 O(n²)

`StreamingLiveText.body` 每次都会调用 `StreamingBlockSegmenter.blocks(for: text)`。它的备忘以全文为键，而流式期间每个快照都是新文本，所以每拍必然未命中，要把整段重新跑一遍 `MarkdownParser.parse`。尾块的 `MarkdownText(tail)` 还要再解析一次。估高路径（问题 1 里那条）再对尾块做一次 TextKit 量测。

单拍成本随回复长度线性增长，一整轮就是 O(n²)。长回复、带表格和代码块的回复越往后越卡，就是这个原因。StreamingBlockProduct.swift:186 的注释写着「单拍切分成本由发布门节流封顶（≤20Hz）、追加链增量无必要」，但实际节拍是 32ms，约 31Hz，这个前提已经不成立。

**修法：** 恢复增量切分，只重切尾块，已闭合块冻结并缓存 `NSAttributedString`。代码高亮、表格、LaTeX 这类重渲染等块闭合后再做。解析放到后台 actor，主线程只接收结果。

### 4. 次要项

- 每个增量都写一次 `appState.liveActivityPhrase = "回复中"`。Swift 6.2 编译器对同值的 String? 赋值会跳过通知，但这个属性带 `didSet`，会顺带写 `liveToolCategory`。建议加等值守卫，只在变化时写。
- 滚动标题每 500ms 发一次 HTTP 轮询（LiveTitlePolling.swift）。主流做法是让服务端把标题作为事件塞进同一条 SSE 流推下来，这样少一条连接，标题也能和正文同序。

## 三、大厂成熟方案的通用分层

各家的内部实现没有公开，下面是公开 API 形态（Anthropic、OpenAI、Vercel AI SDK）和主流客户端可观察行为里共同的部分。

| 层 | 职责 | 关键做法 |
|---|---|---|
| 传输层 | SSE/WebSocket 收事件 | 在后台线程解析 JSON；支持 `Last-Event-ID` 断点续传（本项目已有） |
| 领域层 | 一轮 = 有序 parts | 由 reducer/actor 持有状态，事件以补丁方式应用；思考、工具、文本是同级 part；按轮边界持久化，不逐 token 存盘 |
| 调度层 | 把事件流变成帧 | 每帧最多提交一次 UI（CADisplayLink 对齐刷新率）；文本平滑队列在这一层（本项目已有 `StreamingSmoothQueue`） |
| 呈现层 | 列表与尾行 | 列表结构只在结构事件时变化；逐字更新只触达尾部 cell；尾 cell 自适应高度，滚动锚定到底部 |
| 渲染层 | Markdown | 块级增量：闭合块不可变且缓存，只重解析尾块；重渲染延迟到块闭合 |
| 思考 UX | 过程折叠 | 直播显示「思考中 + 用时 + 短标题」；落定显示「已思考 Xs」；展开看摘要，原文兜底；原始推理不逐字刷进主列表 |

对照下来，本项目的领域层（`OrderedTurnParts`）、调度层（平滑队列 + 32ms 节拍）、思考 UX 都已到位。差距集中在三处：呈现层隔离被击穿（问题 1）、渲染层不是增量的（问题 3）、调度层的诊断带了同步 I/O（问题 2）。

## 四、架构与工程规范层面的差距

**状态与视图耦合。** `driveRun / followRunEvents / tickStreamPublish` 都写在 `ChatView` 的 extension 里，直播状态放在 `@State`。ChatView.swift 10,406 行，ChatNativeList.swift 5,999 行，ChatView+SendAndOutbox.swift 4,236 行。成熟做法是把这些搬进与视图生命周期无关的 `RunSession`（actor 或 `@MainActor` 的 `@Observable` 模型）。View 只做投影，这样也能脱离 UI 单测和压测。

**注释承载了变更史。** ChatView.swift 里有 435 处「§」引用，大量注释写的是「2026-12-05 二修」「先生亲令」「旧 X 已退役、勿复活」这类历史。大厂规范里，这些内容放在 commit message、PR 描述和 ADR（本仓已有 DESIGN-V4.md）里，代码注释只解释「现在为什么这样写」。现状的问题是注释和代码容易脱节，问题 3 那条过期的「≤20Hz」就是例子。

**测试与发版门禁。** 482 个测试文件，量不少。但 README 写明「全量测试定期跑、不卡包」，12-05 的落地记录也写着「全量门按新节奏不跑」，CI 推 main 只构建。主流做法是：合入 main 至少要求受影响模块的测试全绿，并设性能回归门禁。比如用 `XCTOSSignpostMetric` / `XCTCPUMetric` 写一个回放 2,000 字流式回复的 UI 测试，以 hitch rate 或主线程耗时作阈值。仓里已有 `ChatLagProbe` 和 signposter，接成门禁成本不高。

## 五、怎么验证

1. 真机 Release 包，Instruments 选 SwiftUI + Hangs + Time Profiler 模板，发一条会产生约 1,500 字、带表格的回复。
2. 看 SwiftUI 轨道里 `ChatView` 的 body 更新次数。按本文推断应接近每秒 30 次；修复问题 1 后应只剩桶跃迁时的个位数。
3. Time Profiler 里分别看 `ChatDiagTrace.record`、`MarkdownParser.parse`、`nativeRows` 三者在主线程的占比，确认排序。
4. 修复顺序建议 1 → 2 → 3：前两项改动小、风险低，第 3 项涉及渲染器，需要配合已有的「落定不跳」测试一起做。
