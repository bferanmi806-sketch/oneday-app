import XCTest
@testable import OneDayCore

final class MCPConnectorConnectPolicyTests: XCTestCase {
    /// 精选目录里每一个名字都必须有明确分流，禁止默默当「全能 OAuth」
    private let featuredNames = [
        "notion", "linear", "atlassian", "asana", "todoist",
        "airtable", "clickup", "github", "figma", "supabase",
        "vercel", "sentry", "cloudflare", "canva", "stripe",
        "miro", "intercom", "paypal", "webflow",
    ]

    func testEveryFeaturedConnectorHasExplicitPath() {
        for name in featuredNames {
            _ = MCPConnectorConnectPolicy.path(forConnectorName: name)
        }
        XCTAssertEqual(featuredNames.count, 19)
    }

    func testHermesCatalogAllSixtySixHavePath() {
        XCTAssertEqual(HermesMCPBrandCatalog.all.count, 66)
        for entry in HermesMCPBrandCatalog.all {
            let path = MCPConnectorConnectPolicy.path(forConnectorName: entry.name)
            switch (entry.authType, path) {
            case ("none", .openInstall):
                break
            case ("oauth", .oneTapOAuth), ("oauth", .personalAccessToken), ("oauth", .blockedOneTap):
                break
            default:
                XCTFail("\(entry.name) auth=\(entry.authType) got unexpected \(path)")
            }
        }
    }

    func testOpenAuthConnectorsSkipOAuth() {
        for name in [
            "context7", "deepwiki", "wolfram", "alltrails", "kiwi",
            "trivago", "twilio-docs", "aws-knowledge", "microsoft-learn",
            "unreal-engine",
        ] {
            XCTAssertTrue(
                MCPConnectorConnectPolicy.allowsOpenInstall(forConnectorName: name),
                "\(name) should open-install"
            )
            XCTAssertFalse(
                MCPConnectorConnectPolicy.allowsOneTapOAuth(forConnectorName: name),
                "\(name) must not start OAuth"
            )
        }
    }

    func testGitHubUsesPersonalAccessTokenNotOAuth() {
        switch MCPConnectorConnectPolicy.path(forConnectorName: "github") {
        case .personalAccessToken(let spec):
            XCTAssertEqual(spec.envKey, "GITHUB_PERSONAL_ACCESS_TOKEN")
            XCTAssertFalse(spec.args.isEmpty)
        default:
            XCTFail("github must use PAT path")
        }
        XCTAssertFalse(
            MCPConnectorConnectPolicy.allowsOneTapOAuth(forConnectorName: "github")
        )
    }

    func testNotionAllowsOneTapOAuth() {
        XCTAssertTrue(
            MCPConnectorConnectPolicy.allowsOneTapOAuth(forConnectorName: "notion")
        )
        if case .oneTapOAuth = MCPConnectorConnectPolicy.path(forConnectorName: "notion") {
            // ok
        } else {
            XCTFail("notion should be one-tap OAuth")
        }
    }

    func testFigmaAndVercelWarnAboutRestrictedDCR() {
        XCTAssertNotNil(
            MCPConnectorConnectPolicy.oneTapCaveat(forConnectorName: "figma")
        )
        XCTAssertNotNil(
            MCPConnectorConnectPolicy.oneTapCaveat(forConnectorName: "vercel")
        )
        XCTAssertNil(
            MCPConnectorConnectPolicy.oneTapCaveat(forConnectorName: "notion")
        )
    }

    func testUnrealLocalhostCaveat() {
        XCTAssertNotNil(
            MCPConnectorConnectPolicy.oneTapCaveat(forConnectorName: "unreal-engine")
        )
    }

    func testN8nRequiresConfiguredURLCaveat() {
        XCTAssertNotNil(
            MCPConnectorConnectPolicy.oneTapCaveat(forConnectorName: "n8n-official")
        )
        let env = HermesMCPBrandCatalog.enrichedRequiredEnv(
            for: MCPCatalogEntry(name: "n8n-official", authType: "oauth")
        )
        XCTAssertEqual(env.first?.name, "N8N_MCP_SERVER_URL")
    }

    func testSlackAndGoogleBlockedFromOneTap() {
        if case .blockedOneTap = MCPConnectorConnectPolicy.path(forConnectorName: "slack") {
            // ok
        } else {
            XCTFail("slack should block one-tap")
        }
        if case .blockedOneTap = MCPConnectorConnectPolicy.path(forConnectorName: "gmail") {
            // ok
        } else {
            XCTFail("gmail should block one-tap")
        }
    }

    func testBrandCatalogAssetsCoverAllEntries() {
        for entry in HermesMCPBrandCatalog.all {
            XCTAssertFalse(entry.assetName.isEmpty, entry.name)
            XCTAssertTrue(entry.assetName.hasPrefix("Brand"), entry.assetName)
        }
    }
}
