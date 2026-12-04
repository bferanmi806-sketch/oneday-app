import Foundation
import XCTest

/// 远端取数失败收敛结构钉（2026-12-02，工单
/// OD-20261202-BC00 卡顿卡死批）：聊天留痕实证
/// GET /api/files/download 对同一已删文件 2 分
/// 钟内 404 四次——自动取数面（聊天图卡/文件缩
/// 略）旧口径失败不落账，视图每次重建/出现都无
/// 条件重发。本组以结构钉把守收敛接线不被回退
/// 删掉：管线与文件工厂出门前问
/// RemoteFetchFailureLedger、404 在工厂层精确
/// 分型、用户点按重试走 force 绕账、暂存店等待
/// 不许再出现无截止形态。行为口径（退避表/窗
/// 内挡窗外放）由 OneDayCoreTests 的
/// TerminationWatchdogFixTests 把守。
final class FetchFailureConvergencePinTests: XCTestCase {

    private func repoRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func source(_ relative: String) throws -> String {
        try String(
            contentsOf: repoRoot()
                .appendingPathComponent(relative),
            encoding: .utf8
        )
    }

    /// 代码行视图：剔除整行注释，防 prose 提及冒充接线
    private func codeLines(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { line in
                let t = line.trimmingCharacters(
                    in: .whitespaces
                )
                return !t.hasPrefix("///") && !t.hasPrefix("//")
            }
            .joined(separator: "\n")
    }

    /// 管线取图：问账＋记账＋force 形参三件齐全
    func testPipelineConsultsFailureLedger() throws {
        let code = codeLines(try source(
            "Sources/OneDayApp/RemoteImagePipeline.swift"))
        XCTAssertTrue(code.contains(
            "RemoteFetchFailureLedger.shared"),
            "图片管线未接失败账")
        XCTAssertTrue(code.contains("ledger.shouldFetch("),
            "管线取图前未问账")
        XCTAssertTrue(code.contains("ledger.recordFailure("),
            "管线失败未记账")
        XCTAssertTrue(code.contains("ledger.recordSuccess("),
            "管线成功未销账")
        XCTAssertTrue(code.contains("force: Bool = false"),
            "管线缺 force 显式重试口")
    }

    /// 聊天图卡点按重试必须走 force（用户显式重试
    /// 不受退避约束），自动 load 不许带 force
    func testServerRemoteImageRetryUsesForce() throws {
        let code = codeLines(try source(
            "Sources/OneDayApp/RichContentViews.swift"))
        XCTAssertTrue(code.contains("await load(force: true)"),
            "图卡点按重试未走 force")
        XCTAssertTrue(code.contains(
            "config: appState.config, force: force"),
            "图卡 load 未把 force 透传管线")
    }

    /// 文件工厂：单点问账、键带路径、404 精确分型
    func testFileFactoryConsultsLedgerWith404Typing() throws {
        let code = codeLines(try source(
            "Sources/OneDayApp/FileThumbnailStore.swift"))
        XCTAssertTrue(code.contains(
            "let key = \"\\(ServerStorageScope.shared.activeHash):filedata:\\(path)\""),
            "文件工厂失败账键未按路径分账")
        XCTAssertTrue(code.contains("ledger.shouldFetch("),
            "文件工厂出门前未问账")
        XCTAssertTrue(code.contains("notFound = status == 404"),
            "文件工厂未按 404 分型记账")
    }

    /// 暂存店：等待只许带截止形态，无截止
    /// stageFlightCondition.wait() 不许回潮（看门
    /// 狗卡死链正身）
    func testStageFlightWaitIsBoundedOnly() throws {
        let code = codeLines(try source(
            "Sources/OneDayCore/BasicsFixBatch.swift"))
        XCTAssertTrue(code.contains(
            "stageFlightCondition.wait(until: deadline)"),
            "在飞等待未带截止")
        XCTAssertFalse(code.contains(
            "stageFlightCondition.wait()"),
            "在飞等待出现无截止形态（卡死链回潮）")
        XCTAssertTrue(code.contains(".stageStillInFlight"),
            "超时放行错误案缺失")
    }

    /// 未发送编辑：主线程不许再同步 stage 全量写盘，
    /// 必须走 stageDetached 即发即走口
    func testUnsentEditStagesDetached() throws {
        let text = try source(
            "Sources/OneDayApp/ChatView+SendAndOutbox.swift")
        let code = codeLines(text)
        guard let start = code.range(
            of: "func performUnsentEditSend("),
              let end = code.range(
                  of: "\n    func ", range:
                      start.upperBound..<code.endIndex)
        else {
            XCTFail("未找到 performUnsentEditSend 函数体")
            return
        }
        let body = String(code[start.lowerBound..<end.lowerBound])
        XCTAssertTrue(body.contains(
            "stagedSendStore.stageDetached("),
            "未发送编辑未走 stageDetached")
        XCTAssertFalse(body.contains(
            "stagedSendStore.stage("),
            "未发送编辑仍在主线程同步 stage")
    }
}
