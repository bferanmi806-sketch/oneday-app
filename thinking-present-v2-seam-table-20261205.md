# 思考呈现二修 · 逐段接缝对位表（2026-12-05）

线：`work/thinking-present-v2`（基线 304 树尖 `05c9f43f`，worktree `~/build/oneday-thinking-present2`）
性质：动行组装**之前**的对位表（诊断线风险门点名件）。数据层（`LiveTurnTimeline.parts`、装配器、发布门）一概不动，本表只裁呈现层的行归属与接缝。

## 〇、现状病灶（一行版）

直播行组装恒定两行（`ChatView.swift` 直播区）：`liveMetaRows` 过程单元行收走全部
reasoning＋tool（`liveMetaRows` 内 `compactMap` 剔除 text），`liveStreamingRow` 正文行只载
当前打开段；封段正文晋级成条目排在单元行**上方**。到达序 tool1→text1→tool2→text2 上屏
变成 text1／单元［tool1,tool2］／text2——正文被搬位、永不在到达位置（诊断线判死，机制差）。

## 一、逐段接缝对位（每类段一行）

| 段类 | 直播期行（改后） | 直播行键 | 接缝高来源 | 落定行 | 落定同键继承 | 备注 |
|---|---|---|---|---|---|---|
| 打开段 text | `liveStreamingRow` 气泡行（单段单视图，见 §三） | `liveStreamRowKey()`（账本派生 `StreamingRowIdentity.streamRowKey(userEntryID:)`） | `liveTurnEstimatedHeight`（改后＝打开段单段估算）＋`rowMeasureDesk.noteSeamHeight` 登记（既有） | 终态正文条目 `nativeEntryRow` | `streamSettleMap.rowKey(for: entry.id)` 回落直播行键（§494 既有机制，不动） | 接缝机制零改动：直播行撤、落定条目同键入列 |
| 封段 text | 晋级半截条目 `nativeEntryRow`（既有 `finishSealedSegmentPromotion → promoteSealedSegmentToTimeline`） | `entry-<半截条目 id>`（条目自身键） | 条目行自身量测（量测台既有路） | 终态正文条目（落定拍 `deleteTurnPartialEntries` 整段替换） | 半截↔终态为不同条目：替换与直播行撤场同拍发生，偏移由既有落定锚定路径承担（§407 口径，不动） | 晋级拍即该段出口切换点（见 §二） |
| reasoning | **不成行**：只喂尾部活动行二级文案（最新思考原文）＋落定详情页 thought 步 | —（无行） | — | 落定过程摘要行＋详情页 | 摘要行键 `thinking-<本轮用户条目>`（`thinkingRowKey(token:)` 与旧直播单元同源同值，见 §四） | 直播期此键**无行在席**，落定才入列，无双现窗口 |
| tool | **不成行**：只喂活动行相位判定＋落定计数＋详情页 progress 步 | —（无行） | — | 落定留痕条目经组装缓冲并入摘要行＋详情页 | 同 reasoning 行（摘要行）／纯留痕回合走 `trace-group-<组首条目>` 键（既有） | 交互型工具卡走 `liveToolCards` 直播舱（不在原生行内），与本表无关、不动 |

## 二、唯一出口切换点（防双份呈现）

- **打开段**：`liveStreamingRow` 与半截条目二选一由既有谓词把守——
  `hasPersistedOpenAssistantPartial()`（`ChatView.swift`，半截助理条目数 ＞ 已封段数）为真时
  直播行返回 nil、条目行独占；为假时条目侧只有封段（各归其位）、打开段归直播行。
  本线不动此谓词，仅删直播气泡内按 text part 逐个渲染的 ForEach（见 §三）。
- **封段**：切换点＝晋级拍（`completePendingSealIfReady` 判空/force/截止 → `finishSealedSegmentPromotion`）。
  晋级同拍 `publishText("")` 清打开段快照、队列 reset——封段文本自此只在条目行出现；
  直播气泡的新打开段从空起步。切换前（drain 期）封段仍由直播气泡独占（队列已显与封段
  全文逐字一致后才晋级，零跳变，既有口径不动）。
- **reasoning**：首封段晋级时第一半截条目带走思考全文（`takesReasoning`），同拍
  `liveTurnStore.dropReasoningParts()` 撤时间线思考段——旧制下防的是「条目 ReasoningBlock
  与气泡思考行重影」；新制下条目侧思考只以数据形态存在（条目行不渲染 reasoning 字段，
  已走读核实：`nativeEntryRow` 只消费 content，reasoning 仅 `settledProcessUnitRow` 消费）、
  直播期思考出口只剩活动行文案。落定期半截条目整段删除、终态条目＋摘要行接管，单出口。
- **直播期落定单元抑制（本线新增）**：条目组装循环对 `livePartialEntryIDs` 在册的半截条目
  **跳过** `settledProcessUnitRow` 发射（且不清留痕缓冲）——否则第一半截条目（带 reasoning）
  会在直播期提前吐出落定形单元行、与活动行双出口且与旧直播单元同键相撞。在飞期（含对账
  恢复 `activeRunThreadID` 在席）一律适用；落定拍半截条目被终态条目替换（不在册）后自动恢复发射。

## 三、直播气泡单段化（顺带收掉的读码发现）

旧 `liveStreamingContent` 以 `ForEach(timeline.parts.filter { kind == .text })` 逐 part 渲染
`StreamingLiveStoreView`，而该视图恒读 `store.publishedText`（＝打开段文本）——封段后的
时间线里躺着已封 text part 时，打开段文本会被**按 text part 个数重复渲染**在同一气泡内
（代码走读结论；是否已在真机显形未验，不冒充用户可见事故）。新组装：气泡恒单视图
（打开段唯一），估算高同步改单段口径。多段正文的「一段一泡、原位定格」由封段晋级
条目路承担，与参照的消息级交错同构。

## 四、落定摘要行键与接缝

- 摘要行键不变：有思考 `thinking-<本轮用户条目>`、纯留痕 `trace-group-<组首条目>`。
  旧制直播单元与落定单元同键原位换装；新制直播期该键无行，落定行属**新行入列**——
  与历史回合摘要行（从来无直播前身）的入列方式一致，接缝由既有行高量测＋锚定承担，
  不再依赖「直播行高≈落定行高」的原位换装假设。此为本线对 §407/§494 防线的一处
  明确改判：防线本体（同键落定、接缝高登记）只保留在**正文行**上（打开段一栏），
  过程行改走「落定单出口」——理由：过程在直播期的出口已收敛到尾部活动行（恒高一行/
  思考文案两行），落定摘要行出现在正文之前、活动行同时退场，整轮落定本就整表重排。
- 摘要行高：恒一行（`minTapTarget`，分界行在席 +28，既有口径）；展开态/账本展开覆盖
  （`processTurn`/`processTraceGroup` 键）随内联展开退役不再消费（账本键定义保留，
  其他消费方不受影响）。

## 五、落定重建序（详情页交错序的一致性）

- 直播期详情页（活动行点开）：步骤序＝`liveTurnStore.timeline.parts` 到达序
  （reasoning→thought 步、tool→progress 步、text 不入页），与主流活动行同源。
- 落定期详情页：留痕只有时间戳、无 `after` 字段——步骤序按 `createdAt` 派生交错
  （思考步取 reasoning 条目 `createdAt`、progress 步取留痕条目 `createdAt`，同刻按
  原始缓冲序稳定排序）。思考全文挂第一半截→终态条目一处（`entry.reasoning`），
  时间戳即该条目 `createdAt`（≈首段正文时刻）——思考步在详情页的位置因此是
  「首段正文落点」而非思考真实发生段位；多段思考在落定数据里本就并成一段
  （`reasoningPublishGate.fullText` 全文一处），无段位可恢复。此为数据层既有限制，
  不改事件协议（规格明示），交卷注明。
- 全轮总时长：直播期＝首末 part 的 `startedAt/endedAt` 差（现成字段）；落定期＝
  步骤时间戳跨度与正文条目 `createdAt` 取包络（首步时刻 → max(末步, 正文条目)），
  跨度 <1s 视为不可派生、摘要回落 `reasoningSeconds`（实测思考秒，既有字段）。

## 六、与 f0a19ff7（思考展开动画线）的关系（预判，合并由主线裁）

- 其宿主（主流内联展开：`processUnitView` 容器动画、单元头 chevron 单字形旋转、
  ReasoningBlock 展开）中，过程单元宿主被本线整件退役——该分支对 `processUnitView/
  processUnitHeader` 的改动与本线删除**同区相撞**，合并时以本线删除为准，
  其 `ChatNativeList` animator 化＋动画期裁剪修复（独立文件、宿主是列表本体）不受影响、可直接保留。
- 非对称曲线令牌 `disclosureOpen/Close`（DesignTokens）在新形态的对应宿主：
  详情页为整页滚动时间线、无折叠展开，不迁移；摘要行无展开动作，不迁移。
  令牌本身去留随该分支与主线裁（本线基线不含该分支、不动 DesignTokens）。
- 注册表：该分支删 SM-3＋SM-15（chevron 字形切换退役）；本线删 SM-14（工具状态行
  图标形变，随 `liveToolStatusLine` 退役）＋SM-15（过程单元 chevron，随单元退役）。
  两线合并后注册表应为 SM-3/14/15 三条全删、余 12 条；SM-15 两线同删不冲突，
  SM-3 与 SM-14 各删各的、互不相干。
