# 名字＋颜色扫查（320）

基线：本地 main `5511eba20`（319 尖）。分支 `work/name-color-sweep-320`，工作区 `~/build/oneday-namesweep`。

## 一、名字扫查（查＋改）

_待名字线交卷后补：改了哪几处（文件＋行号＋改前→改后）、待裁清单、提交号。_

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
