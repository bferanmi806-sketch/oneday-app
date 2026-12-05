import XCTest
@testable import OneDayCore

/// 思考摘要契约钉测（2026-12-05 原地展开）：
/// ready 节数组、generating 空节、未知状态回落
/// unknown（客户端显原文）、缺字段不崩。
final class ThinkingSummaryTests: XCTestCase {

    private func decode(_ json: String) throws -> ThinkingSummaryResponse {
        try JSONDecoder().decode(
            ThinkingSummaryResponse.self, from: Data(json.utf8)
        )
    }

    func testReadySections() throws {
        let response = try decode("""
        {
          "session_id": "s1",
          "reply_message_id": 2409,
          "user_message_id": 2400,
          "status": "ready",
          "sections": [
            {"title": "先查状态", "body": "确认网关与容器都活着。"},
            {"title": "再看内存", "body": "水位在红线以内。"}
          ],
          "model": "deepseek-flash",
          "generated_at": "2026-12-05T08:00:00Z",
          "source_message_ids": [2401, 2405, 2409],
          "source_chars": 4200,
          "summary_chars": 180
        }
        """)
        XCTAssertEqual(response.status, .ready)
        XCTAssertEqual(response.sessionID, "s1")
        XCTAssertEqual(response.replyMessageID, 2409)
        XCTAssertEqual(response.sections.count, 2)
        XCTAssertEqual(response.sections[0].title, "先查状态")
        XCTAssertEqual(response.sourceMessageIDs, [2401, 2405, 2409])
    }

    func testGeneratingAndTerminalStates() throws {
        for (raw, expected) in [
            ("generating", ThinkingSummaryStatus.generating),
            ("failed", .failed),
            ("not_applicable", .notApplicable),
            ("absent", .absent),
        ] {
            let response = try decode(
                #"{"status": "\#(raw)", "sections": []}"#
            )
            XCTAssertEqual(response.status, expected)
            XCTAssertTrue(response.sections.isEmpty)
        }
    }

    func testUnknownStatusAndMissingFieldsFallBack() throws {
        let response = try decode(#"{"status": "queued_v2"}"#)
        XCTAssertEqual(response.status, .unknown)
        XCTAssertTrue(response.sections.isEmpty)
        XCTAssertNil(response.replyMessageID)

        let empty = try decode("{}")
        XCTAssertEqual(empty.status, .unknown)
        XCTAssertTrue(empty.sourceMessageIDs.isEmpty)
    }
}


/// 滚动标题契约钉测（插件 v0.2 /live）：五态＋
/// superseded、terminal 字段与状态推导、缺字段
/// 不崩；事件解析器 turn_id 宽容提取（服务端现行
/// 不带、缺席恒 nil）。
final class ThinkingLiveTitleTests: XCTestCase {

    private func decode(
        _ json: String
    ) throws -> ThinkingLiveTitleResponse {
        try JSONDecoder().decode(
            ThinkingLiveTitleResponse.self, from: Data(json.utf8)
        )
    }

    func testReadyTitle() throws {
        let response = try decode("""
        {
          "session_id": "s1",
          "turn_id": "s1:s1:39f19168",
          "status": "ready",
          "title": "核验插件加载与日志证据",
          "seq": 2,
          "updated_at": "2026-12-05T08:00:00Z",
          "terminal": false
        }
        """)
        XCTAssertEqual(response.status, .ready)
        XCTAssertEqual(response.title, "核验插件加载与日志证据")
        XCTAssertEqual(response.seq, 2)
        XCTAssertFalse(response.terminal)
    }

    func testGeneratingNullTitleAndAbsent() throws {
        let generating = try decode(
            #"{"status": "generating", "title": null, "seq": 0, "terminal": false}"#
        )
        XCTAssertEqual(generating.status, .generating)
        XCTAssertNil(generating.title)
        XCTAssertFalse(generating.terminal)

        let absent = try decode(
            #"{"status": "absent", "title": null, "seq": 0, "terminal": false}"#
        )
        XCTAssertEqual(absent.status, .absent)
        XCTAssertFalse(absent.terminal)
    }

    func testTerminalStates() throws {
        for (raw, expected) in [
            ("superseded", ThinkingLiveTitleStatus.superseded),
            ("failed", .failed),
            ("not_applicable", .notApplicable),
        ] {
            let response = try decode(
                #"{"status": "\#(raw)", "title": null, "seq": 3, "terminal": true}"#
            )
            XCTAssertEqual(response.status, expected)
            XCTAssertTrue(response.terminal)
        }
        // terminal 字段缺席时按状态推导
        let derived = try decode(#"{"status": "superseded"}"#)
        XCTAssertTrue(derived.terminal)
        let unknown = try decode(#"{"status": "queued_v2"}"#)
        XCTAssertEqual(unknown.status, .unknown)
        XCTAssertFalse(unknown.terminal)
        XCTAssertEqual(unknown.seq, 0)
    }

    func testEventParserTurnIDSeam() {
        var parser = RunEventParser()
        let withTurn = parser.consume(
            line: #"data: {"event": "tool.started", "run_id": "r1", "seq": 1, "tool": "terminal", "preview": "ls", "turn_id": "s1:s1:39f19168"}"#
        )
        XCTAssertEqual(withTurn?.turnID, "s1:s1:39f19168")

        let without = parser.consume(
            line: #"data: {"event": "message.delta", "run_id": "r1", "seq": 2, "delta": "好"}"#
        )
        XCTAssertNil(without?.turnID)

        let empty = parser.consume(
            line: #"data: {"event": "message.delta", "run_id": "r1", "seq": 3, "delta": "好", "turn_id": ""}"#
        )
        XCTAssertNil(empty?.turnID)
    }
}
