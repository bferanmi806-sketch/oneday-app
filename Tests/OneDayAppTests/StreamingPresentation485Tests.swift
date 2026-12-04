import XCTest
@testable import OneDayApp
import OneDayCore

/// §494（2026-11-24）流式呈现接线钉：匀速队
/// 列（2026-12-02 换代，原发布门）与聊天页的
/// 接线点逐点钉死——增量同点喂队列／封段·终
/// 态·断流三拍落定／直播行四守卫与流式行键／
/// 落定收尾整清／driveRun 武装与心跳／呈现视
/// 图只走块级切分不复活逐词元件。
/// 数据面行为钉在 Core 两套（StreamingBlock-
/// ProductTests／StreamingSmoothQueueTests）
final class StreamingPresentation485Tests: XCTestCase {

    // MARK: - 源码读取（与 ChatSimplifiedModelPinTests 同路）

    private func repoRoot() -> URL {
        var url = URL(fileURLWithPath: #filePath)
        while url.pathComponents.count > 1 {
            url.deleteLastPathComponent()
            if FileManager.default.fileExists(
                atPath: url.appendingPathComponent(
                    "Sources/OneDayApp/ChatView.swift"
                ).path
            ) {
                return url
            }
        }
        XCTFail("找不到仓库根")
        return url
    }

    private func source(_ relative: String) throws -> String {
        try String(
            contentsOf: repoRoot()
                .appendingPathComponent(relative),
            encoding: .utf8
        )
    }

    private func segment(
        _ src: String, from: String, to: String
    ) throws -> String {
        let start = try XCTUnwrap(
            src.range(of: from), "找不到段起点 \(from)"
        )
        let end = try XCTUnwrap(
            src.range(of: to, range: start.upperBound..<src.endIndex),
            "找不到段终点 \(to)"
        )
        return String(src[start.lowerBound..<end.lowerBound])
    }

    private var chatView: String {
        get throws {
            // #37 模块化拆分后 ChatView 分布在多个文件，合并读取
            let main = try source("Sources/OneDayApp/ChatView.swift")
            let send = try source("Sources/OneDayApp/ChatView+SendAndOutbox.swift")
            let overlays = try source("Sources/OneDayApp/ChatView+OverlaysAndModifiers.swift")
            let header = try source("Sources/OneDayApp/ChatView+HeaderAndActions.swift")
            return main + "\n" + send + "\n" + overlays + "\n" + header
        }
    }

    // MARK: - 接线钉

    /// 增量路径：装配器入账与队列喂入必须同
    /// 点（followRunEvents 的 delta 分支内）
    func testDeltaPathFeedsPublishGate() throws {
        let follow = try segment(
            chatView,
            from: "func followRunEvents(",
            to: "func sealStreamSegment()"
        )
        XCTAssertTrue(follow.contains("streamAssembler.offer(delta, messageID: envelope.visibleMessageID)"))
        XCTAssertTrue(
            follow.contains("offerStreamPublish()"),
            "delta 分支须同点喂队列")
    }

    /// 全量落定三拍：封段（sealStreamSegment 本
    /// 体）＋终态＋断流落盘前（同在 followRun-
    /// Events 本体内、共 ≥2 处）
    func testSealAndTerminalAndStreamLostFlush() throws {
        let seal = try segment(
            chatView,
            from: "func sealStreamSegment()",
            to: "func appendLiveToolCard"
        )
        // 封段拍改判（清扫线 G5 定性）：封段已不再走
        // 发布门 flush——现行机制为装配器封段后整段
        // 直提时间线（promoteSealedSegmentToTimeline）
        // ＋发布门复位，全量落定语义不变、路径换代
        // 2026-12-02 再改判（匀速队列换代）：封段分
        // 两路——已显尽走同步直提；尚有积压挂起
        // pendingSeal 由队列 drain 排空后经
        // finishSealedSegmentPromotion 晋级，段内
        // 令牌同段在席（晋级与队列复位在收尾函数
        // 内、位于本段范围内）
        XCTAssertTrue(
            seal.contains("sealCurrentSegment(recording: &liveOrder)"),
            "封段拍须先由装配器封段")
        XCTAssertTrue(
            seal.contains("promoteSealedSegmentToTimeline"),
            "封段拍须整段直提时间线（全量落定）")
        XCTAssertTrue(
            seal.contains("streamQueue.reset()"),
            "封段晋级收尾须复位匀速队列")
        let follow = try segment(
            chatView,
            from: "func followRunEvents(",
            to: "func sealStreamSegment()"
        )
        let flushCount = follow.components(
            separatedBy: "flushStreamPublish()"
        ).count - 1
        XCTAssertGreaterThanOrEqual(
            flushCount, 2,
            "终态拍与断流拍须各有一次全量发布")
    }

    /// 行集组装：直播行优先于占位行（同 if 分
    /// 支内先问直播行、回落占位行）
    func testNativeRowsPreferLiveRowOverPlaceholder() throws {
        let rows = try segment(
            chatView,
            from: "func nativeRows()",
            to: "func nativeEntryRow("
        )
        let liveIndex = try XCTUnwrap(
            rows.range(of: "liveStreamingRow(")?.lowerBound)
        let placeholderIndex = try XCTUnwrap(
            rows.range(of: "livePlaceholderRow(")?.lowerBound)
        XCTAssertLessThan(
            liveIndex, placeholderIndex,
            "直播行须先于占位行判定")
    }

    /// 直播行四守卫与行键/临界高口径
    func testLiveRowGuardsKeyAndProvisionalHeight() throws {
        let row = try segment(
            chatView,
            from: "func liveStreamingRow(",
            to: "func liveStreamRowKey()"
        )
        // 0.51.0 改钉（判读 B2）：gen4StreamingEnabled
        // 随 §503 gen4 特性退役摘除（退役已在 Streaming-
        // BlockProductTests.testStreamingFeatureRetired503
        // 落钉），令牌数组删该项，余五项不变
        // 清扫线 G5 改钉：守卫令牌 livePartialEntryIDs
        // .isEmpty 已换代——封段直提时间线后半截名单
        // 常非空，现行以 hasPersistedOpenAssistantPartial()
        // 精确判「打开段已落盘」才让位，语义同门更准
        for token in [
            "streamPresentationArmed",
            "hasPersistedOpenAssistantPartial()",
            "liveStreamRowKey()",
            "heightIsProvisional: true",
            "StreamingLiveText.estimatedHeight(",
        ] {
            XCTAssertTrue(
                row.contains(token),
                "直播行构建缺 \(token)")
        }
    }

    /// 流式限宽接线（2026-12-02 流式限宽包改
    /// 钉，用户亲令「流式可以动，不动就还是那
    /// 么宽」）：呈现与估算同读分类单源——直播
    /// 卡按已发布快照单判 hasWideSegments 传
    /// capsProseWidth；估算高整段单判后以 wide
    /// 钉死段片宽；恒全宽旧口（markdownHeight-
    /// FullWidth）两文件不许残留
    func testLiveWidthFollowsSettledClassification() throws {
        let content = try segment(
            chatView,
            from: "func liveStreamingContent(",
            to: "static func liveHeightBucket"
        )
        for token in [
            "capsProseWidth",
            "hasWideSegments",
            "forAssistantText: livePublishedText",
        ] {
            XCTAssertTrue(
                content.contains(token),
                "直播卡限宽接线缺 \(token)")
        }
        let liveText = try source(
            "Sources/OneDayApp/StreamingLiveText.swift")
        XCTAssertTrue(liveText.contains("hasWideSegments"))
        XCTAssertTrue(liveText.contains("wide: wide"))
        XCTAssertFalse(
            liveText.contains("markdownHeightFullWidth"),
            "流式恒全宽估算口不许复活")
        let heights = try source(
            "Sources/OneDayApp/ChatNativeRowHeight.swift")
        XCTAssertTrue(heights.contains("wide: Bool"))
        XCTAssertFalse(
            heights.contains("markdownHeightFullWidth"),
            "流式恒全宽估算口不许复活")
    }

    /// 落定收尾：发布态整清与在飞旗同点（全部
    /// 落定出口共用 finishRunPresentation）
    func testFinishClearsPresentation() throws {
        let finish = try segment(
            chatView,
            from: "func finishRunPresentation(",
            to: "func requestRunStop()"
        )
        XCTAssertTrue(finish.contains("resetStreamPresentation()"))
        XCTAssertTrue(finish.contains("streamingText = nil"))
    }

    /// driveRun：武装直播行＋发布心跳在席
    func testDriveRunArmsPresentationAndTicker() throws {
        let drive = try segment(
            chatView,
            from: "func driveRun(",
            to: "func followRunEvents("
        )
        XCTAssertTrue(
            drive.contains("streamPresentationArmed = true"),
            "新发轮须武装直播行")
        XCTAssertTrue(
            drive.contains("tickStreamPublish()"),
            "心跳须在 driveRun 期驱动队列排空")
    }

    /// 呈现视图：只走块级切分、逐词元件不复活
    func testLiveTextViewUsesBlockSegmenterOnly() throws {
        let view = try source(
            "Sources/OneDayApp/StreamingLiveText.swift")
        XCTAssertTrue(view.contains("StreamingBlockSegmenter"))
        XCTAssertFalse(
            view.contains("StreamingText("),
            "(b) 口径：StreamingText 逐词元件不复活")
    }
}
