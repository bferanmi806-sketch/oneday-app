# 删除清单（319 删除线，第一批）

先生两令：2026-12-06 18:47「聊天页常驻那 6 个快开面，都删了」；18:48「连接器、推理这些已经隐藏了的东西，都删了」＋新口径「没展示出来的数据也删」（上一条「只删展示层」作废）。
大厂口径（已查实）：一份数据只一个主人；不显示的东西不挂载；聊天页只放对话本身，设置/模型/工具住统一的地方；折叠可见、可展开的算展示、留。

基线：本地 main `3f7bc73b`。分支 `work/all-pages-jank-sweep`，目标 319。不碰 318，不动 main，不 push。

## 已删：快开面 4 ＋ 推理强度面 1

| # | 删了什么 | 位置（删前行号） | 定性依据 |
|---|---|---|---|
| 1 | 档案快开面挂载＋入口 | ChatView.swift:1234 blurScaleSheet、showQuickProfilesSheet、QuickSheetKind.profiles、斜杠 `/profiles`、SheetCoordinator `.quickProfiles` | 面本体 ProfilesView 留着（设置页 SettingsView:192 在用，单源在那边） |
| 2 | 连接器快开面挂载＋入口 | ChatView.swift:1260 blurScaleSheet、showQuickConnectorsSheet、`.connectors`、`/connectors`、`.quickConnectors` | 面本体 ConnectorsView 留着（设置页 SettingsView:303 在用） |
| 3 | 常驻分身快开面挂载＋面本体＋入口 | ChatView.swift:1247 blurScaleSheet、showSpawnResidentSheet、`.spawn`、`/spawn` 斜杠项、`.spawnResident`；SpawnResidentSubagentSheet 本体（ResidentSubagentStore.swift:352–420，连 MARK 注释一起删） | 全仓只在聊天页用。功能未死：`/spawn 名字` 文字命令仍在（MainlineAndSync 拦截直接建分身）、`/close`、＠召唤、卡片 × 关闭都在。入口同步拆：＠浮层「管理分身」钮删、@浮层「开分身」钮删（ResidentSubagentBarView）、两处创建提示行改为静态提示（指向 `/spawn` 文字命令） |
| 4 | 技能组合快开面挂载＋面本体＋入口 | ChatView.swift:1314 blurScaleSheet、showSkillBundlesSheet、`.bundles`、`/bundle` 斜杠项、`.skillBundles`；SkillBundlesSheet 本体（SessionPowerSheets.swift:718–842）＋ SkillBundlePreset（710–716，连 `#39` MARK 一起删） | 全仓只在聊天页用 |
| 5 | 推理强度面（聊天页副本） | ChatView.swift:1283 `.sheet` 挂载、showReasoningEffortSheet、`.reasoning`、`/reasoning` 斜杠项、`.reasoningEffort` | 面本体 ReasoningEffortSheet 留着（模型设置页 ModelSettingsView:236「推理强度与 Fast 档位」在用；数据单源在 ReasoningEffortStore，`reasoning_effort` 字段在 HermesAdvancedModels）。斜杠项删后，输入 `/reasoning` 走 default 分支插文本发送，服务端命令接管 |

附带：QuickSheetKind 只剩 context / checkpoint / export / preview / approval；SheetCoordinator.ChatSheet 删 5 个 case（只剩 6 个），注释里「11 张」改「6 张」，`.quickProfiles` 旧例改通用写法；`onManageProfiles` / `onAddNewResident` 回调及透传全拆（ChatView、ChatBottomBarViews、ChatMentionPaletteView、ResidentSubagentStore）。

## 已删：死数据 3（新口径：没展示、没可见消费者，连数据本身一起删）

| # | 删了什么 | 位置 | 定性依据 |
|---|---|---|---|
| 6 | `outboxDraining` @State | ChatView.swift:172（连 4 行注释一起删） | 全仓除声明外 0 引用。注释自称 §336 drain 重入闸，但 §451 提交泵（submitPumpThreads/submitPumpTasks）已接管，注释过期 |
| 7 | `echoTraces` @State＋赋值 | ChatView.swift:132（连 8 行注释）、:8835 赋值 | 声明注释自述「呈现不再读本缓冲（回响行读条目自带快照）」；物化直接用 `fetched`。只写不读 |
| 8 | `composerFocused` @State | ChatView.swift:653 声明、:9695 赋值 | 只写不读（另有一处测试注释提及，非代码，见下）。`onFocusChange` 回调改传空闭包 `{ _ in }` |

## 未删（留着，原因）

- **语音准备页 DictationPrepSheet**（ChatView:1328 blurScaleSheet）：活触发——DictationController:272 麦克风权限未定时置 `showPrep=true`；删挂载会断语音权限流程。它不是快开面。
- **文件打开页 FileOpenView**（ChatView:1919 blurScaleSheet）：活触发——fileQuoteBlock 点文件引用即开页；删挂载会断聊天内文件打开。它不是快开面。
- **其余 `.sheet` 快开面**：上下文仪表（context）、检查点（checkpoint）、导出（export）、交互预览（preview）、审批（approval）——系统 `.sheet` 懒挂载，不常驻耗算力，斜杠可见、按需显示，先生未令删。
- **面本体**：ProfilesView / ConnectorsView / ReasoningEffortSheet（设置页 / 模型设置页在用，单源在那边）。
- **思考折叠行「已处理 N 步」**：折叠可见、可展开，算展示，留。思考摘要插件、reasoning 存取、工具调用记录一律未动。
- **`windowTopSafeInset`**（ChatView:631）：只读不写、恒等于 62，但喂 `nativeFedTopInset` 可见布局——未删，见「请先生裁」。
- **测试注释残留**：Tests/OneDayAppTests/TopBarHitIntermittentTests.swift:64 注释提及 `composerFocused`（「生产 composerFocused 同一位的开关」），注释不影响编译，未动。

## 请先生裁

1. `windowTopSafeInset` 恒 62：改成字面量 62、删 @State，还是留着？（行为不变，只去一个误导性 @State）
2. DictationPrepSheet / FileOpenView 两处 blurScaleSheet：若坚持 6 个全删，这两处连同语音权限流程 / 文件引用打开功能一起去掉，还是改挂 `.sheet` 懒挂载？
3. 其余 `.sheet` 快开面（context / checkpoint / export / preview / approval）要不要也删？
4. 6 个快开面删后，聊天页顶栏「＋ …」入口若还有指向它们的项（待合流后真机核对），一并拆。

## 保留的功能（删后仍在）

- `/spawn 名字` 文字命令建分身、`/close` 关分身、＠召唤、常驻分身卡片 × 关闭、＠花名册
- `/reasoning` 文字命令：斜杠项删后输入 `/reasoning` 走 default 分支插文本发送，服务端命令接管
- 推理强度设置：模型设置页「推理强度与 Fast 档位」
- 档案 / 连接器：设置页直达
- 语音输入、文件引用打开、上下文仪表、检查点、导出、交互预览、审批面：均未动

## 验证

- 全仓残留引用 0：删的符号（5 个 show 旗、SpawnResidentSubagentSheet、SkillBundlesSheet、SkillBundlePreset、onManageProfiles、onAddNewResident、5 个 SheetCoordinator case）逐一 grep，0 命中；`reasoningEffort` 剩余命中全是模型层合法 plumbing（MoaView 绑定、HermesAdvancedModels `reasoning_effort` 字段）。
- `swiftc -parse` 7 个改动文件 0 error：ChatView.swift、ChatSlashCommandPalette.swift、ChatMentionPaletteView.swift、ChatBottomBarViews.swift、ResidentSubagentStore.swift、SessionPowerSheets.swift、SheetCoordinator.swift。
- 未跑构建 / 测试 / 模拟器（先生 17:57 停建令）；合流构建后跑回归＋真机点验：斜杠面板无 5 项、＠浮层无创建钮、`/spawn` 文字命令建分身、模型设置页推理强度仍在、设置页档案/连接器仍在。

## 本支待续（卡顿横扫）

删除是本支第一批；全页卡顿横扫（聊天页深查＋全部页面过一遍＋改造归因）继续，审计文档另出 `docs/all-pages-jank-sweep-20261206.md`。
