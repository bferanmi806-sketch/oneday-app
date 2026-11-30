import XCTest
@testable import OneDayCore

final class MCPOAuthErrorHumanizerTests: XCTestCase {
    func testDynamicClientRegistrationEnglishIsHumanized() {
        let raw = #"""
        'github' does not support automatic client registration — the registration request returned 404 (typical for Google's hosted Gmail/Drive MCP servers and other providers without RFC 7591 dynamic client registration). Create an OAuth client for this provider and add it under config.yaml as `oauth: {client_id: ..., client_secret: ...}`, then re-run: `hermes mcp login github`
        """#
        let msg = MCPOAuthErrorHumanizer.userMessage(
            raw: raw, displayName: "GitHub"
        )
        XCTAssertFalse(msg.lowercased().contains("rfc 7591"))
        XCTAssertFalse(msg.contains("hermes mcp login"))
        XCTAssertFalse(msg.contains("config.yaml"))
        XCTAssertTrue(msg.contains("GitHub"))
        XCTAssertTrue(msg.contains("一键自动授权") || msg.contains("不支持"))
        XCTAssertTrue(msg.contains("自定义连接器"))
    }

    func testDetectsDCRMarkers() {
        XCTAssertTrue(
            MCPOAuthErrorHumanizer.looksLikeDynamicClientRegistrationFailure(
                "does not support automatic client registration"
            )
        )
        XCTAssertTrue(
            MCPOAuthErrorHumanizer.looksLikeDynamicClientRegistrationFailure(
                "registration request returned 404"
            )
        )
        XCTAssertFalse(
            MCPOAuthErrorHumanizer.looksLikeDynamicClientRegistrationFailure(
                "invalid_redirect_uri plaintext http"
            )
        )
    }

    func testDoesNotDumpRawEnglishFallback() {
        let msg = MCPOAuthErrorHumanizer.userMessage(
            raw: "ECONNREFUSED 127.0.0.1:8443 weird stack",
            displayName: "GitHub"
        )
        XCTAssertFalse(msg.contains("ECONNREFUSED"))
        XCTAssertTrue(msg.contains("GitHub"))
    }

    func testKeepsShortChinese() {
        let raw = "授权被拒绝，请换账号重试。"
        XCTAssertEqual(
            MCPOAuthErrorHumanizer.userMessage(
                raw: raw, displayName: "Notion"
            ),
            raw
        )
    }

    func testAuthorizationReceivedPageCopy() {
        let msg = MCPOAuthErrorHumanizer.userMessage(
            raw: "Authorization received. You can close this tab and return to Hermes.",
            displayName: "Notion"
        )
        XCTAssertTrue(msg.contains("Notion"))
        XCTAssertTrue(msg.contains("下拉刷新") || msg.contains("关闭"))
        XCTAssertFalse(msg.lowercased().contains("close this tab"))
    }

    func testOAuthFlowSuccessStatusesAreInclusive() {
        for status in ["connected", "authorized", "success", "ok", "Done"] {
            let snap = MCPOAuthFlowSnapshot(
                flowID: "f", serverName: "notion", status: status
            )
            XCTAssertTrue(snap.isSuccess, status)
            XCTAssertTrue(snap.isTerminal, status)
        }
        let failed = MCPOAuthFlowSnapshot(
            flowID: "f", serverName: "notion", status: "failed"
        )
        XCTAssertFalse(failed.isSuccess)
        XCTAssertTrue(failed.isTerminal)
    }
}
