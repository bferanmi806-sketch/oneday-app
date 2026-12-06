# 全页卡顿横扫审计（319）

先生令（2026-12-06 18:45）：聊天页先查有没有卡顿、是不是咱们改造改出来的；全部页面过一遍。
基线：313＝`cb0fced9d`（大改版前）。分支 `work/all-pages-jank-sweep`，目标 319。不碰 318，不动 main，不 push。

> 结论先行：**静态上没找到第二种独立卡顿机制。** 推页卡顿已定性（318 横扫：过渡期造嵌套导航整棵子树，轻则卡、重则崩）。除推页之外，全仓只有两类静态可疑点——①聊天页 6 个 blurScaleSheet 常驻挂载（314–318 波次引入，本支已删，见删除清单）；②全部列表页 `ScrollView＋VStack＋ForEach` 非懒加载（**313 就有，改造前就有，不是改造引入的**）。聊天页流式、滚动跟随、定时器、图片解码四项静态无问题。所有「疑似」都要 Instruments 实测定量，不许只凭静态猜就动手改。

## 一、聊天页深查

| # | 查项 | 结论 | 归因 |
|---|---|---|---|
| 1 | 6 个 blurScaleSheet 常驻挂载 | **卡，已删**。内容永远挂载、仅 opacity 藏起，首帧＋每次 body 求值都算 6 棵子树；顶栏泄漏已实证同根 | **改造引入**（快开面波次）。本支已删 4 个挂载＋推理强度面，见 `docs/deletion-sweep-20261206.md`；语音准备页／文件打开页是活触发功能面，未删 |
| 2 | 消息列表本体 | **不卡（架构上）**。`ChatNativeList.swift`（6002 行）：原生 UICollectionView＋DiffableDataSource，cell 复用；流式 token 只走 cell 内 `view.apply(prose)`（UITextView 原地改字），**不经过快照 apply**；结构变化才走单点 `applySnapshot` | 改造前就有。313→HEAD 只 1 提交（气泡内链接着色），波次未动本体 |
| 3 | 流式逐字成本（疑似） | **疑似，未定量**。每 token：UITextView 改字＋`layoutViewport()`＋高度变化超 0.5pt 即 `invalidateIntrinsicContentSize()`（自适应尺寸重算）。快流时主线程逐字布局，可能是流式期掉帧的来源 | 改造前就有（原生列表架构）。需 Instruments Time Profiler 在流式中量；若热，修法是按帧合并 token 应用，不是改结构 |
| 4 | 滚动跟随 | **不卡（静态）**。`ChatView+ScrollFollow.swift` 225 行，贴底跟随＋settle 机制；313→HEAD **0 提交**，波次未动 | 改造前就有 |
| 5 | 定时器／轮询 | **不卡**。全仓只 2 个 `Timer.publish`（AddDeviceView 1s、NotificationsView 60s），聊天页 0 个；标题 0.5s／摘要 1s 轮询是服务端取数，只改标题字符串，不驱动列表重绘 | 改造前就有 |
| 6 | 图片解码 | **不卡**。`RemoteImagePipeline.downsampled`＋`CGImageSourceCreateThumbnailAtIndex` 按目标像素降采样（DeliveryViews、longEdgeCap），大图不走主线程全尺寸解码 | 改造前就有 |
| 7 | 有序部件渲染 | **不卡（静态）**。一轮一部件数组，行内按需构造；`livePlaceholderRow` 行键恒定、相位变化只改修订不换行。输入舱状态已隔离（composerStore），按键不触发整页 body 重绘（注释口径，待真机复核） | 310 落地，改造前就有 |
| 8 | 思考折叠行「已处理 N 步」 | **不卡**。折叠可见、可展开，算展示，留。思考摘要插件、reasoning 存取未动 | — |

## 二、全部页面清单（静态三档）

判定标准：首帧重活（非懒加载大列表／首屏重计算）、滚动掉帧（逐行重活／逐行模糊阴影／逐行 GeometryReader）、切换卡顿（推页已另定性，不重复计）。
`LazyVStack` 计数 313 vs HEAD 全仓 9 个重点文件均为 0 vs 0——非懒加载是改造前就有的统一形态。

### 卡（静态可定性，修法方向明确）

| 页 | 卡在哪一步 | 证据 | 归因 |
|---|---|---|---|
| 动态页 FeedView | 首帧：全部帖子一次性构造（ScrollView＋VStack＋ForEach，`FeedView.swift:682` 一带）；滚动：逐帖 ArticleBody＋图集全量在树内 | `FeedView.swift:657–730` 无 LazyVStack；313 同样 0 个 LazyVStack | 改造前就有。波次 31 提交多为拆分（类型检查）＋去色＋去重（去重是减负），未引入也未修掉非懒加载 |
| 点子页 IdeasView | 同上（ScrollView＋VStack＋ForEach，`:347` 一带） | `IdeasView.swift:309–370` 无 LazyVStack；313 同 0 | 改造前就有。波次 20 提交多为拆分＋去色 |
| 全部对话 AllConversationsView | 首帧：全部会话一次性构造（ScrollView＋VStack＋ForEach，`:735`） | `:735` 起 ForEach mineRows；313 同 0 LazyVStack | 改造前就有 |
| 通知页 NotificationsView | 首帧：ScrollView＋VStack（`:712`）全量构造；另有一处 List（`:124` 目标列表，原生懒加载，不卡） | `:712`；313 同 0 | 改造前就有 |
| 文件／目标等列表页 BoxFilesView、FileOpenView、GoalListRows、MuseChatCardsView、HubLedgerSection | 首帧全量构造（ScrollView＋VStack 或 ScrollViewReader＋VStack） | 313 vs HEAD LazyVStack 均为 0 | 改造前就有 |

### 疑似卡（静态可见、需实测定量，不许直接改）

| 页／项 | 疑点 | 证据 | 归因 |
|---|---|---|---|
| 聊天页流式期 | 逐 token `layoutViewport()`＋自适应尺寸重算（见一、3） | ChatNativeList.swift:1025 apply、2932 selfSizingInvalidation 默认 enabled | 改造前就有 |
| 设置页 SettingsView | 文件内有 GeometryReader（38 处之一）；是否在行内逐行求值，静态未定 | grep GeometryReader 命中 SettingsView | 待查：若在行内，滚动逐行量测；若在顶层，只算一次 |
| 共享元素动效 5 处 | matchedGeometryEffect（ConnectView、AgentPluginsView、ConnectorsView、SkillsViews、AgentHubView）——转场动画期逐帧插值，低端机可能掉帧 | grep 8 处 matchedGeometryEffect | **改造引入**（Stringers 六动效，315）。但只是转场瞬时成本，不是常驻卡顿 |
| 动态／点子卡片展开 | CardExpandOverlay 锚点量测＋详情重排（317 修过裁字，修法是删减法） | SharedElementCardExpand | 改造引入（315 卡片展开），317 已修裁字；展开动画期成本待实测 |

### 不卡（静态无问题）

- **设置栈各页（List 系）**：原生 List 懒加载，行底白底横扫是 316 机制性收口，不涉性能。
- **聊天页其余**：见一、2/4/5/6/7。
- **图片**：全仓降采样有，见一、6。
- **水滴刷新 CapsuleDripRefresh**：无 Timer／DisplayLink／repeatForever，被动指示器，不常驻耗算力。
- **弹窗／面板**：系统 `.sheet`／`.fullScreenCover` 懒求值；只有 blurScaleSheet 常驻挂载是 eager 的（推页横扫已定性，318 宿主层延后挂载治）。
- **逐行 blur／shadow**：`.blur(radius` 全仓 11 处、`.shadow(` 35 处，未见在滚动行内逐行挂载（多在卡片／浮层一次性处）。

## 三、改造归因总账（314–318 波次）

**波次引入的卡顿相关项（已处理／处理中）：**
1. blurScaleSheet 常驻挂载 6 处（聊天页）——本支已删 4＋1，见删除清单；其余 11 处在设置栈目的页——318 宿主层延后挂载（860db106）一次性治。
2. Stringers 六动效——转场瞬时成本，见二、疑似。
3. 卡片展开锚点量测——317 已修裁字。

**波次未引入、也不是波次的锅：**
- 非懒加载列表（全部 9 个重点文件 313 即 0 LazyVStack）。
- 聊天原生列表流式成本、滚动跟随、定时器、图片解码（均改造前就有，波次提交数 0–1）。
- FeedView／IdeasView／ChatView 的 20–38 提交多为 body 拆分（类型检查超时绕法）、去色、去重——无行为级性能变化；去重（删卡外重复 ArticleBody）是减负。

**波次没修、但静态上最值得修的一处（另开线，不在本支硬改）：**
- 全部列表页改 LazyVStack。不是一行能改完的：FeedView 有 ScrollViewAnchorRegistration、卡片展开锚点、引用锚点等依赖整树一次性布局的量测；LazyVStack 只布局可见行，锚点与滚动锚点行为会变，需单开线逐页迁移＋真机量测。静态猜改必出回归。

## 四、修法方向（本支不硬改，只定方向）

1. **已落**：聊天页 6 常驻挂载删除（本支 commit `149d8af1b`）；推页过渡期轻壳化（318）。
2. **另开线**：列表页 LazyVStack 迁移（动态／点子／全部对话／通知／文件／目标／卡片），逐页＋真机量测，勿批量。
3. **实测后定**：聊天流式逐 token 布局——Instruments 量热了再定（按帧合并 token 应用 vs 维持现状）。
4. **不做**：逐行 GeometryReader／blur／shadow 静态上未见行内滥用，不开横扫线；全仓 Timer 只有 2 个，不开线。

## 五、待实测清单（合流构建后）

1. Instruments Time Profiler：聊天页流式 30 秒（看 `layoutViewport`／自适应尺寸占比）；动态页首帧＋滚动 30 秒（看行构造占比）；点子页同。
2. 真机逐页手点：动态／点子／全部对话／通知首帧体感＋滚动掉帧与否；设置页滚动。
3. 318 包真机复核：推页 17 页不崩＋切换不卡（导航横扫待验证清单同）。
4. 删除线回归：斜杠面板无 5 项、＠浮层无创建钮、`/spawn` 文字命令建分身、模型设置页推理强度仍在、设置页档案／连接器仍在。
5. SettingsView 内 GeometryReader 定位：行内还是顶层（静态补查一次即可）。
