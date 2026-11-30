import Foundation
import XCTest

/// §388 H6/H7 结构钉测：两条新面的接线形态在源码层把守——
/// 模板入口只许在定时任务页一处、目录入口只许在连接器面
/// 一处（一个功能一个家）；表单不许再回到 deliver 恒 nil
/// 的旧形态；五个新端点路径在客户端实现里各就一位。
final class H6H7StructureTests: XCTestCase {

    private func source(_ relativePath: String) throws -> String {
        let testFile = URL(fileURLWithPath: #filePath)
        let url = testFile
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(relativePath)
        return try String(contentsOf: url, encoding: .utf8)
    }

    private func occurrences(_ haystack: String, _ needle: String) -> Int {
        haystack.components(separatedBy: needle).count - 1
    }

    func testCronViewHasSingleBlueprintEntryAndDeliveryWiring() throws {
        let src = try source("Sources/OneDayApp/CronViews.swift")
        // 模板挑选面入口恰一处（任务页 sheet）
        XCTAssertEqual(
            occurrences(src, "CronBlueprintPickerView {"), 1,
            "§388：蓝图挑选面入口应恰一处"
        )
        // 投递目标真接线：取数一次、保存透传，不许回恒 nil
        XCTAssertEqual(
            occurrences(src, "cronDeliveryTargets(config: config)"), 1
        )
        XCTAssertEqual(
            occurrences(src, "deliver: nil"), 0,
            "§388：建任务不许再恒传 deliver: nil（投递不可选的旧形态）"
        )
        XCTAssertTrue(src.contains("selectedDeliver"))
    }

    /// 清扫改钉（2026-11-30 归因亲验）：目录面已收
    /// 编进连接器面本体——条目经 facade.catalog-
    /// Entries 并入可连接列表、详情/安装同面承接，
    /// 独立 MCPCatalogView 呈现退役（结构体留
    /// MCPCatalogViews.swift 未挂载）。「一个功能一
    /// 个家」的 §388 实质不变，入口形态改钉内联三件
    func testConnectorsViewHasSingleCatalogEntry() throws {
        let src = try source("Sources/OneDayApp/ConnectorsView.swift")
        XCTAssertEqual(
            occurrences(src, "MCPCatalogView("), 0,
            "§388 改钉：独立目录面不许再被连接器面呈现（已内联收编）"
        )
        XCTAssertTrue(
            src.contains("facade.loadCatalog(appState:"),
            "§388：目录回读须由连接器面装载"
        )
        XCTAssertTrue(
            src.contains("facade.installCatalogEntry("),
            "§388：目录安装须在连接器面内可达"
        )
    }

    func testClientImplementsNewEndpoints() throws {
        let mainSrc = try source("Sources/OneDayApp/HermesClient.swift")
        let extSrc = try source("Sources/OneDayApp/HermesClient+SessionsAndMemory.swift")
        // 清扫改钉（2026-11-30 归因亲验）：/api/mcp/
        // catalog 两端点实现已随客户端拆分迁 Hermes-
        // Client+AdminAndOps，合并面补入该文件
        let opsSrc = try source("Sources/OneDayApp/HermesClient+AdminAndOps.swift")
        let combined = mainSrc + extSrc + opsSrc
        for path in [
            "/api/cron/blueprints",
            "/api/cron/blueprints/instantiate",
            "/api/cron/delivery-targets",
            "/api/mcp/catalog",
            "/api/mcp/catalog/install",
        ] {
            XCTAssertTrue(
                combined.contains("path: \"\(path)\""),
                "§388：客户端缺端点实现 \(path)"
            )
        }
    }

    func testFacadeOwnsCatalogReadbackInstall() throws {
        let src = try source("Sources/OneDayApp/ConnectorsFacade.swift")
        // 安装落定靠回读目录 installed 对账，不认回执即成功
        XCTAssertTrue(src.contains("func installCatalogEntry"))
        XCTAssertTrue(src.contains("?.installed == true"))
        XCTAssertTrue(src.contains("receipt.background"))
    }
}
