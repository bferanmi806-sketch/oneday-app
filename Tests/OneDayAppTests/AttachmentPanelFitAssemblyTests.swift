import Photos
import SwiftUI
import UIKit
import XCTest
@testable import OneDayApp

/// 附件面板真实装配断言（§327／D5 沿革收口、
/// 2026-12-05 动画线换代）：面板呈现自系统 sheet
/// 改自有覆盖层（AttachmentPanelOverlay）后，本
/// 套断言随之换代——
/// ①本体尺寸契约：独立托管的 AttachmentPanel-
/// View 理想高逐值对账 Core 定版贴合高（无选态
/// 305＝fittedSheetHeight(showsLibrary: true,
/// hasSelection: false)；注入 bottomInset 34
/// 时为 339，留白带由面板自垫、底色盖满）；
/// ②真窗口覆盖层装配：真窗口里开面板——落定后
/// 层级内存在与窗口等宽、底边贴窗口底、高＝贴
/// 合高＋窗口底部安全区的面板帧；关面板——帧
/// 消失且收起真完成回调恰响一次（§317 登记动
/// 作的执行点契约：回调不响＝动作永不执行、
/// 多响＝重复执行）；
/// ③高度跟随模式探针：面板的钉高机制（frame
/// (height:)＋.animation 呈现弹簧，本体修饰器
/// 为私有不可直测）以同形探针复刻，验高度态
/// 305↔377 切换时布局高跟随 ±72pt（56 确认钮
/// 高＋16 间距）——与旧 ③ 的 detent 镜像探针同
/// 性质：验模式成立，本体选择态不可外驱（照片
/// 条选择是面板内部 @State、测试环境无照片可
/// 点），本体已选态高由 Core 纯函数单测与 ① 的
/// 无选态契约夹逼。
/// 沿革：§327 系统档位 [.medium, .large]、D5
/// .height() 贴合档＋detents 断言随 sheet 呈现
/// 整批退役（2026-12-05）；呈现曲线量测与换代
/// 理由见 AttachmentPanelOverlay 头注。
/// 环境假设沿旧套：测试以标准字阶运行（AX 大
/// 字体下本体不钉高、①③ 的定高断言不适用）；
/// 在场断言不用 AX 标签（§303 首轮实测本环境
/// AX 标签集为空集），改走帧几何对账。
@MainActor
final class AttachmentPanelFitAssemblyTests: XCTestCase {

    private let windowW: CGFloat = 402
    private let windowH: CGFloat = 874

    private var window: UIWindow!

    override func tearDown() {
        window?.isHidden = true
        window = nil
        super.tearDown()
    }

    // MARK: - 真壳

    private func makeWindow<Root: View>(
        rootView: Root
    ) -> UIViewController {
        // 呈现类断言须场景窗口（iOS 26 起 init
        // (frame:) 已弃用）：有场景挂场景并钉帧，
        // 无场景回落旧式帧窗
        if let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first {
            window = UIWindow(windowScene: scene)
            window.frame = CGRect(
                x: 0, y: 0, width: windowW, height: windowH
            )
        } else {
            window = UIWindow(
                frame: CGRect(
                    x: 0, y: 0, width: windowW, height: windowH
                )
            )
        }
        let root = UIHostingController(rootView: rootView)
        window.rootViewController = root
        window.makeKeyAndVisible()
        return root
    }

    private func spinRunLoop(seconds: TimeInterval) {
        let exp = expectation(description: "spin \(seconds)s")
        DispatchQueue.main.asyncAfter(
            deadline: .now() + seconds
        ) { exp.fulfill() }
        wait(for: [exp], timeout: seconds + 5)
    }

    private func makePanel(
        bottomInset: CGFloat = 0
    ) -> AttachmentPanelView {
        AttachmentPanelView(
            onCamera: {},
            onConfirmPhotos: { _ in },
            onViewAll: {},
            onAddFile: {},
            onAddVideo: {},
            bottomInset: bottomInset
        )
    }

    // MARK: - ① 本体尺寸契约

    func testPanelSizingMatchesFittedHeight() throws {
        // 无选态贴合高（Core 定版值 305）：独立托
        // 管 sizeThatFits 逐值对账
        let probe = UIHostingController(rootView: makePanel())
        let ideal = probe.sizeThatFits(
            in: CGSize(
                width: windowW, height: .greatestFiniteMagnitude
            )
        ).height
        XCTAssertEqual(
            ideal, 305, accuracy: 4,
            "面板理想高 \(ideal) ≠ 无选态贴合高 305"
                + "（fittedSheetHeight 定版值）"
        )
        XCTAssertGreaterThan(
            ideal, 100, "面板高 \(ideal) 进塌陷带"
        )

        // 底部留白自垫：注入 34（指示条机型窗口安
        // 全区）时理想高恰 +34——覆盖层呈现下留白
        // 带由面板自垫、宿主位移按此总高整段滑出
        let probeInset = UIHostingController(
            rootView: makePanel(bottomInset: 34)
        )
        let idealInset = probeInset.sizeThatFits(
            in: CGSize(
                width: windowW, height: .greatestFiniteMagnitude
            )
        ).height
        XCTAssertEqual(
            idealInset, 339, accuracy: 4,
            "注入 bottomInset 34 后理想高 \(idealInset)"
                + " ≠ 305＋34"
        )
        print(
            "ATTACH-FIT-OVERLAY ideal=\(ideal) "
                + "idealInset=\(idealInset)"
        )
    }

    // MARK: - ② 真窗口覆盖层装配

    private final class OverlayHostModel: ObservableObject {
        @Published var presented = false
        @Published var dismissedCount = 0
    }

    private struct OverlayHost: View {
        @ObservedObject var model: OverlayHostModel

        var body: some View {
            Color.clear
                .overlay {
                    AttachmentPanelOverlay(
                        isPresented: $model.presented,
                        onCamera: {},
                        onConfirmPhotos: { _ in },
                        onViewAll: {},
                        onAddFile: {},
                        onAddVideo: {},
                        onDismissed: {
                            model.dismissedCount += 1
                        }
                    )
                }
                .onAppear { model.presented = true }
        }
    }

    /// 窗口内全部子视图帧（窗口坐标系）
    private func allFrames(in view: UIView) -> [CGRect] {
        var out: [CGRect] = []
        for sub in view.subviews {
            out.append(sub.convert(sub.bounds, to: window))
            out.append(contentsOf: allFrames(in: sub))
        }
        return out
    }

    /// 面板帧判定：与窗口等宽、底边贴窗口底、高
    /// ≈ 期望（贴合高＋窗口底部安全区）
    private func panelFrame(expectedHeight: CGFloat) -> CGRect? {
        guard let window else { return nil }
        return allFrames(in: window).first {
            abs($0.width - windowW) <= 4
                && abs($0.maxY - windowH) <= 4
                && abs($0.height - expectedHeight) <= 4
        }
    }

    /// 等面板帧落定：匹配帧连续三读不变后返回
    private func settledPanelFrame(
        expectedHeight: CGFloat,
        timeout: TimeInterval = 10
    ) -> CGRect? {
        let deadline = Date().addingTimeInterval(timeout)
        var last: CGRect?
        var stableReads = 0
        while Date() < deadline {
            RunLoop.main.run(
                until: Date().addingTimeInterval(0.1)
            )
            guard let frame = panelFrame(
                expectedHeight: expectedHeight
            ) else {
                stableReads = 0
                last = nil
                continue
            }
            if let last, frame.equalTo(last) {
                stableReads += 1
                if stableReads >= 3 { return frame }
            } else {
                stableReads = 0
                last = frame
            }
        }
        return nil
    }

    /// 等面板帧消失（收起动画走完、撤出层级）
    private func waitPanelGone(
        expectedHeight: CGFloat,
        timeout: TimeInterval = 10
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            RunLoop.main.run(
                until: Date().addingTimeInterval(0.1)
            )
            if panelFrame(expectedHeight: expectedHeight)
                == nil {
                return true
            }
        }
        return false
    }

    func testOverlayPresentsPanelAtBottomAndDismisses() throws {
        let model = OverlayHostModel()
        let root = makeWindow(rootView: OverlayHost(model: model))
        _ = root

        // 期望高＝无选态贴合高 305＋窗口底部安全区
        // （宿主按 keyWindow 实值垫入，与本窗口同源）
        let safeBottom = window.safeAreaInsets.bottom
        let expected = 305 + safeBottom

        let frame = try XCTUnwrap(
            settledPanelFrame(expectedHeight: expected),
            "覆盖层面板未在时限内升起落定"
                + "（期望高 \(expected)）"
        )
        let labels = collectAccessibilityLabels(in: window)
        let access = PHPhotoLibrary.authorizationStatus(
            for: .readWrite
        ).rawValue
        print(
            "ATTACH-OVERLAY frame=\(frame) "
                + "safeBottom=\(safeBottom) "
                + "photoAccess=\(access) labels=\(labels)"
        )

        // 关面板：帧消失＋收起真完成回调恰一次
        // （§317 契约：登记动作只在此点执行）
        model.presented = false
        XCTAssertTrue(
            waitPanelGone(expectedHeight: expected),
            "关面板后帧未在时限内消失"
        )
        spinRunLoop(seconds: 0.3)
        XCTAssertEqual(
            model.dismissedCount, 1,
            "收起真完成回调应恰响一次，实得 "
                + "\(model.dismissedCount)"
        )
    }

    // MARK: - ③ 高度跟随模式探针

    /// 钉高模式探针：复刻面板本体的高度机制——
    /// frame(height:) 钉高＋顶锚、高度变化经
    /// .animation(呈现弹簧）跟随；弹簧逐值＝
    /// MotionTokens.selectionSpring（response
    /// 0.35／ζ 1.0，2026-12-05 录屏量测拟合值、
    /// 本体经 MotionTokens.resolved 取用，探针无
    /// Reduce Motion 环境故直写同值）
    private final class HeightFollowModel: ObservableObject {
        @Published var hasConfirmRow = false
    }

    private struct HeightFollowProbe: View {
        @ObservedObject var model: HeightFollowModel

        private var fittedHeight: CGFloat {
            // 有库未选 305、已选 377（＋确认行 72）
            model.hasConfirmRow ? 377 : 305
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                Text("库区占位").font(.body)
                    .frame(minHeight: 152)
                if model.hasConfirmRow {
                    Text("确认按钮")
                        .font(.body)
                        .frame(minHeight: 56)
                }
                Text("动作行占位").font(.body)
                    .frame(minHeight: 105)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: fittedHeight, alignment: .top)
            .animation(
                .spring(response: 0.35, dampingFraction: 1.0),
                value: fittedHeight
            )
        }
    }

    func testHeightFollowProbeTogglesByConfirmRow() throws {
        let model = HeightFollowModel()
        let probe = UIHostingController(
            rootView: HeightFollowProbe(model: model)
        )
        func idealHeight() -> CGFloat {
            probe.sizeThatFits(
                in: CGSize(
                    width: windowW,
                    height: .greatestFiniteMagnitude
                )
            ).height
        }

        let initial = idealHeight()
        XCTAssertEqual(
            initial, 305, accuracy: 4,
            "探针初始高 \(initial) ≠ 305"
        )

        model.hasConfirmRow = true
        spinRunLoop(seconds: 0.5)
        let withConfirm = idealHeight()
        XCTAssertEqual(
            withConfirm - initial, 72, accuracy: 4,
            "确认行出现，探针高应 +72（56＋16），"
                + "实际 \(withConfirm - initial)"
        )

        model.hasConfirmRow = false
        spinRunLoop(seconds: 0.5)
        let back = idealHeight()
        XCTAssertEqual(
            back, initial, accuracy: 2,
            "确认行消失，探针高应回到 \(initial)，"
                + "实际 \(back)"
        )
        print(
            "ATTACH-HEIGHT-FOLLOW initial=\(initial) "
                + "withConfirm=\(withConfirm) back=\(back)"
        )
    }

    // MARK: - 工具

    private func collectAccessibilityLabels(
        in view: UIView
    ) -> [String] {
        var out: [String] = []
        if let label = view.accessibilityLabel {
            out.append(label)
        }
        // SwiftUI 托管内容的无障碍元素多挂在元素的
        // accessibilityElements 而非子视图本体，两面
        // 都收（重复无妨、本函数只作 contains 判定）
        if let elements = view.accessibilityElements {
            for element in elements {
                if let elementView = element as? UIView {
                    out.append(
                        contentsOf: collectAccessibilityLabels(
                            in: elementView
                        )
                    )
                } else if let object = element as? NSObject,
                          let label = object.accessibilityLabel {
                    out.append(label)
                }
            }
        }
        for sub in view.subviews {
            out.append(contentsOf: collectAccessibilityLabels(in: sub))
        }
        return out
    }
}
