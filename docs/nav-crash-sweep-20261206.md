# 导航闪退全栈横扫审计（318）

- 日期：2026-12-06；基线：main `08aa3cde`；分支：`work/nav-crash-sweep`
- 先生原话（18:12）：「我说了不只有反馈界面好几个页面都有这个问题」
  （16:47 已说过「类似问题不少」，主线此前收窄到反馈＋服务器两处，漏了）
- 新并入症状（18:22）：「现在点点自动开目标，就这几个页面咋这么卡，
  就是导航栏切换卡」——点行推页时导航切换很卡、很顿
- 结论先行：全栈查完，**同病 17 页**（全部是「目的页体内 blurScaleSheet
  内容含 NavigationStack，推页时被宿主 eager 构造」）；**推页卡顿与闪退
  同根**，就是这 17 页在推页过渡期构造嵌套导航子树；其余目的页静态上
  无重活证据。修法分三层：317 已有宿主层延后挂载（治本）＋本支栈级
  防重（兜底）＋回归探针（防复发）。

## 1. 已知根因（e5155a49，已进 317）

1. **反馈单点崩**：FeedbackView 体内诊断预览 sheet 嵌 NavigationStack
   ＋内层 .sheet；`blurScaleSheet` 的 overlay 在 body 求值时就调
   `content()` 闭包，推页过渡期构造嵌套导航顶坏外层 `boundPathChange`。
   二分 5 笔实证（占位目的页不崩、裸 body 不崩；摘 PhotosPicker 仍崩、
   停 onAppear 仍崩、整表单换占位仍崩、只停 .sheet 仍崩）。
2. **服务器双击崩**：Button 行 path 塞重复值 `[.serverDetail, .serverDetail]`；
   SwiftUI 导航列无法区分两个相同值，`boundPathChange` 抛错。
   第一下没反应（推页卡住）、第二下炸，与真机一致。

## 2. 方法

- 枚举口径：设置栈 `navigationDestination(for: SettingsRoute.self)`
  全部目的页＋栈内 14 处 `NavigationLink(value:)` 目的地＋动态栈
  （FeedView:170）全部目的页＋聊天栈快开面。
- 逐页静态查三件事：①体内是否在推页时就构造嵌套 NavigationStack／
  内层 .sheet／blurScaleSheet 内容（与反馈同构）；②是否可能塞重复值；
  ③（卡顿档）推页时是否求值重内容、挂嵌套导航、做重初始化。
- 全 App `NavigationStack` 共 107 处；设置栈与动态栈的目的页里，
  所有嵌套导航都走 `blurScaleSheet` 内容（推页时被宿主 eager 求值）
  或原生 `.sheet`（懒求值、安全）；目的页主 body 里没有直接嵌套栈。
- 不许只写「都查了」：下表逐页给证据行号。

## 3. 栈结构（基线 08aa3cde）

### 设置栈

- `NavigationStack(path:)`：SettingsView:60，`@State path: [SettingsRoute]`
- `navigationDestination(for: SettingsRoute.self)`：SettingsView:138，
  `settingsDestination` 覆盖约 40 路由，含 `agent(AgentRoute)` 子路由：
  memory / skills / toolsets / delegation / cron / serverSessionDetail /
  mcp→ConnectorsView / devicePermissions / plugins / hostPTY /
  customEndpoints / botMode / gitWorkbench / localModels / botRoster /
  providerOAuthPortal / messagingOnboardingRelay / workspaceFiles /
  nativeDisplayEvents
- 入队点：`settingsNavRow` :892（`path.append(route)` :902）；用量回调
  :327（`path.append(.usage)` :337）；整段替换 :699（`path = [route]`）；
  `consumePendingRoutes` :985-993（`path = [route]` / `path = [.agent(route)]`，
  触发在 :129/132/135 的 onAppear/onChange）
- `NavigationLink(value:)` 栈内 14 处：SettingsView:1172（usage）、
  SettingsSupportViews:319/331（feedback bug/feature）、:483
  （connectionSelfCheck）、:494（healthCheck）、:597（help）、:598
  （feedback other）、:663（通用 route）、ProfilesView:56（identity）、
  BotRosterView:106（profiles）、:115（agent botMode）、
  QuickDeployView:2139（hostPTY）、:2176（skills）、IdentityDetailView:116
  （serverDetail）。栈外另有 HermesChannelView:177、FilesView:894（各有自家栈）。

### 动态栈

- `NavigationStack(path:)`：FeedView:170，`@State path = NavigationPath()`（:62）
- Route 仅两 case：`post(String)`、`ref(BridgeFeedRef)`
- `navigationDestination`：FeedView:337，`routeDestination` 约 :602
  （post→FeedPostDetailView；ref→`refDestination`：idea→IdeaDetailView、
  goal/briefing→GoalDetailView、task→KanbanTaskDetailView、
  monitor→MonitorDetailView）
- 入队点（修前）：:627（详情内 ref 回调）、:1156 `openPost`、
  :1167 `resolveFeedOpen`、:1301 ref chip Button；整段重置 :644 与
  tabRetapTick（重置点不动）

## 4. 清单 A：同病（17 页）

全部是「blurScaleSheet 内容含 NavigationStack，推页时被宿主 eager 求值」，
与反馈同构。317 的 `860db106`（BlurScaleModalHost 加 `contentMounted` 态，
只在打开或退场动画期间挂载内容）已在宿主层兜底全部 17 页；本支负责
审计＋栈级防重＋验证。

| # | 页 | 证据 | 备注 |
|---|---|---|---|
| 1 | FeedbackView 诊断预览 | FeedbackView:98/571 | 已知，317 已修（e5155a49 出现后才挂＋860db106） |
| 2 | CloudComputerDetailView 凭据表单 | CloudComputerViews:612-614 | 主机详情页内 |
| 3 | QuickDeployView 安装范围表单 | QuickDeployView:1529-1530 | |
| 4 | QuickDeployView 部署日志 | QuickDeployView:1538（deployLogsSheet :1990） | |
| 5 | QuickDeployView 待决 | QuickDeployView:1568（pendingDecisionsSheet :1927） | |
| 6 | LocalModelsManagerView 仓库文件列表 | LocalModelsManagerView:85-86（.agent(.localModels)） | |
| 7 | ProfileExportSheet | ProfilesView:172-173（本体 root 即 NavigationStack :992） | |
| 8 | MCPServerDetailView | ConnectorsView:188/701（本体 root 即 NavigationStack :747，经 detailSheet(for:)） | 同文件 :2366 原生 .sheet 内同 struct 实例判安全 |
| 9 | InstallCustomPluginSheet | AgentPluginsView:118-119（本体 root 即 NavigationStack :575） | |
| 10 | AddReminderView | DeviceViews:834-835（本体 root 即 NavigationStack :951） | |
| 11 | AddCustomEndpointSheet | CustomEndpointsAndPoolView:83-84（本体 :331） | |
| 12 | AddCredentialPoolKeySheet | CustomEndpointsAndPoolView:88-89（本体 :498） | |
| 13 | WorkspaceFilesBrowserView 内编辑文件表 | HermesNativeCapabilitiesViews:862-863（.agent(.workspaceFiles)） | |
| 14 | CronBlueprintPickerView | CronViews:147（本体 root 即 NavigationStack，CronBlueprintViews:84） | |
| 15 | CreateSkillSheet | SkillsViews:130（本体 root 即 NavigationStack :37） | |
| 16 | 聊天栈快开档案面 | ChatView:1234（内容 `NavigationStack { ProfilesView() }`） | 聊天栈，非设置／动态栈 |
| 17 | 聊天栈快开连接器面 | ChatView:1260（内容 `NavigationStack { ConnectorsView() }`） | 聊天栈，非设置／动态栈 |

## 5. 清单 B：同病疑似

| 项 | 定性 | 证据／说明 |
|---|---|---|
| 动态栈双击塞重复值 | 疑似（理论风险，无崩溃证据） | NavigationPath 四处入队点连续点同一帖／同一引用会再塞一个；本支已加 `appendFeedRoute` 0.6s 防抖（见 §8） |
| NavigationLink 14 处双击 | 疑似→已兜底（见 §7） | 原结论「Link 机制无罪、行离屏形不成双击」先生不认；反馈本身就是 NavigationLink 推页单点崩，证明 Link 路径同样会把病带进过渡期 |
| HermesChannelView:177、FilesView:894 的 NavigationLink | 疑似（另两个栈，未在本支处理） | 各有自家栈，同 guard 形态可推广；建议 319 另起一支或合流时顺带 |
| 860db106 的 onAppear 已打开态边界 | 疑似 | 宿主层延后挂载依赖打开态；若某面在已打开态下 onAppear，内容挂载时序需合流构建后实测 |
| 聊天栈其余快开面 | 无病（已查） | :1247（SpawnResident）、:1314（skillBundles）、:1328（dictation）、:1919（fileOpen）内容无 NavigationStack；:1284 原生 .sheet 懒求值 |

## 6. 清单 C：无病

- **原生 `.sheet`／`.fullScreenCover` 懒求值，推页时不构造**：
  TokenBudgetEditor（SettingsView:1232）、ReleaseEvidenceCardView
  （SettingsSupportViews:606）、CreateProfileSheet／ImportProfileSheet
  （ProfilesView:154/159）、AddComputerView（CloudComputerViews:215）、
  AddCustomMCPServerSheet（ConnectorsView:192）、GitDiff／Commit／
  AddWorktree（GitWorktreeWorkbenchView:139/142/148）、
  CreateSpecialistBotSheet（BotRosterView:145）、CronJobFormView
  （CronViews:142/361，IdeasView:957）、DelegationModel／
  ProfileRoutesEditor（DelegationRoutingView:83/96）、MemoryAdvancedView
  （MemoryViews:71）、EventEditView 与 NativeColorPickerSheet
  （UIViewControllerRepresentable）、ProactiveConsentSheet（无导航）、
  各页 `.sheet(item: $shareItem)` 分享、`.fullScreenCover`
  （HermesNativeCapabilitiesViews:1078）。
- **目的页无嵌套导航**：ServerDetailView、ModelSettingsView、EnvVarsView、
  UsageDetailView、GatewayView、VoiceSettingsView、NotificationSettingsView、
  AddDeviceView、PairingManagementView、ChatDiagnosticsView、CrashReportsView、
  MainSessionView、AISettingsAuditView、SecurityGuardrailsView、
  ACPEditorApprovalView、ExternalSessionImportView、HealthCheckView、
  ConnectionSelfCheckView、LanguageSettingsView、ReactionSettingsView、
  IdentityDetailView、MessagingChannelsSettingsView、HostPTYTerminalView、
  BotModeCollaborationView、ServerSessionDetailView、ToolsetsSettingsView、
  HelpView／AboutView／LegalDocumentView（均在 SettingsSupportViews.swift 内）。
- **动态栈目的页无病**：FeedPostDetailView（FeedView:1451，全文无嵌套导航／
  blurScaleSheet）；IdeaDetailView（IdeasView:742，无嵌套导航／
  blurScaleSheet）；GoalDetailView、KanbanTaskDetailView、MonitorDetailView
  无命中。IdeasView:123 的 NavigationStack 是点子页自身根栈，不是被推
  目的页的嵌套栈。

## 7. NavigationLink 14 处重验结论

先生 18:12 不认「Link 机制无罪」——认得对。重验证据：

- 反馈崩溃本身就是 NavigationLink 推页（SettingsSupportViews:598
  feedback other，及 :319/331 bug/feature）单点崩，证明 Link 路径
  同样会把「目的页体内 eager 构造」带进推页过渡期；「行离屏形不成
  双击」只在推页已完成时成立，过渡期约 0.35s 内行仍在屏上、可命中，
  第二下仍能 append。
- 因此不逐处打补丁，改走栈级通用兜底：本支在 SettingsView 的
  `.navigationDestination` 后加 `.onChange(of: path)`，连续重复值即
  `path.removeLast()`（见 §8）。合法往返不连续，不受影响。
- 与 317 的 `pushSettingsRoute`（拦 Button 行）互补：Button 行在入口
  拦，Link 与整段替换在栈级兜底。

## 8. 推页卡顿档（先生 18:22 新报）

症状：「点点自动开目标，就这几个页面咋这么卡，就是导航栏切换卡」。

### 已定位（与闪退同根）

卡顿就是这 17 页在推页过渡期干的活：blurScaleSheet overlay 在 body
求值时调 `content()`，把嵌套 NavigationStack 及其整棵子树（列表、
表单、再内层的 sheet）一次性构造出来，推页动画帧被吃掉；轻则卡顿、
重则顶坏 `boundPathChange` 崩掉。**卡顿与闪退是同一根因的轻重两档**，
不是两个病。

修法与闪退同口径：推页过渡期只挂轻壳、重内容出现后再挂——

- 317 `860db106`：BlurScaleModalHost 加 `contentMounted` 态，只在打开
  或退场动画期间挂载内容，关后 0.45s 卸载（退场 0.42s）。17 页的卡顿
  主因由它一次性治。
- 317 `e5155a49`：FeedbackView 诊断预览只在出现后挂
  （`diagnosticsPreviewReady` 旗）。

### 无重活证据（其余目的页）

对 16 个目的页文件扫 `.task`／`onAppear`／`init(`／`VStack{`／`List{`：

| 文件 | .task | onAppear | init( | VStack{ | List{ |
|---|---|---|---|---|---|
| FeedbackView.swift | 0 | 1 | 2 | 0 | 0 |
| SettingsSupportViews.swift | 1 | 1 | 0 | 0 | 3 |
| CloudComputerViews.swift | 2 | 0 | 0 | 0 | 2 |
| QuickDeployView.swift | 1 | 0 | 0 | 0 | 4 |
| ConnectorsView.swift | 1 | 0 | 2 | 0 | 2 |
| ProfilesView.swift | 4 | 0 | 3 | 0 | 1 |
| LocalModelsManagerView.swift | 1 | 0 | 0 | 0 | 4 |
| AgentPluginsView.swift | 1 | 0 | 9 | 0 | 1 |
| DeviceViews.swift | 3 | 0 | 0 | 0 | 4 |
| CustomEndpointsAndPoolView.swift | 1 | 0 | 0 | 0 | 1 |
| HermesNativeCapabilitiesViews.swift | 3 | 0 | 0 | 0 | 4 |
| SkillsViews.swift | 3 | 0 | 1 | 0 | 2 |
| CronViews.swift | 3 | 1 | 2 | 0 | 3 |
| CronBlueprintViews.swift | 1 | 0 | 1 | 0 | 2 |
| IdeasView.swift | 2 | 1 | 0 | 0 | 1 |
| FeedView.swift | 3 | 2 | 6 | 0 | 2 |

读法：`.task` 是异步、不堵过渡期；`List` 懒渲染；`VStack{` 零命中
（无大列表 eager 展开）；`init(` 多为轻量构造。**静态上没找到第二种
独立的卡顿机制**。本支因此不另加卡顿补丁——若合流构建后真机仍卡，
下一步是 Instruments Time Profiler 量测，不是继续静态猜。

### 疑似量测（若 317 后仍卡，先查这三页）

- QuickDeployView（4 个 List＋.task）：目的页本体最重的一档
- ProfilesView（4 个 .task＋3 个 init）：同上
- DeviceViews（4 个 List＋3 个 .task）：同上
- 另：FeedPostDetailView 推页（帖内容渲染）无重活证据，但推页频率
  最高，体感卡先看它

## 9. 本支修法（提交 f218692a）

1. **设置栈栈级防重**（SettingsView.swift）：`.navigationDestination`
   后加 `.onChange(of: path)`，连续重复值即 `path.removeLast()`。
   兜底 NavigationLink 与整段替换漏网的重复；去重在同一更新周期内
   完成，onChange 再触发时条件已不成立，不会循环。
2. **动态栈防重**（FeedView.swift）：新增 `appendFeedRoute(_:)`
   ＋`lastFeedAppend`（0.6s 防抖，同一路由 0.6s 内第二下拦），
   替换四处入队点（:627、:1156、:1167、:1301）；整段重置点不动。
3. **回归探针**（新建 `Tests/OneDayUITests/NavCrashSweepProbeTests.swift`，
   5 用例，见 §10）。
4. **本审计文档**随提交进 worktree。

与 317 的合并不冲突：e5155a49 改的是 `pushSettingsRoute` 函数、
settingsNavRow（:892/:902）、用量回调（:327/:337）；860db106 改的是
BlurScaleModal.swift；本支只动 SettingsView 的 navigationDestination
后一段与 FeedView 四处入队点，区域不重叠。注意：本支基线里
SettingsView:337（`path.append(.usage)`）与 :902（`path.append(route)`）
仍是裸 append——317 合入后它们走 pushSettingsRoute，本支的 onChange
留作第二道防线。

只过 `swiftc -parse`（0 error），未构建未测；复现与点验等合流构建后再补。
不碰 317、不动 main、不 push、不合 main。

## 10. 回归探针（NavCrashSweepProbeTests.swift，5 用例）

| 用例 | 覆盖 |
|---|---|
| testServerRowDoubleTapNoCrash | 服务器行双击（复现 316 真机第一下没反应、第二下闪退） |
| testFeedbackSingleTapNoCrash | 反馈页单点（复现 315 点一下就崩；候选文案「意见反馈／提交反馈」） |
| testQuickDeployPushNoCrash | 快速部署推页（同病页，推页本身即回归点，不开 sheet） |
| testLocalModelsPushNoCrash | 本地模型推页（同病页） |
| testFeedPostDoubleTapNoCrash | 动态首帖双击（动态栈防抖） |

双击用坐标连点（0.12s 间隔），复现「第二下落在推页过渡期内」；
寻址按 SmokeGateUITests／FeedIdeasProbeUITests 已有模式
（drawer.open→齿轮「设置」→滚动找行；动态走 tabBars）。
行文案漂移时只改文件内 LABEL 常量。聊天栈快开面（ChatView:1234/1260）
探针未覆盖——进设置栈的路走不通，需合流构建后真机手点验证。

## 11. 待验证（合流构建后）

1. 跑 `NavCrashSweepProbeTests` 全 5 用例（＋317 的
   `ServerDoubleTapProbeTests` 全 5 用例），双击类用例重点看
2. 真机逐页手点 17 页同病页：推页不崩＋切换不卡（卡顿体感＋帧率）
3. 聊天栈快开档案面／连接器面手点验证
4. 若 317 后仍卡：Instruments Time Profiler 量 QuickDeploy／Profiles／
   DeviceViews 三页（§8 疑似量测），不要再静态猜
5. HermesChannelView:177、FilesView:894 两栈的同 guard 推广，建议 319 另起一支

## 附：交卷说明

- 审计时「第一笔落码 15 分钟」目标因审计深度（107 处 NavigationStack
  逐页定性＋卡顿档加查）已过，修法提交 f218692a 已落，探针＋文档
  随第二笔提交，交卷时如实说明。
- 本支不含 317 的三处去重（CI 修三份同款只留一份由 317 协调者处置）。
