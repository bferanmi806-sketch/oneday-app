import Foundation

/// Hermes optional-mcps 全量 66 条的品牌与鉴权元数据
/// （从本地 Hermes 源码目录生成，供图标与连接策略共用）。
public enum HermesMCPBrandCatalog: Sendable {
    public struct Entry: Sendable, Equatable {
        public let name: String
        public let displayName: String
        public let assetName: String
        public let domain: String
        public let bgHex: UInt32
        public let defaultDesc: String
        public let authType: String
        public let mcpURL: String
    }

    public static let all: [Entry] = [
        .init(name: "airtable", displayName: "Airtable", assetName: "BrandAirtable", domain: "airtable.com", bgHex: 0x18BFFF, defaultDesc: "Bases, tables, and records from your Airtable workspace.", authType: "oauth", mcpURL: "https://mcp.airtable.com/mcp"),
        .init(name: "algolia", displayName: "Algolia", assetName: "BrandAlgolia", domain: "algolia.com", bgHex: 0x003DFF, defaultDesc: "Algolia search: indices, analytics, and settings (read-only).", authType: "oauth", mcpURL: "https://mcp.algolia.com/mcp"),
        .init(name: "alltrails", displayName: "Alltrails", assetName: "BrandAlltrails", domain: "alltrails.com", bgHex: 0x428A13, defaultDesc: "AllTrails: find hikes and trails with reviews and ratings.", authType: "none", mcpURL: "https://www.alltrails.com/mcp"),
        .init(name: "amplitude", displayName: "Amplitude", assetName: "BrandAmplitude", domain: "amplitude.com", bgHex: 0x1D1D1F, defaultDesc: "Amplitude analytics: charts, dashboards, experiments, flags.", authType: "oauth", mcpURL: "https://mcp.amplitude.com/mcp"),
        .init(name: "asana", displayName: "Asana", assetName: "BrandAsana", domain: "asana.com", bgHex: 0xF06A6A, defaultDesc: "Tasks, projects, and goals from your Asana workspace.", authType: "oauth", mcpURL: "https://mcp.asana.com/v2/mcp"),
        .init(name: "atlassian", displayName: "Atlassian", assetName: "BrandAtlassian", domain: "atlassian.net", bgHex: 0x0052CC, defaultDesc: "Jira issues and Confluence pages via Atlassian's hosted remote MCP.", authType: "oauth", mcpURL: "https://mcp.atlassian.com/v1/mcp/authv2"),
        .init(name: "attio", displayName: "Attio", assetName: "BrandAttio", domain: "attio.com", bgHex: 0x5B5BD6, defaultDesc: "Connect Attio", authType: "oauth", mcpURL: "https://mcp.attio.com/mcp"),
        .init(name: "aws-knowledge", displayName: "AWS Knowledge", assetName: "BrandAwsKnowledge", domain: "aws.amazon.com", bgHex: 0xFF9900, defaultDesc: "Connect AWS Knowledge", authType: "none", mcpURL: "https://knowledge-mcp.global.api.aws"),
        .init(name: "betterstack", displayName: "Better Stack", assetName: "BrandBetterstack", domain: "betterstack.com", bgHex: 0x000000, defaultDesc: "Better Stack: logs, uptime monitors, incidents, and status pages.", authType: "oauth", mcpURL: "https://mcp.betterstack.com"),
        .init(name: "buildkite", displayName: "Buildkite", assetName: "BrandBuildkite", domain: "buildkite.com", bgHex: 0x14CC80, defaultDesc: "Connect Buildkite", authType: "oauth", mcpURL: "https://mcp.buildkite.com/mcp"),
        .init(name: "calendly", displayName: "Calendly", assetName: "BrandCalendly", domain: "calendly.com", bgHex: 0x006BFF, defaultDesc: "Connect Calendly", authType: "oauth", mcpURL: "https://mcp.calendly.com"),
        .init(name: "canva", displayName: "Canva", assetName: "BrandCanva", domain: "canva.com", bgHex: 0x00C4CC, defaultDesc: "Connect Canva", authType: "oauth", mcpURL: "https://mcp.canva.com/mcp"),
        .init(name: "circleci", displayName: "Circleci", assetName: "BrandCircleci", domain: "circleci.com", bgHex: 0x343434, defaultDesc: "CircleCI: diagnose build failures, read logs, rerun workflows.", authType: "oauth", mcpURL: "https://mcp.circleci.com/v1/mcp"),
        .init(name: "clickup", displayName: "Clickup", assetName: "BrandClickup", domain: "clickup.com", bgHex: 0x7B68EE, defaultDesc: "Connect Clickup", authType: "oauth", mcpURL: "https://mcp.clickup.com/mcp"),
        .init(name: "close", displayName: "Close", assetName: "BrandClose", domain: "close.com", bgHex: 0x1A1A1A, defaultDesc: "Sales CRM: leads, opportunities, calls, and emails.", authType: "oauth", mcpURL: "https://mcp.close.com/mcp"),
        .init(name: "cloudflare", displayName: "Cloudflare", assetName: "BrandCloudflare", domain: "cloudflare.com", bgHex: 0xF38020, defaultDesc: "Connect Cloudflare", authType: "oauth", mcpURL: "https://mcp.cloudflare.com/mcp?codemode=false"),
        .init(name: "cloudinary", displayName: "Cloudinary", assetName: "BrandCloudinary", domain: "cloudinary.com", bgHex: 0x3448C5, defaultDesc: "Connect Cloudinary", authType: "oauth", mcpURL: "https://asset-management.mcp.cloudinary.com/mcp"),
        .init(name: "comfy-cloud", displayName: "Comfy Cloud", assetName: "BrandComfyCloud", domain: "comfy.org", bgHex: 0x1A1A2E, defaultDesc: "Connect Comfy Cloud", authType: "oauth", mcpURL: "https://cloud.comfy.org/mcp"),
        .init(name: "context7", displayName: "Context7", assetName: "BrandContext7", domain: "context7.com", bgHex: 0x0B1220, defaultDesc: "Connect Context7", authType: "none", mcpURL: "https://mcp.context7.com/mcp"),
        .init(name: "craft", displayName: "Craft", assetName: "BrandCraft", domain: "craft.do", bgHex: 0x111111, defaultDesc: "Craft: structured docs, tasks, and personal knowledge base.", authType: "oauth", mcpURL: "https://mcp.craft.do/my/mcp"),
        .init(name: "datadog", displayName: "Datadog", assetName: "BrandDatadog", domain: "datadoghq.com", bgHex: 0x632CA6, defaultDesc: "Logs, monitors, dashboards, and incidents from Datadog.", authType: "oauth", mcpURL: "https://mcp.datadoghq.com/api/unstable/mcp-server/mcp"),
        .init(name: "deepwiki", displayName: "DeepWiki", assetName: "BrandDeepwiki", domain: "deepwiki.com", bgHex: 0x111827, defaultDesc: "Connect DeepWiki", authType: "none", mcpURL: "https://mcp.deepwiki.com/mcp"),
        .init(name: "dropbox", displayName: "Dropbox", assetName: "BrandDropbox", domain: "dropbox.com", bgHex: 0x0061FF, defaultDesc: "Connect Dropbox", authType: "oauth", mcpURL: "https://mcp.dropbox.com/mcp"),
        .init(name: "figma", displayName: "Figma", assetName: "BrandFigma", domain: "figma.com", bgHex: 0x1E1E1E, defaultDesc: "Official Figma remote MCP — design context, Code Connect, and write-to-canvas via https://mcp.figma.com/mcp (OAuth).", authType: "oauth", mcpURL: "https://mcp.figma.com/mcp"),
        .init(name: "fireflies", displayName: "Fireflies", assetName: "BrandFireflies", domain: "fireflies.ai", bgHex: 0x8250FF, defaultDesc: "Connect Fireflies", authType: "oauth", mcpURL: "https://api.fireflies.ai/mcp"),
        .init(name: "gamma", displayName: "Gamma", assetName: "BrandGamma", domain: "gamma.app", bgHex: 0x8B5CF6, defaultDesc: "Gamma: generate and edit AI presentations, docs, and sites.", authType: "oauth", mcpURL: "https://mcp.gamma.app/mcp"),
        .init(name: "gitlab", displayName: "Gitlab", assetName: "BrandGitlab", domain: "gitlab.com", bgHex: 0xFC6D26, defaultDesc: "GitLab: issues, merge requests, pipelines, and repo context.", authType: "oauth", mcpURL: "https://gitlab.com/api/v4/mcp"),
        .init(name: "globalping", displayName: "Globalping", assetName: "BrandGlobalping", domain: "globalping.io", bgHex: 0x00A86B, defaultDesc: "Connect Globalping", authType: "oauth", mcpURL: "https://mcp.globalping.dev/mcp"),
        .init(name: "grafana", displayName: "Grafana", assetName: "BrandGrafana", domain: "grafana.net", bgHex: 0xF46800, defaultDesc: "Query metrics, logs, dashboards, alerts, and incidents from Grafana Cloud.", authType: "oauth", mcpURL: "https://mcp.grafana.com/mcp"),
        .init(name: "hugging_face", displayName: "Hugging Face", assetName: "BrandHuggingFace", domain: "huggingface.co", bgHex: 0xFFD21E, defaultDesc: "Models, datasets, Spaces, and papers from the Hugging Face Hub.", authType: "oauth", mcpURL: "https://huggingface.co/mcp"),
        .init(name: "indeed", displayName: "Indeed", assetName: "BrandIndeed", domain: "indeed.com", bgHex: 0x003A9B, defaultDesc: "Connect Indeed", authType: "oauth", mcpURL: "https://mcp.indeed.com/claude/mcp"),
        .init(name: "intercom", displayName: "Intercom", assetName: "BrandIntercom", domain: "intercom.com", bgHex: 0x1F8DED, defaultDesc: "Conversations, tickets, and customer data from Intercom.", authType: "oauth", mcpURL: "https://mcp.intercom.com/mcp"),
        .init(name: "kiwi", displayName: "Kiwi", assetName: "BrandKiwi", domain: "kiwi.com", bgHex: 0x00A382, defaultDesc: "Kiwi.com flight search: itineraries with direct booking links.", authType: "none", mcpURL: "https://mcp.kiwi.com"),
        .init(name: "klaviyo", displayName: "Klaviyo", assetName: "BrandKlaviyo", domain: "klaviyo.com", bgHex: 0x000000, defaultDesc: "Klaviyo marketing: campaigns, flows, segments, and reporting.", authType: "oauth", mcpURL: "https://mcp.klaviyo.com/mcp?core-tools-only=true&disable-tools-with-user-generated-content=true"),
        .init(name: "linear", displayName: "Linear", assetName: "BrandLinear", domain: "linear.app", bgHex: 0x5E6AD2, defaultDesc: "Connect Linear", authType: "oauth", mcpURL: "https://mcp.linear.app/mcp"),
        .init(name: "microsoft-learn", displayName: "Microsoft Learn", assetName: "BrandMicrosoftLearn", domain: "learn.microsoft.com", bgHex: 0x0078D4, defaultDesc: "Connect Microsoft Learn", authType: "none", mcpURL: "https://learn.microsoft.com/api/mcp"),
        .init(name: "miro", displayName: "Miro", assetName: "BrandMiro", domain: "miro.com", bgHex: 0xFFD02F, defaultDesc: "Connect Miro", authType: "oauth", mcpURL: "https://mcp.miro.com/"),
        .init(name: "mixpanel", displayName: "Mixpanel", assetName: "BrandMixpanel", domain: "mixpanel.com", bgHex: 0x7856FF, defaultDesc: "Mixpanel analytics: events, funnels, retention, dashboards.", authType: "oauth", mcpURL: "https://mcp.mixpanel.com/mcp"),
        .init(name: "monday", displayName: "Monday", assetName: "BrandMonday", domain: "monday.com", bgHex: 0xFF3D57, defaultDesc: "Connect Monday", authType: "oauth", mcpURL: "https://mcp.monday.com/mcp"),
        .init(name: "motherduck", displayName: "MotherDuck", assetName: "BrandMotherduck", domain: "motherduck.com", bgHex: 0xFFD21E, defaultDesc: "MotherDuck: query DuckDB cloud warehouses with SQL.", authType: "oauth", mcpURL: "https://api.motherduck.com/mcp"),
        .init(name: "n8n-official", displayName: "n8n", assetName: "BrandN8nOfficial", domain: "n8n.io", bgHex: 0xEA4B71, defaultDesc: "Connect n8n", authType: "oauth", mcpURL: "${N8N_MCP_SERVER_URL}"),
        .init(name: "neon", displayName: "Neon", assetName: "BrandNeon", domain: "neon.tech", bgHex: 0x00E699, defaultDesc: "Neon serverless Postgres: projects, branches, and SQL.", authType: "oauth", mcpURL: "https://mcp.neon.tech/mcp"),
        .init(name: "netlify", displayName: "Netlify", assetName: "BrandNetlify", domain: "netlify.com", bgHex: 0x00C7B7, defaultDesc: "Sites, deploys, and env vars via Netlify's hosted MCP.", authType: "oauth", mcpURL: "https://netlify-mcp.netlify.app/mcp"),
        .init(name: "notion", displayName: "Notion", assetName: "BrandNotion", domain: "notion.so", bgHex: 0x191919, defaultDesc: "Pages and databases from your Notion workspace.", authType: "oauth", mcpURL: "https://mcp.notion.com/mcp"),
        .init(name: "paypal", displayName: "Paypal", assetName: "BrandPaypal", domain: "developer.paypal.com", bgHex: 0x003087, defaultDesc: "Payments, invoices, and subscriptions via PayPal's hosted MCP.", authType: "oauth", mcpURL: "https://mcp.paypal.com/sse"),
        .init(name: "plaid", displayName: "Plaid", assetName: "BrandPlaid", domain: "plaid.com", bgHex: 0x000000, defaultDesc: "Plaid dashboard: integrations, Items, and usage debugging.", authType: "oauth", mcpURL: "https://api.dashboard.plaid.com/mcp/"),
        .init(name: "postman", displayName: "Postman", assetName: "BrandPostman", domain: "postman.com", bgHex: 0xFF6C37, defaultDesc: "Connect Postman", authType: "oauth", mcpURL: "https://mcp.postman.com/minimal"),
        .init(name: "prisma-postgres", displayName: "Prisma", assetName: "BrandPrismaPostgres", domain: "prisma.io", bgHex: 0x2D3748, defaultDesc: "Connect Prisma", authType: "oauth", mcpURL: "https://mcp.prisma.io/mcp"),
        .init(name: "railway", displayName: "Railway", assetName: "BrandRailway", domain: "railway.com", bgHex: 0x0B0D0E, defaultDesc: "Railway: projects, services, deployments, and environments.", authType: "oauth", mcpURL: "https://mcp.railway.com"),
        .init(name: "rentahuman", displayName: "RentAHuman", assetName: "BrandRentahuman", domain: "rentahuman.ai", bgHex: 0x111111, defaultDesc: "Connect RentAHuman", authType: "oauth", mcpURL: "https://rentahuman.ai/api/mcp"),
        .init(name: "robinhood", displayName: "Robinhood", assetName: "BrandRobinhood", domain: "robinhood.com", bgHex: 0x00C805, defaultDesc: "Robinhood agentic trading: portfolio, balances, and orders.", authType: "oauth", mcpURL: "https://agent.robinhood.com/mcp/trading"),
        .init(name: "semgrep", displayName: "Semgrep", assetName: "BrandSemgrep", domain: "semgrep.dev", bgHex: 0x9C2DFF, defaultDesc: "Connect Semgrep", authType: "oauth", mcpURL: "https://mcp.semgrep.ai/mcp"),
        .init(name: "sentry", displayName: "Sentry", assetName: "BrandSentry", domain: "sentry.io", bgHex: 0x362D59, defaultDesc: "Issues, stack traces, and error context from Sentry.", authType: "oauth", mcpURL: "https://mcp.sentry.dev/mcp"),
        .init(name: "square", displayName: "Square", assetName: "BrandSquare", domain: "squareup.com", bgHex: 0x000000, defaultDesc: "Catalog, orders, and payments via Square's hosted MCP.", authType: "oauth", mcpURL: "https://mcp.squareup.com/sse"),
        .init(name: "strava", displayName: "Strava", assetName: "BrandStrava", domain: "strava.com", bgHex: 0xFC4C02, defaultDesc: "Strava: activities, fitness trends, training load (read-only).", authType: "oauth", mcpURL: "https://mcp.strava.com/mcp"),
        .init(name: "stripe", displayName: "Stripe", assetName: "BrandStripe", domain: "dashboard.stripe.com", bgHex: 0x635BFF, defaultDesc: "Payments, customers, and invoices via Stripe's hosted MCP.", authType: "oauth", mcpURL: "https://mcp.stripe.com"),
        .init(name: "supabase", displayName: "Supabase", assetName: "BrandSupabase", domain: "supabase.com", bgHex: 0x1C1C1C, defaultDesc: "Database, auth, and storage from your Supabase projects.", authType: "oauth", mcpURL: "https://mcp.supabase.com/mcp"),
        .init(name: "todoist", displayName: "Todoist", assetName: "BrandTodoist", domain: "todoist.com", bgHex: 0xE44332, defaultDesc: "Connect Todoist", authType: "oauth", mcpURL: "https://ai.todoist.net/mcp"),
        .init(name: "trivago", displayName: "Trivago", assetName: "BrandTrivago", domain: "trivago.com", bgHex: 0xE07C24, defaultDesc: "trivago hotel search: compare prices by city and dates.", authType: "none", mcpURL: "https://mcp.trivago.com/mcp"),
        .init(name: "twelve-data", displayName: "Twelve Data", assetName: "BrandTwelveData", domain: "twelvedata.com", bgHex: 0x1A73E8, defaultDesc: "Connect Twelve Data", authType: "oauth", mcpURL: "https://mcp.twelvedata.com/mcp"),
        .init(name: "twilio-docs", displayName: "Twilio Docs", assetName: "BrandTwilioDocs", domain: "twilio.com", bgHex: 0xF22F46, defaultDesc: "Twilio developer docs search (public beta, read-only).", authType: "none", mcpURL: "https://mcp.twilio.com/docs"),
        .init(name: "unreal-engine", displayName: "Unreal Engine", assetName: "BrandUnrealEngine", domain: "unrealengine.com", bgHex: 0x0E1128, defaultDesc: "Connect Unreal Engine", authType: "none", mcpURL: "http://127.0.0.1:8000/mcp"),
        .init(name: "vercel", displayName: "Vercel", assetName: "BrandVercel", domain: "vercel.com", bgHex: 0x111111, defaultDesc: "Deployments, logs, and projects via Vercel's hosted MCP.", authType: "oauth", mcpURL: "https://mcp.vercel.com"),
        .init(name: "webflow", displayName: "Webflow", assetName: "BrandWebflow", domain: "webflow.com", bgHex: 0x146EF5, defaultDesc: "Sites, CMS collections, and pages via Webflow's hosted MCP.", authType: "oauth", mcpURL: "https://mcp.webflow.com/mcp"),
        .init(name: "wolfram", displayName: "Wolfram", assetName: "BrandWolfram", domain: "wolfram.com", bgHex: 0xDD1100, defaultDesc: "Connect Wolfram", authType: "none", mcpURL: "https://agenttools.wolfram.com/mcp"),
        .init(name: "wordpress-com", displayName: "WordPress", assetName: "BrandWordpressCom", domain: "wordpress.com", bgHex: 0x21759B, defaultDesc: "WordPress.com: posts, pages, drafts, stats, and comments.", authType: "oauth", mcpURL: "https://public-api.wordpress.com/wpcom/v2/mcp/v1"),
    ]

    private static let byName: [String: Entry] = {
        Dictionary(uniqueKeysWithValues: all.map { ($0.name, $0) })
    }()

    public static func entry(for rawName: String) -> Entry? {
        let key = rawName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let hit = byName[key] { return hit }
        return all.first { key.contains($0.name) || $0.name.contains(key) }
    }

    public static var openAuthNames: Set<String> {
        Set(all.filter { $0.authType == "none" }.map(\.name))
    }

    /// App 离线兜底目录：Hermes `/api/mcp/catalog` 未返回时仍展示全量 66 条
    public static var fallbackCatalogEntries: [MCPCatalogEntry] {
        all.map { $0.asCatalogEntry() }
    }

    /// 补齐服务端漏下的必填 env（例如 n8n 的 MCP Server URL）
    public static func enrichedRequiredEnv(
        for entry: MCPCatalogEntry
    ) -> [MCPCatalogEnvSpec] {
        if !entry.requiredEnv.isEmpty { return entry.requiredEnv }
        let key = entry.name.lowercased()
        if key == "n8n-official" || key == "n8n" {
            return [
                MCPCatalogEnvSpec(
                    name: "N8N_MCP_SERVER_URL",
                    prompt: "n8n MCP Server URL（Settings > Instance-level MCP，以 /mcp-server/http 结尾）",
                    required: true
                ),
            ]
        }
        return []
    }
}

extension HermesMCPBrandCatalog.Entry {
    public func asCatalogEntry() -> MCPCatalogEntry {
        var requiredEnv: [MCPCatalogEnvSpec] = []
        if name == "n8n-official" {
            requiredEnv = [
                MCPCatalogEnvSpec(
                    name: "N8N_MCP_SERVER_URL",
                    prompt: "n8n MCP Server URL（Settings > Instance-level MCP，以 /mcp-server/http 结尾）",
                    required: true
                ),
            ]
        }
        let resolvedURL = mcpURL.contains("${") ? nil : mcpURL
        return MCPCatalogEntry(
            name: name,
            description: defaultDesc,
            source: "hermes_catalog",
            transport: "http",
            authType: authType,
            requiredEnv: requiredEnv,
            url: resolvedURL
        )
    }
}
