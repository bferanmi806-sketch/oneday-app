import XCTest
@testable import OneDayCore

/// 活动步整份档案（2026-12-02 对尺 Muse 规格）：
/// 内容句模板、记账工厂、分组编号、标题/总结收口。
final class ActivityStepsTests: XCTestCase {

    // MARK: - B 内容句：terminal

    func testTerminalLineWithCwdAndSuccess() {
        let line = ActivityContentLine.make(
            toolName: "terminal",
            arguments: #"{"command":"pwd","workdir":"/tmp/work"}"#,
            rawResult: #"{"output":"/tmp/work","exit_code":0}"#,
            resultFailed: false, exitCode: 0
        )
        XCTAssertEqual(line, "确认了工作目录〈/tmp/work〉，已完成")
    }

    func testTerminalLineFailureCarriesExitCode() {
        let line = ActivityContentLine.make(
            toolName: "terminal",
            arguments: #"{"command":"make test"}"#,
            rawResult: #"{"output":"boom","exit_code":2}"#,
            resultFailed: true, exitCode: 2
        )
        XCTAssertEqual(line, "运行了〈make test〉，未成功（退出码 2）")
    }

    func testTerminalLineRunningHasNoStatusTail() {
        let line = ActivityContentLine.make(
            toolName: "terminal",
            arguments: #"{"command":"ls -la"}"#,
            rawResult: nil, resultFailed: false, exitCode: nil
        )
        XCTAssertEqual(line, "运行了〈ls -la〉")
    }

    func testTerminalLineCompoundGistIsFirstSegmentOnly() {
        let line = ActivityContentLine.make(
            toolName: "terminal",
            arguments: #"{"command":"cd /x && make all"}"#,
            rawResult: "ok", resultFailed: false, exitCode: 0
        )
        XCTAssertEqual(line, "运行了〈cd /x〉，已完成")
    }

    func testTerminalLineLivePreviewFallback() {
        // 直播 events 通道无参数：preview（命令本体）兜底要旨
        let line = ActivityContentLine.make(
            toolName: "terminal",
            arguments: "",
            rawResult: nil, resultFailed: false, exitCode: nil,
            previewHint: "ffmpeg -i in.mp4 out.mp4"
        )
        XCTAssertEqual(line, "运行了〈ffmpeg -i in.mp4 out.mp4〉")
    }

    // MARK: - B 内容句：文件

    func testReadFileLine() {
        let line = ActivityContentLine.make(
            toolName: "read_file",
            arguments: #"{"path":"~/workspace/video-studio/COPY-FIX.md"}"#,
            rawResult: "正文", resultFailed: false, exitCode: nil
        )
        XCTAssertEqual(line, "读取了〈COPY-FIX.md〉")
    }

    func testReadFileLineFailureTail() {
        let line = ActivityContentLine.make(
            toolName: "read_file",
            arguments: #"{"path":"/tmp/x.md"}"#,
            rawResult: "not found", resultFailed: true, exitCode: nil
        )
        XCTAssertEqual(line, "读取了〈x.md〉，失败")
    }

    func testWriteFileLineWithoutCounts() {
        let line = ActivityContentLine.make(
            toolName: "write_file",
            arguments: #"{"path":"/tmp/a.swift","content":"x"}"#,
            rawResult: "ok", resultFailed: false, exitCode: nil
        )
        XCTAssertEqual(line, "修改了〈a.swift〉")
    }

    func testPatchLineCountsDiffLines() {
        let patch = "+新行一\n+新行二\n-旧行\n 上下文\n+++ b/f\n--- a/f"
        let args = "{\"path\":\"/tmp/a.swift\",\"patch\":\(jsonString(patch))}"
        let line = ActivityContentLine.make(
            toolName: "patch",
            arguments: args,
            rawResult: "ok", resultFailed: false, exitCode: nil
        )
        XCTAssertEqual(line, "修改了〈a.swift〉（＋2/−1 行）")
    }

    func testPatchLineReplaceFormCounts() {
        let args = "{\"path\":\"/tmp/a.swift\",\"old_string\":\"一\\n二\",\"new_string\":\"一\"}"
        let line = ActivityContentLine.make(
            toolName: "patch",
            arguments: args,
            rawResult: "ok", resultFailed: false, exitCode: nil
        )
        XCTAssertEqual(line, "修改了〈a.swift〉（＋1/−2 行）")
    }

    // MARK: - B 内容句：搜索 / 技能 / 委派 / 浏览器 / 通用

    func testSearchFilesLineWithTotalCount() {
        let line = ActivityContentLine.make(
            toolName: "search_files",
            arguments: #"{"pattern":"TODO","path":"/tmp"}"#,
            rawResult: #"{"total_count":7,"matches":[]}"#,
            resultFailed: false, exitCode: nil
        )
        XCTAssertEqual(line, "搜索了「TODO」，找到 7 条")
    }

    func testSearchFilesLineWithoutCountOmitsIt() {
        let line = ActivityContentLine.make(
            toolName: "search_files",
            arguments: #"{"pattern":"TODO"}"#,
            rawResult: "plain text result",
            resultFailed: false, exitCode: nil
        )
        XCTAssertEqual(line, "搜索了「TODO」")
    }

    func testWebSearchLineCountsResults() {
        let line = ActivityContentLine.make(
            toolName: "web_search",
            arguments: #"{"query":"西安天气"}"#,
            rawResult: #"{"results":[{"url":"a"},{"url":"b"}]}"#,
            resultFailed: false, exitCode: nil
        )
        XCTAssertEqual(line, "搜索了「西安天气」，找到 2 条")
    }

    func testSkillViewLine() {
        let line = ActivityContentLine.make(
            toolName: "skill_view",
            arguments: #"{"name":"video-shotcraft"}"#,
            rawResult: "ok", resultFailed: false, exitCode: nil
        )
        XCTAssertEqual(line, "调用了技能〈video-shotcraft〉")
    }

    func testSkillsListLine() {
        let line = ActivityContentLine.make(
            toolName: "skills_list",
            arguments: "{}",
            rawResult: "ok", resultFailed: false, exitCode: nil
        )
        XCTAssertEqual(line, "查看了技能列表")
    }

    func testDelegateSingleLine() {
        let line = ActivityContentLine.make(
            toolName: "delegate_task",
            arguments: #"{"goal":"查一下竞品价格"}"#,
            rawResult: nil, resultFailed: false, exitCode: nil
        )
        XCTAssertEqual(line, "派分身去做〈查一下竞品价格〉")
    }

    func testDelegateBatchLine() {
        let line = ActivityContentLine.make(
            toolName: "delegate_task",
            arguments: #"{"tasks":[{"goal":"查资料"},{"goal":"写草稿"}]}"#,
            rawResult: nil, resultFailed: false, exitCode: nil
        )
        XCTAssertEqual(line, "派了 2 个分身，第一个去做〈查资料〉")
    }

    func testBrowserNavigateLineUsesHost() {
        let line = ActivityContentLine.make(
            toolName: "browser_navigate",
            arguments: #"{"url":"https://github.com/yyyyymmmmm/oneday-app"}"#,
            rawResult: nil, resultFailed: false, exitCode: nil
        )
        XCTAssertEqual(line, "打开了〈github.com〉")
    }

    func testGenericLineFallsBackToActionOnly() {
        let line = ActivityContentLine.make(
            toolName: "manage_connections",
            arguments: "{}",
            rawResult: "ok", resultFailed: false, exitCode: nil
        )
        XCTAssertEqual(line, "管理连接")
    }

    // MARK: - 复合命令拆条

    func testCommandSegmentsSplitOnAllSeparators() {
        let segments = ActivityCommandSegments.split(
            "cd /x; make && test || echo fail\nls"
        )
        XCTAssertEqual(
            segments, ["cd /x", "make", "test", "echo fail", "ls"]
        )
    }

    func testCommandSegmentsRespectQuotesAndPipes() {
        let segments = ActivityCommandSegments.split(
            "echo 'a;b' && make 2>&1 | tee log"
        )
        XCTAssertEqual(
            segments, ["echo 'a;b'", "make 2>&1 | tee log"]
        )
    }

    // MARK: - A 输出截断与编解码

    func testOutputCapKeepsShortText() {
        let capped = ActivityOutputCap.cap("短输出")
        XCTAssertEqual(capped.text, "短输出")
        XCTAssertFalse(capped.truncated)
    }

    func testOutputCapTruncatesLongText() {
        let long = String(repeating: "a", count: 40_000)
        let capped = ActivityOutputCap.cap(long)
        XCTAssertTrue(capped.truncated)
        XCTAssertLessThanOrEqual(
            capped.text.utf8.count, ActivityOutputCap.byteLimit
        )
    }

    func testRecordCodableRoundTrip() throws {
        let record = ActivityStepRecord(
            id: "call_1", sessionID: "s1", parentSessionID: nil,
            toolName: "terminal", title: "运行命令",
            contentLine: "运行了〈pwd〉，已完成",
            arguments: #"{"command":"pwd"}"#,
            output: "/tmp", outputTruncated: false,
            startedAt: 100, endedAt: 105,
            status: .succeeded, exitCode: 0
        )
        let data = try JSONEncoder().encode(record)
        let decoded = try JSONDecoder().decode(
            ActivityStepRecord.self, from: data
        )
        XCTAssertEqual(decoded, record)
        XCTAssertEqual(decoded.duration, 5)
    }

    // MARK: - A 工厂：transcript 重建

    private func terminalMessages(
        rowContent: String?
    ) -> [SessionMessage] {
        let call = SessionToolCall(
            id: "call_1", name: "terminal",
            arguments: #"{"command":"pwd","workdir":"/tmp/work"}"#
        )
        var messages = [SessionMessage(
            id: 1, role: "assistant", content: "",
            timestamp: 1_000, toolCalls: [call]
        )]
        if let rowContent {
            messages.append(SessionMessage(
                id: 2, role: "tool", content: rowContent,
                timestamp: 1_005, toolCallID: "call_1",
                toolName: "terminal"
            ))
        }
        return messages
    }

    func testFactoryBuildsSucceededRecord() {
        let records = ActivityStepFactory.records(
            from: terminalMessages(
                rowContent: #"{"output":"/tmp/work","exit_code":0}"#
            ),
            sessionID: "s1"
        )
        XCTAssertEqual(records.count, 1)
        let record = records[0]
        XCTAssertEqual(record.status, .succeeded)
        XCTAssertEqual(record.exitCode, 0)
        XCTAssertEqual(record.startedAt, 1_000)
        XCTAssertEqual(record.endedAt, 1_005)
        XCTAssertEqual(record.output, "/tmp/work")
        XCTAssertEqual(
            record.contentLine, "确认了工作目录〈/tmp/work〉，已完成"
        )
        XCTAssertEqual(record.sessionID, "s1")
        XCTAssertNil(record.parentSessionID)
    }

    func testFactoryBuildsFailedRecordWithExitCode() {
        let records = ActivityStepFactory.records(
            from: terminalMessages(
                rowContent: #"{"output":"boom","exit_code":3}"#
            ),
            sessionID: "s1"
        )
        XCTAssertEqual(records.first?.status, .failed)
        XCTAssertEqual(records.first?.exitCode, 3)
        XCTAssertEqual(
            records.first?.contentLine,
            "确认了工作目录〈/tmp/work〉，未成功（退出码 3）"
        )
    }

    func testFactoryRunningWhenRowMissing() {
        let records = ActivityStepFactory.records(
            from: terminalMessages(rowContent: nil),
            sessionID: "s1"
        )
        XCTAssertEqual(records.first?.status, .running)
        XCTAssertNil(records.first?.endedAt)
        XCTAssertEqual(
            records.first?.contentLine, "确认了工作目录〈/tmp/work〉"
        )
    }

    // MARK: - D 分组编号

    func testGroupLabels() {
        XCTAssertEqual(ActivityGrouping.label(forGroupIndex: 0), "MAIN")
        XCTAssertEqual(
            ActivityGrouping.label(forGroupIndex: 1), "SUBAGENT 01"
        )
        XCTAssertEqual(
            ActivityGrouping.label(forGroupIndex: 12), "SUBAGENT 12"
        )
    }

    func testGroupsSortChildrenByStartTime() {
        let groups = ActivityGrouping.groups(
            mainSessionID: "main", mainSteps: [],
            children: [
                (sessionID: "child-b", startedAt: 200, steps: []),
                (sessionID: "child-a", startedAt: 100, steps: []),
                (sessionID: "child-c", startedAt: nil, steps: []),
            ]
        )
        XCTAssertEqual(
            groups.map(\.label),
            ["MAIN", "SUBAGENT 01", "SUBAGENT 02", "SUBAGENT 03"]
        )
        XCTAssertEqual(
            groups.map(\.sessionID),
            ["main", "child-a", "child-b", "child-c"]
        )
    }

    // MARK: - 任务头：标题与总结

    func testIsPathLike() {
        XCTAssertTrue(
            ActivityRunTitle.isPathLike("~/build/oneday-deploy291")
        )
        XCTAssertTrue(
            ActivityRunTitle.isPathLike(
                "/Users/yangminjie/build/oneday"
            )
        )
        XCTAssertFalse(
            ActivityRunTitle.isPathLike("修复终端默认目录")
        )
        XCTAssertFalse(
            ActivityRunTitle.isPathLike("讨论 A/B 两个方案")
        )
    }

    func testDisplayTitleFallsBackWhenRawIsPath() {
        let title = ActivityRunTitle.displayTitle(
            rawTitle: "~/build/oneday-deploy291",
            summary: nil,
            firstUserText: "帮我看看活动页为什么不全"
        )
        XCTAssertEqual(title, "帮我看看活动页为什么不全")
    }

    func testDisplayTitleKeepsHumanTitle() {
        let title = ActivityRunTitle.displayTitle(
            rawTitle: "汇报文案修改进度",
            summary: nil, firstUserText: "别的话"
        )
        XCTAssertEqual(title, "汇报文案修改进度")
    }

    func testSummaryPrefersFinalReplyFirstParagraph() {
        let summary = ActivityRunSummary.make(
            finalAssistantText: "第一段结论。\n还在第一段。\n\n第二段细节",
            lastActivityDescription: "服务端描述"
        )
        XCTAssertEqual(summary, "第一段结论。 还在第一段。")
    }

    func testSummaryFallsBackToServerDescription() {
        XCTAssertEqual(
            ActivityRunSummary.make(
                finalAssistantText: nil,
                lastActivityDescription: "服务端描述"
            ),
            "服务端描述"
        )
        XCTAssertNil(
            ActivityRunSummary.make(
                finalAssistantText: "  ",
                lastActivityDescription: nil
            )
        )
    }

    // MARK: - ServerSession 新字段解码

    func testServerSessionDecodesParentAndActivityFields() throws {
        let json = """
        {"id":"child-1","parent_session_id":"main-1",
         "last_activity_description":"跑完了构建",
         "cwd":"/Users/yangminjie/build/oneday"}
        """
        let session = try JSONDecoder().decode(
            ServerSession.self, from: Data(json.utf8)
        )
        XCTAssertEqual(session.parentSessionID, "main-1")
        XCTAssertEqual(session.lastActivityDescription, "跑完了构建")
        XCTAssertEqual(
            session.sessionCwd, "/Users/yangminjie/build/oneday"
        )
    }

    // MARK: - 工具

    private func jsonString(_ value: String) -> String {
        let data = try! JSONSerialization.data(
            withJSONObject: [value], options: []
        )
        let text = String(data: data, encoding: .utf8)!
        return String(text.dropFirst().dropLast())
    }
}

extension ActivityStepsTests {
    func testProgressSummaryReflectsObservedStepStatesOnly() {
        let steps = [
            ActivityStepRecord(id: "ok", sessionID: "s", parentSessionID: nil, toolName: "read_file", title: "读取文件",
                contentLine: "读取了文件", arguments: nil, output: nil, outputTruncated: false,
                startedAt: 1, endedAt: 2, status: .succeeded, exitCode: nil),
            ActivityStepRecord(id: "failed", sessionID: "s", parentSessionID: nil, toolName: "terminal", title: "运行命令",
                contentLine: "未成功", arguments: nil, output: nil, outputTruncated: false,
                startedAt: 2, endedAt: 3, status: .failed, exitCode: 2),
        ]
        XCTAssertEqual(ActivityStepPresentation.progressLine(steps, running: false),
                       "已记录 2 步 · 1 步成功 · 1 步失败")
        XCTAssertTrue(ActivityStepPresentation.isRoutineDirectoryChange(
            ActivityStepRecord(id: "cd", sessionID: "s", parentSessionID: nil, toolName: "terminal", title: "运行命令",
                contentLine: "切换目录", arguments: #"{"command":"cd /opt/hermes","workdir":"/opt/hermes"}"#,
                output: nil, outputTruncated: false, startedAt: 1, endedAt: 2,
                status: .succeeded, exitCode: 0)
        ))
    }
}
