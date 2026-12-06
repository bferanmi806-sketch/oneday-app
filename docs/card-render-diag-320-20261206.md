# 卡片不显示＋AI 泄漏原始卡片值：定因（320）

基线：本地 main `5511eba20`（319）。分支 `work/card-render-diag-320`。
证据链按先生三张截图＋一条新消息（2026-12-06 20:22–20:32，318）。

## 结论先行：三件事是三根病，不要混成一根

| # | 现象 | 定因 | 状态 |
|---|---|---|---|
| 1 | 流式中气泡印出原始 `[[card:map\|...]]`（深色图） | 客户端直播路只剥引用标注、不剥卡片标记 | 已修（本支） |
| 2 | 落定后旧行迟迟不刷新，直到换主题／发新消息才现形 | 刷新只靠修订／戳的旁路触发（styleKey、joins），落定那一拍的内容驱动刷新在该实例里没及时落下；静态代码里找不出持久性结构洞，最大可能是时序窗口（落定喂入撞上滚动冻结／transcript 换入与行重建的时序差） | 已定位到机制，未静态定死，需 320 真机复现 |
| 3 | 拉不下去：末行（地图卡按钮、免责行）被输入框／免责行盖住 | 底 inset 机制本身自愈（每布局拍重测＋舱高变化跟随），无持久性结构洞；最可能是主题切换重建期的暂态（行高临界＋inset 滞后一拍）＋直播行临界高估算滞后溢出 | 未静态定死，需 320 真机复现 |

## 1. 原始标记泄漏：客户端直播路（已修）

- 地图卡注册与渲染器全在、没丢：`ChatCardKind.map`（`ChatCardProtocol.swift:57`）、`ChatMapCard`（`:412`）、`ChatMapCardView`（`MuseChatCardsView.swift:414`）、分发 `MuseChatCardsStack` 的 `.map` 分支（`:1126`）。319 删除线删的是聊天页快开面与 `CardExpandOverlay` 一系，320 删卡线未进装机 318——两者都没碰卡片编解码器与渲染器。
- 解析器本身认这条标记：`ChatCardCodec.extract`（`ChatCardProtocol.swift:719`）经 `normalizingMarkerLines`（`:955`，2026-12-04 行内标记归位）把行中 `[[card:map|...]]` 切成独立行，`parseInlineMarker`（`:993` 附近）解 JSON；`strippingCardMarkers`（`:857`）同口径摘除，未识别／半截标记由 `consumeFailedCardMarker` 宁缺毋滥整段摘除。
- 漏洞在**直播路**：`noteStreamPublish`（`ChatView.swift:5272`）只做 `CitationMarker.strip`，直播泡 `liveStreamingContent`（`:5216`）原样渲染 `publishedTextSnapshot`；定格旁白泡 `liveSealedTextRow`（`:4631`）同样只剥引用标注。落定路则已剥（`ChatView:7107` 的 `strippingCardMarkers`＋`MuseChatCardsStack` 在 `:7436`），所以同一条消息：流式中印原始标记（深色图），落定后标记消失、卡片现形（白天图）。
- 修法（本支，`ChatView.swift` 两处）：`noteStreamPublish` 在引用剥离后追加 `ChatCardCodec.strippingCardMarkers(from:)`；`liveSealedTextRow` 同口径。只动显示快照，不动转录原文（`liveTurnStore.currentText` 仍是全量原文，落定重解析以 transcript 为准）；无标记时编解码器 `contains` 早退，开销可忽略；半截标记按既有口径整段摘除。
- 服务端归属：模型发 `[[card:map|...]]` 是**按设计**——`hermes-native-skills-cn/skills/claude-chat-cards/SKILL.md` 与 `SYSTEM_PROMPT.md:130-131` 明令地图用 `map` 卡、禁止编造坐标；技能「输出规范」原有「文字给结论，卡片本身」——模型说的「卡片已带上完整路线折线」就是念卡片。修法（本支，`SKILL.md` 输出规范加一行）：正文不提卡片本身，标记单独成行静默发出。注意：母本改完须重打 kit 包并装到 Hermes 才生效（kit 重打对齐是既有待办，本支只改母本）。

## 2. 旧行不刷新：刷新靠旁路触发（机制已定位，落点未静态定死）

- 渲染器没坏是铁证：先生发新消息后，旧地图卡完整现形（白卡「禹州市／河南省许昌市禹州市」＋蓝色「打开导航」），正文也不再印标记。数据在、卡在，只差一次重绘。
- 直播行与落定行同键接缝：`liveStreamRowKey()`（`ChatView.swift:5196`，由本轮用户条目 id 派生，「与 applySettledTurn 落定登记同源同值」）；落定行继承同一行键（`liveStreamingRow` 内 `noteSeamHeight` 注释）。
- 追踪器已补过同款缺口：`ChatFeedChangeTracker.ingest`（`:327`）的「首见条目／键续行」支写明：落定同键换代时按同键修订差补入 `changeSet.updated`，「不补则落定行永不重构、停在直播内容」（§374.2 步骤 2 实查缺口）。本支复核该分支在码——覆盖逻辑存在。
- 冻结闸自清：`currentFeedFreeze`（`ChatNativeList.swift:3329`）只在 `userBrowsing || isTracking || isDecelerating` 时冻结；`userBrowsing` 在拖动结束／减速结束时清零并 `flushDeferredSettle`（`:5232`、`:5256`）。无卡死口。
- 但该实例里可见刷新只发生在两件事上，都是旁路：
  - 换主题 → `nativeRowStyleKey` 变 → 每行修订（`revision.addText(styleKey)`）与戳（stamp 含 styleKey，`ChatView.swift:3654`）全变 → 全表重配 → 落定行现形（白天图按钮出现）。
  - 发新消息 → 旧行下方新增行 → 旧行 `joinsBelow` 变 → 戳变（stamp 含 joinsBelow）＋修订变（`revision.addFlag(joins.above/below)`）→ 追踪器判更新 → 重配 → 整卡现形。
- 静态复核未找到持久性结构洞：追踪器换代分支在、冻结自清在、落定写库在（`applySettledTurn`，`ChatView+SendAndOutbox.swift:3328`，落定助理条目 `modelContext.insert`）。最大可能：落定喂入撞上滚动冻结（先生看流式回复时正在拖动）或 transcript 换入与行重建的时序差，窗口期内旧行停在直播内容，直到下一个旁路触发（主题／新消息）才重配。需 320 真机复现定死（见验证清单），不许硬编成结构洞。

## 3. 拉不下去／免责叠字，气泡末行与免责行无重叠。
5. 部署侧：kit 重打后，模型不再念「卡片已带上…」。
