# 「回执不对账」同类缺陷横扫审计报告

- 日期：2026-12-02
- 基线：main @ 453b6704（worktree `wt-recaudit`，分支 `audit/receipt-reconcile-sweep`）
- 性质：**只审计、不改代码**。本报告所有落点均为亲读代码实证（file:line 以基线为准）。
- 缺陷定义：用户动作的网络请求发出后，App 只凭本地请求结果（超时/失败/无响应）就向用户报失败或保留待办状态，**从不向服务端查一次真实状态对账**——服务端其实已办成，App 却报失败、留僵尸状态。
- 参照原案：审批卡（用户真机实证）——**不在本单范围**，另线 `fix/approval-receipt-reconcile` 在修；此处只登记存在：落点 `ChatView+SendAndOutbox.swift:3772 respondActiveRunApproval`（发送前会预取 runStatus 补 requestID/generation，但发送失败后无对账）。

## 总表（逐条判定）

| # | 面 | 判定 | 严重度 |
|---|---|---|---|
| 1 | 消息发送 submitRun 全链 | ⚠️ 部分对账（主干健全，边缘两洞） | 低 |
| 2 | Clarify 回答提交 | ❌ 无对账 | 中 |
| 3 | 现调 client-tool 结果回传 | ⚠️ 部分对账（靠服务端超时收尾） | 低—中 |
| 4 | 停止生成（含撤回已受理条目子项） | ⚠️ 部分对账 | 低—中 |
| 5 | 反馈提交 | ❌ 提交当下无对账（事后对账覆盖不到的那一类） | 中—低 |
| 6a | 会话改名/置顶/归档 | ✅ 有对账 | — |
| 6b | 会话删除 | ✅ 有对账 | — |
| 6c | 会话新建/分支 | ⚠️ 基本健全（围栏幂等，无显式回读） | 低 |
| 6d | 会话模型切换（服务端重锁） | ⚠️ 部分对账 | 低 |
| 7a | 点赞本体 | ✅ 有对账 | — |
| 7b | 动态已读上报 | ⚠️ 部分对账（设计性静默，下轮纠正） | 低 |
| 7c | 口味信号同步 | ❌ 无对账（静默丢失） | 中—低 |
| 8a | 身份改名/换头像保存 | ⚠️ 部分对账（链内回读有，失败无待推标记） | 中 |
| 8b | 服务器连接（配置保存入口） | ✅ 有对账（验过才落盘） | — |
| 8c | 面板配置保存 | ⚠️ 部分对账 | 低 |
| 8d | 部署 QuickDeploy | ✅ 有对账（逐项回读） | — |
| 8e | 连接自检后动作 | 查过：自检面只读，无状态变更动作，无此路径 | — |
| 9a | 纠偏 steer | ❌ 无对账 | 低 |
| 9b | 网关启停/重启 | ⚠️ 部分对账 | 低 |
| 9c | 凭据卡写入（vault_request） | ⚠️ 部分对账 | 中—低 |
| 9d | 定时任务新建/编辑（及管理面写操作一类） | ⚠️ 部分对账 | 低 |
| 9e | 文件上传（发送附件） | ⚠️ 基本健全 | 低 |
| 9f | 交付下载 | 查过：纯读操作，失败即失败，无状态分叉，无此路径 | — |

**汇总：✅ 5 条 ｜ ⚠️ 12 条 ｜ ❌ 4 条**（#2、#5、#7c、#9a）。

---

## 逐面详述

### 1. 消息发送（submitRun 全链）— ⚠️ 部分对账，严重度低

主干是全仓最健全的一条，**失败提示前多重对账已成体系**：

- 幂等身份双带：`HermesClient.swift:2079 submitRun`，请求头 `Idempotency-Key`＋body `client_message_id` 同值，服务端按 key 回原 run；条目侧 key 恒定（`ChatView+SendAndOutbox.swift:943 ensureIdempotencyKey`，首投/自动重试/手点重发共用一 key）。
- 超时不当失败：`HermesError.swift:435-437` 把 `.timedOut/.networkConnectionLost` 映射为 `.transientNetwork`；分类器 `OneDayCore/RunTurn.swift:1129 RunSubmitRetry.classify` 分四档（离线/瞬态/未知/明确拒绝）。
- `ChatView+SendAndOutbox.swift:719 performSubmit`：限流→等待或停泊待发（不落失败）；离线→停泊；瞬态重试耗尽→**定性「结果未知」**：账本留席、返回 `.accepted`，由消费环 `driveRun`（:1672）同 key 重演取回；未知成因同理（只重试 1 次后交对账）。
- App 级对账：`AppState+RunReconcile.swift:45 reconcileAllRunsAtAppLevel`（回前台/网络恢复/冷启触发）→ `:128 reconcileOneRunAtAppLevel` 查 `runStatus`，查询抛错＝无证据、保持未知、不定性；`AppState+RunReconcile.swift:609 healMissingUserEntries` 在落定时按服务端 transcript 补回本地缺失的 user 条目并回填附件路径。

**仍裸报失败的两洞：**

- **洞一（❌ 边缘）**：`submitRun` 在 2xx 后解码失败抛 `HermesError.decodingFailed`、准入后 5xx 抛 `.serverError`——两者都不是 `.transientNetwork`，被分类器落到 `.rejected`（`RunTurn.swift` classify：非 transient 即 rejected）→ `performSubmit` 的 `.rejected` 支（`ChatView+SendAndOutbox.swift:901`）`markTurnFailed`＋`presentSendFailure`＋**摘除账本条目**。这两种情形下 run 可能已在服务端建成，App 却定性失败且自断对账路。后果靠两条兜底收敛：用户手点重发同条（key 恒定、服务端回原 run 不双跑）；或 transcript 同步把那轮带回来。严重度低：触发条件窄（202 回执畸形或准入后 5xx），且有人工收敛路。
- **洞二（⚠️）**：`healMissingUserEntries` 只补「服务端有、本地缺」的条目与路径回填，**不翻案「本地已标 failed」的条目状态**——被洞一误判的条目不会被对账自动改判，要等用户手动重发或整段 transcript 重建。

### 2. Clarify 回答提交 — ❌ 无对账，严重度中

- 落点：`ChatView+SendAndOutbox.swift:3880 respondActiveRunClarify`（接口 `HermesClient.swift:2550 respondRunClarify`）。
- 现状一句话：乐观先清卡，POST 抛错即恢复原卡＋弹「答复发送失败，请重试」，**全程不查 runStatus**。
- 用户可见后果：POST 实际已达、只是回执丢失时，服务端已消费答案并续跑，App 却把澄清卡原样还回来成僵尸卡；用户按提示重点提交，大概率撞服务端 already-resolved/代际不符再吃一次失败。与审批原案同型同位（同为 run 挂起控制面）。
- 严重度中：假失败＋僵尸卡都是用户当场可见的；不丢数据，轮次本身在服务端正常推进，最终呈现会被 transcript 落定收口。

### 3. 现调 client-tool 结果回传 — ⚠️ 部分对账，严重度低—中

- 落点：`ChatView+SendAndOutbox.swift:3914 executeActiveRunClientTool`（接口 `HermesClient.swift:2581 respondRunClientTool`，今晚新码）。
- 现状一句话：respond POST 失败只记一条 `ChatDiagTrace`，**不重试、不查状态、不给用户任何信号**；本地挂起态照常清除。
- 对账靠服务端兜底（设计内）：服务端挂起会自行超时收尾（默认 120s），迟到答复命中 already_resolved 由服务端静默处理——所以**无僵尸态、无假成功**，这是它不定 ❌ 的原因。
- 用户可见后果：结果已在本机算出却没送达时，模型白等到客户端工具超时（最长 120s）才拿「取不到」继续，用户侧毫无信号，只觉得这一轮特别慢且没用上定位/日历。
- 附注：respond 本身带 `request_id＋execution_generation`、服务端幂等，**一次同键重发是安全的**，现实现一次都不发。

### 4. 停止生成 — ⚠️ 部分对账，严重度低—中

- 落点：`ChatView+SendAndOutbox.swift:3658 requestRunStop`＋`:3733 requestBestEffortStopRun`（重试口径 `OneDayCore/ClientRunHangPolicy.swift:20`：3 次×1.2s）。
- 现状一句话：本地先落定呈现＋「已停止生成」，后台尽力重试 stop 3 次；**重试全失败后不再查 run 状态确认**，就此收尾。
- 用户可见后果：stop 全部丢失时服务端继续生成，最终由 transcript 落定把完整答案补回——用户先被告知「已停止」，随后全文又冒出来，口径自相矛盾。
- 子项（同面）：`ChatView+SendAndOutbox.swift:1203 withdrawAcceptedEntry` 撤回已受理未执行条目——`stopRun` 用 `try?` 一次性发出后即删本地条目并摘账。stop 未达时，排队中的 run 仍会开轮执行，其服务端行事后同步回来：用户以为撤回了，服务端却照跑并留痕。严重度中—低。

### 5. 反馈提交 — ❌ 提交当下无对账（已知同类、已部分缓解），严重度中—低

- 落点：`FeedbackService.swift:192 submit`（超时 18s，:227）。
- 现状一句话：任何错误（含超时）一律回 `.fallbackRequired`「网络连接失败…可重试或使用下方备用方式」；**载荷里没有客户端工单号/幂等键**，超时后重试必成第二张工单。
- 缓解的边界：事后状态对账 `FeedbackStatusService.swift:124 refresh` 只查得到「已记录工单号」的单，而留底（`FeedbackService.swift:253 FeedbackHistoryStore.append`）只发生在提交成功时——**超时已达的那一张恰恰不在册，永远查不到**。`fallbackTicketID()` 生成的本地号从未发给服务端，也无从回查。
- 差在哪：提交当下无对账＋无客户端可查的提交身份。与用户今晚实遇（报超时、工单其实到了）逐字吻合。
- 用户可见后果：假失败提示＋重复工单；不伤用户数据。

### 6. 会话操作

#### 6a. 改名/置顶/归档 — ✅ 有对账

- `HermesClient.swift:388 updateServerSession`（协议注即口径）：先 GET 取 revision、带 `request_id＋expected_revision` 发 PATCH，409 冲突重读修订号重试一次，且明文「落定仍靠调用方 GET 回读对账，2xx 只算服务端受理」。
- `ServerSessionActions.swift:37 rename / :62 setPinned / :91 setArchived`：均以回读结果裁决落定，未落定返回人话原因。全仓标杆实现之一。

#### 6b. 删除 — ✅ 有对账

- `ServerSessionActions.swift:126 delete`：DELETE 后（或 404 时）GET 回查——还读得到判失败、读不到才 `.verified`；上层 `SessionDeletionCoordinator` 乐观先删、失败恢复。标杆实现。

#### 6c. 新建/分支 — ⚠️ 基本健全，严重度低

- `HermesSessionProvisioner.swift:22 ensureSessionRow`：客户端定 id＋确定性 `seedRequestID`＋`expectedRevision` 围栏，import 失败（空种子）回退网关直建；回执丢失后重试按同一身份收敛、不会双建。fork 路径事后有 GET 回读（`:123`）。`ensureSessionRow` 本身无显式回读，靠围栏＋调用方报错呈现，故记 ⚠️（轻微）。

#### 6d. 模型切换 — ⚠️ 部分对账，严重度低

- App 内模型选择是本地态、且逐请求随 submitRun 带 `model`——**呈现与实际生成口径一致**，这一层无分叉。
- 服务端会话模型重锁 `HermesSessionProvisioner.swift:133 tryRelockModel`：失败静默（只记 ChatDiagTrace）、无回读。后果：服务端会话记录里的模型可能长期与 App 显示不一致；同一会话被他端/旁路不带 model 续接时可能用回旧模型。严重度低。

### 7. 点赞、口味信号、已读

#### 7a. 点赞本体 — ✅ 有对账

- `FeedStore.swift:343 toggleLiked`：乐观翻心→桥幂等写→回执整帖替换对账；失败恢复原帖＋轻提醒，注释明文「不许再 try? 静默吞」。

#### 7b. 已读上报 — ⚠️ 部分对账（设计性），严重度低

- `FeedStore.swift:394 markRead`：本地先落已读，确认失败静默保留本地态，下一轮 load 以服务端名单纠正。分叉窗口内未读数可能回跳，属已声明的低危取舍。

#### 7c. 口味信号同步 — ❌ 无对账（静默丢失），严重度中—低

- 落点：`NativeWorkspaceBridgeClient.swift:266 appendTasteSignal`（点赞在 `:236 setFeedPostLiked` 内调用）。
- 现状一句话：对工作区 `taste/signals.md` 做**整文件读-改-写**，末端 `try? await writeText`——写失败或回执丢失**无重试、无待发账、无任何信号**，且代码注释明示「写失败静默，不挡主流程」。
- 用户可见后果：点赞呈现完全成功（心亮了、帖落定了），但点赞真正的产品效应——口味信号（决定后续选题权重）——可能从未落账，用户与系统都以为记上了。这是最隐蔽的一类：不是假失败，是**假成功**。
- 附记同族隐患：整文件读-改-写，两次信号短时间内并发追加可互相覆盖丢行（丢失更新，与回执无关，顺带登记）。

### 8. 设置类保存

#### 8a. 身份改名/换头像 — ⚠️ 部分对账，严重度中（今晚新改，单独定性）

- 落点：`AppState+Identity.swift:404 renameAgent / :442 selectAvatarPreset / :474 setCustomAvatar`。
- 现状一句话：今晚迟钝治理改为本机先落即完成、写穿＋回读整链移后台——**链内有回读**（写成后回读整份替换缓存）；但写失败**静默且不置待推标记**。
- 关键缺口：待推重试机制本就存在（`AgentProfileStore.swift:70/231 namePushPending/markNamePushed`），却只由旧迁移路径置位（`AgentProfileStore.swift:492`）；新改名/换头像失败后，下个身份刷新触发点走 `AppState+Identity.swift:127 adoptFetchedIdentityName`，在无待推时以服务端（旧）值整份覆盖本地新名，头像同理经仓指针回刷。
- 用户可见后果：改名/换头像当时明明成功，稍后（回前台、对话落定刷新）**悄悄变回去**，全程无任何提示。属本族缺陷的「静默回滚」变体。

#### 8b. 服务器连接（配置保存入口） — ✅ 有对账

- `AppState.swift` connectDirect（~:1330）/ connectWithKey（~:1430）：健康检查→钥经 `/v1/models` 实证可用→才落盘存钥，明文「换来的钥必须真能用才算连上，不许拿空壳钥落盘」。标杆实现。

#### 8c. 面板配置保存 — ⚠️ 部分对账，严重度低

- `AppState.swift:1553 applyDashboardConfig`：写错原样抛给设置面报错，无保存后回读；各设置页重进时重读，分叉自限于「重进页面前」。回执丢失（实际已改）时用户会看到失败提示，重进页面可见新值已生效—— mild 假失败。

#### 8d. 部署 QuickDeploy — ✅ 有对账

- `QuickDeployView.swift:976` 起配置步逐项回读验证，明文「写回执不算数，读回来对上才算已写入」（:1072），回读不一致逐项记失败；收尾再回读服务器资产数（:515 probe）。文件级核对是计数级而非内容级，附记不扣级。

#### 8e. 连接自检后动作 — 查过，无此路径

- `ConnectionSelfCheckView.swift` 只有只读检查与「重新自检」（:121），不带任何状态变更动作，无回执问题。

### 9. 其余横扫

#### 9a. 纠偏 steer — ❌ 无对账，严重度低

- `ChatView+SendAndOutbox.swift:3750 steerActiveRun`：POST 失败即弹「纠偏指令发送失败」，不查 run 状态。回执丢失时指令其实已注入生成中的任务，用户却被告知失败——可能重复发一遍纠偏。属审批/clarify 同族（run 控制面）。

#### 9b. 网关启停/重启 — ⚠️ 部分对账，严重度低

- `GatewayView.swift:421 perform`：文案诚实（「重启指令已发送」，不冒充已重启），成功路径等 3 秒后 `load()` 回读状态；**失败路径不回读**——回执丢失（指令已执行）时显示「操作失败」，而网关其实正在重启。

#### 9c. 凭据卡写入 — ⚠️ 部分对账，严重度中—低

- `VaultRequestCardView.swift:448 submit`：逐字段 `setEnvVar` 串行写，无写后回读校验。中途失败报错、重试以同值重写收敛（幂等）；但最后一字段回执丢失时会呈现失败而实际已写全；部分字段已写、其余未写时也只有一句通用错误，无逐项状态。本地「已 fulfilled」标记只在全程成功后落。

#### 9d. 定时任务新建/编辑及管理面写操作一类 — ⚠️ 部分对账，严重度低

- `CronViews.swift`（~:1160 保存路径）：新建有服务端回执对象回传并回交（`onCreated(created)`）；编辑 `updateCronJob` 抛错即报错、无回读，靠列表重进重读纠正。kanban 状态 PATCH、MCP 增删、档案（profile）增删等管理面写操作同型（抛错呈现＋重进重读），不逐条展开，归此一类。

#### 9e. 文件上传（发送附件） — ⚠️ 基本健全，严重度低

- `ChatView+SendAndOutbox.swift:1343 uploadPendingFiles`：逐个上传、必取回执 `serverPath`，无落点判失败且整轮不发——**无假成功**。回执丢失时重传走同一确定路径覆盖收敛，最多在服务端留一份孤儿文件。

#### 9f. 交付下载 — 查过，无此路径

- 纯读操作，失败即失败，不产生本地/服务端状态分叉。

#### 附记（不列缺陷）

- 崩溃报告归档 `uploadCrashReports`（HermesClient.swift）：写前先读服务端现有集合作去重合并再整文件覆盖，属后台尽力而为、非用户动作回执，不按本族定性。

---

## ❌ / ⚠️ 清单汇总

**❌ 无对账（4 条）**
1. #2 Clarify 回答提交 — 假失败＋僵尸澄清卡（中）
2. #5 反馈提交当下 — 假失败＋重复工单，事后对账够不着（中—低）
3. #7c 口味信号 — 假成功、静默丢失（中—低）
4. #9a 纠偏 steer — 假失败，可能重复注入（低）

**⚠️ 部分对账（12 条）**
#1 发送主干边缘两洞（低）｜#3 client-tool 回传（低—中）｜#4 停止生成＋撤回子项（低—中）｜#6c 会话新建（低）｜#6d 模型重锁（低）｜#7b 已读（低）｜#8a 身份保存待推缺口（中）｜#8c 面板配置（低）｜#9b 网关动作（低）｜#9c 凭据卡（中—低）｜#9d 管理面写操作一类（低）｜#9e 文件上传（低）

**✅ 可作修法范本（5 条）**：会话改名/置顶/归档（围栏＋回读）、会话删除（删后回查）、点赞本体（回执整帖对账＋失败恢复）、服务器连接（验过才落盘）、QuickDeploy 配置步（逐项回读）。

## 修复顺序建议（只建议，不动手）

1. **Clarify 对账**——与审批同型同位，直接复用另线给审批建的「发送失败先查 runStatus 再定性」口径，一次收口全部 run 挂起控制面（审批/clarify/steer 可同批，#2＋#9a）。
2. **身份保存接通待推标记**——机制现成，只差 `renameAgent`/头像三口在后台写失败时置 `namePushPending`（及头像对应位）；改动最小、堵住「改名悄悄变回去」（#8a，中）。
3. **反馈提交加客户端身份**——提交载荷带客户端生成的提交 id（Worker 幂等去重），超时后按该 id 查一次状态再决定提示文案；同时让这类单进本地留底可回查（#5）。
4. **口味信号落待发账**——写失败进本地待发队列、下次进动态面/回前台重试；或改服务端追加式写口，顺带消掉整文件读-改-写的并发覆盖（#7c）。
5. **停止生成终局核对**——stop 重试耗尽后查一次 runStatus 再定呈现（真停了才说已停止）；撤回条目在 stop 失败时留痕并保留账本待对账（#4）。
6. **client-tool respond 同键重发一次**——幂等条件已备，成本极低，消掉最长 120s 的无谓等待（#3）。
7. **管理面随手收口**——网关动作失败路径补一次状态回读、凭据卡写后逐项回读、cron 编辑后回读（#9b/#9c/#9d），低优先、可搭车。
8. **发送主干洞一**——`decodingFailed` 与准入后 5xx 改判「结果未知」交对账而非 `.rejected`（改动在分类器一处，但动的是最核心链，须配钉测，排在同族其余项之后）（#1）。
