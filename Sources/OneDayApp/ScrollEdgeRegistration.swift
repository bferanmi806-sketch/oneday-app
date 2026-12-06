import OneDayDesign
import SwiftUI
import UIKit

/// 聊天列表登记实际滚动视图，供独立托管的顶栏绑定顶部边缘。
/// 输入区由列表控制器直接绑定底部边缘；原生标签栏由 UIKit 管理。
final class ChatListScrollViewHandle {
    weak var scrollView: UIScrollView?

    func register(_ scrollView: UIScrollView) {
        if self.scrollView !== scrollView {
            self.scrollView = scrollView
        }
    }
}

/// 登记锚本体：坐在列表内容栈一角（ChatView 以
/// background 挂 0 帧），入层级即沿祖先链找首个
/// UIScrollView 登记进句柄——祖先链首个滚动视图
/// 恒是聊天列表本体（锚不在任何气泡内层滚动区
/// 里）。纯登记：透明、不接命中、不占布局
final class ChatListScrollAnchorView: UIView {
    var handle: ChatListScrollViewHandle?

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        resolve()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        resolve()
    }

    func resolve() {
        guard let handle else { return }
        var node = superview
        while let current = node {
            if let scrollView = current as? UIScrollView {
                handle.register(scrollView)
                return
            }
            node = current.superview
        }
    }
}


/// 0 帧登记锚的 SwiftUI 挂载件：挂进列表内容里
/// （background），入层级即沿祖先链把首个
/// UIScrollView 登记进句柄，供胶囊水滴控制器读
/// 越界量。纯登记：透明、不接命中、不占布局。
struct ScrollViewAnchorRegistration: UIViewRepresentable {
    var handle: ChatListScrollViewHandle

    func makeUIView(context: Context) -> ChatListScrollAnchorView {
        let view = ChatListScrollAnchorView()
        view.handle = handle
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: ChatListScrollAnchorView, context: Context) {
        uiView.handle = handle
        uiView.resolve()
    }
}


/// 顶栏的透明注册容器。宿主用主栏高度限定作用范围，系统根据
/// 列表滚动内容绘制边缘效果；透明子视图提供注册范围。
final class EdgeBandContainerView: UIView {
    private let interaction =
        UIScrollEdgeElementContainerInteraction()
    private weak var boundScrollView: UIScrollView?

    init(edge: UIRectEdge) {
        super.init(frame: .zero)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        let filler = UIView()
        filler.backgroundColor = .clear
        filler.isUserInteractionEnabled = false
        filler.frame = bounds
        filler.autoresizingMask = [
            .flexibleWidth, .flexibleHeight,
        ]
        addSubview(filler)
        interaction.edge = edge
        addInteraction(interaction)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// 把本缘效果绑定到列表本体（指针未变即无操作）
    func bind(scrollView: UIScrollView) {
        guard boundScrollView !== scrollView else { return }
        boundScrollView = scrollView
        interaction.scrollView = scrollView
    }

    /// 自述/测试定位口：注册的 interaction 本体
    var traceInteraction:
        UIScrollEdgeElementContainerInteraction { interaction }
}

/// 输入卡后方不再铺任何底色。此前这层是
/// `chatBackground`(0.72) 的渐变＋实色，横向还
/// 带负 padding 外扩——于是输入卡与标签栏之间出
/// 现一条全宽、直边的灰矩形，聊天文字从半透明里
/// 透出来（用户 2026-12 点名）。玻璃材质只由胶
/// 囊自己承担，容器一律 clear。
struct BottomControlBackdrop: View {
    var body: some View {
        Color.clear
    }
}
