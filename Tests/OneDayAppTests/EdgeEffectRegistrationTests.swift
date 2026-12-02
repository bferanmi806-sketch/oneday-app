import SwiftUI
import UIKit
import XCTest
@testable import OneDayApp

/// §213 滚动边缘效果内容驱动注册的宿主级验收（取
/// 代 §200 的 SystemBackdropTests）：两宿主不再垫
/// 常驻材质片——顶缘 interaction 挂顶簇的带面注
/// 册容器（§340 起，帧高只认主栏基线；此前挂顶
/// 簇宿主视图本体）、舱带保留 A2 卡段几何但载体
/// 换透明注册容器＋底缘 interaction、坞（UITab-
/// Bar）不被塞任何自家子视图；绑定经 ChatList-
/// ScrollViewHandle 在赋值/显形拍对齐列表本体；
/// 栏位几何（顶簇落点/舱带高链）与 §200 时代逐
/// 值不变；深色＋AX 最大字号下同断。像素级双态
/// 验收（静止不可见/滚动朦胧在）由 EdgeEffect-
/// ProbeTests 承担。
@MainActor
final class EdgeEffectRegistrationTests: XCTestCase {

    /// 设备窗口：覆写为真机安全区（顶 62／底 34）
    /// ——裸 UIWindow 的安全区恒 0、顶簇落点无从分
    /// 辨（照 SystemBackdropTests 旧脚手架先例）
    private final class EdgeDeviceWindow: UIWindow {
        override var safeAreaInsets: UIEdgeInsets {
            UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0)
        }
    }

    private var windows: [UIWindow] = []

    override func tearDown() async throws {
        for window in windows { window.isHidden = true }
        windows = []
        try await super.tearDown()
    }

    private func spinRunLoop(seconds: TimeInterval) {
        let exp = expectation(description: "spin \(seconds)s")
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            exp.fulfill()
        }
        wait(for: [exp], timeout: seconds + 5)
    }

    private func makeWindow() -> EdgeDeviceWindow {
        let window = EdgeDeviceWindow(
            frame: CGRect(x: 0, y: 0, width: 402, height: 874)
        )
        windows.append(window)
        return window
    }

    private func findViews(
        _ root: UIView, where matches: (UIView) -> Bool
    ) -> [UIView] {
        var out: [UIView] = []
        if matches(root) { out.append(root) }
        for sub in root.subviews {
            out += findViews(sub, where: matches)
        }
        return out
    }

    // MARK: - 顶宿主装配（与旧底衬测试同式）

    private func mountTopHost(
        topOffset: CGFloat, barHeight: CGFloat
    ) -> (EdgeDeviceWindow, TopBarGuideHostController) {
        let window = makeWindow()
        let wrapper = UIViewController()
        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints =
            false
        wrapper.view.addSubview(container)
        let host = TopBarGuideHostController()
        wrapper.addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints =
            false
        container.addSubview(host.view)
        host.didMove(toParent: wrapper)
        NSLayoutConstraint.activate([
            container.leadingAnchor.constraint(
                equalTo: wrapper.view.leadingAnchor),
            container.trailingAnchor.constraint(
                equalTo: wrapper.view.trailingAnchor),
            container.topAnchor.constraint(
                equalTo: wrapper.view.topAnchor,
                constant: topOffset),
            container.bottomAnchor.constraint(
                equalTo: wrapper.view.bottomAnchor),
            host.view.leadingAnchor.constraint(
                equalTo: container.leadingAnchor),
            host.view.trailingAnchor.constraint(
                equalTo: container.trailingAnchor),
            host.view.topAnchor.constraint(
                equalTo: container.topAnchor),
            host.view.bottomAnchor.constraint(
                equalTo: container.bottomAnchor),
        ])
        window.rootViewController = wrapper
        window.makeKeyAndVisible()
        host.updateBarContentHeight(barHeight)
        window.layoutIfNeeded()
        spinRunLoop(seconds: 0.6)
        window.layoutIfNeeded()
        return (window, host)
    }


    // MARK: - 顶缘注册

    func testTopEdgeInteractionBindsToRegisteredScrollView() {
        let (_, host) = mountTopHost(
            topOffset: 0, barHeight: 72
        )
        // 结构：宿主层级内恰两层——带面注册容器＋
        // 顶簇宿主视图（§200 材质片兄弟退役；§327
        // 不透明背板已于 2026-11-22 随带面构造改
        // 版整件退役——带内不垫任何自绘层，朦胧归
        // 系统边缘效果；§340 注册容器透明无绘、不
        // 成可见层）；「无材质视图」的 §213 不变
        // 量不变
        XCTAssertEqual(host.view.subviews.count, 2)
        XCTAssertTrue(
            host.view.subviews.first
                === host.traceBandContainer
        )
        XCTAssertTrue(
            host.view.subviews.last === host.traceBarView
        )
        XCTAssertTrue(
            findViews(host.view) {
                $0 is UIVisualEffectView
            }.isEmpty,
            "顶宿主子树内不应再有任何材质视图"
        )
        // 注册本体：interaction 挂在带面注册容器上
        //（§340；此前挂顶簇宿主视图本体）、edge=
        // .top、未喂句柄时 scrollView 为空
        let interaction = host.traceEdgeInteraction
        XCTAssertTrue(
            host.traceBandContainer.interactions.contains(
                where: { $0 === interaction }
            )
        )
        XCTAssertEqual(interaction.edge, .top)
        XCTAssertNil(interaction.scrollView)
        // 喂入已登记本体的句柄：赋值即绑定
        let handle = ChatListScrollViewHandle()
        let scroll = UIScrollView()
        handle.register(scroll)
        host.edgeScrollHandle = handle
        XCTAssertTrue(interaction.scrollView === scroll)
    }

    func testTopEdgeBindingRefreshesOnAppearAfterLateRegistration() {
        let (_, host) = mountTopHost(
            topOffset: 0, barHeight: 72
        )
        // 先喂空句柄（列表本体未登记）：不绑
        let handle = ChatListScrollViewHandle()
        host.edgeScrollHandle = handle
        XCTAssertNil(host.traceEdgeInteraction.scrollView)
        // 本体后到登记：显形拍（syncTopConstant 同路
        // 刷新）补绑
        let scroll = UIScrollView()
        handle.register(scroll)
        host.viewDidAppear(false)
        XCTAssertTrue(
            host.traceEdgeInteraction.scrollView === scroll
        )
    }

    // MARK: - 顶簇几何（§200 时代逐值不变）

    func testTopBarGeometryUnchangedWithoutSheet() {
        let (window, host) = mountTopHost(
            topOffset: 0, barHeight: 72
        )
        let barFrame = host.traceBarView.convert(
            host.traceBarView.bounds, to: window
        )
        XCTAssertEqual(barFrame.minY, 62, accuracy: 0.6)
        XCTAssertEqual(barFrame.maxY, 134, accuracy: 0.6)
        XCTAssertEqual(barFrame.width, 402, accuracy: 0.6)
    }

    func testTopBarGeometryCompensatesShiftedHostFrame() {
        let (window, host) = mountTopHost(
            topOffset: 25, barHeight: 72
        )
        let barFrame = host.traceBarView.convert(
            host.traceBarView.bounds, to: window
        )
        XCTAssertEqual(barFrame.minY, 62, accuracy: 0.6)
        XCTAssertEqual(barFrame.maxY, 134, accuracy: 0.6)
    }

    // MARK: - 舱带容器（A2 几何不变、载体换注册）



    // MARK: - 舱带绑定＋坞零侵入


    // MARK: - 登记锚（祖先链定位本体）

    func testAnchorRegistersAncestorScrollView() {
        let window = makeWindow()
        let wrapper = UIViewController()
        let scroll = UIScrollView(
            frame: CGRect(x: 0, y: 0, width: 402, height: 874)
        )
        let chain = UIView()
        scroll.addSubview(chain)
        let handle = ChatListScrollViewHandle()
        let anchor = ChatListScrollAnchorView()
        anchor.handle = handle
        chain.addSubview(anchor)
        wrapper.view.addSubview(scroll)
        window.rootViewController = wrapper
        window.makeKeyAndVisible()
        window.layoutIfNeeded()
        spinRunLoop(seconds: 0.4)
        XCTAssertTrue(handle.scrollView === scroll)
    }

    // MARK: - 深色＋AX 最大字号自查帧

    func testRegistrationUnderDarkAndLargestAX() {
        let (window, host) = mountTopHost(
            topOffset: 0, barHeight: 72
        )
        window.overrideUserInterfaceStyle = .dark
        if let wrapper = window.rootViewController {
            wrapper.setOverrideTraitCollection(
                UITraitCollection(traitsFrom: [
                    UITraitCollection(
                        preferredContentSizeCategory:
                            .accessibilityExtraExtraExtraLarge
                    ),
                    UITraitCollection(
                        userInterfaceStyle: .dark),
                ]),
                forChild: host
            )
        }
        window.layoutIfNeeded()
        spinRunLoop(seconds: 0.6)
        window.layoutIfNeeded()
        // 两 trait 下顶簇落点不变、注册仍在位、子树无
        // 材质视图
        let barFrame = host.traceBarView.convert(
            host.traceBarView.bounds, to: window
        )
        XCTAssertEqual(barFrame.minY, 62, accuracy: 0.6)
        XCTAssertEqual(host.traceEdgeInteraction.edge, .top)
        XCTAssertTrue(
            host.traceBandContainer.interactions.contains(
                where: { $0 === host.traceEdgeInteraction }
            )
        )
        XCTAssertTrue(
            findViews(host.view) {
                $0 is UIVisualEffectView
            }.isEmpty
        )
    }
}
