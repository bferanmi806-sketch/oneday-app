import OneDayCore
import OneDayDesign
import SwiftUI
import UIKit
import XCTest
@testable import OneDayApp

/// 277 普查探针（临时，普查后删）：逐卡多形态量
/// 「真视图拟合高 vs 现行通用公式高（toolCard-
/// HeightUncached, expanded=false, plain=false）」
/// 的差，print 出 CENSUS 行供主线/施工读数。
@MainActor
final class StructuredCardCensusProbeTests: XCTestCase {

    private let screenW: CGFloat = 402
    private var contentW: CGFloat { screenW - 40 }

    private func makeComposer() -> ChatNativeRowHeightComposer {
        ChatNativeRowHeightComposer(
            screenWidth: screenW,
            horizontalPadding: OneDayMetrics.pageGutter,
            sizeCategory: .large,
            boldText: false,
            displayScale: 3,
            ledger: ChatRowStateLedger(),
            hubStore: AppState().sharedHubStore(),
            agentDisplayName: "Hermes",
            emptyStateAvatarSize: 72
        )
    }

    private func fit(_ view: AnyView) -> CGFloat {
        let host = UIHostingController(rootView: view)
        return host.sizeThatFits(
            in: CGSize(
                width: contentW,
                height: .greatestFiniteMagnitude
            )
        ).height
    }

    private func census(
        _ name: String, card: ToolCard, view: AnyView
    ) {
        let composer = makeComposer()
        let real = fit(view)
        let generic = composer.toolCardHeightUncached(
            card: card, width: contentW,
            expanded: false, plain: false
        )
        print(
            String(
                format: "CENSUS|%@|real=%.2f|generic=%.2f|delta=%+.2f",
                name, real, generic, real - generic
            )
        )
    }

    private func card(
        _ id: String, _ tool: String, title: String = "",
        summary: String = "", result: String? = nil,
        failed: Bool = false, arguments: String? = nil
    ) -> ToolCard {
        ToolCard(
            id: id, toolName: tool, category: .task,
            title: title, summary: summary, result: result,
            resultFailed: failed, arguments: arguments
        )
    }

    // MARK: - Todo

    func testCensusTodo() {
        let t1 = card(
            "p-t1", "todo",
            arguments: #"{"todos":[{"content":"写周报","status":"pending"}]}"#
        )
        census(
            "todo/单项短", card: t1,
            view: AnyView(
                TodoChecklistCardView(
                    items: TodoChecklistParser.parse(from: t1)!
                ).environment(\.dynamicTypeSize, .large)
            )
        )
        let t2 = card(
            "p-t2", "todo",
            arguments: #"{"todos":[{"content":"查日志","status":"completed"},{"content":"改配置","status":"in_progress"},{"content":"重启服务","status":"pending"}]}"#
        )
        census(
            "todo/三项混合", card: t2,
            view: AnyView(
                TodoChecklistCardView(
                    items: TodoChecklistParser.parse(from: t2)!
                ).environment(\.dynamicTypeSize, .large)
            )
        )
        let t3 = card(
            "p-t3", "todo",
            arguments: #"{"todos":[{"content":"把活动列表与详情页的全部文案逐条核对一遍，找出与服务端字段对不上的地方并列成清单交回来确认后再统一修正","status":"pending"}]}"#
        )
        census(
            "todo/单项长文折行", card: t3,
            view: AnyView(
                TodoChecklistCardView(
                    items: TodoChecklistParser.parse(from: t3)!
                ).environment(\.dynamicTypeSize, .large)
            )
        )
        let t4 = card(
            "p-t4", "todo",
            arguments: #"{"todos":[{"content":"一","status":"completed"},{"content":"二","status":"completed"},{"content":"三","status":"in_progress"},{"content":"四","status":"pending"},{"content":"五","status":"pending"},{"content":"六","status":"cancelled"}]}"#
        )
        census(
            "todo/六项", card: t4,
            view: AnyView(
                TodoChecklistCardView(
                    items: TodoChecklistParser.parse(from: t4)!
                ).environment(\.dynamicTypeSize, .large)
            )
        )
    }

    // MARK: - Clarify

    func testCensusClarify() {
        let c1 = card(
            "p-c1", "clarify",
            arguments: #"{"question":"继续吗？"}"#
        )
        census(
            "clarify/短问无选项", card: c1,
            view: AnyView(
                ClarifyPromptCardView(
                    prompt: ClarifyPromptParser.parse(from: c1)!
                ) { _ in }.environment(\.dynamicTypeSize, .large)
            )
        )
        let c2 = card(
            "p-c2", "clarify",
            arguments: #"{"question":"要现在部署吗？","choices":["好的，现在部署","先等等"]}"#
        )
        census(
            "clarify/短问两选项", card: c2,
            view: AnyView(
                ClarifyPromptCardView(
                    prompt: ClarifyPromptParser.parse(from: c2)!
                ) { _ in }.environment(\.dynamicTypeSize, .large)
            )
        )
        let c3 = card(
            "p-c3", "clarify",
            arguments: #"{"question":"这条记录在服务端有两份口径不一致的副本，一份是上周部署时留下的旧账，一份是今天新写的，你希望我以哪一份为准继续处理？","choices":["以今天新写的为准","以旧账为准","先把两份都导出给我看一遍再决定"]}"#
        )
        census(
            "clarify/长问三选项", card: c3,
            view: AnyView(
                ClarifyPromptCardView(
                    prompt: ClarifyPromptParser.parse(from: c3)!
                ) { _ in }.environment(\.dynamicTypeSize, .large)
            )
        )
    }

    // MARK: - Terminal

    func testCensusTerminal() {
        let m1 = card(
            "p-m1", "terminal",
            arguments: #"{"command":"ls"}"#
        )
        census(
            "terminal/短命令运行中", card: m1,
            view: AnyView(
                TerminalExecutionCardView(
                    card: TerminalExecutionParser.parse(from: m1)!
                ).environment(\.dynamicTypeSize, .large)
            )
        )
        let m2 = card(
            "p-m2", "terminal", result: "line1\nline2\nline3\nline4",
            arguments: #"{"command":"docker logs hermes --since 2026-11-29T00:00:00 --tail 200 | grep -E \"error|401\" | head -50"}"#
        )
        census(
            "terminal/长命令带输出", card: m2,
            view: AnyView(
                TerminalExecutionCardView(
                    card: TerminalExecutionParser.parse(from: m2)!
                ).environment(\.dynamicTypeSize, .large)
            )
        )
        let m3 = card(
            "p-m3", "terminal", result: "boom",
            failed: true,
            arguments: #"{"command":"systemctl restart hermes"}"#
        )
        census(
            "terminal/短命令失败带输出", card: m3,
            view: AnyView(
                TerminalExecutionCardView(
                    card: TerminalExecutionParser.parse(from: m3)!
                ).environment(\.dynamicTypeSize, .large)
            )
        )
    }

    // MARK: - Cloud

    func testCensusCloud() {
        let w1 = card(
            "p-w1", "computer_act", title: "打开浏览器",
            summary: "导航到示例页面", result: "done"
        )
        census(
            "cloud/短题短详情", card: w1,
            view: AnyView(
                CloudComputerActionCardView(
                    card: CloudComputerActionParser.parse(from: w1)!
                ) { }.environment(\.dynamicTypeSize, .large)
            )
        )
        let w2 = card(
            "p-w2", "computer_act",
            title: "在云电脑上打开电子表格并把第三季度的汇总数据逐行核对一遍",
            summary: "正在逐行核对汇总数据与源表是否一致，发现差异会停下来标注",
            result: "done"
        )
        census(
            "cloud/长题长详情", card: w2,
            view: AnyView(
                CloudComputerActionCardView(
                    card: CloudComputerActionParser.parse(from: w2)!
                ) { }.environment(\.dynamicTypeSize, .large)
            )
        )
        let w3 = card(
            "p-w3", "screenshot", title: "截取当前屏幕",
            summary: "等待画面返回"
        )
        census(
            "cloud/运行中", card: w3,
            view: AnyView(
                CloudComputerActionCardView(
                    card: CloudComputerActionParser.parse(from: w3)!
                ) { }.environment(\.dynamicTypeSize, .large)
            )
        )
    }

    // MARK: - Code

    func testCensusCode() {
        let d1 = card(
            "p-d1", "python_repl",
            arguments: #"{"code":"print(1)"}"#
        )
        census(
            "code/短代码运行中", card: d1,
            view: AnyView(
                CodeExecutionCardView(
                    card: CodeExecutionParser.parse(from: d1)!
                ).environment(\.dynamicTypeSize, .large)
            )
        )
        let d2 = card(
            "p-d2", "python_repl", result: #"{"stdout":"hello\nworld"}"#,
            arguments: #"{"code":"print('hello')\nprint('world')"}"#
        )
        census(
            "code/两行输出", card: d2,
            view: AnyView(
                CodeExecutionCardView(
                    card: CodeExecutionParser.parse(from: d2)!
                ).environment(\.dynamicTypeSize, .large)
            )
        )
        let d3 = card(
            "p-d3", "python_repl",
            result: #"{"stdout":"row1 ok\nrow2 ok\nrow3 ok\nrow4 ok\nrow5 ok\nrow6 ok\nrow7 ok\nrow8 ok","stderr":"warn: slow query\nwarn: retry once","note":"saved to /tmp/out/report.pdf"}"#,
            arguments: #"{"code":"import pandas as pd\ndf = pd.read_csv('q3.csv')\nprint(df.head(8))"}"#
        )
        census(
            "code/长输出带错误带产物", card: d3,
            view: AnyView(
                CodeExecutionCardView(
                    card: CodeExecutionParser.parse(from: d3)!
                ).environment(\.dynamicTypeSize, .large)
            )
        )
        let d4 = card(
            "p-d4", "python_repl", result: #"{"stdout":"42"}"#,
            arguments: ""
        )
        census(
            "code/无代码一段输出", card: d4,
            view: AnyView(
                CodeExecutionCardView(
                    card: CodeExecutionParser.parse(from: d4)!
                ).environment(\.dynamicTypeSize, .large)
            )
        )
    }

    // MARK: - Elicitation

    func testCensusElicitation() {
        let e1 = card(
            "p-e1", "mcp_elicitation", arguments: "plain"
        )
        census(
            "elicitation/兜底单字段", card: e1,
            view: AnyView(
                MCPElicitationCardView(
                    prompt: MCPElicitationParser.parse(from: e1)!
                ) { _ in }.environment(\.dynamicTypeSize, .large)
            )
        )
        let e2 = card(
            "p-e2", "mcp_elicitation",
            result: #"{"server":"filesvc","title":"文件服务参数确认","message":"请补齐以下参数。","requestedSchema":{"type":"object","required":["name","token"],"properties":{"name":{"type":"string","title":"文件名","description":"要处理的文件名"},"token":{"type":"string","format":"password","title":"访问令牌"},"agree":{"type":"boolean","title":"是否覆盖","description":"覆盖已有文件"},"mode":{"type":"string","title":"模式","enum":["快速","完整"]}}}}"#
        )
        census(
            "elicitation/四字段全型", card: e2,
            view: AnyView(
                MCPElicitationCardView(
                    prompt: MCPElicitationParser.parse(from: e2)!
                ) { _ in }.environment(\.dynamicTypeSize, .large)
            )
        )
        let e3 = card(
            "p-e3", "mcp_elicitation",
            result: #"{"server":"db","message":"这个操作会改动生产库里的一张表，需要你确认目标库名与执行窗口，两项都填好才能继续往下走。","requestedSchema":{"type":"object","properties":{"db":{"type":"string","title":"目标库名"},"window":{"type":"string","title":"执行窗口"}}}}"#
        )
        census(
            "elicitation/长消息两字段", card: e3,
            view: AnyView(
                MCPElicitationCardView(
                    prompt: MCPElicitationParser.parse(from: e3)!
                ) { _ in }.environment(\.dynamicTypeSize, .large)
            )
        )
    }
}
