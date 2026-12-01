import XCTest
@testable import OneDayCore

/// 客户端工具协议（2026-12-02 试点）的客户端契约
/// 测试：声明形状、接受回执解码（缺席/空集/子集三
/// 态严格分开）、client_tool.request 事件解码、
/// pending_controls 恢复解码、「优先调用、没有则
/// 注入」的分流判定。设计真源：client-tool-
/// protocol-design-20261202.md §1.2/§1.3/§3.5
final class ClientToolProtocolTests: XCTestCase {

    // MARK: - 声明形状（submitRun 的 client_tools 字段）

    func testDeclarationShapeIsNamesOnlyInStableOrder() {
        // 只传工具名、不传 schema；顺序恒定（定位/
        // 日历/提醒），与服务端目录对账时一眼可比
        XCTAssertEqual(
            ClientToolDeclaration.payload,
            [
                ["name": "device_location"],
                ["name": "device_calendar"],
                ["name": "device_reminders"],
            ]
        )
    }

    func testToolNameSourceMappingIsClosed() {
        XCTAssertEqual(
            ClientToolName.source(forToolName: "device_location"),
            .location
        )
        XCTAssertEqual(
            ClientToolName.source(forToolName: "device_calendar"),
            .calendar
        )
        XCTAssertEqual(
            ClientToolName.source(forToolName: "device_reminders"),
            .reminders
        )
        // 名册外一律 nil（执行器据此回 unknown_tool）
        XCTAssertNil(ClientToolName.source(forToolName: "device_photos"))
        XCTAssertNil(ClientToolName.source(forToolName: ""))
        XCTAssertEqual(
            ClientToolName.name(forSource: .location),
            "device_location"
        )
    }

    // MARK: - 202 回执的 accepted 解码

    func testSubmitResponseAcceptedSubset() throws {
        let json = #"{"run_id":"r1","status":"started","client_tools":{"protocol":1,"accepted":["device_location","device_calendar"]}}"#
        let response = try JSONDecoder().decode(
            RunSubmitResponse.self, from: Data(json.utf8)
        )
        XCTAssertEqual(
            response.clientToolsAccepted,
            ["device_location", "device_calendar"]
        )
        XCTAssertEqual(response.clientToolProtocolVersion, 1)
    }

    func testSubmitResponseAcceptedAbsentMeansUnsupported() throws {
        // 原装 Hermes 的回执没有 client_tools 字段：
        // 必须解成 nil（不支持），不许当成空集
        let json = #"{"run_id":"r1","status":"started","replayed":false}"#
        let response = try JSONDecoder().decode(
            RunSubmitResponse.self, from: Data(json.utf8)
        )
        XCTAssertNil(response.clientToolsAccepted)
        XCTAssertNil(response.clientToolProtocolVersion)
    }

    func testSubmitResponseAcceptedEmptyMeansSupportedButNone() throws {
        // 字段在席、accepted 为空集＝支持协议但本轮
        // 一件不收（与字段缺席严格分开落账）
        let json = #"{"run_id":"r1","status":"started","client_tools":{"protocol":1,"accepted":[]}}"#
        let response = try JSONDecoder().decode(
            RunSubmitResponse.self, from: Data(json.utf8)
        )
        XCTAssertEqual(response.clientToolsAccepted, [])
    }

    // MARK: - client_tool.request 事件解码

    private func parse(_ line: String) -> RunEventEnvelope? {
        var parser = RunEventParser()
        return parser.consume(line: line)
    }

    func testParseClientToolRequest() {
        let envelope = parse(
            #"data: {"event":"client_tool.request","seq":7,"prompt_id":"p-123","execution_generation":3,"tool":"device_calendar","arguments":{"days_ahead":4,"limit":8},"timeout_s":120}"#
        )
        XCTAssertEqual(envelope?.seq, 7)
        guard case .clientToolRequest(let prompt)? = envelope?.event
        else {
            return XCTFail("应解成 clientToolRequest，实际 \(String(describing: envelope?.event))")
        }
        XCTAssertEqual(prompt.requestID, "p-123")
        XCTAssertEqual(prompt.toolName, "device_calendar")
        XCTAssertEqual(prompt.executionGeneration, 3)
        XCTAssertEqual(prompt.timeoutSeconds, 120)
        XCTAssertEqual(prompt.intArgument("days_ahead"), 4)
        XCTAssertEqual(prompt.intArgument("limit"), 8)
        // 状态卡人话句带参数里真有的范围
        XCTAssertEqual(prompt.statusText, "正在读取你的日历（今起 4 天）")
    }

    func testParseClientToolRequestTolerantKeys() {
        // request_id/tool_name/args 别名口径同样可解
        let envelope = parse(
            #"data: {"event":"client_tool.request","request_id":"p-9","tool_name":"device_reminders","args":{"include_completed":true}}"#
        )
        guard case .clientToolRequest(let prompt)? = envelope?.event
        else {
            return XCTFail("别名键应可解，实际 \(String(describing: envelope?.event))")
        }
        XCTAssertEqual(prompt.requestID, "p-9")
        XCTAssertEqual(prompt.toolName, "device_reminders")
        XCTAssertEqual(prompt.boolArgument("include_completed"), true)
    }

    func testParseClientToolSettled() {
        let envelope = parse(
            #"data: {"event":"client_tool.settled","prompt_id":"p-123"}"#
        )
        XCTAssertEqual(envelope?.event, .clientToolResponded)
    }

    // MARK: - GET run 的 pending_controls 恢复解码

    func testStatusResponseRecoversClientToolFromPendingControls() throws {
        let json = #"{"run_id":"r1","status":"waiting_for_client_tool","pending_controls":[{"kind":"client_tool","prompt_id":"p-77","execution_generation":2,"tool":"device_location","arguments":{"fresh":true},"timeout_s":120},{"kind":"approval","prompt_id":"p-78"}]}"#
        let response = try JSONDecoder().decode(
            RunStatusResponse.self, from: Data(json.utf8)
        )
        XCTAssertEqual(response.status, .waitingForClientTool)
        XCTAssertTrue(response.status.isActive)
        XCTAssertEqual(response.pendingControls.count, 2)
        let prompt = response.clientToolPrompt
        XCTAssertEqual(prompt?.requestID, "p-77")
        XCTAssertEqual(prompt?.toolName, "device_location")
        XCTAssertEqual(prompt?.boolArgument("fresh"), true)
        XCTAssertEqual(prompt?.executionGeneration, 2)
    }

    func testStatusResponseWithoutPendingControlsHasNoClientTool() throws {
        let json = #"{"run_id":"r1","status":"running"}"#
        let response = try JSONDecoder().decode(
            RunStatusResponse.self, from: Data(json.utf8)
        )
        XCTAssertTrue(response.pendingControls.isEmpty)
        XCTAssertNil(response.clientToolPrompt)
    }

    // MARK: - 分流判定（优先调用、没有则注入）

    func testRoutingAllAcceptedMeansCallOnlyNoInjection() {
        // 全部 accepted：三类目只走现调、注入全跳
        // ——不双发、不附带
        let routing = ClientToolRouting.decide(
            wanted: [.location, .calendar, .reminders],
            acceptedTools: [
                "device_location", "device_calendar",
                "device_reminders",
            ]
        )
        XCTAssertEqual(
            routing.callOnlySources,
            [.location, .calendar, .reminders]
        )
        XCTAssertTrue(routing.injectSources.isEmpty)
    }

    func testRoutingPartialAcceptedSplitsPerCategory() {
        // 只有日历被 accepted：日历现调，定位/提醒
        // 仍走注入——逐类目分流，不是一刀切
        let routing = ClientToolRouting.decide(
            wanted: [.location, .calendar, .reminders],
            acceptedTools: ["device_calendar"]
        )
        XCTAssertEqual(routing.callOnlySources, [.calendar])
        XCTAssertEqual(
            routing.injectSources, [.location, .reminders]
        )
    }

    func testRoutingNoAcceptedFallsBackToFullInjection() {
        // 能力未知/原装不支持（空集）：全量注入，
        // 与协议不存在时的既有行为逐字一致
        let routing = ClientToolRouting.decide(
            wanted: [.location, .calendar],
            acceptedTools: []
        )
        XCTAssertTrue(routing.callOnlySources.isEmpty)
        XCTAssertEqual(routing.injectSources, [.location, .calendar])
    }

    func testRoutingIgnoresUnwantedCategories() {
        // 本轮没想要的类目不进结论（accepted 了也
        // 不现调、不注入）
        let routing = ClientToolRouting.decide(
            wanted: [.reminders],
            acceptedTools: ["device_location", "device_reminders"]
        )
        XCTAssertEqual(routing.callOnlySources, [.reminders])
        XCTAssertTrue(routing.injectSources.isEmpty)
    }

    func testRoutingDisjointAndComplete() {
        // 不变量：两格不交、并集恒等于想要集
        let routing = ClientToolRouting.decide(
            wanted: [.location, .calendar, .reminders],
            acceptedTools: ["device_location"]
        )
        XCTAssertTrue(
            routing.callOnlySources.isDisjoint(
                with: routing.injectSources
            )
        )
        XCTAssertEqual(
            routing.callOnlySources.union(routing.injectSources),
            [.location, .calendar, .reminders]
        )
    }
}
