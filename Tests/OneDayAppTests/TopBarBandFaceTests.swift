import SwiftUI
import UIKit
import XCTest
@testable import OneDayApp

/// 顶簇带面构造断言（2026-11-22 带面改版，取代
/// §327 背板时代的 TopBarBackingPlateTests）：
/// §327 不透明背板（Palette.chatSurface 实色、
/// 窗口顶→顶簇底全带）已整件退役——用户真机反
/// 馈「顶栏实色块又在、朦胧感没了」。改后断言：
/// ①控制器子视图恒恰两层——带面注册容器（下，
/// 透明无绘不接命中、只作效果注册元素）＋顶簇
/// 宿主（上，唯一可见层）：带内无任何自绘垫层
/// （背板/材质片/色片同禁），静止透明、滚动
/// 朦胧归 §213 系统滚动边缘效果；
/// ②内容链缺席（未报实测高）时结构不变——无
/// 板即无裸板，「实心白块」物理上不再可能（原
/// 入席闸门的结构等价物）；
/// ③顶簇落点不退（§195）：静止/宿主帧下移补
/// 偿场景顶簇顶恒为窗口顶安全区；
/// ④树内契约在内容缺席/入席两态都成立；
/// ⑤§340（2026-12-02）带面注册几何：注册容器
/// 高只认主栏基线——整簇生长（查找栏）与主栏
/// 瞬时长高（活动行）都不撑带，字号类别变更
/// 后重立基线，未量得时回落整簇实高。
@MainActor
final class TopBarBandFaceTests: XCTestCase {

    /// 设备窗口（与 EdgeEffectRegistrationTests
    /// 同式：覆写真机安全区顶 62／底 34）
    private final class BandDeviceWindow: UIWindow {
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
        DispatchQueue.main.asyncAfter(
            deadline: .now() + seconds
        ) { exp.fulfill() }
        wait(for: [exp], timeout: seconds + 5)
    }

    /// barHeight 传 nil＝不喂实测高：模拟内容链
    /// 缺席帧（空根停留/量测未达），供结构断言用
    private func mountTopHost(
        topOffset: CGFloat, barHeight: CGFloat?
    ) -> (BandDeviceWindow, TopBarGuideHostController) {
        let window = BandDeviceWindow(
            frame: CGRect(x: 0, y: 0, width: 402, height: 874)
        )
        windows.append(window)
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
        if let barHeight {
            host.updateBarContentHeight(barHeight)
        }
        window.layoutIfNeeded()
        spinRunLoop(seconds: 0.6)
        window.layoutIfNeeded()
        return (window, host)
    }

    // MARK: - ① 带内两层：注册容器＋宿主，无自绘垫层

    func testBandContainsOnlyClusterHost() throws {
        let (window, host) = mountTopHost(
            topOffset: 0, barHeight: 52
        )
        let bar = host.traceBarView

        // 控制器子视图恰两层＝带面注册容器（下）＋
        // 顶簇宿主本体（上）；带内不许再垫背板/材
        // 质片/色片（§327 退役口径，§340 注册容器
        // 透明无绘、不成可见层，不在此禁）
        let subviews = host.view.subviews
        XCTAssertEqual(
            subviews.count, 2,
            "带内须恰为注册容器＋顶簇宿主两层，实得 "
                + "\(subviews.count) 层"
        )
        XCTAssertTrue(
            subviews.first === host.traceBandContainer,
            "下层须是带面注册容器"
        )
        XCTAssertTrue(
            subviews.last === bar,
            "上层须是顶簇宿主本体"
        )
        // 注册容器透明且不接命中（只作注册元素）
        XCTAssertEqual(
            host.traceBandContainer.backgroundColor,
            .clear
        )
        XCTAssertFalse(
            host.traceBandContainer.isUserInteractionEnabled
        )

        // 顶簇落点不退（§195）：顶＝窗口顶安全区 62
        let barFrame = bar.convert(bar.bounds, to: window)
        print("TOPBAR-BAND bar=\(barFrame)")
        XCTAssertEqual(
            barFrame.minY, 62, accuracy: 1,
            "顶簇顶须为窗口顶安全区 62，实得 \(barFrame.minY)"
        )
        // 注册容器同锚：顶 62；未喂主栏基线时高回
        // 落整簇实高 52（§340 前行为）
        let bandFrame = host.traceBandContainer.convert(
            host.traceBandContainer.bounds, to: window
        )
        XCTAssertEqual(bandFrame.minY, 62, accuracy: 1)
        XCTAssertEqual(bandFrame.height, 52, accuracy: 1)
    }

    // MARK: - ② 内容链缺席：结构不变、无裸板可呈

    /// 故障帧复刻：控制器已装配、内容链未交付
    /// （未报任何实测高——空根停留/量测未达同
    /// 形）——带内仍是注册容器＋透明宿主两层、
    /// 无可见垫层：原入席闸门防的「只剩实心白
    /// 块」自此是结构不可能，不是运行时 hidden
    /// 巧合
    func testBandStructureUnchangedWhenContentAbsent() {
        let (_, host) = mountTopHost(
            topOffset: 0, barHeight: nil
        )
        let subviews = host.view.subviews
        XCTAssertEqual(
            subviews.count, 2,
            "内容缺席时带内仍须恰为注册容器＋顶簇宿主"
                + "两层，实得 \(subviews.count) 层"
        )
        XCTAssertTrue(
            subviews.first === host.traceBandContainer
        )
        XCTAssertTrue(subviews.last === host.traceBarView)

        // 首个实测高到达后结构同样不变（无层入席）
        host.updateBarContentHeight(52)
        XCTAssertEqual(
            host.view.subviews.count, 2,
            "实测高到达不许带来任何新层，实得 "
                + "\(host.view.subviews.count) 层"
        )
        XCTAssertTrue(
            host.view.subviews.first
                === host.traceBandContainer
        )
        XCTAssertTrue(
            host.view.subviews.last === host.traceBarView
        )
    }

    // MARK: - ③ 宿主帧下移：顶簇补偿落点不退

    func testShiftedHostFrameStillLandsClusterAtSafeArea()
        throws
    {
        let (window, host) = mountTopHost(
            topOffset: 49, barHeight: 52
        )
        let bar = host.traceBarView
        let barFrame = bar.convert(bar.bounds, to: window)
        print("TOPBAR-BAND-SHIFTED bar=\(barFrame)")
        XCTAssertEqual(
            barFrame.minY, 62, accuracy: 1,
            "宿主下移 49 时顶簇须补偿回安全区 62，实得 "
                + "\(barFrame.minY)"
        )
        XCTAssertEqual(
            host.view.subviews.count, 2,
            "补偿场景带内仍须恰为注册容器＋顶簇宿主两层"
        )
        // 注册容器同锚补偿：顶同为安全区 62
        let bandFrame = host.traceBandContainer.convert(
            host.traceBandContainer.bounds, to: window
        )
        XCTAssertEqual(
            bandFrame.minY, 62, accuracy: 1,
            "宿主下移 49 时带面注册容器须同锚补偿回 62，"
                + "实得 \(bandFrame.minY)"
        )
    }

    // MARK: - ④ 树内契约（2026-11-20 立，2026-11-22 改版）

    /// 契约在内容缺席态成立：带内单层/安全区纪
    /// 律两条全过——「内容缺席时无裸块」是装配
    /// 不变量、不是单点行为巧合
    func testAssemblyContractHoldsWhenContentAbsent() {
        let (_, host) = mountTopHost(
            topOffset: 0, barHeight: nil
        )
        XCTAssertEqual(
            host.assemblyContractViolations(), [],
            "内容缺席态装配契约须成立"
        )
    }

    /// 契约在内容入席后仍成立（宿主下移补偿场景
    /// 同验）
    func testAssemblyContractHoldsAfterFirstMeasure() {
        let (_, host) = mountTopHost(
            topOffset: 49, barHeight: 52
        )
        XCTAssertEqual(
            host.assemblyContractViolations(), [],
            "内容入席后装配契约须成立"
        )
    }

    // MARK: - ⑤ §340 带面注册几何（2026-12-02）

    /// 带面帧（窗口系）：注册容器的活帧——带面下
    /// 沿＝minY＋height，是「朦胧最下沿」的记账口
    private func bandFrame(
        _ window: UIWindow,
        _ host: TopBarGuideHostController
    ) -> CGRect {
        host.traceBandContainer.convert(
            host.traceBandContainer.bounds, to: window
        )
    }

    /// 整簇生长（查找栏开：106→158）只长视觉宿主
    /// 与留位记账，带面恒停主栏基线 106、下沿恒
    /// 168——治「有时更靠下」的主断点（2026-12-02
    /// 用户真机点名：进展/生长态把朦胧撑低）
    func testBandStaysAtBaselineWhenClusterGrows() {
        let (window, host) = mountTopHost(
            topOffset: 0, barHeight: 106
        )
        host.updateBandContentHeight(106)
        window.layoutIfNeeded()
        var band = bandFrame(window, host)
        XCTAssertEqual(band.minY, 62, accuracy: 1)
        XCTAssertEqual(band.height, 106, accuracy: 1)
        XCTAssertEqual(band.maxY, 168, accuracy: 1)

        host.updateBarContentHeight(158)
        window.layoutIfNeeded()
        let bar = host.traceBarView.convert(
            host.traceBarView.bounds, to: window
        )
        XCTAssertEqual(
            bar.height, 158, accuracy: 1,
            "整簇视觉高须照常长到 158（留位记账不动）"
        )
        band = bandFrame(window, host)
        XCTAssertEqual(
            band.height, 106, accuracy: 1,
            "整簇生长不许撑带，实得 \(band.height)"
        )
        XCTAssertEqual(band.maxY, 168, accuracy: 1)
    }

    /// 主栏瞬时长高（身份胶囊活动行 106→118）不
    /// 撑带；更小的量测即新基线（静息形收敛）
    func testBandIgnoresTransientGrowthAndFollowsShrink() {
        let (window, host) = mountTopHost(
            topOffset: 0, barHeight: 106
        )
        host.updateBandContentHeight(106)
        host.updateBandContentHeight(118)
        window.layoutIfNeeded()
        XCTAssertEqual(
            bandFrame(window, host).height, 106,
            accuracy: 1,
            "活动行 +12 瞬时长高不许撑带"
        )
        host.updateBandContentHeight(100)
        window.layoutIfNeeded()
        XCTAssertEqual(
            bandFrame(window, host).height, 100,
            accuracy: 1,
            "更小的量测须成为新基线"
        )
    }

    /// 字号类别变更后重立基线：旧字号基线 106 不
    /// 再钉死新字号的主栏高 118（防基线被旧环境
    /// 小值锁死、渐变收尾悬在胶囊下沿之上）
    func testBandRebaselinesAfterContentSizeCategoryChange() {
        let (window, host) = mountTopHost(
            topOffset: 0, barHeight: 106
        )
        host.updateBandContentHeight(106)
        host.updateBandContentHeight(118)
        window.layoutIfNeeded()
        XCTAssertEqual(
            bandFrame(window, host).height, 106,
            accuracy: 1
        )
        let current = host.traitCollection
            .preferredContentSizeCategory
        let other: UIContentSizeCategory =
            current == .large ? .extraLarge : .large
        host.traitCollectionDidChange(
            UITraitCollection(
                preferredContentSizeCategory: other
            )
        )
        host.updateBandContentHeight(118)
        window.layoutIfNeeded()
        XCTAssertEqual(
            bandFrame(window, host).height, 118,
            accuracy: 1,
            "字号类别变更后一笔量测须重立基线"
        )
    }

    /// 主栏基线未量得时带面回落整簇实高（§340 前
    /// 行为）：无悬空帧、几何与旧版逐值一致
    func testBandFallsBackToClusterHeightBeforeBaseline() {
        let (window, host) = mountTopHost(
            topOffset: 0, barHeight: 72
        )
        let band = bandFrame(window, host)
        XCTAssertEqual(band.minY, 62, accuracy: 1)
        XCTAssertEqual(
            band.height, 72, accuracy: 1,
            "未量得基线时带面高须回落整簇实高 72，实得 "
                + "\(band.height)"
        )
    }
}
