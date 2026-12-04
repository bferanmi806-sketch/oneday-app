import XCTest
@testable import OneDayCore

/// 带外通道包（2026-12-02）：本机实时上下文块的存量
/// 剥离与判同——旧口径注入器把时间/位置方括号块拼进
/// 用户正文发出、服务端原样落档；回读规范化须剥净
/// （显示只剩原话），且带块服务端行与本地干净条目
/// 判同配对（不再补缺补出双份气泡）。新发送已改走
/// runs 的 instructions 带外字段，剥离只管存量。
final class DeviceContextBlockTests: XCTestCase {
    /// 与注入器实出一致的样本块（时间＋位置两行）
    private var sampleBlock: String {
        DeviceContextBlock.compose(lines: [
            "当前时间：2026年12月2日 星期三 03:06 (GMT+8)",
            "当前位置：陕西省西安市高陵区 | 34.4450, 109.0170（精度约 16 米）",
        ])
    }

    private func timedMessage(
        role: String, content: String, at epoch: Double
    ) -> SessionMessage {
        SessionMessage(
            id: 0, role: role, content: content,
            timestamp: epoch, displayKind: nil
        )
    }

    // MARK: - 剥离四类

    func testStripCompleteBlockAtStart() {
        // 真机截图本案形态：块在正文首、原话紧随其后
        let stored = sampleBlock + "\n现在看到的我的位置了吗"
        XCTAssertEqual(
            DeviceContextBlock.stripping(from: stored),
            "现在看到的我的位置了吗"
        )
    }

    func testStripBlockInMiddle() {
        let stored = "前置一行\n" + sampleBlock + "\n后置正文"
        XCTAssertEqual(
            DeviceContextBlock.stripping(from: stored),
            "前置一行\n后置正文"
        )
    }

    func testNoBlockUnchanged() {
        let plain = "现在看到的我的位置了吗\n第二行原话"
        XCTAssertEqual(
            DeviceContextBlock.stripping(from: plain), plain
        )
    }

    func testHalfBlockUnchanged() {
        // 只有块头、其后无「]」收尾行：半块不剥、原文
        // 逐字不动（用户正文不得被吞）
        let half = DeviceContextBlock.headerLine
            + "\n当前时间：2026年12月2日 星期三 03:06 (GMT+8)"
            + "\n现在看到的我的位置了吗"
        XCTAssertEqual(
            DeviceContextBlock.stripping(from: half), half
        )
    }

    // MARK: - 规范化集成（导入/补缺/判同同走此口）

    func testNormalizedUserContentStripsDeviceBlock() {
        let stored = sampleBlock + "\n现在看到的我的位置了吗"
        let normalized = SessionHistoryImport
            .normalizedUserContent(stored)
        XCTAssertEqual(normalized.text, "现在看到的我的位置了吗")
    }

    // MARK: - 判同（C 件）：带块服务端行配本地干净条目

    func testReconcilePairsDeviceBlockServerUserWithCleanLocal() {
        // 本案形态：服务端 user 行＝块＋原话、本地条
        // 目＝原话——规范形判同应配上对、不判缺（旧
        // 口径必判缺、heal 再按带块文本补一份进来，
        // 同一句话双气泡并存＝真机截图形态）
        let missing = RunTranscriptSettle.missingUserMessages(
            messages: [
                timedMessage(
                    role: "user",
                    content: sampleBlock + "\n现在看到的我的位置了吗",
                    at: 1_000
                ),
                timedMessage(
                    role: "assistant", content: "看到了。", at: 1_001
                ),
            ],
            localUserEntries: [
                (content: "现在看到的我的位置了吗",
                 createdAt: Date(timeIntervalSince1970: 999))
            ]
        )
        XCTAssertTrue(missing.isEmpty)
    }

    func testReconcileDoesNotMergeTwoIdenticalTurns() {
        // 防误合并守卫：服务端两行同文（各带块）、本
        // 地只有一条——配对是一对一消耗式，剥块只改
        // 单行规范形、不改行数：仍有一行判缺待补，不
        // 许把两轮并成一轮
        let stored = sampleBlock + "\n在哪"
        let missing = RunTranscriptSettle.missingUserMessages(
            messages: [
                timedMessage(role: "user", content: stored, at: 1_000),
                timedMessage(
                    role: "assistant", content: "在高陵。", at: 1_001
                ),
                timedMessage(role: "user", content: stored, at: 1_060),
                timedMessage(
                    role: "assistant", content: "还在高陵。", at: 1_061
                ),
            ],
            localUserEntries: [
                (content: "在哪",
                 createdAt: Date(timeIntervalSince1970: 999))
            ]
        )
        XCTAssertEqual(missing.map(\.content), [stored])
        XCTAssertEqual(missing.first?.timestamp, 1_060)
    }
}
