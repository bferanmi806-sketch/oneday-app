import XCTest
@testable import OneDayCore

final class CloudComputerActionParserTests: XCTestCase {
    private func card(
        tool: String,
        title: String = "",
        summary: String = "",
        result: String? = nil
    ) -> ToolCard {
        ToolCard(
            id: "t-\(tool)",
            toolName: tool,
            category: ToolCardClassifier.category(forToolName: tool),
            title: title.isEmpty ? tool : title,
            summary: summary,
            result: result,
            resultFailed: false
        )
    }

    func testPassiveBrowseToolsStayOffTimeline() {
        for name in [
            "browser_navigate", "screenshot",
            "browser_click", "browser_snapshot",
            "mcp__box__browser_navigate",
        ] {
            XCTAssertNil(
                CloudComputerActionParser.parse(
                    from: card(tool: name, summary: "打开首页")
                ),
                "\(name) must not become a takeover card"
            )
        }
    }

    func testPassiveBrowseSurfacesWhenLoginOrCaptcha() {
        let login = CloudComputerActionParser.parse(
            from: card(
                tool: "browser_navigate",
                summary: "请登录后继续"
            )
        )
        XCTAssertNotNil(login)
        XCTAssertEqual(login?.needsTakeover, true)

        let captcha = CloudComputerActionParser.parse(
            from: card(
                tool: "screenshot",
                result: #"{"error":"captcha challenge"}"#
            )
        )
        XCTAssertNotNil(captcha)
    }

    func testComputerActOnlyWhenHumanNeeded() {
        XCTAssertNil(
            CloudComputerActionParser.parse(
                from: card(
                    tool: "computer_act",
                    summary: "点击搜索按钮"
                )
            )
        )
        let blocked = CloudComputerActionParser.parse(
            from: card(
                tool: "computer_act",
                result: #"{"code":"human_has_control"}"#
            )
        )
        XCTAssertNotNil(blocked)
        XCTAssertTrue(blocked?.needsTakeover == true)
    }

    func testBoxViewIsExplicitTakeover() {
        let parsed = CloudComputerActionParser.parse(
            from: card(tool: "box_view", summary: "打开画面")
        )
        XCTAssertNotNil(parsed)
        XCTAssertEqual(parsed?.needsTakeover, true)
    }

    func testIsCloudComputerToolCoversBrowseFamily() {
        XCTAssertTrue(
            CloudComputerActionParser.isCloudComputerTool(
                card(tool: "browser_navigate")
            )
        )
        XCTAssertTrue(
            CloudComputerActionParser.isCloudComputerTool(
                card(tool: "mcp__box__screenshot")
            )
        )
        XCTAssertFalse(
            CloudComputerActionParser.isCloudComputerTool(
                card(tool: "terminal")
            )
        )
    }
}
