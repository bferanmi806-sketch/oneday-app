# 颜色清单修法（320）— docs/color-sweep-fix-20261206.md

基线：本地 main `5511eba20`（319）。分支：`work/color-sweep-fix-320`，工作区 `~/build/oneday-colorfix2`。
来源：名字颜色扫查线 `docs/name-color-sweep-20261206.md`（颜色清单共 72 页、188 处，四类）。
顺序：先 A 后 B，C 类最后，D 类随手。只 `swiftc -parse` 轻验，未跑构建／测试／模拟器（停建令）。

## 计数总账

| 类 | 清单数 | 已修 | 剩 |
|---|---|---|---|
| A 行底缺失 | 9 | 9 | 0 |
| B 写死 hex | 36 | 36（其中 24 处裁决保留，见下） | 0 |
| C 系统色 | 139 | 127（iOS 53＋macOS 74） | 12（小组件） |
| D 自造灰 | 4 | 4 | 0 |
| 合计 | 188 | 176 | 12 |

## A 类（提交 `ad0e7e73b`，3 文件，+7 行）

根因：`settingsFormLayout()`（SettingsView:1684）只有隐藏系统底＋铺纸色，没有 `settingsListLayout()` 同款行底机制，21 个使用文件全靠各行自补行底。

- `SettingsView.swift`：`settingsFormLayout()` 补 `.listRowBackground(Palette.surface)`，与 `settingsListLayout()` 同款机制，收口 21 个 Form 页。PresetEditor、ProfileDetailEditSheet、ProviderEditor 三页本支零改动、机制覆盖。
- `AllConversationsView.swift`：5 个 `.plain` List 各补行底（:450／476／506／623／647）。
- `GlobalSearchView.swift`：insetGrouped List 补行底（:94）。

## B 类（提交 `8276d0011`，7 文件，+13/−18）

| 文件:行 | 改前 | 改后 |
|---|---|---|
| VoiceSettingsView:46 | tint `0x5856D6`（紫） | `Palette.primary` |
| ConnectorsView:1470 | 渐变 `0x1677FF`／`0x0052D9` | `[Palette.primary, Palette.primary]` |
| ConnectorsView:1471 | `0x8E8E93`×2 | `[Palette.inkMuted, Palette.inkMuted]` |
| ConnectView:30／36 | `#367BF6`／`#5695FF`（深档写死蓝） | `Palette.primary`（注释同步） |
| TopAnchoredPanel:51 | errorText `Color(red: 1.0, 0.45, 0.42)` | `Palette.danger`（注释同步） |
| CronOverviewRow:105／117-121 | 金 amber（自造定义） | `Palette.warning`，删定义 |
| DemoHermesClient:1072／1076 | 演示缩略图写死色（仅演示模式可见） | `UIColor(Palette.fillSecondary)`／`UIColor(Palette.primary)` |
| HermesNativeRFBLiveView:40／41 | Web CSS 手写 `#FAF8F3`／`#17161A`（与令牌同值、手写重复） | `PaletteCSS.hex(IvoryTideColors.paper, dark: false／true)`（现成单源机制） |

### B 类裁决保留（未改，理由写清）

- **HubIdentitySection:217–241 暖棕／深红 8 处**：注释明写"按参照帧像素采样"，是参照采样美术色，不是主题色；改色会改走样。
- **VaultRequestCardView:296／297 青绿卡面渐变**：卡面固定设计色，不是状态色。
- **FileTypeIconView:96–122 7 类文件×底／折角双色**：文件类型内容语义色，各类型固定身份色，类 Finder／Files；改成主题色会丢类型辨识。

## C 类（139 处）

### 收口方式

- 图标 tint → 新增 tint 语义令牌（`BrandTint` 只有蓝／紫／绿／琥珀 4 对，不够；`BadgeGradient` 是渐变对，不是单色 tint）。
- 状态色 → `Palette.success`／`.warning`／`.danger`；主钮 → `Palette.primary`。
- 新增令牌（`Palette.swift`，`warning` 之后）：`tintBlue`、`tintIndigo`、`tintTeal`、`tintPurple`、`tintOrange`、`tintGreen`、`tintRed`、`tintMint`、`tintYellow`，均为 `Color(UIColor.systemX)`（与 `success`／`warning` 同款写法；macOS 侧 `typealias UIColor = NSColor`，`NSColor.systemMint` 已在 Mac 上实测存在）。视觉与系统色一致，仅换引用处。

### C-iOS（提交 `2b6ac5954`，22 文件，+62/−52；52 行、53 色点）

- 装饰 tint 41 处 → tint*：`.blue` 12、`.indigo` 8、`.teal` 8、`.purple` 4、`.orange` 5、`.green` 3、`.mint` 1。文件：MemoryViews:276／283、ChatDiagnosticsView:33、AddDeviceView:272／283／291／297、CronViews:567、HealthCheckView:64、SkillHubViews:46／420／430／432／435、CloudComputerViews:24、MemoryPowerSheets:303／313、SessionPowerSheets:297／311／658、MainSessionView:22／66／73／83／120／127／135／150、ExternalSessionImportView:196、ACPEditorApprovalView:117、MCPCatalogViews:39／209／219／221／224。
- 状态／主钮 12 处：
  - ConnectionSelfCheckView:46 诊断通过绿 → `Palette.success`
  - SkillHubViews:731／732／733 安全三态 → success／warning／danger
  - AppLockPadlockView:694、AppIconPickerView:115 错误文字 → `Palette.danger`
  - ConnectorsView:588、SkillsViews:675 启用态橙 → `Palette.warning`
  - GitWorktreeWorkbenchView:210 暂存切换 `.orange : .green` → warning : success
  - MainSessionView:91 本地状态失败行橙 → `Palette.warning`（:135 同文件另一处橙是装饰 → tintOrange，按行号逐行改，不许整文件批量替换）
  - QuickDeployView:1824 部署主钮 `.tint(.blue)` → `.tint(Palette.primary)`
- 残留核对：C-iOS 21 个文件内裸系统 tint 已清零（grep `tint: .blue|…`／`color: .blue|…` 无命中）。

### C-macOS（提交 `ea049f6d2`，36 文件，+74/−74）

- 错误／提示红字 → `Palette.danger`：MacVaultDetailView:97／185、MacIdeaDetailView:158、MacHubPairingView:36／99、MacHubEnvView:49、MacSessionListView:29、MacBriefView:43、MacHubAuditView:77／119、MacHubGatewayView:58、LoginView:20、MacHubMemoryView:79、MacVaultRequestCard:141、MacGrantsView:42／97、MacApprovalsWindowView:120、MacHubCronView:78、MacGoalDetailView:135、MacHubWebhooksView:76、MacHubPresetsView:39、MacHubKanbanView:103、MacQuickEntry:154、MacChatView:31／298、MacVaultEditView:106、MacWriteGateCardView:43／121、MacHubMonitorsView:70、MacGoalFormView:49。
- 警告橙字／待定态 → `Palette.warning`：MacVaultView:139、MacHubDelegationView:24、MacHubView:93、MacHubAuditView:54／87／93、MacGrantsView:106、MacApprovalsWindowView:56／109、MacHubWebhooksView:93、MacApprovalDockView:86、MacVaultEditView:97、MacWriteGateCardView:38／95／101。
- 状态绿／黄／红 → success／warning／danger：MacMenuBarView:31／32／33（在线／探测中／离线）、:148（`pending > 0 ? .orange : .secondary` → warning : secondary）、MacGoalsView:87、MacHubAuditView:28（`? .green : .red` → `? Palette.success : Palette.danger`）、MacApprovalsWindowView:201（审批决定）、MacHubWebhooksView:23（平台启用态）、MacApprovalDockView:116、MacQuickEntry:115、MacHubConnectorsView:27、MainShellView:209（连接状态圆点）、MacVaultRequestCard:46／52／57（已履行／已拒绝／已过期状态行）。
- 装饰／代码着色 → tint 令牌：MacMarkdownView:226／228／232（代码注释着色 → tintPurple／tintGreen／tintBlue）、MacVaultRequestCard:89（钥匙图标橙 → tintOrange）。
- 点赞红心 → tintRed（内容色，非错误）：MacFeedDetailView:97、MacFeedView:99。
- 未读分隔线 → tintRed：MacMessageRow:149／153／155。
- 查找高亮：MacMessageRow:28 橙底 → `Palette.warning.opacity(0.25)`；:31 黄底 → `Palette.tintYellow.opacity(0.15)`（黄色是查找匹配经典色，不改橙）。
- 审批 Dock 待批底 → `Palette.warning.opacity(0.05)`（MacApprovalDockView:76）；监控胶囊橙底 → `Palette.warning`（MacHubMonitorsView:37）；聊天发送失败底 → `Palette.danger.opacity(0.06)`（MacChatView:323）。
- 残留核对：C-macOS 36 个文件内裸系统色已清零（grep foregroundStyle／Color.／tint:／return 形态无命中）。

### C 类剩下的：小组件 12 处（未改，交 320 协调者裁）

`OneDayWidgets.swift`：:26／92 品牌蓝（`Color(red: 0, 0.322, 0.851)`≈`#0052D9` → `Palette.primary`）、:117／149／161 浅蓝、:55／103 待审批橙圆点、:70／81／116／148 失败红。
原因：Widget target 目前不能引用 OneDayDesign——`Project.swift:202`，OneDayWidgets 依赖只有 `[.target(name: "OneDayCore")]`。OneDayDesign 本身是 framework、destinations 含 iOS、依赖只有 OneDayCore，结构上加依赖可行，但扩展安全性需构建验证，本线停建令下无法验证。**不擅自加依赖、不改小组件**，二选一：①加依赖＋12 处映射到 Palette ②另开线。待裁。

## D 类（提交 `7d5d030d4`，4 文件，+4/−4）

- MainSessionView:112、GatewayView:294 行图标 `tint: .gray` → `Palette.inkMuted`
- MacMarkdownView:230 代码注释灰 → `Palette.inkMuted`
- MacMenuBarView:34 未连接态圆点 → `Palette.inkMuted`

## 有意没动的

- 关于页整页、FeedView:712／:844、动态／聊天／全部对话页 TideBackgroundView、DynamicPresenceOrbView 全文件（颜色修法线已改）。
- 316 白底横扫已修 6 处不重复。
- 扫查文档附录「有意／内容色」（品牌数据驱动、固定 artwork 复刻、角色美术、锁屏／登录美术、终端调色板、遮罩阴影、白字前景、令牌定义本身）不计入、不改。
- xcstrings 名字键一律未动（26 组名字改动等合流时重做，不在本线）。

## 提交

- `ad0e7e73b` A 类
- `8276d0011` B 类
- `7d5d030d4` D 类
- `2b6ac5954` C 类 iOS（含 Palette tint 令牌族）
- `ea049f6d2` C 类 macOS
- 本文档随支提交（未推远程、未合 main）

## 待验证（320 合流构建后真机验，深／浅两档逐页目视）

- A：21 个 Form 页行底通页均匀（改前行底缺失、纸色与系统底拼色）；全部对话页 5 个列表、全局搜索列表行底正常。
- B：语音设置页紫 tint 变主题强调蓝；连接器页连接钮渐变、禁用态灰；连接页深档蓝；顶部提示条错误红；定时总览金→警告；演示缩略图；RFB 直播页 Web 底色深／浅与令牌一致。
- C-iOS：设置行图标 tint 深／浅同色（视觉与系统色一致）；安全三态、启用态、暂存切换、部署主钮状态色正确；换主题后图标色跟随。
- C-macOS：各页错误红／警告橙／状态绿深／浅正确；点赞红心仍红；未读分隔线仍红；查找高亮橙／黄底仍在；Mac 菜单栏在线／探测／离线三态点色正确。
- 保留项目视与改前一致（本应不变）：HubIdentitySection 暖棕／深红、VaultRequestCardView 青绿卡面、FileTypeIconView 7 类文件色。
- 小组件 12 处：等裁决（加依赖＋映射，或另开线）后再验。
