import OneDayCore
import XCTest

/// 行内卡标记钉（2026-12-04）：协议要求单独成行，
/// 模型实际会写在句尾（「给你几个选项：[[card:…]]」）。
/// 旧解析器三个入口全走 hasPrefix，认不出就把整行
/// 源码当正文渲染——真机上就是「流式时看到卡片代码」。
/// 归位后：标记照常成卡，正文只留句子，位置不再
/// 决定成败。
final class ChatCardInlineMarkerTests: XCTestCase {

    private let listCard = #"{"title":"先做哪件","rows":[{"kind":"reply","title":"清系统盘","send_text":"清系统盘"}]}"#

    func testLineStartMarkerStillWorks() {
        let text = "先说一下\n[[card:list|\(listCard)]]\n后面的话"
        XCTAssertEqual(
            ChatCardCodec.strippingCardMarkers(from: text),
            "先说一下\n后面的话"
        )
        XCTAssertEqual(ChatCardCodec.validCards(from: text).count, 1)
    }

    func testInlineMarkerAfterProseIsStrippedAndDecoded() {
        let text = "给你几个选项：[[card:list|\(listCard)]]"
        XCTAssertEqual(
            ChatCardCodec.strippingCardMarkers(from: text),
            "给你几个选项："
        )
        XCTAssertEqual(ChatCardCodec.validCards(from: text).count, 1)
    }

    func testInlineMarkerKeepsTrailingProse() {
        let text = "选项在这：[[card:list|\(listCard)]] 选一个就行"
        let stripped = ChatCardCodec.strippingCardMarkers(from: text)
        XCTAssertFalse(stripped.contains("[[card"))
        XCTAssertTrue(stripped.contains("选一个就行"))
        XCTAssertEqual(ChatCardCodec.validCards(from: text).count, 1)
    }

    func testTwoMarkersOnOneLine() {
        let text = "甲[[card:list|\(listCard)]]乙[[card:list|\(listCard)]]丙"
        let stripped = ChatCardCodec.strippingCardMarkers(from: text)
        XCTAssertFalse(stripped.contains("[[card"))
        XCTAssertEqual(ChatCardCodec.validCards(from: text).count, 2)
    }

    func testUnterminatedInlineMarkerNeverReachesTheBubble() {
        let text = "先说一句：[[card:list|{\"title\":\"先做哪件\",\"rows\":["
        let stripped = ChatCardCodec.strippingCardMarkers(from: text)
        XCTAssertFalse(stripped.contains("[[card"))
        XCTAssertFalse(stripped.contains("\"rows\""))
    }

    func testPlainProseIsUntouched() {
        let text = "没有任何卡的一段话。\n第二行。"
        XCTAssertEqual(ChatCardCodec.strippingCardMarkers(from: text), text)
        XCTAssertTrue(ChatCardCodec.validCards(from: text).isEmpty)
    }

    func testMarkerInsideProseDoesNotSwallowTheParagraph() {
        let text = "结论：值得做。[[card:list|\(listCard)]]\n下一步我等你点头。"
        let stripped = ChatCardCodec.strippingCardMarkers(from: text)
        XCTAssertTrue(stripped.contains("结论：值得做。"))
        XCTAssertTrue(stripped.contains("下一步我等你点头。"))
    }
}
