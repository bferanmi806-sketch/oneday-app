import OneDayCore
import XCTest

/// 同轮去重＋组间距包（2026-12-02，用户亲点截图
/// 实证）：①累积快照应用——状态口整轮累积全文喂
/// 有序部件时已封存段作前缀剥离、只换打开段，分叉
/// 拒收；②相邻行距判定——同轮同侧气泡成组小距、
/// 跨轮大距；③存量累积收敛判定——快照链只留最
/// 终版、真实连续消息永不误删。
final class ChatTurnGroupingTests: XCTestCase {

    // MARK: - ① 累积快照应用

    /// 无封存段：快照整段成打开段（与旧 restore
    /// (sealed: [], current:) 同效，首拍续屏不回退）
    func testSnapshotWithoutSealedBecomesCurrent() {
        var assembler = OrderedTurnParts()
        XCTAssertTrue(
            assembler.applyCumulativeSnapshot("第一段全文", now: 0)
        )
        XCTAssertEqual(assembler.sealedTextSegments, [])
        XCTAssertEqual(assembler.currentText, "第一段全文")
    }

    /// 事故原文回放（服务端取证）：已封存段 A 在
    /// 场时，累积快照 A＋B 只把 B 换进打开段——A
    /// 不回流打开段、封存列原样（旧口径整段
    /// restore 后下一道边界封段即产 A＋B 累积条目）
    func testSnapshotStripsSealedPrefixVerbatim() {
        var assembler = OrderedTurnParts()
        assembler.appendTextDelta("我查到文件里已有同名协议扩展，", now: 0)
        assembler.appendTextDelta("刚才没有插入新的会话适配；", now: 0)
        let sealed = assembler.sealCurrentText(now: 0)
        XCTAssertEqual(
            sealed,
            "我查到文件里已有同名协议扩展，刚才没有插入新的会话适配；"
        )
        // 服务端累积拼接无分隔：快照＝A 直拼 B
        let snapshot = "我查到文件里已有同名协议扩展，"
            + "刚才没有插入新的会话适配；"
            + "我继续修，不再只报状态。"
        XCTAssertTrue(
            assembler.applyCumulativeSnapshot(snapshot, now: 0)
        )
        XCTAssertEqual(
            assembler.sealedTextSegments,
            ["我查到文件里已有同名协议扩展，刚才没有插入新的会话适配；"]
        )
        XCTAssertEqual(
            assembler.currentText, "我继续修，不再只报状态。"
        )
        // 再封段：晋级的是纯 B，不是 A＋B 累积
        XCTAssertEqual(
            assembler.sealCurrentText(now: 0),
            "我继续修，不再只报状态。"
        )
    }

    /// 分隔容忍：本地合并口径 "\n\n" 拼接的快照同
    /// 样剥得掉已封存前缀
    func testSnapshotStripsSealedPrefixWithDoubleNewline() {
        var assembler = OrderedTurnParts()
        assembler.appendTextDelta("段甲", now: 0)
        _ = assembler.sealCurrentText(now: 0)
        assembler.appendTextDelta("段乙半截", now: 0)
        XCTAssertTrue(
            assembler.applyCumulativeSnapshot("段甲\n\n段乙全文", now: 0)
        )
        XCTAssertEqual(assembler.sealedTextSegments, ["段甲"])
        XCTAssertEqual(assembler.currentText, "段乙全文")
    }

    /// 多封存段逐段剥离、顺序不错位
    func testSnapshotStripsMultipleSealedSegments() {
        var assembler = OrderedTurnParts()
        assembler.appendTextDelta("一", now: 0)
        _ = assembler.sealCurrentText(now: 0)
        assembler.appendTextDelta("二", now: 0)
        _ = assembler.sealCurrentText(now: 0)
        XCTAssertTrue(
            assembler.applyCumulativeSnapshot("一二三", now: 0)
        )
        XCTAssertEqual(assembler.sealedTextSegments, ["一", "二"])
        XCTAssertEqual(assembler.currentText, "三")
    }

    /// 分叉拒收：快照含不住已封存段 → 返回 false
    /// 且有序部件一字不动（不许整段甩回重造累积）
    func testSnapshotDivergenceRejectedAndStateUntouched() {
        var assembler = OrderedTurnParts()
        assembler.appendTextDelta("本地段", now: 0)
        _ = assembler.sealCurrentText(now: 0)
        assembler.appendTextDelta("打开段", now: 0)
        let before = assembler
        XCTAssertFalse(
            assembler.applyCumulativeSnapshot("完全不同的全文", now: 0)
        )
        XCTAssertEqual(assembler, before)
        // 快照短于已封存内容同拒
        XCTAssertFalse(
            assembler.applyCumulativeSnapshot("本地", now: 0)
        )
        XCTAssertEqual(assembler, before)
        XCTAssertFalse(assembler.applyCumulativeSnapshot("", now: 0))
        XCTAssertEqual(assembler, before)
    }

    /// 快照恰等于已封存全文：打开段清空、返回 true
    func testSnapshotEqualToSealedClearsCurrent() {
        var assembler = OrderedTurnParts()
        assembler.appendTextDelta("全段", now: 0)
        _ = assembler.sealCurrentText(now: 0)
        assembler.appendTextDelta("半截", now: 0)
        XCTAssertTrue(assembler.applyCumulativeSnapshot("全段", now: 0))
        XCTAssertEqual(assembler.currentText, "")
        XCTAssertEqual(assembler.fullTextSegments, ["全段"])
    }

    // MARK: - ② 相邻行距判定

    private func bubble(
        _ role: String, divider: Bool = false
    ) -> ChatRowGapInput {
        ChatRowGapInput(
            role: role, isPlainBubble: true,
            hasDivider: divider
        )
    }

    func testGapKindSameTurnGroups() {
        // AI 连发多条：同组小距
        XCTAssertEqual(
            ChatRowGrouping.gapKind(
                previous: bubble("assistant"),
                current: bubble("assistant")
            ), .group
        )
        // 用户连发多条：同理成组（用户侧同病同修）
        XCTAssertEqual(
            ChatRowGrouping.gapKind(
                previous: bubble("user"),
                current: bubble("user")
            ), .group
        )
    }

    func testGapKindAcrossTurnsStaysTurn() {
        // 用户↔AI 交替恒轮间距
        XCTAssertEqual(
            ChatRowGrouping.gapKind(
                previous: bubble("user"),
                current: bubble("assistant")
            ), .turn
        )
        XCTAssertEqual(
            ChatRowGrouping.gapKind(
                previous: bubble("assistant"),
                current: bubble("user")
            ), .turn
        )
        // 首行无前行
        XCTAssertEqual(
            ChatRowGrouping.gapKind(
                previous: nil, current: bubble("assistant")
            ), .turn
        )
        // 带时间分界的行断组
        XCTAssertEqual(
            ChatRowGrouping.gapKind(
                previous: bubble("assistant"),
                current: bubble("assistant", divider: true)
            ), .turn
        )
        // 上一行不是气泡（工具卡/锚定行）断组
        XCTAssertEqual(
            ChatRowGrouping.gapKind(
                previous: ChatRowGapInput(
                    role: "assistant", isPlainBubble: false,
                    hasDivider: false
                ),
                current: bubble("assistant")
            ), .turn
        )
        // 本行不是气泡恒轮间距
        XCTAssertEqual(
            ChatRowGrouping.gapKind(
                previous: bubble("assistant"),
                current: ChatRowGapInput(
                    role: "assistant", isPlainBubble: false,
                    hasDivider: false
                )
            ), .turn
        )
    }

    // MARK: - ③ 存量累积收敛判定

    private func fact(
        _ role: String, _ content: String,
        pinned: Bool = false, anchored: Bool = false,
        toolCard: Bool = false
    ) -> ConvergeEntryFact {
        ConvergeEntryFact(
            role: role, content: content, isPinned: pinned,
            isAnchored: anchored, hasToolCard: toolCard
        )
    }

    /// 截图事故形态：同轮两条未钉桩累积快照（后
    /// 条＝前条全文＋续写）→ 只留最长一条
    func testConvergeDropsEarlierCumulativeSnapshot() {
        let entries = [
            fact("user", "还在干活吗"),
            fact("assistant", "我查到文件里已有同名协议扩展。我继续修，不再只报状态。"),
            fact("assistant", "我查到文件里已有同名协议扩展。我继续修，不再只报状态。我在干。先精确补到现有协议扩展里。"),
        ]
        XCTAssertEqual(
            CumulativeEntryConverger.indicesToDelete(entries),
            [1]
        )
    }

    /// 三拍快照链收敛到最终版（链式取代）
    func testConvergeCollapsesSnapshotChainToLongest() {
        let entries = [
            fact("assistant", "甲"),
            fact("assistant", "甲乙"),
            fact("assistant", "甲乙丙"),
        ]
        XCTAssertEqual(
            CumulativeEntryConverger.indicesToDelete(entries),
            [0, 1]
        )
    }

    /// 同文重晋级（两条全等、均未钉桩）删前留后
    func testConvergeDropsRepromotedIdenticalSnapshot() {
        let entries = [
            fact("assistant", "同一段话"),
            fact("assistant", "同一段话"),
        ]
        XCTAssertEqual(
            CumulativeEntryConverger.indicesToDelete(entries),
            [0]
        )
    }

    /// 未钉桩半截是已钉桩全文的前缀 → 半截删、全
    /// 文（服务端真行）留
    func testConvergeDropsUnpinnedPartialBeforePinnedFull() {
        let entries = [
            fact("assistant", "全文的前半截", pinned: false),
            fact("assistant", "全文的前半截和后半截", pinned: true),
        ]
        XCTAssertEqual(
            CumulativeEntryConverger.indicesToDelete(entries),
            [0]
        )
    }

    /// 已钉桩两行互为前缀＝服务端真行（模型真的
    /// 复述了）→ 永不删，服务端真源说了算
    func testConvergeKeepsPinnedPrefixPair() {
        let entries = [
            fact("assistant", "先说结论。", pinned: true),
            fact("assistant", "先说结论。再补细节。", pinned: true),
        ]
        XCTAssertEqual(
            CumulativeEntryConverger.indicesToDelete(entries),
            []
        )
    }

    /// 拼接覆盖：未钉桩大条恰等于在前两条已钉桩
    /// 行的直拼 → 大条是累积重述，删大条、真行留
    func testConvergeDropsBlobCoveredByPinnedSiblings() {
        let entries = [
            fact("assistant", "第一行。", pinned: true),
            fact("assistant", "第二行。", pinned: true),
            fact("assistant", "第一行。第二行。"),
        ]
        XCTAssertEqual(
            CumulativeEntryConverger.indicesToDelete(entries),
            [2]
        )
        // "\n\n" 拼接形态同删
        let joinedEntries = [
            fact("assistant", "第一行。", pinned: true),
            fact("assistant", "第二行。", pinned: true),
            fact("assistant", "第一行。\n\n第二行。"),
        ]
        XCTAssertEqual(
            CumulativeEntryConverger.indicesToDelete(joinedEntries),
            [2]
        )
    }

    /// 不误删钉测：真实连续两条（多条）不同消息——
    /// 正文互不为前缀、拼接也不相等 → 全保留
    func testConvergeKeepsRealConsecutiveMessages() {
        let entries = [
            fact("user", "帮我看看构建为什么失败"),
            fact("assistant", "我先看失败摘要，定位是哪一处编译断点。"),
            fact("assistant", "查到了：协议扩展里缺一个会话适配方法，我现在补上。"),
            fact("assistant", "补完已经重跑构建，这次通过了。"),
            fact("user", "好，继续下一件"),
            fact("assistant", "下一件是顶端朦胧，我先查历史实现。"),
        ]
        XCTAssertEqual(
            CumulativeEntryConverger.indicesToDelete(entries),
            []
        )
    }

    /// 轮界纪律：前缀关系跨 user 条目不认（两轮的
    /// 真实复述不许收敛）
    func testConvergeRespectsTurnBoundary() {
        let entries = [
            fact("assistant", "收到，我来处理。"),
            fact("user", "再说一遍进度"),
            fact("assistant", "收到，我来处理。当前进度是三件已完成。"),
        ]
        XCTAssertEqual(
            CumulativeEntryConverger.indicesToDelete(entries),
            []
        )
    }

    /// user 条目永不收敛（连发同文是真实用户行为）
    func testConvergeNeverTouchesUserEntries() {
        let entries = [
            fact("user", "在吗"),
            fact("user", "在吗"),
            fact("user", "在吗在吗在吗"),
        ]
        XCTAssertEqual(
            CumulativeEntryConverger.indicesToDelete(entries),
            []
        )
    }

    /// 锚定行/工具卡不进收敛面：同形文本也保留
    func testConvergeSkipsAnchoredAndToolCards() {
        let entries = [
            fact("assistant", "快照半截", anchored: true),
            fact("assistant", "快照半截全文"),
            fact("assistant", "卡片文本", toolCard: true),
            fact("assistant", "卡片文本全文"),
        ]
        XCTAssertEqual(
            CumulativeEntryConverger.indicesToDelete(entries),
            []
        )
    }
}
