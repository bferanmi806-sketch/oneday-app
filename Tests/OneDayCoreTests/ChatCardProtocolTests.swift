import XCTest
@testable import OneDayCore

final class ChatCardProtocolTests: XCTestCase {
    func testListCardInlineMarker() {
        let content = """
        下面是选项：
        [[card:list|{"title":"待办","rows":[{"kind":"reply","title":"开始","send_text":"开始吧"}]}]]
        """
        let cards = ChatCardCodec.validCards(from: content)
        XCTAssertEqual(cards.count, 1)
        guard case .list(let list) = cards[0] else {
            return XCTFail("expected list")
        }
        XCTAssertEqual(list.title, "待办")
        XCTAssertEqual(list.rows.count, 1)
        XCTAssertEqual(list.rows[0].kind, .reply)
    }

    func testInvalidCardFallsBackWithoutValidPayload() {
        let content = #"[[card:list|{"title":"","rows":[]}]]"#
        XCTAssertTrue(ChatCardCodec.validCards(from: content).isEmpty)
        let extracted = ChatCardCodec.extract(from: content)
        XCTAssertEqual(extracted.count, 1)
        if case .textFallback = extracted[0] {
            // ok
        } else {
            XCTFail("expected text fallback")
        }
    }

    /// 跨行内联标记（模型写长 JSON 的自然形态，
    /// 2026-12-02 真机实证）：标记起行、JSON 跨行、
    /// ]] 收尾且尾巴带正文——须认出卡、摘净标记、
    /// 正文尾巴保留。
    func testMultilineInlineMarkerWithTrailingProse() {
        let content = """
        [[card:schedule|
        {"date":"2026-12-01","title":"示例日程卡","events":[{"start":"09:00","end":"09:30","title":"晨间规划"}]}]]我先补齐真实坐标
        """
        let cards = ChatCardCodec.validCards(from: content)
        XCTAssertEqual(cards.count, 1)
        guard case .schedule(let schedule) = cards[0] else {
            return XCTFail("expected schedule")
        }
        XCTAssertEqual(schedule.title, "示例日程卡")
        let stripped = ChatCardCodec.strippingCardMarkers(from: content)
        XCTAssertFalse(stripped.contains("[[card:"))
        XCTAssertTrue(stripped.contains("我先补齐真实坐标"))
    }

    /// 简报卡正文双重转义：解码后字面 \n 须还原
    /// 为真换行（2026-12-02 真机实证）。
    func testLetterBodyUnescapesLiteralNewlines() {
        let json = #"{"subject":"示例简报卡","body":"你好，\\n\\n今日重点：确认卡片内容。"}"#
        let decoded = ChatCardCodec.decode(kind: .letter, json: json)
        guard case .card(.letter(let letter)) = decoded else {
            return XCTFail("expected letter card")
        }
        XCTAssertEqual(letter.body, "你好，\n\n今日重点：确认卡片内容。")
    }

    func testStripCardMarkers() {
        let content = """
        前文
        [[card:list|{"title":"T","rows":[{"kind":"plain","title":"A"}]}]]
        后文
        """
        let stripped = ChatCardCodec.strippingCardMarkers(from: content)
        XCTAssertFalse(stripped.contains("[[card:"))
        XCTAssertTrue(stripped.contains("前文"))
        XCTAssertTrue(stripped.contains("后文"))
    }

    func testHTMLSizeGate() {
        let huge = String(repeating: "x", count: ChatHTMLCard.maxBytes + 10)
        let card = ChatHTMLCard(html: huge)
        XCTAssertFalse(card.isValid)
        let ok = ChatHTMLCard(html: "<p>hi</p>")
        XCTAssertTrue(ok.isValid)
    }

    func testImagePickCapsAtFour() throws {
        let json = """
        {"image_urls":["a","b","c","d","e"]}
        """
        let result = ChatCardCodec.decode(kind: .imagePick, json: json)
        guard case .card(.imagePick(let card)) = result else {
            return XCTFail("expected image pick")
        }
        XCTAssertEqual(card.imageURLs.count, 4)
    }

    func testScheduleLetterMapProductFlight() {
        assertCard(ChatCardCodec.decode(
            kind: .schedule,
            json: #"{"date":"2026-12-01","events":[{"start":"09:00","title":"站会"}]}"#
        ))
        assertCard(ChatCardCodec.decode(
            kind: .letter,
            json: #"{"subject":"周报","body":"本周完成协议底盘。"}"#
        ))
        assertCard(ChatCardCodec.decode(
            kind: .map,
            json: #"{"places":[{"name":"机场","lat":31.14,"lng":121.80}]}"#
        ))
        assertCard(ChatCardCodec.decode(
            kind: .product,
            json: #"{"name":"耳机","price":"¥199"}"#
        ))
        assertCard(ChatCardCodec.decode(
            kind: .flight,
            json: #"{"flights":[{"depart_time":"08:00","arrive_time":"10:30","price":"¥680"}]}"#
        ))
    }

    private func assertCard(
        _ result: ChatCardDecodeResult,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        if case .card = result { return }
        XCTFail("expected card payload, got \(result)", file: file, line: line)
    }
}
