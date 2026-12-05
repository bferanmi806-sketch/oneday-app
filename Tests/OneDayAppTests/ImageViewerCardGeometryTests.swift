import UIKit
import XCTest
@testable import OneDayApp

/// 查看器卡态几何钉（2026-12-04 第二次返工）：卡帧
/// 由缩放承载自己在 layoutSubviews 里算——这条钉的就
/// 是「组件」这一侧：不管 SwiftUI 什么时候给 bounds、
/// 给多大，卡都必须按 fitWithin 装进 box、图帧恒等
/// 于卡帧、重排后不残留旧帧。
@MainActor
final class ImageViewerCardGeometryTests: XCTestCase {

    private func makeScrollView(
        size: CGSize
    ) -> ZoomableScrollView {
        let view = ZoomableScrollView(
            frame: CGRect(origin: .zero, size: size)
        )
        return view
    }

    private func layout(_ view: ZoomableScrollView) {
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    /// 竖长图（真机那类聊天截图）：装进 box 后
    /// 高度吃满、宽度只损失少量——不许出现「原尺寸
    /// 小卡摆在整屏空白里」
    func testPortraitCardFillsBox() {
        let view = makeScrollView(size: CGSize(width: 402, height: 874))
        view.imageSize = CGSize(width: 1206, height: 2622)
        view.contentInsets = UIEdgeInsets(
            top: 56, left: 16, bottom: 24, right: 16
        )
        layout(view)

        // box = (16, 56, 370, 794)；scale = 794/2622
        XCTAssertEqual(view.cardView.frame.height, 794, accuracy: 0.5)
        XCTAssertEqual(view.cardView.frame.width, 365.2, accuracy: 0.5)
        XCTAssertEqual(view.cardView.frame.midX, 201, accuracy: 0.5)
        // 卡宽必须接近满宽（旧缺陷：246pt）
        XCTAssertGreaterThan(view.cardView.frame.width, 402 - 32 - 8)
        // 图帧恒等于卡帧（旧缺陷：图按 402 宽铺进
        // 246 宽的卡，左右被裁）
        XCTAssertEqual(view.imageView.frame, view.cardView.bounds)
    }

    /// 小图不许只缩不放（旧实现 1× 上限）
    func testSmallImageUpscalesToBoxWidth() {
        let view = makeScrollView(size: CGSize(width: 402, height: 874))
        view.imageSize = CGSize(width: 200, height: 100)
        view.contentInsets = UIEdgeInsets(
            top: 56, left: 16, bottom: 24, right: 16
        )
        layout(view)

        XCTAssertEqual(view.cardView.frame.width, 370, accuracy: 0.5)
        XCTAssertEqual(view.cardView.frame.height, 185, accuracy: 0.5)
    }

    /// 宽图高度受限、宽度吃满，居中落位
    func testWideImageFillsWidthAndCenters() {
        let view = makeScrollView(size: CGSize(width: 402, height: 874))
        view.imageSize = CGSize(width: 1600, height: 900)
        view.contentInsets = UIEdgeInsets(
            top: 56, left: 16, bottom: 24, right: 16
        )
        layout(view)

        XCTAssertEqual(view.cardView.frame.width, 370, accuracy: 0.5)
        XCTAssertEqual(view.cardView.frame.height, 208.1, accuracy: 0.5)
        // 上下居中于 box（box 中线 = (56 + 874-24)/2 = 453）
        XCTAssertEqual(view.cardView.frame.midY, 453, accuracy: 0.5)
    }

    /// 沉浸态（内边 .zero）按屏满幅、保比例
    func testImmersiveCardUsesWholeBounds() {
        let view = makeScrollView(size: CGSize(width: 402, height: 874))
        view.imageSize = CGSize(width: 3000, height: 2000)
        view.contentInsets = UIEdgeInsets.zero
        view.cardCornerRadius = 0
        layout(view)

        XCTAssertEqual(view.cardView.frame.width, 402, accuracy: 0.5)
        XCTAssertEqual(view.cardView.frame.height, 268, accuracy: 0.5)
        XCTAssertEqual(view.cardView.frame.midX, 201, accuracy: 0.5)
        XCTAssertEqual(view.cardView.frame.midY, 437, accuracy: 0.5)
    }

    /// 回归钉：先以容器尺寸建出、再缩到卡宽（SwiftUI
    /// 两段布局），图帧必须跟着卡帧走
    func testReLayoutAfterBoundsChangeFollowsCard() {
        let view = makeScrollView(size: CGSize(width: 402, height: 874))
        view.imageSize = CGSize(width: 1206, height: 2622)
        view.contentInsets = UIEdgeInsets.zero
        layout(view)

        view.frame = CGRect(x: 0, y: 0, width: 246, height: 874)
        layout(view)

        XCTAssertEqual(view.cardView.frame.width, 246, accuracy: 0.5)
        XCTAssertEqual(view.imageView.frame, view.cardView.bounds)
    }
}
