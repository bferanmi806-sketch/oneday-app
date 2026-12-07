import OneDayCore
import OneDayDesign
import SwiftUI
import UIKit
import XCTest
@testable import OneDayApp

/// 台账 149（贴底四触发源验收清单）：数据到达/
/// 行布局变化/页脚变化/整体布局变化四源，逐源成
/// 对钉住——读者在底时保持贴底、离底时不拽回。
/// 判定面是句柄回读的离底距离（report 链）与偏移
/// 本体；机制映射见 Core BottomFollowTrigger
@MainActor
final class ChatNativeFollowSourceTests: XCTestCase {
    private var window: UIWindow!
    private var controller: ChatRootViewController!
    private var handle: ChatNativeListHandle!

    override func tearDown() {
        window?.isHidden = true
        window = nil
        controller = nil
        handle = nil
        super.tearDown()
    }

    private func assemble(in scene: UIWindowScene? = nil) {
        let activeScene = scene ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let win = activeScene.map(UIWindow.init(windowScene:)) ?? UIWindow(
            frame: CGRect(x: 0, y: 0, width: 402, height: 874)
        )
        let root = UIViewController()
        win.rootViewController = root
        win.makeKeyAndVisible()
        let listHandle = ChatNativeListHandle()
        let list = ChatRootViewController()
        list.handle = listHandle
        list.callbacks = ChatNativeListCallbacks(
            onScrollGeometry: {},
            onTopVisibleEntry: { _ in },
            onBlankTap: {}
        )
        listHandle.controller = list
        root.addChild(list)
        list.view.frame = root.view.bounds
        root.view.addSubview(list.view)
        list.didMove(toParent: root)
        root.view.layoutIfNeeded()
        window = win
        controller = list
        handle = listHandle
    }

    private func apply(
        _ rows: [ChatNativeRow], composerHeight: CGFloat = 54
    ) {
        controller?.apply(
            rows: rows,
            layout: ChatNativeLayout(
                horizontalPadding: OneDayMetrics.pageGutter,
                topPadding: OneDayMetrics.spacingM,
                bottomPadding: 8,
                rowSpacing: OneDayMetrics.spacingL,
                arrowTrailing: OneDayMetrics.spacingM,
                arrowGapAboveComposer: 8,
                arrowSize: OneDayMetrics.minTapTarget
            ),
            topInset: 122,
            bottomMargin: 0,
            composerView: AnyView(
                Rectangle()
                    .fill(Color.gray)
                    .frame(height: composerHeight)
            ),
            arrowView: AnyView(Color.clear)
        )
        window?.layoutIfNeeded()
    }

    private func drain(_ seconds: TimeInterval) {
        let exp = expectation(description: "drain \(seconds)")
        DispatchQueue.main.asyncAfter(
            deadline: .now() + seconds
        ) { exp.fulfill() }
        wait(for: [exp], timeout: seconds + 10)
        window?.layoutIfNeeded()
    }

    private func row(
        _ index: Int, height: CGFloat = 60
    ) -> ChatNativeRow {
        ChatNativeRow(
            key: "r\(index)", entryID: nil,
            revision: ChatNativeRowRevision(
                parts: [.text("row \(index) h\(Int(height))")]
            ),
            height: height,
            makeView: {
                AnyView(
                    Text("row")
                        .frame(
                            maxWidth: .infinity,
                            alignment: .leading
                        )
                )
            }
        )
    }

    private func rows(_ count: Int) -> [ChatNativeRow] {
        (0..<count).map { row($0) }
    }

    private func scrollUpFromBottom(by delta: CGFloat) {
        let cv = controller.collectionView
        cv.setContentOffset(
            CGPoint(x: 0, y: cv.contentOffset.y - delta),
            animated: false
        )
        window?.layoutIfNeeded()
    }

    // MARK: - 源一：数据到达（dataChange）

    func testOwnSendMovesVisibleHistoryAndNewBubbleTogether() throws {
        try XCTSkipIf(UIAccessibility.isReduceMotionEnabled, "系统已开启减弱动态效果")
        assemble(in: try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first))
        let history = rows(30)
        apply(history)
        drain(0.5)
        let id = UUID()
        handle.beginOutgoingBubble(id)
        let sent = ChatNativeRow(key: "outgoing", entryID: id, revision: ChatNativeRowRevision(),
            height: 46, makeView: { AnyView(Text("收到").frame(height: 46)) })
        apply(history + [sent])
        let layout = try XCTUnwrap(controller.collectionView.collectionViewLayout as? ChatMessageCollectionLayout)
        let path = try XCTUnwrap(layout.outgoingIndexPath)
        let initial = try XCTUnwrap(layout.initialLayoutAttributesForAppearingItem(at: path))
        XCTAssertEqual(initial.transform, .identity, "气泡入场由 SwiftUI 绘制，列表不能再次缩放")
        XCTAssertEqual(initial.alpha, 1)
        drain(0.7)
        XCTAssertNil(layout.outgoingIndexPath)
        XCTAssertEqual(layout.layoutAttributesForItem(at: path)?.transform, .identity)
        XCTAssertLessThanOrEqual(abs(handle.latestDistance), 1)
    }

    func testFreshBubbleWaitsForDeliveryConfirmation() async throws {
        let entry = ChatEntry(role: "user", content: "Hello")
        let director = SendFlightDirector()
        director.launch(entry: entry, reduceMotion: false)
        let message = try XCTUnwrap(director.latestMessage)
        XCTAssertNil(director.confirmedMessage)
        await director.finishReceipt(message, reduceMotion: false)
        XCTAssertFalse(message.showedReceipt)
        entry.sendStateRaw = "accepted"
        XCTAssertTrue(director.confirmedMessage === message)
        let receipt = Task { await director.finishReceipt(message, reduceMotion: false) }
        try await Task.sleep(for: .seconds(1))
        XCTAssertTrue(message.showedReceipt)
        XCTAssertFalse(message.fading)
        await receipt.value
        XCTAssertTrue(message.fading)
        XCTAssertNil(director.latestMessage)
        XCTAssertEqual(entry.content, "Hello")
    }

    func testDataChangeAtBottomStaysPinned() {
        assemble()
        apply(rows(30))
        drain(1.2)
        XCTAssertLessThanOrEqual(
            abs(handle.latestDistance), 0.5,
            "冷开须贴底，实测 \(handle.latestDistance)"
        )
        apply(rows(31))
        drain(0.8)
        XCTAssertLessThanOrEqual(
            abs(handle.latestDistance), 0.5,
            "在底时新数据到达经生产跟随链须保持贴底，实测 \(handle.latestDistance)"
        )
    }

    func testGrowingLiveReplyFollowsUntilReaderScrollsAwayAndResumesAtLatest() {
        assemble()
        let key = StreamingRowIdentity.streamRowKey(userEntryID: "follow-test")
        func publish(height: CGFloat, settled: Bool = false) {
            let tail = ChatNativeRow(key: key, entryID: settled ? UUID() : nil,
                revision: ChatNativeRowRevision(parts: [.real(Double(height)), .flag(settled)]),
                height: height, makeView: { AnyView(Text("回复").frame(height: height)) })
            apply(rows(30) + [tail])
            drain(0.35)
        }
        publish(height: 70)
        publish(height: 210)
        publish(height: 370)
        XCTAssertLessThanOrEqual(abs(handle.latestDistance), 1)
        let list = controller.collectionView
        controller.scrollViewWillBeginDragging(list)
        scrollUpFromBottom(by: 300)
        controller.scrollViewDidEndDragging(list, willDecelerate: false)
        let readingOffset = list.contentOffset.y
        publish(height: 530)
        XCTAssertEqual(list.contentOffset.y, readingOffset, accuracy: 1)
        controller.scrollToBottom(animated: false)
        publish(height: 720, settled: true)
        XCTAssertLessThanOrEqual(abs(handle.latestDistance), 1)
    }

    func testDataChangeOffBottomDoesNotYank() {
        assemble()
        apply(rows(30))
        drain(1.2)
        let list = controller.collectionView
        controller.scrollViewWillBeginDragging(list)
        scrollUpFromBottom(by: 400)
        controller.scrollViewDidEndDragging(list, willDecelerate: false)
        drain(0.5)
        let before = controller.collectionView.contentOffset.y
        XCTAssertGreaterThan(handle.latestDistance, 100)
        apply(rows(31))
        drain(0.8)
        XCTAssertEqual(
            controller.collectionView.contentOffset.y, before,
            accuracy: 1,
            "离底读史时新数据到达不得拽动位置"
        )
    }

    // MARK: - 源二：行布局变化（itemLayout）

    func testItemLayoutAtBottomStaysPinned() {
        assemble()
        apply(rows(30))
        drain(1.2)
        var changed = rows(30)
        changed[10] = row(10, height: 160)
        apply(changed)
        drain(0.8)
        XCTAssertLessThanOrEqual(
            abs(handle.latestDistance), 0.5,
            "在底时行高变须保持贴底，实测 \(handle.latestDistance)"
        )
    }

    func testItemLayoutOffBottomKeepsVisiblePosition() throws {
        assemble()
        apply(rows(30))
        drain(1.2)
        scrollUpFromBottom(by: 400)
        drain(0.5)
        let cv = controller.collectionView
        // 视口上方行变高：可见内容位置不得跳（保位）
        let anchor = try XCTUnwrap(cv.indexPathsForVisibleItems.sorted().first)
        XCTAssertNotEqual(anchor, IndexPath(item: 0, section: 0))
        let attrsBefore = try XCTUnwrap(cv.layoutAttributesForItem(at: anchor))
        let shownBefore = attrsBefore.frame.minY - cv.contentOffset.y
        var changed = rows(30)
        changed[0] = row(0, height: 160)
        apply(changed)
        drain(0.8)
        let attrsAfter = try XCTUnwrap(cv.layoutAttributesForItem(at: anchor))
        let shownAfter = attrsAfter.frame.minY - cv.contentOffset.y
        XCTAssertEqual(
            shownAfter, shownBefore, accuracy: 2,
            "离底时上方行高变须保可见位置（偏移随增高补偿）"
        )
    }

    // MARK: - 源三：页脚变化（footerLayout）

    func testFooterLayoutAtBottomStaysPinned() {
        assemble()
        apply(rows(30))
        drain(1.2)
        apply(rows(30), composerHeight: 110)
        drain(1.0)
        XCTAssertLessThanOrEqual(
            abs(handle.latestDistance), 0.5,
            "在底时输入舱变高须保持贴底，实测 \(handle.latestDistance)"
        )
    }

    func testFooterLayoutOffBottomDoesNotYank() {
        assemble()
        apply(rows(30))
        drain(1.2)
        scrollUpFromBottom(by: 400)
        drain(0.5)
        let before = controller.collectionView.contentOffset.y
        apply(rows(30), composerHeight: 110)
        drain(1.0)
        XCTAssertEqual(
            controller.collectionView.contentOffset.y, before,
            accuracy: 1,
            "离底时页脚变化不得拽动位置"
        )
    }

    // MARK: - 源四：整体布局变化（layout）

    func testLayoutAtBottomStaysPinned() {
        assemble()
        apply(rows(30))
        drain(1.2)
        controller.view.frame = CGRect(
            x: 0, y: 0, width: 402, height: 700
        )
        window?.layoutIfNeeded()
        drain(0.8)
        XCTAssertLessThanOrEqual(
            abs(handle.latestDistance), 0.5,
            "在底时视口变高须保持贴底，实测 \(handle.latestDistance)"
        )
    }

    func testLayoutOffBottomDoesNotYank() {
        assemble()
        apply(rows(30))
        drain(1.2)
        scrollUpFromBottom(by: 400)
        drain(0.5)
        let before = controller.collectionView.contentOffset.y
        controller.view.frame = CGRect(
            x: 0, y: 0, width: 402, height: 700
        )
        window?.layoutIfNeeded()
        drain(0.8)
        XCTAssertEqual(
            controller.collectionView.contentOffset.y, before,
            accuracy: 2,
            "离底时视口变化不得拽动位置"
        )
    }
}
