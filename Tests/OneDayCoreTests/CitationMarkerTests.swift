import XCTest
@testable import OneDayCore

/// 引用标注剥离钉测（2026-12-02，用户真机截图
/// 报障）：带搜索的中转模型以 Unicode 私有区字
/// 符定界的引用标注（E200 起、E202 分隔、E201
/// 止）原样上屏成方框乱码。本组逐项钉死剥离口
/// 径防漂移：完整跨度整段删、落单残字清、流式
/// 未闭合暂扣、代码围栏不剥、正常文本零误伤。
/// 落定路经 EntryScanMemo 扫描链首、直播路经
/// 发布单点，两路同函数——接线在本组末尾钉。
final class CitationMarkerTests: XCTestCase {

    private let span1 = "\u{E200}cite\u{E202}turn2search0\u{E201}"
    private let span2 = "\u{E200}cite\u{E202}turn2search0\u{E202}turn2search4\u{E201}"

    // MARK: - 完整跨度

    /// 截图原形：句末紧贴的单引用跨度整段消失，
    /// 前后正文逐字不动
    func testSingleSpanInline() {
        let text = "你的车是普通燃油车。\(span1)按现行规则："
        XCTAssertEqual(
            CitationMarker.strip(in: text),
            "你的车是普通燃油车。按现行规则："
        )
    }

    /// 多引用跨度（截图第二处原形）：E202 分隔
    /// 的两个引用名随跨度一并删除
    func testMultiReferenceSpan() {
        let text = "是否受影响还取决于你是否进入限行区域；"
            + "新能源专用号牌车辆不受该规则限制。\(span2)\n\n"
            + "你刚才提供的时间是 2026 年 12 月 2 日。"
        XCTAssertEqual(
            CitationMarker.strip(in: text),
            "是否受影响还取决于你是否进入限行区域；"
                + "新能源专用号牌车辆不受该规则限制。\n\n"
                + "你刚才提供的时间是 2026 年 12 月 2 日。"
        )
    }

    /// 跨度在标点之前：删后标点紧贴正文，不留
    /// 空格不留残字
    func testSpanBeforePunctuation() {
        let text = "周二限行 2 和 7\(span1)。"
        XCTAssertEqual(
            CitationMarker.strip(in: text),
            "周二限行 2 和 7。"
        )
    }

    /// 整条消息只有一跨：剥成空串（气泡不渲染
    /// 由上层按空文判）
    func testSpanOnlyMessage() {
        XCTAssertEqual(CitationMarker.strip(in: span1), "")
    }

    // MARK: - 残留收拾

    /// 跨度两侧各有空格：删除后双空格压单空格
    func testDoubleSpaceCollapsedAfterRemoval() {
        let text = "结论 \(span1) 如上。"
        XCTAssertEqual(
            CitationMarker.strip(in: text),
            "结论 如上。"
        )
    }

    /// 跨度前空格、后接中文标点：标点前的残留
    /// 空格摘除（「规则 ，」不是中文排版）
    func testSpaceBeforeCjkPunctuationRemoved() {
        let text = "规则 \(span1)，继续说明。"
        XCTAssertEqual(
            CitationMarker.strip(in: text),
            "规则，继续说明。"
        )
    }

    /// 纯标注行：整行摘除、段落直接相邻，不留
    /// 空行增生
    func testSpanOnlyLineDropped() {
        let text = "段一。\n\(span1)\n段二。"
        XCTAssertEqual(
            CitationMarker.strip(in: text),
            "段一。\n段二。"
        )
    }

    /// 标注行夹在空行之间：摘后仍只一个空行
    /// （collapseBlankRuns 同法）
    func testBlankRunsCollapsed() {
        let text = "段一。\n\n\(span1)\n\n段二。"
        XCTAssertEqual(
            CitationMarker.strip(in: text),
            "段一。\n\n段二。"
        )
    }

    // MARK: - 流式未闭合

    /// 直播中途：E201 还没到——从 E200 起整段
    /// 暂扣不上屏，已到正文原样
    func testUnclosedSpanHeldBack() {
        let partial = "正在说明\u{E200}cite\u{E202}turn2se"
        XCTAssertEqual(
            CitationMarker.strip(in: partial),
            "正在说明"
        )
    }

    /// 闭合到达后：同一文本整段剥离，与暂扣态
    /// 衔接无残留
    func testUnclosedThenClosedStripsFully() {
        let full = "正在说明\(span1)完毕。"
        XCTAssertEqual(
            CitationMarker.strip(in: full),
            "正在说明完毕。"
        )
    }

    /// 终局仍未闭合（模型断流/服务端原文就残）：
    /// 整段丢弃，不把 cite 字样漏给用户
    func testUnclosedAtEndDropped() {
        let text = "前文。\u{E200}cite\u{E202}turn2search0"
        XCTAssertEqual(
            CitationMarker.strip(in: text),
            "前文。"
        )
    }

    /// 未闭合跨度跨行：E201 出现前的内容全在
    /// 跨度内（含换行后的行），按跨度口径丢弃
    func testUnclosedSpanCrossesLines() {
        let text = "甲\u{E200}cite\n乙"
        XCTAssertEqual(CitationMarker.strip(in: text), "甲")
    }

    // MARK: - 落单残字

    /// 落单的 E202/E201（无 E200 起头）：只清
    /// 残字本身，两侧正文不动
    func testStrayMarkersRemoved() {
        XCTAssertEqual(
            CitationMarker.strip(in: "甲\u{E202}乙"),
            "甲乙"
        )
        XCTAssertEqual(
            CitationMarker.strip(in: "甲\u{E201}乙"),
            "甲乙"
        )
    }

    // MARK: - 不误伤

    /// 正常文本零误伤：中文方括号、普通英文
    /// cite 单词、与引用名同形的纯文本都在，无
    /// 私有区字符即逐字返回
    func testNormalTextUntouched() {
        let text = "【提示】引用请 cite 来源，"
            + "例如 turn2search0 不是标注。\n第二行照旧。"
        XCTAssertEqual(CitationMarker.strip(in: text), text)
    }

    /// 未被剥行上的既有双空格不许顺手改动：
    /// 收拾只作用于被剥过的行
    func testUntouchedLineKeepsDoubleSpace() {
        let text = "第一行  有双空格。\n第二行。\(span1)"
        XCTAssertEqual(
            CitationMarker.strip(in: text),
            "第一行  有双空格。\n第二行。"
        )
    }

    /// 幂等：剥过的文本再剥逐字不变
    func testIdempotent() {
        let text = "甲。\(span2)\n\n乙 \(span1) 丙。"
        let once = CitationMarker.strip(in: text)
        XCTAssertEqual(CitationMarker.strip(in: once), once)
    }

    // MARK: - 代码围栏口径

    /// 围栏内的同形字节是原文呈现：整段保留，
    /// 围栏外的跨度照剥
    func testFencedBlockPreserved() {
        let text = "示例：\n```\n\(span1)\n```\n正文。\(span1)"
        XCTAssertEqual(
            CitationMarker.strip(in: text),
            "示例：\n```\n\(span1)\n```\n正文。"
        )
    }

    /// 标注只出现在围栏内：全文逐字返回（呈现
    /// 层不许碰代码原文分毫）
    func testMarkersOnlyInsideFenceVerbatim() {
        let text = "代码：\n```swift\nlet s = \"\(span1)\"\n```"
        XCTAssertEqual(CitationMarker.strip(in: text), text)
    }

    // MARK: - 接线（落定扫描链）

    /// 落定路接线钉：EntryScanMemo 扫描链产出
    /// 的呈现正文已剥（链首预处理在席），且无
    /// 标注的旧内容链产出与逐遍现算逐字相等
    func testScansChainStripsCitations() {
        let content = "结论如下。\(span2)\n后文照旧。"
        let scans = EntryScanMemo.scans(
            entryID: UUID(), content: content,
            remoteImagePaths: []
        )
        XCTAssertEqual(
            scans.media.text,
            "结论如下。\n后文照旧。"
        )
        XCTAssertFalse(
            scans.media.text.unicodeScalars.contains {
                $0.value >= 0xE200 && $0.value <= 0xE202
            }
        )
    }
}
