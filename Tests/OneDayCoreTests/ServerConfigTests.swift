import OneDayCore
import XCTest

final class ServerConfigTests: XCTestCase {
    func testBareDomainGetsHTTPS() {
        let config = ServerConfig(rawInput: "your-hermes.example.com")
        XCTAssertEqual(config?.baseString, "https://your-hermes.example.com")
    }

    func testTrailingSlashRemoved() {
        let config = ServerConfig(rawInput: "https://your-hermes.example.com/")
        XCTAssertEqual(config?.baseString, "https://your-hermes.example.com")
    }

    func testWhitespaceTrimmedAndHTTPPreserved() {
        let config = ServerConfig(rawInput: "  http://192.168.1.10:9119  ")
        XCTAssertEqual(config?.baseString, "http://192.168.1.10:9119")
    }

    func testQueryAndFragmentDropped() {
        let config = ServerConfig(rawInput: "https://your-hermes.example.com/?a=1#top")
        XCTAssertEqual(config?.baseString, "https://your-hermes.example.com")
    }

    func testEndpointBuilding() {
        let config = ServerConfig(rawInput: "your-hermes.example.com")
        XCTAssertEqual(config?.endpoint("/health").absoluteString, "https://your-hermes.example.com/health")
        XCTAssertEqual(config?.endpoint("/v1/models").absoluteString, "https://your-hermes.example.com/v1/models")
        XCTAssertEqual(config?.host, "your-hermes.example.com")
    }

    func testAccountIsolationPreservesCaseAndUsesKeyOnlyWhenUnnamed() throws {
        var a = try XCTUnwrap(ServerConfig(rawInput: "https://EXAMPLE.com:443/Work/"))
        var b = try XCTUnwrap(ServerConfig(rawInput: "https://example.com/Work"))
        a.username = "Alice"
        b.username = "Alice"
        XCTAssertEqual(a.localAccountID(gatewayKey: "old"), b.localAccountID(gatewayKey: "new"))
        b.username = "alice"
        XCTAssertNotEqual(a.localAccountID(gatewayKey: "key"), b.localAccountID(gatewayKey: "key"))
        let unnamed = try XCTUnwrap(ServerConfig(rawInput: "https://example.com/Work"))
        XCTAssertNotEqual(unnamed.localAccountID(gatewayKey: "first"), unnamed.localAccountID(gatewayKey: "second"))
        XCTAssertNotEqual(a.canonicalAddress, ServerConfig(rawInput: "https://example.com/work")?.canonicalAddress)
    }

    func testInvalidInputs() {
        XCTAssertNil(ServerConfig(rawInput: ""))
        XCTAssertNil(ServerConfig(rawInput: "   "))
        XCTAssertNil(ServerConfig(rawInput: "ftp://example.com"))
        XCTAssertNil(ServerConfig(rawInput: "https://"))
    }
}
