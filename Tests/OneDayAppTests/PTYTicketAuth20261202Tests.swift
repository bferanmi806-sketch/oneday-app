import Foundation
import OneDayCore
import XCTest

@testable import OneDayApp

/// 实时终端带票拨号钉测（2026-12-02，用户真机实报「电脑 → 终端」
/// WS /api/pty 握手失败、连接异常）：Hermes v0.23.5 gated 模式下
/// /api/pty 的升级门（web_server_chat._ws_gate）只认一次性票据
/// ?ticket=、?internal= 与经会话核验的 ?token=，面板 Cookie 与
/// Bearer 均不在认可之列——旧流程「performAdmin 预热 Cookie 后
/// 直连」必被拒，且失败文案还误导用户去查 Nginx。本组钉住新口径：
/// ①铸票走既有 POST /api/auth/ws-ticket（面板会话、30 秒单次）；
/// ②带票 URL 构造（wss + ticket + fresh）；③票据不缓存、每次
/// connect 现铸；④失败按铸票失败／票据被拒／中断三型分说，
/// 不许再出现甩锅 Nginx 的旧文案。端到端真机拨号不在本组射程。
final class PTYTicketAuth20261202Tests: XCTestCase {

    private func source(_ relative: String) throws -> String {
        let testFile = URL(fileURLWithPath: #filePath)
        let srcURL = testFile
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(relative)
        return try String(contentsOf: srcURL, encoding: .utf8)
    }

    private func queryItems(_ url: URL?) -> [URLQueryItem] {
        guard let url else { return [] }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    }

    // MARK: - 带票 URL 构造

    /// https 拨号必须升 wss、路径恒 /api/pty、query 只带本次票据
    func testDialURLUsesWSSAndCarriesTicket() throws {
        let config = try XCTUnwrap(ServerConfig(rawInput: "https://hermes.didichou.site"))
        let url = PTYTerminalDial.webSocketURL(config: config, ticket: "tick-abc_123", fresh: false)
        let unwrapped = try XCTUnwrap(url)
        XCTAssertEqual(unwrapped.scheme, "wss")
        XCTAssertEqual(unwrapped.host, "hermes.didichou.site")
        XCTAssertEqual(unwrapped.path, "/api/pty")
        XCTAssertEqual(queryItems(url), [URLQueryItem(name: "ticket", value: "tick-abc_123")])
    }

    /// http（本机直连面板）降 ws；票据值逐字透传不被改写
    func testDialURLUsesWSForHTTP() throws {
        let config = try XCTUnwrap(ServerConfig(rawInput: "http://127.0.0.1:9119"))
        let url = PTYTerminalDial.webSocketURL(config: config, ticket: "t0ken-with.dots", fresh: false)
        XCTAssertEqual(url?.scheme, "ws")
        XCTAssertEqual(queryItems(url).first?.name, "ticket")
        XCTAssertEqual(queryItems(url).first?.value, "t0ken-with.dots")
    }

    /// fresh 只在「新会话」开启时附带，且恒与 ticket 同行（服务端 force_fresh 口径）
    func testDialURLFreshFlag() throws {
        let config = try XCTUnwrap(ServerConfig(rawInput: "https://hermes.didichou.site"))
        let fresh = queryItems(PTYTerminalDial.webSocketURL(config: config, ticket: "x", fresh: true))
        XCTAssertEqual(
            fresh,
            [URLQueryItem(name: "ticket", value: "x"), URLQueryItem(name: "fresh", value: "1")]
        )
        let resumed = queryItems(PTYTerminalDial.webSocketURL(config: config, ticket: "x", fresh: false))
        XCTAssertFalse(resumed.contains { $0.name == "fresh" })
    }

    // MARK: - 失败分型

    /// 铸票期会话过期单列（用户动作是重登），不许混进通用失败
    func testMintFailureSessionExpired() {
        XCTAssertEqual(
            PTYTerminalDial.mintFailure(for: HermesError.sessionExpired),
            .mintSessionExpired
        )
        XCTAssertEqual(
            PTYTerminalDial.mintFailure(for: HermesError.unexpectedStatus(endpoint: "票据", status: 401)),
            .mintSessionExpired
        )
    }

    /// 铸票期其余失败（服务端 5xx／网络不通）归铸造失败并带细节
    func testMintFailureOtherCauses() {
        let server = PTYTerminalDial.mintFailure(
            for: HermesError.unexpectedStatus(endpoint: "票据", status: 500)
        )
        guard case .mintFailed(let serverDetail) = server else {
            return XCTFail("5xx 应归铸造失败，实际 \(server)")
        }
        XCTAssertFalse(serverDetail.isEmpty)

        let offline = PTYTerminalDial.mintFailure(
            for: URLError(.notConnectedToInternet)
        )
        guard case .mintFailed(let netDetail) = offline else {
            return XCTFail("网络错误应归铸造失败，实际 \(offline)")
        }
        XCTAssertFalse(netDetail.isEmpty)
    }

    /// 三型横幅各说真因：票据被拒不许再提 Nginx 查代理；会话过期要指引重登
    func testFailureBannersAreTypedAndTruthful() {
        let rejected = PTYTerminalFailure.ticketRejected.bannerText
        XCTAssertTrue(rejected.contains("票据"))
        XCTAssertFalse(rejected.contains("Nginx"))
        XCTAssertTrue(PTYTerminalFailure.mintSessionExpired.bannerText.contains("重新登录"))
        XCTAssertTrue(PTYTerminalFailure.dropped("boom").bannerText.contains("PTY 连接已断开"))
        XCTAssertTrue(PTYTerminalFailure.missingConfig.bannerText.contains("请先连接"))
    }

    // MARK: - 接线源码钉

    /// connect 必须经 performAdmin 现铸 ws-ticket 再拨号（与实时事件流同口径）
    func testConnectMintsTicketViaPerformAdmin() throws {
        let view = try source("Sources/OneDayApp/HostPTYTerminalView.swift")
        XCTAssertTrue(view.contains("try await client.issueWebSocketTicket(config: cfg)"))
        XCTAssertTrue(view.contains("appState.performAdmin"))
        XCTAssertTrue(view.contains("PTYTerminalDial.webSocketURL"))
    }

    /// 票据不缓存：文件内不许出现票据存储位；旧 Cookie 附带与旧预热一并退役
    func testTicketIsNeverCachedAndCookieAttachRetired() throws {
        let view = try source("Sources/OneDayApp/HostPTYTerminalView.swift")
        XCTAssertFalse(view.contains("cachedTicket"))
        XCTAssertFalse(view.contains("var ticket"))
        XCTAssertFalse(view.contains("httpCookieStorage"))
        XCTAssertFalse(view.contains("HTTPCookie.requestHeaderFields"))
        XCTAssertFalse(view.contains("client.status(config: cfg)"))
    }

    /// 旧误导文案（甩锅 Nginx Upgrade 透传）不许回潮
    func testMisleadingNginxBannerRetired() throws {
        let view = try source("Sources/OneDayApp/HostPTYTerminalView.swift")
        XCTAssertFalse(view.contains("请确认服务器 Nginx"))
        XCTAssertFalse(view.contains("握手失败：请确认"))
    }

    /// 铸票请求构造钉：既有签发口恒为 POST /api/auth/ws-ticket（PTY 与事件流共用）
    func testMintRequestShape() throws {
        let ext = try source("Sources/OneDayApp/HermesClient+NativeExtensions.swift")
        XCTAssertTrue(ext.contains("path: \"/api/auth/ws-ticket\""))
        XCTAssertTrue(ext.contains("func issueWebSocketTicket(config: ServerConfig) async throws -> String"))
    }
}
