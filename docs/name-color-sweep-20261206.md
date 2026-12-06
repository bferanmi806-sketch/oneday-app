# 名字＋颜色扫查（320）

基线：本地 main `5511eba20`（319 尖）。分支 `work/name-color-sweep-320`，工作区 `~/build/oneday-namesweep`。

## 一、名字扫查（查＋改）

提交：`e92d247fe`（17 文件，32 行，只改名；只 `swiftc -parse` 轻验 17 文件全过，未跑构建／测试／模拟器；未动 main、未 push）。

### 已改 32 处

| 文件:行 | 改前 → 改后 |
|---|---|
| SettingsSupportViews.swift:692 | `© 2026 OneDay` → `© 2026 Hodie`（主线已裁） |
| Project.swift:77–103（10 处） | Info.plist 权限用途说明（局域网／日历／提醒／相册／相册写入／麦克风／面容／语音识别／相机／定位）`OneDay …` → `Hodie …`；相机那条「存进 OneDay 自己的文件夹」→「存进 Hodie 自己的文件夹」 |
| OneDayMac/LoginView.swift:45 | `Text("OneDay")` → `Text("Hodie")`（Mac 登录大字） |
| ConnectorsView.swift:1345／1349／1350／1355 | `OneDay 会按你的指令读取…`／`你可以选择 OneDay 能执行的操作`／`默认情况下，OneDay 会先询问确认…`／`OneDay 可能会按流程自动执行操作…` → 均改 `有天` |
| ConnectionSelfCheckView.swift:248 | `OneDay 连接自检报告` → `Hodie 连接自检报告` |
| HealthCheckView.swift:199 | `OneDay 体检报告` → `Hodie 体检报告` |
| DeviceSyncViews.swift:348 | `OneDay 设备同步诊断` → `Hodie 设备同步诊断` |
| QuickDeployView.swift:2046 | `OneDay 部署日志` → `Hodie 部署日志` |
| DemoMode.swift:73 | `OneDay 的智能体页…` → `有天的智能体页…` |
| DemoMode.swift:112 | `OneDay-1.0.5-313.ipa` → `Hodie-1.0.5-313.ipa`（Demo 假数据文件名） |
| FeedbackTypes.swift:34 | `希望 OneDay 增加什么能力…` → `希望有天增加…` |
| FeedbackTypes.swift:94 | `App 版本：OneDay v…` → `App 版本：Hodie v…` |
| FeedbackView.swift:116、FeedbackService.swift:160 | 邮件主题 `【OneDay 反馈】` → `【Hodie 反馈】`（两条发送路径） |
| DeviceViews.swift:259／265 | `…OneDay 会按需自动向你申请…`／`…OneDay 会自动附带本机实时上下文…` → `有天` |
| AgentShareCard.swift:57 | `OneDay-Agent-Card.png` → `Hodie-Agent-Card.png`（分享面板显示的图名） |
| GoalsStore.swift:1306 | `[OneDay 完成回执：…]` → `[Hodie 完成回执：…]`（全仓无代码回解析） |
| SkillHubViews.swift:298 | 技能作者 `OneDay Community` → `Hodie Community` |
| BotCharacterAvatarView.swift:270 | `.accessibilityLabel("一日伴")` → `.accessibilityLabel("天天")`（一日伴视觉角色资产名、注释均未动） |

### 撤下的 26 组（xcstrings＋配对 Swift 字面量，待颜色线合入后按清单重做）

原因：`Localizable.xcstrings` 被颜色线改过（分享 OneDay 一处），按规矩撤下本线全部 xcstrings 改动；配对 Swift 源字面量必须同撤，否则 `L10n.string`/Text 查键落空、英文／法文用户会看到中文原文（查键失败回落显示 key 本身）。每组＝Swift 源字面量与 xcstrings 键同步改（中文句 OneDay→有天；zh-Hans/zh-Hant 值仍含 OneDay 的一并改）。完整逐条原文见 `~/workspace/namesweep-320-report.md`。

1. ConnectView:333「OneDay，直连你的 Hermes 个人 AI 工作台」
2. VoiceSettingsView:133 语音试听句「你好，这是 OneDay 语音试听…」
3. ProactiveSettingsView:894「帮我调整一下 OneDay 的「每日动态」和「每日点子」计划」
4. ProactiveSettingsView:975「开启后，OneDay 仅通过官方接口…」
5. FeedbackView:530「感谢你花时间帮助 OneDay 变得更好」
6. AppIconPickerView:100「在主屏幕上以所选图标呈现 OneDay…」
7. LanguageSettingsView:26「更改后会立即应用到 OneDay」
8. Onboarding:361「…在 iOS 设置 → OneDay 里随时开启」
9. GoalBriefingViews:216「OneDay 目标简报」
10. AgentShareCard:98「OneDay 智能体」
11. LedgerBoard:52「OneDay 发起」
12. ImageViewerView:452 `OneDay图片.png` → `Hodie图片.png`
13. SettingsCatalog:564「使用 OneDay 的条款」
14. SettingsCatalog:549「关于 OneDay」
15. ExternalSessionImportView:267「导入选中的 %@ 条会话到 OneDay」
16. ConnectorsView:1438「连接后，OneDay 会通过你的 Hermes 服务器…交换授权信息」
17. LoginView:47（Mac）「…开始在 Mac 上用 OneDay」
18. SettingsSupportViews:848 隐私首段（两处 OneDay→有天，`oneday.didichou.site` URL 不动）
19. SettingsSupportViews:852「OneDay 没有账号体系…」
20. SettingsSupportViews:880「OneDay 面向能够自行部署与管理个人服务器的用户」
21. SettingsSupportViews:891「OneDay 是由知和数智开发的原生客户端软件」
22. SettingsSupportViews:903「…不利用 OneDay 从事违法违规…」
23. SettingsSupportViews:907「OneDay 客户端以开源形式发布于 GitHub 仓库…」
24. SettingsSupportViews:911「…OneDay 按「现状」和「现有」提供…」
25. SettingsSupportViews:915「…停止使用、断开连接或卸载 OneDay…」（`oneday.didichou.site/terms` URL 不动）
26. SettingsSupportViews:184「不会。OneDay 没有账号体系…」

另：36 条 xcstrings 键无仓内调用点、四语值已是 Hodie/有天（欢迎来到 OneDay、OneDay 设置页、OneDay 文件夹系、智能体可调用系等），显示已正确，键是查找键、改键有查键落空风险，故不动；「分享 OneDay」已由颜色线在 `90d8d6984` 改为分享 Hodie，本线未碰。

### 待裁清单（名字＋改／不改的代价）

1. **「OneDay 开源」行标题**（SettingsSupportViews:681，链 `github.com/yyyyymmmmm/oneday-app`）：改→标题 Hodie 与仓库名 oneday-app 不一致，彻底改名涉仓库改名＋全部外链，跨仓库动作；不改→关于页唯一英文旧名残留，但该标题本就是指仓库，保留帮用户认出项目。
2. **「OneDay 系统轮」「OneDay 目标」活动名**（HubCron:17-30 前缀匹配）：改→须服务端 cron 任务改名＋客户端匹配规则同步，两边同发，否则旧任务认不出；不改→活动／定时任务列表继续出现 OneDay。
3. **「OneDay 每日动态」「OneDay 每日点子」定时任务名**（ProactiveSettingsView:37-38，按名精确匹配服务端 CronJob）＋技能定义（`oneday-daily-briefing` 等）：改→服务端任务改名＋技能重部署；不改→定时任务页继续出现 OneDay。
4. **「OneDay 开源项目」xcstrings 键**：无调用点、值已正确；改→仓外查键方落空风险，不改代价为零。建议不动。
5. **ReleaseNotes:33-34**（0.51.2 历史条目，一日伴品牌引导／「一日伴日轮」主题）：历史记录且 `entries` 全仓无引用、无处展示；改→改写历史，不改代价为零。建议不动。
6. **「OneDayBackup-」备份文件名前缀**：改→恢复端若按前缀匹配会认不出旧备份，需先核恢复逻辑；不改→导出文件名留一次 OneDay。
7. **bundled 技能文档**（`hermes-native-skills-cn` 两份副本一致）：deploy-config.json 的 platform_hints、AGENTS.md 里的 OneDay 客户端自称；改→随技能包重部署，CHANGELOG 是历史不宜改；不改→智能体可能在对话里向用户复述 OneDay。
8. **「# 口味信号（OneDay 客户端自动追加…」**（TasteSignalOutbox:123）与本机实时上下文标签：均非用户可见（后者明标勿向用户复述），服务端技能可能按字面识别；建议不动或随技能包一并改。

### 确认未动

bundle id、模块／类型名、文件名、URL、仓库名、代码标识符、注释、测试名；HTTP 头、MCP 客户端名、内部目录／文件名、`OneDayVersionLabel`（productName 早已是有天／Hodie）。天天／Hodie 混用扫查：Swift 里助手名已统一是天天，Hodie 仅 AppLockStore:69「确认是你本人在打开 Hodie」一处且已正确；iOS 与 Mac 的 CFBundleDisplayName 均已是 Hodie。

## 二、颜色清单（只查未改）

方法：Mac 工作区 `~/build/oneday-namesweep`，HEAD `5511eba20`；只读审计，零写入。先读 `~/workspace/white-sweep-checklist-20261206.md`，其已修 6 处与 adjudicated 不改项均未重复列。grep 口径：`Color(hex:`（45）、`#RRGGBB`（139）、`Color(red:`（78）、`UIColor/NSColor(red:`（23）、`.black/.white`（273）、`Color(white:`（25）、`.gray`（4）、`scrollContentBackground(.hidden)`（45）、`background(Color.clear)`（3）、`TideBackgroundView`（4）、系统色（约 180）。List 覆盖核对法：`settingsListLayout()`（SettingsView:1694）已含 `.listRowBackground(Palette.surface)`＋`.background(IvoryTideColors.paper)`，其使用者全覆盖；其余文件按 List 数 vs 行底数核对＋关键点读上下文。

### A. List／Form 行底缺失（9 处，5 页）——应走 `Palette.surface`

| 页面 | 位置 | 现状 | 应走 |
|---|---|---|---|
| 全部对话页 AllConversationsView.swift | :450、:476、:506、:623、:647 | 5 个 `.plain` List＋`scrollContentBackground(.hidden)`，文件内 0 处 `listRowBackground`，行回落系统底 | `Palette.surface` |
| 全局搜索 GlobalSearchView.swift | :94 | `insetGrouped` List＋`.background(Palette.settingsBG)`，0 处行底 | `Palette.surface` |
| 预设编辑 PresetEditorView.swift | :96 | Form＋`settingsFormLayout()`，文件内 0 处行底 | `Palette.surface` |
| 档案详情编辑 ProfileDetailEditSheet.swift | :189 | 同上 | `Palette.surface` |
| 供应方编辑 ProviderEditorView.swift | :169 | 同上 | `Palette.surface` |

机制缺口：`settingsFormLayout()`（SettingsView:1684）只有 `scrollContentBackground(.hidden)`＋`.background(IvoryTideColors.paper)`，**没有** `settingsListLayout()` 同款行底机制，21 个使用文件全靠各行自补行底；除上面 3 个外其余 18 个文件内有行底。

### B. 写死 hex／Color(red:)（36 处，10 页）

| 页面 | 位置 | 现行色值 | 应走 |
|---|---|---|---|
| 语音设置 VoiceSettingsView.swift | :46 | tint `Color(hex: 0x5856D6)` 紫 | `Palette.primary` 或新增强调令牌 |
| 连接器 ConnectorsView.swift | :1470 | 渐变 `0x1677FF`／`0x0052D9`（开启态） | `Palette.primary` 系 |
| 连接器 ConnectorsView.swift | :1471 | `0x8E8E93`×2（关闭态灰） | `Palette.inkMuted` |
| 连接页 ConnectView.swift | :30、:36 | `#367BF6`／`#5695FF` 深浅档强调蓝（注释称腾讯蓝） | `Palette.primary` |
| 顶栏面板 TopAnchoredPanel.swift | :51 | errorText `Color(red: 1.0, 0.45, 0.42)` | `Palette.danger` |
| 定时总览行 CronOverviewRow.swift | :119、:120 | 金 `UIColor #C9962E`／`#E6B036`（深／浅档角标） | `Palette.warning` 或新增语义令牌 |
| 身份卡 HubIdentitySection.swift | :217、:218、:222、:223、:235、:236、:240、:241 | 参照采样暖棕 `#57493B/#7C6B59/#77644C/#AB8D71`、深红 `#571216/#7B1C20/#6E1F28/#962C36`（双档手写） | 语义令牌，或裁决保留参照采样 |
| 保险库请求卡 VaultRequestCardView.swift | :296、:297 | 青绿卡面渐变 `Color(red: 0.12,0.38,0.34)`／`(0.08,0.28,0.26)` | 语义令牌，或裁决保留 |
| 演示客户端 DemoHermesClient.swift | :1072、:1076 | `UIColor(red: 0.85,0.91,0.98)` 浅蓝底、`UIColor(red: 0.1,0.25,0.55)` 深蓝字（仅演示模式可见） | `Palette.fillSecondary`／`Palette.primary` |
| 远程桌面 HermesNativeRFBLiveView.swift | :40、:41 | Web CSS `background:#FAF8F3`／dark `#17161A`（与令牌同值、手写重复） | `IvoryTideColors.paper`（浅／深档） |
| 文件类型图标 FileTypeIconView.swift | :96、:98、:100、:102、:104、:106、:108、:110、:112、:114、:116、:118、:120、:122 | 7 类文件×底／折角双色（红／蓝／绿／橙／棕／紫／灰／粉／灰蓝／青／黄／灰） | 新增文件类型语义令牌，或裁决保留 |

### C. 系统色（139 处，最多的一类）——自适应深浅、未走令牌

**iOS 主 App（53 处，21 页），多为 `SettingsRowIcon`／`SettingsValueRow` tint 与状态色：** MemoryViews.swift:276（.indigo）、:283（.teal）；ConnectorsView.swift:588（.orange 启用态）；ChatDiagnosticsView.swift:33（.indigo）；ConnectionSelfCheckView.swift:46（.green）；AppLockPadlockView.swift:694（.red 前景）；AddDeviceView.swift:272（.indigo）、:283（.green）、:291（.blue）、:297（.teal）；CronViews.swift:567（.blue）；HealthCheckView.swift:64（.mint）；AppIconPickerView.swift:115（.red 前景）；SkillHubViews.swift:46（.indigo）、:420（.indigo）、:430（.blue）、:432（.purple）、:435（.blue）、:731（.green）、:732（.orange）、:733（.red 安全三态）；CloudComputerViews.swift:24（.blue）；MemoryPowerSheets.swift:303、:313（.purple）；SessionPowerSheets.swift:297、:311（.orange）、:658（.blue）；MainSessionView.swift:22（.teal）、:66（.blue）、:73（.indigo）、:83（.teal）、:91（.orange）、:120（.blue）、:127（.indigo）、:135（.orange）、:150（.green）；ExternalSessionImportView.swift:196（.blue）；ACPEditorApprovalView.swift:117（.blue）；SkillsViews.swift:675（.orange 启用态）；GatewayView.swift:62（.blue）、:70（.indigo）、:265（.teal）、:273（.orange）、:282（.blue）、:288（.purple）；GitWorktreeWorkbenchView.swift:210（.orange／.green 暂存切换）；QuickDeployView.swift:1824（.blue 部署主钮）；MCPCatalogViews.swift:39（.teal）、:209（.teal）、:219（.green）、:221（.teal）、:224（.orange）。应走：图标 tint→新增图标 tint 语义令牌（或沿用 `BadgeGradient`／`BrandTint` 体系）；状态色→`Palette.success`／`.warning`／`.danger`；主钮→`Palette.primary`。

**小组件 OneDayWidgets.swift（12 处，1 页）：** :26、:92 品牌蓝 `Color(red: 0, 0.322, 0.851)`≈`#0052D9`；:117、:149、:161 浅蓝 `Color(red: 0.42, 0.65, 1)`（:161 为 `keylineTint`）；:55、:103 `.orange` 待审批圆点；:70、:81、:116、:148 `Color.red` 失败态（:81 同行另含品牌蓝）。应走：品牌蓝→`Palette.primary`（需确认 Widget target 可否引用 OneDayDesign）；状态→`Palette.danger`／`.warning`。

**macOS OneDayMac（74 处，36 页，按文件→行；只按行号分组、未逐行定元素，抽查 3 处均为状态／前景系统色）：** MacVaultDetailView.swift:97、185；MacVaultView.swift:139；MacFeedDetailView.swift:97；MacIdeaDetailView.swift:158；MacMarkdownView.swift:226、228、232；MacHubPairingView.swift:36、99；MacMenuBarView.swift:31、32、33、148；MacGoalsView.swift:87；MacHubEnvView.swift:49；MacHubDelegationView.swift:24；MacSessionListView.swift:29；MacHubView.swift:93；MacBriefView.swift:43；MacHubAuditView.swift:28、54、77、87、93、119；MacHubGatewayView.swift:58；LoginView.swift:20；MacHubMemoryView.swift:79；MacMessageRow.swift:28、31、149、153、155；MacVaultRequestCard.swift:46、52、57、89、141；MacGrantsView.swift:42、97、106；MacApprovalsWindowView.swift:56、109、120、201；MacHubCronView.swift:78；MacGoalDetailView.swift:135；MacHubWebhooksView.swift:23、76、93；MacHubPresetsView.swift:39；MainShellView.swift:209；MacHubKanbanView.swift:103；MacFeedView.swift:99；MacApprovalDockView.swift:76、86、116；MacQuickEntry.swift:115、154；MacChatView.swift:31、298、323；MacVaultEditView.swift:97、106；MacHubConnectorsView.swift:27；MacWriteGateCardView.swift:38、43、95、101、121；MacHubMonitorsView.swift:37、70；MacGoalFormView.swift:49。应走：同 iOS（状态→`Palette` 语义，图标 tint→tint 令牌）。注：Mac 侧全部是自适应系统色、无写死 hex，优先级低于 A／B。

### D. 自造灰（4 处，4 页）——应走 `Palette.inkSecondary`／`.inkMuted`

MainSessionView.swift:112（`tint: .gray`）；GatewayView.swift:294（`tint: .gray`）；MacMarkdownView.swift:230（`.gray` 前景）；MacMenuBarView.swift:34（`.gray` 未连接态）。

### 已覆盖／跳过（注明，不计入）

- 关于页整页（修法线在改；本仓无独立 AboutView.swift，关于内容在 SettingsView／SettingsSupportViews 内，未列）。
- FeedView.swift:712、:844 两处 List 背景（修法线）；FeedView.swift:2172 TextEditor 在深色卡上、白字有意，不列。
- TideBackgroundView：动态／聊天／全部对话页三处 FeedView:240、ChatView:1259、AllConversationsView:211（修法线）；全仓其余用量为零（定义 IvoryTideViews:15 除外）。
- DynamicPresenceOrbView.swift 全文件。
- 316 白底横扫已修 6 处未重复列；清单 adjudicated 不改项未重复列。
- 经核对已覆盖的 `scrollContentBackground(.hidden)` 页（文件内行底数≥List 数或走 `settingsListLayout()`）：SettingsView、AppearanceView:347、ConnectorsView:499、GoalFormViews:70／:160、ChannelPairingScaffold:329（同文件 6 处行底）、SkillHubViews、MemoryPowerSheets、SessionPowerSheets、SkillsViews、CronBlueprintViews、EnvVarEditorView、NotificationsView、EmptyCleanupView、IdeasView、MCPCatalogViews、KanbanTaskDetailView、LedgerDetailView、ContextMeterSheet、ServerInternalsViews、SettingsSupportViews、MemoryEntriesViews。`#RRGGBB` 命中除 B 类与注释外无其余代码命中。

### 附录：有意／内容色（不计入 188 处）

品牌数据驱动：ConnectorBrandIcons.swift:161（`spec.bgHex`）、DeviceViews.swift:115／:658（`calendarColorHex`）、OneDayCore/HermesMCPBrandCatalog.swift 全表 `bgHex`（第三方品牌底色数据）；固定 artwork 复刻：DeviceViews.swift:74／:140／:144／:170–172／:181（日历／提醒事项图标）；角色美术 BotCharacterAvatarView.swift 全文件（数据驱动元组）；锁屏／登录美术 AppLockPadlockView.swift 各 `Color(red:)` 行（先生裁定双档配色）、LoginParticleRingView.swift:489–491／:556–557／:621–622；深色面板／终端：CloudComputerTakeoverView、TopAnchoredPanel、InlineAgentCardsView、HostPTYTerminalView:173–177（终端调色板）、ImageViewerView:104、ImageZoomViewer:89；遮罩／阴影／蒙版：BlurScaleModal:108、MultiDetentSheet:207、SharedElementCardExpand:158、AttachmentPanelView:470、ChatView:7741／:8317–8391、ProcessInlineView／ReasoningBlock 黑渐变（mask）、InkDropThemeFlip、CapsuleDripRefresh、SkeletonShimmer；白字前景（彩色／深色底上）与 `.black.opacity` 阴影（全仓约定）；令牌定义本身 Palette.swift、IvoryTideTokens.swift、PaletteCSS.swift、ChatTheme.swift（用户主题档）；已走令牌体系的 `BadgeGradient`（SkillsViews:1044／:1116–1154）、`BrandTint`（MessagingChannelsSettingsView:302–306）；测试文件未列；DrawerContainerView.swift:454 `.white` 蒙层有 2026-12-05 真机定因注释，不列；VaultRequestCardView:705 深档 `#111111` 钮字有逐款对比度实算注释，不列。

## 总结

共 72 页、188 处，最多的是系统色（139 处，约占 74%）。

两点提醒：① `settingsFormLayout()` 缺行底机制是 A 类的根因，补一行可收口 21 个 Form 页；② C 类系统色全部自适应深浅、无视觉翻车风险，修法优先级建议排在 A（行底回落系统底）与 B（写死强调色）之后。
