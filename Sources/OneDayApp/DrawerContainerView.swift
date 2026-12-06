import OneDayCore
import OneDayDesign
import SwiftData
import SwiftUI
import UIKit

/// 桥 apply 的输入指纹（§365 D1 等值守卫）：两个
/// 宿主根视图与四回调的全部造料——环境对象身份
/// （AppState/ModelContext）＋locale 标识＋Reduce
/// Motion。页签从宿主内观察选择状态，不因切页重设 rootView。指纹不变即桥两侧产物必
/// 同，整次 apply 可跳过。
/// （只写 ContentView 的 @State 身份存储、新旧闭
/// 包写同一存储，见 §365.3）
struct DrawerBridgeFingerprint: Equatable {
    var appState: ObjectIdentifier
    var modelContext: ObjectIdentifier
    var localeIdentifier: String
    var reduceMotion: Bool
}

/// 抽屉容器（§156，用户 2026-11-11 20:58 亲递方案定
/// 调）：外层容器换 UIKit，现有 SwiftUI 页面与底栏
/// 一字不动。取代 0.17.0 的 SwiftUI 覆盖式 Drawer-
/// Shell——旧形态是抽屉自左滑入**盖在**静止内容之
/// 上（蒙层压暗）；新形态照用户方案与 Muse 本体
/// 形态：侧栏在后静止、**完整主页面整体右移**露出
/// 侧栏，右侧留一条明亮窄条，点窄条/左拖关闭，第
/// 一版不缩放。
/// §313（第 78 条＋横扫 A-01/A-02/A-21）在此形态上
/// 做变换对齐与内部收敛：抽屉层改与主面锁步同行、
/// travel 改宽×0.75、弹簧定版（其值 §322 已重定
/// 版、慢阻尼旧值作废）、深色阴影归零；位移单源、
/// 阴影单写、几何/弹簧单源逐项见
/// 下结构注（宿主 safeAreaRegions 的 §313 清零已
/// 由 §318 订正为分界口径、见彼段）。
///
/// 结构（两个长期存在的 UIHostingController，开关
/// 抽屉从不重建——聊天滚动位/输入草稿/导航栈/生成
/// 中回复全靠它保住）：
/// - 底层 drawerHost：DrawerView，宽 travel，**静止
///   底板**（2026-12-06 大厂标准重做：Telegram／
///   Gmail 同式）——关态被前景整幅盖住、常驻不
///   isHidden（隐藏/显示的首帧会让 SwiftUI 在点按
///   那一拍同步渲染整棵侧栏）；开合只写前景
///   transform，侧栏零 transform、零 alpha、零重建。
/// - 前景 wrapper → clip（圆角裁切层）→ contentHost
///   （现有 TabView）：主页面恒按容器全尺寸布局，
///   位移只写 wrapper.transform 的 translationX，
///   拖动期不改任何宽高约束、不逐帧动安全区
///   （0.6.1/0.17.0 两代「外层包裹扰动 TabView 安全
///   区、底栏下沉」的病根正是变换/量测加在 TabView
///   本人身上；本代变换只落在本容器自有的普通
///   UIView 上，TabView 在宿主内仍是零修饰根级
///   安放）。容器唯一位移事实源是 offset 一值：前景/
///   抽屉两层 transform 与全部呈现派生只在
///   applyOffset 一处写（A-01 收敛）。§323 起
///   clip/内容宿主两帧同归本口唯一写点（layout
///   不再直写帧、只更新未变换几何事实后经本口
///   重派生），呈现派生本体立 DrawerMotion 为
///   唯一通道（裁切几何迁入 DrawerMotion.clip-
///   Geometry）——收口包单写点治理，学 Simplenote
///   单 animator 单写点。
/// - 裁切层和投影层共用连续圆角和变换，前景容器透明，圆角外露出抽屉底色。
/// - 宿主安全区（§318 分界口径，订正 §313 的
///   A-21 一刀切）：drawerHost/contentHost 两宿主
///   走默认 regions 派生、**不清零**——两宿主承载
///   的是常规安全区消费方（DrawerView 身份行顶
///   栏注册与 .safeAreaBar 底条、其余四 Tab 页
///   面），其安全
///   区只能由本层派生、没有下层真宿主自理；清零
///   纪律只适用于内容自管几何的宿主（聊天页内
///   ComposerGuideHost/TopBarGuideHost/列表行宿
///   主——它们各自手排几何、宿主派生只会叠成第二
///   份）。§313 曾把两宿主一并清零、.64 真机实证
///   误伤（身份行撞状态栏/底条进 Home 区），本口
///   径回到 .63 已验形态。
/// - 强黑蒙层整套退役（覆盖形态的分离手段）；分离
///   感由页卡圆角＋柔影＋窄条明亮承担。
///
/// 环境显式注入（方案点名）：宿主不继承桥的环境——
/// AppState、modelContext、locale、粗体映射在本桥
/// 读出后逐项写进两个宿主的根视图；.id(appLanguage)
/// 的整树重建在桥的上层（OneDayApp 根），切语言时
/// 本桥整体重建、宿主随之新建，口径与旧壳一致。
/// scenePhase/reduceTransparency/深色等走宿主 trait
/// 自动派生，不手工搬。
///
/// 手势（方案清单逐项）：
/// - 关闭态：左缘 24pt 热区（OneDayMetrics.drawer-
///   EdgeZone）UIPan 开抽屉；对系统返回手势让行——
///   本手势 require 系统边缘返回手势先失败（二级页
///   返回优先、根页返回手势即刻失败不拖开抽屉）。
/// - 打开态：前景窄条 UIPan 左拖跟手关＋点按关；
///   内容本体交互关闭（防穿透）；抽屉面上不挂横拖
///   手势，纵向滚动天然不被抢（旧壳抽屉面共用拖拽
///   手势的口径就此变更）。
/// - 场景门（§323）：左缘开手势 shouldBegin 先过
///   三道场合门（任一侧列表 dragging 中/内容导航
///   深层/编辑态不开，学 Simplenote C/D/F），与方
///   向锁定分工——场合归 shouldBegin、方向归接管
///   后判定，判定走 DrawerMotion.allowsOpenGesture。
/// - 跟手：DrawerMotion 方向锁定（10pt/1.5 倍）达
///   成前不写位移、纵向主导即取消本手势；写入走
///   followedOffset（扣锁定段＋橡皮筋），判定走
///   settleOpens（动量投影以速度×DrawerSpring-
///   Timing.settleProjectionInterval 近似）。
/// - 动画中再拖：停 animator 并从 presentation 层
///   当前 tx 接管，无跳变帧。
/// - 归位动画：UIViewPropertyAnimator＋UISpring-
///   TimingParameters（参数出 OneDayCore.Drawer-
///   SpringTiming 定版单源——§322 重定版 response
///   0.35/ζ 0.85 快档欠阻尼（§313 的 1.4/ζ 1.2 慢
///   阻尼档经 Muse 录屏对照证伪作废），Motion-
///   Tokens.drawerSpring 只以同字面值镜像、单测对
///   钉；旧「双口径换算等价」表述随换算层退役作
///   废）；松手速度按相对位
///   移换算作初速交接；Reduce Motion 时瞬时归位。
/// - 打开先收键盘（旧纪律沿用）；VoiceOver：开态
///   抽屉出 a11y 树、内容退出，关态反之，切换时发
///   screenChanged（开→抽屉面、关→内容面；回触发
///   钮本体的精确落点真机验）。
///
/// 语义开合：AppState.router.drawerPresented 仍是各入口的
/// 写入面——ContentView 在 body 里读它并以 presented
/// 入参喂本桥（观察在 ContentView 层成立），桥在更
/// 新时与容器语义对账执行；容器侧手势/点按改变开
/// 合经 onPresentedChange 回写同一值， guard 防回环。
private struct DrawerHostedContent<BodyContent: View>: View {
    @ViewBuilder let build: () -> BodyContent
    var body: some View { build() }
}

struct DrawerContainer<Content: View>: UIViewControllerRepresentable {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Binding var selection: ContentView.MainTab
    /// 语义开合（ContentView 以 appState.drawer-
    /// Presented 喂入；本桥据此与容器对账）
    var presented: Bool
    @ViewBuilder var content: () -> Content

    func makeUIViewController(
        context: Context
    ) -> DrawerContainerController {
        let controller = DrawerContainerController()
        let appState = appState
        controller.onPresentedChange = { newValue in
            if appState.router.drawerPresented != newValue {
                appState.router.drawerPresented = newValue
            }
        }
        apply(to: controller)
        controller.setDrawer(presented, animated: false)
        return controller
    }

    func updateUIViewController(
        _ controller: DrawerContainerController, context: Context
    ) {
        apply(to: controller)
        if !controller.isDragging, controller.semanticPresented != presented {
            controller.setDrawer(presented, animated: true)
        }
    }

    /// 把当前 SwiftUI 侧状态（环境、回调、内容）刷进
    /// 容器：两个宿主的根视图以同型新值更新（SwiftUI
    /// 按身份 diff、宿主与页内 @State 不重建）；抽屉
    /// 宽随容器 travel 变时由容器回调本处 builder 重建
    private func apply(to controller: DrawerContainerController) {
        let appState = appState
        let modelContext = modelContext
        let locale = locale
        // §365 D1 等值守卫：AnyView/闭包本体不可比——
        // 以「造视图的全部输入」指纹对账，与上次落账
        // 相等即整次跳过（开合翻转本身不再重建双宿主
        // 根，调研 D1 定因）；开合对账在本函数外独立
        // 执行、不受守卫影响
        let fingerprint = DrawerBridgeFingerprint(
            appState: ObjectIdentifier(appState),
            modelContext: ObjectIdentifier(modelContext),
            localeIdentifier: locale.identifier,
            reduceMotion: reduceMotion
        )
        guard controller.lastAppliedFingerprint != fingerprint
        else { return }
        controller.lastAppliedFingerprint = fingerprint
        controller.reduceMotion = reduceMotion
        // 台账 147：呈现进度与关打断回写 Router 的
        // 延迟导航喂入口（判定在 Core 状态机）
        controller.hasPendingNavigation = { appState.router.hasPendingDrawerNavigation }
        controller.onDrawerProgress = { progress in
            appState.router.noteDrawerProgress(progress)
        }
        controller.onDrawerCloseInterrupted = {
            appState.router.noteDrawerCloseInterrupted()
        }
        // §365 D2：落定回写 Router（打开刷新自此只在
        // 开落定时触发、退出动画窗，见 DrawerView）
        controller.onDrawerSettled = { open in
            appState.router.noteDrawerSettled(open: open)
        }
        controller.drawerBuilder = { [weak controller] width in
            AnyView(
                DrawerHostedContent {
                    DrawerView(
                        width: width,
                        currentTab: selection,
                        onSelectTab: { selection = $0 },
                        onClose: { controller?.setDrawer(false, animated: true) }
                    )
                }
                .environment(appState)
                .environment(\.modelContext, modelContext)
                .environment(\.locale, locale)
                .boldTextMapping()
            )
        }
        controller.contentRoot = AnyView(
            DrawerHostedContent(build: content)
                .environment(appState)
                .environment(\.modelContext, modelContext)
                .environment(\.locale, locale)
                .boldTextMapping()
        )
    }
}

/// UIKit 抽屉容器本体（职责见 DrawerContainer 文件
/// 注）：只管两层宿主的安放、位移变换与手势/动画，
/// 不知道任何业务页面
final class DrawerContainerController: UIViewController,
    UIGestureRecognizerDelegate
{
    /// 开合语义（与 AppState.router.drawerPresented 对账的
    /// 容器侧副本；setDrawer 是唯一写口）
    private(set) var semanticPresented = false
    /// 推开量（§313：第 78 条 D2——容器宽×0.75、无
    /// cap，派生单源 DrawerCardGeometry.travel；旧
    /// 口径 min(宽×0.79, 400) 作废）
    private(set) var travel: CGFloat = 0
    /// Reduce Motion（桥注入；true 时归位瞬时）
    var reduceMotion = false
    /// 容器开合变化回写（桥接回 AppState）
    var onPresentedChange: ((Bool) -> Void)?
    /// 呈现进度回写（台账 147 延迟导航的事实源）：
    /// 动画在途时为 presentation 层逐帧采样、其余
    /// 时刻为 model 值——桥接回 AppRouter 的进度喂
    /// 入口（判定在 Core DrawerDeferredNavigation）。
    /// 本口报的 DrawerMotion.progress 即开度（off-
    /// set 为前景位移：0＝合、travel＝开），与状态
    /// 机同口径、Router 直喂不换算
    var hasPendingNavigation: (() -> Bool)?
    var onDrawerProgress: ((Double) -> Void)?
    /// 关动画被另一运动打断的回写（台账 147）：桥
    /// 接回 AppRouter——待办导航即刻执行、不吞
    var onDrawerCloseInterrupted: (() -> Void)?
    /// 抽屉根视图 builder（桥注入；travel 变化时容器
    /// 以新宽重取根视图，闭包内回调恒取最新桥状态）
    /// §365 D1：赋值只存不建——根重建唯一时机是布局
    /// 里 travel 真变（rebuildDrawerRoot 以 travel 为
    /// 唯一入参；闭包捕获的 Binding/环境恒为活引用，
    /// 存而不建不丢更新）；旧 didSet 无条件重建是开
    /// 合翻转自带整树重建的定因（调研 D1）
    var drawerBuilder: ((CGFloat) -> AnyView)?
    /// 内容根视图（桥注入；赋值即刷进内容宿主；桥侧
    /// 由 §365 指纹守卫把关，容器侧赋值语义不变）
    var contentRoot: AnyView? {
        didSet {
            if let contentRoot {
                contentHost.rootView = contentRoot
                contentRootApplyCount += 1
            }
        }
    }
    /// 桥上次 apply 的输入指纹（§365 D1 对账面；桥
    /// 写、容器只存）
    var lastAppliedFingerprint: DrawerBridgeFingerprint?
    /// 抽屉根实际重建次数（§365 钉测对账口：只在
    /// rebuildDrawerRoot 真正落笔时 +1）
    private(set) var drawerRootRebuildCount = 0
    /// 内容根实际刷入次数（§365 钉测对账口）
    private(set) var contentRootApplyCount = 0
    /// 开合落定回写（桥注入；§365 D2——finishSettle
    /// 是开合两路的唯一收口，落定事实只从这里出）
    var onDrawerSettled: ((Bool) -> Void)?

    /// 定位开关：`DRAWER_NO_SHADOW=1` 关闭整屏投影，
    /// 用于把「起手首帧卡顿」归因到阴影栅格化还是别的
    private static let shadowsEnabled =
        ProcessInfo.processInfo.environment["DRAWER_NO_SHADOW"] != "1"

    private let drawerHost = UIHostingController<AnyView>(
        rootView: AnyView(EmptyView())
    )
    private let contentHost = UIHostingController<AnyView>(
        rootView: AnyView(EmptyView())
    )
    /// 前景变换层（只承 transform 与窄条手势）
    private let foreground = UIView()
    /// 前景投影层（台账 201 双层结构）：不裁切、只
    /// 投影——与裁切层同帧同半径、垫在其下，柔影
    /// 自本层 alpha 形状（圆角矩形填充）向外投射；
    /// 纯视觉、永不承命中
    private let shadowView = UIView()
    /// 前景裁切层（只承圆角裁切、装内容）：台账
    /// 201 前柔影曾与裁切同层（§313 A-01），像素
    /// 实测证伪后投影迁出至 shadowView（见装配注）
    private let clipView = UIView()
    /// 前景白罩（开态弱化主页面正文）。2026-12-06 起
    /// 是唯一的前景遮罩：原 5% 透明度整屏实时模糊层
    /// 肉眼不可见却逐帧离屏采样，已删除
    private let contentWash = UIView()
    /// 关闭态左缘热区（24pt；开态隐藏不挡抽屉）
    private let edgeView = UIView()

    /// 当前呈现位移（0…travel，橡皮筋段可越界；跟手
    /// 与动画的唯一事实源，与旧壳 S1 口径同构）——
    /// 前景/抽屉双层 transform 与圆角/阴影/命中/a11y
    /// 派生只许经 applyOffset 由本值写出（§313 A-01）
    private var offset: CGFloat = 0
    /// §351 显式阴影路径的当前键（帧＋半径）：与实
    /// 际路径不一致时才在 applyOffset 重设——飞行
    /// 途中帧/半径恒定、路径零重设（零重栅格钉点）
    private var shadowPathBounds: CGRect = .null
    private var shadowPathRadius: CGFloat = -1
    /// 上次同步给前景三层（shadow/clip/content）的容器尺寸：
    /// 拖动与动画期间尺寸未变时跳过冗余 bounds/center 赋值。
    private var lastSyncedForegroundSize: CGSize = .zero
    /// 呈现口等值守卫：拖动每帧都走 applyOffset，
    /// 同值重写 layer/UIView 属性同样进 CA 事务，
    /// 纯属主线程浪费；只在本值变化时落笔
    private var lastCornerRadius: CGFloat = -1
    private var lastShadowOpacity: Float = -1
    private var lastContentInteraction: Bool?
    private var lastEdgeHidden: Bool?
    private var animator: UIViewPropertyAnimator?
    /// 在途 animator 的目标方向（true＝开）：停
    /// animator 时据此分「关被打断」（147 待办即刻
    /// 执行）与「开被顶替」（待办继续等关）
    private var animatorHeadingOpen = false
    // 普通开合不采样，点选会话后的关闭过程才观察呈现层位移。
    /// 手势会话：接管起点位移＋锁定段（nil＝未锁定）＋拖动期护栏（屏蔽 SwiftUI 流式刷新抢状态）
    private var dragStartOffset: CGFloat = 0
    private var dragLockTranslation: CGFloat?
    private(set) var isDragging = false

    private lazy var edgePan: UIPanGestureRecognizer = {
        let recognizer = UIPanGestureRecognizer(
            target: self, action: #selector(handlePan(_:))
        )
        recognizer.delegate = self
        return recognizer
    }()
    private lazy var stripPan: UIPanGestureRecognizer = {
        let recognizer = UIPanGestureRecognizer(
            target: self, action: #selector(handlePan(_:))
        )
        recognizer.delegate = self
        recognizer.isEnabled = false
        return recognizer
    }()
    /// 开态抽屉区水平左滑关闭手势（带严格方向锁，不抢抽屉列表纵向滚动）
    private lazy var drawerClosePan: UIPanGestureRecognizer = {
        let recognizer = UIPanGestureRecognizer(
            target: self, action: #selector(handlePan(_:))
        )
        recognizer.delegate = self
        recognizer.isEnabled = false
        return recognizer
    }()
    private lazy var stripTap: UITapGestureRecognizer = {
        let recognizer = UITapGestureRecognizer(
            target: self, action: #selector(handleStripTap)
        )
        recognizer.isEnabled = false
        return recognizer
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(DesignTokens.chatBackground)
        foreground.backgroundColor = .clear

        // §318（A-21 分界订正）：两宿主安全区派生**不
        // 清零**、走默认 regions——.64 曾按 A-21 一刀
        // 切清零（原注称「内容安全区归 TabView 内真
        // 宿主自理」），但该立论只对聊天页成立：Drawer-
        // View 与其余四 Tab 都是常规安全区消费方（身
        // 份行顶栏注册靠安全区顶定位、底条是 .safeAreaBar），
        // 清零后身份行上移 59pt 撞状态栏、底条下沉
        // 34pt 进 Home 区（2026-11-17 真机定因，诊断
        // drawer-broken-diagnosis-20261117.md）。清零
        // 纪律自此按宿主性质分界：自管几何者（聊天页
        // 内 ComposerGuideHost/TopBarGuideHost/列表
        // 行宿主等）清零、常规消费方的承载宿主不列。
        // 本处恢复 .63 已验形态（默认派生、聊天页当
        // 时正常，无双份安全区）

        addChild(drawerHost)
        // 键盘安全区隔离：抽屉关闭/起飞期间仅继承容器安全区（状态栏+Home条），屏蔽聊天页键盘安全区向隐藏抽屉宿主渗透，彻底杜绝底条漂浮到屏幕正中。
        drawerHost.safeAreaRegions = [.container]
        drawerHost.view.backgroundColor = .clear
        drawerHost.view.addGestureRecognizer(drawerClosePan)
        view.addSubview(drawerHost.view)
        drawerHost.didMove(toParent: self)
        // 2026-12-06 大厂口径（Telegram／Gmail 同式）：
        // 侧栏常驻、关态被前景完全盖住——不再 isHidden
        // 开关。隐藏→显示的第一次切换会让 SwiftUI 在
        // 点按那一拍同步渲染整棵侧栏（真机点按卡顿定
        // 因），常驻后这次渲染摊到启动、开合零建树

        view.addSubview(foreground)
        // 台账 201 双层结构（订正 §313 A-01）：§313
        // 自述「clipsToBounds 只裁子层、阴影不被自
        // 裁」——2026-11-22 像素剖面实测证伪：同层
        // masksToBounds 把自家阴影一并裁掉，真机图
        // 与模拟器剖面接缝全程 252、无任何暗带（数
        // 值断言却全绿，规格 drawer-card-edge-
        // shadow-20261122.md §1/§3）。改业界通行双
        // 层：投影层垫底（不裁切、同帧同半径、填充
        // 取卡面色只供轮廓成影、本体被裁切层同帧
        // 盖住）＋裁切层在上装内容；shadowPath §351
        // 起改显式（自动成影随帧 bounds 逐帧重栅格
        // ＝卡顿定因之一；路径只在帧/半径变化时于
        // applyOffset 一处重设、单写点纪律不变）；
        // radius/offset 定值出
        // DrawerCardGeometry 单源（经 DrawerMotion
        // 转发），opacity 只在 applyOffset 随
        // progress 与外观派生
        shadowView.backgroundColor = UIColor(DesignTokens.chatBackground)
        shadowView.layer.cornerCurve = .continuous
        shadowView.layer.shadowColor = DesignTokens.UI.shadowBase.cgColor
        shadowView.layer.shadowRadius = 32
        shadowView.layer.shadowOffset = CGSize(
            width: -12, height: 0
        )
        shadowView.layer.shadowOpacity = 0
        shadowView.isUserInteractionEnabled = false
        foreground.addSubview(shadowView)
        clipView.clipsToBounds = true
        clipView.layer.cornerCurve = .continuous
        foreground.addSubview(clipView)
        addChild(contentHost)
        contentHost.view.backgroundColor = .clear
        clipView.addSubview(contentHost.view)
        contentHost.didMove(toParent: self)
        // 蒙层走白色口径（DrawerMotion.contentWashOpacity 单源）：
        // 只弱化前景页正文、不压暗页面底色——旧黑罩 0.5 把
        // 露出条带压到约 48% 亮度（真机对比定因，2026-12-05）
        contentWash.backgroundColor = UIColor(DesignTokens.highlightWhite)
        contentWash.isUserInteractionEnabled = false
        contentWash.accessibilityElementsHidden = true
        // 2026-12-06 拖动中段卡顿定因之二：蒙层原先
        // 挂在裁切层内，逐帧改 α 会把整棵圆角子树
        // 的离屏合成缓存每帧作废。改挂前景、与裁切
        // 层平级（纯色平层自带同半径圆角，遮罩代价
        // 是一次贴图裁剪、不牵连内容子树）
        contentWash.layer.cornerCurve = .continuous
        contentWash.layer.masksToBounds = true
        foreground.addSubview(contentWash)
        foreground.addGestureRecognizer(stripPan)
        foreground.addGestureRecognizer(stripTap)

        edgeView.backgroundColor = .clear
        view.addSubview(edgeView)
        edgeView.addGestureRecognizer(edgePan)

        applyOffset(0)
    }

    // §323：前景裁切几何的派生已迁 DrawerMotion.
    // clipGeometry（progress 纯派生、与全部呈现派
    // 生同源，DrawerMotion 立为唯一通道）；本容器
    // 私收实现删除。派生口径沿革（§202 K1/K2 反向
    // 补偿、§313 阴影挂 clip 本人自动成影）见
    // DrawerMotion 该函数注

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = view.bounds
        // 防首次零尺寸帧把抽屉位置错算到 x=0 或建出空宿主
        guard bounds.width > 0, bounds.height > 0 else { return }
        let newTravel = min(bounds.width, 320, max(280, bounds.width - view.safeAreaInsets.right - 52))
        let travelChanged = newTravel != travel
        travel = newTravel
        // 抽屉未变换几何口径不变（原点 0/宽 travel/
        // 全高）：锁步靠 transform 承担（applyOffset
        // 写 offset−travel）。§313 起抽屉层同带
        // transform——与前景同一纪律：布局只准以
        // bounds＋center 写未变换几何，**不许写 frame**
        // （frame setter 会按当前 transform 反解
        // center：合态布局一趟就能把抽屉显示位补偿回
        // x=0、下次打开整体错位一个 travel）
        drawerHost.view.bounds = CGRect(
            origin: .zero,
            size: CGSize(width: travel, height: bounds.height)
        )
        drawerHost.view.center = CGPoint(
            x: travel / 2, y: bounds.midY
        )
        // 前景同纪律：transform 非 identity 时 frame
        // 未定义（Apple 文档明文），布局只准以 bounds
        // ＋center 写「未变换几何」、位移全部由
        // transform 承担。旧写法在此以 frame 重设——
        // animator 已把 model transform 承诺到目标
        // 值，frame setter 按当前 transform 反解 center，
        // 一次布局往返就把视觉位置补偿回原位（0.50.18
        // 真机抽屉打不开的定案主因：动画只剩布局触发前
        // 约 30pt 的呈现残移，见诊断报告与回归测试
        // testAnimatedOpenSurvivesMidFlightResize）
        foreground.bounds = CGRect(origin: .zero, size: bounds.size)
        foreground.center = CGPoint(x: bounds.midX, y: bounds.midY)
        edgeView.frame = CGRect(
            x: 0, y: 0,
            width: OneDayMetrics.drawerEdgeZone,
            height: bounds.height
        )
        if travelChanged || drawerRootRebuildCount == 0 {
            rebuildDrawerRoot()
            // 旋转/尺寸变：无拖无动画时开态位移跟到新
            // travel（主页面仍完整露出同一比例）
            if animator == nil, dragLockTranslation == nil {
                offset = semanticPresented ? travel : 0
            }
        }
        // §323 单写点：clip/内容宿主两帧自此只许
        // applyOffset 一处写——本处不再直写（收掉
        // layout 与 applyOffset 的双调用点，学
        // Simplenote 单写点）；布局事实（bounds/
        // center/travel）更新后统一经呈现口按当前
        // offset 重派生一遍：关态把抽屉锁步位钉到
        // 新 −travel（§313：合态抽屉恒藏于主面之
        // 后一个 travel、首次布局后即成立）、高度
        // 单变（travel 不变）时裁切帧同源跟随。动
        // 画在途时 model 值已是目标值、重派生同值
        // 不打架（traitCollectionDidChange 同先例）
        applyOffset(offset)
    }

    private func rebuildDrawerRoot() {
        guard travel > 0, let drawerBuilder else { return }
        drawerHost.rootView = drawerBuilder(travel)
        drawerRootRebuildCount += 1
    }

    /// 外观（浅/深）切换：阴影口径随外观分叉（第 78
    /// 条 D4），以当前 offset 经唯一呈现口重派生一次
    /// （offset 不变、只换阴影口径；动画在途时 model
    /// 值已是目标值、重派生与飞行呈现同值不打架）
    override func traitCollectionDidChange(
        _ previousTraitCollection: UITraitCollection?
    ) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.userInterfaceStyle
            != previousTraitCollection?.userInterfaceStyle {
            applyOffset(offset)
            // 窗口换外观时，系统可能在本轮布局之后改写
            // hosting view 的 frame。抽屉位移全靠 transform，
            // frame 被改一次，抽屉内容就滑出可视区，只剩
            // 被推开的主页面和一块空白。下一拍按未变换
            // 几何再钉一次。
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.view.setNeedsLayout()
                self.view.layoutIfNeeded()
            }
        }
    }

    // MARK: - 位移呈现

    /// 位移唯一呈现口：只写双层 transform（主页面布
    /// 局尺寸恒不变）＋圆角/阴影/命中/a11y 派生——全
    /// 容器不许有第二处写 transform 或阴影（§313
    /// A-01 单源收敛）。§323 起 clip/内容宿主两帧
    /// 同归本口唯一写点（layout 只写未变换几何事实
    /// 后经本口重派生，学 Simplenote 单写点）
    /// §351 起三层帧在本口钉前景全幅（开合全程恒
    /// 定、只随布局尺寸变），呈现全走 transform——
    /// 逐帧零帧写、零 bounds 变化（刚体口径，定
    /// 因与对位见 DESIGN §351）
    private func applyOffset(_ newOffset: CGFloat) {
        offset = newOffset
        foreground.transform = CGAffineTransform(
            translationX: newOffset, y: 0
        )
        let progress = DrawerMotion.progress(offset: newOffset, travel: travel)
        // 2026-12-06 大厂标准重做：侧栏是静止底板，只
        // 由前景平移揭开——不淡化（alpha＜1 会让整棵
        // 侧栏每帧走透明组离屏合成，开合卡顿主因）、
        // 不做视差。Telegram／Gmail／Apple 抽屉同式
        let currentSize = foreground.bounds.size
        if currentSize != lastSyncedForegroundSize {
            let fullBounds = CGRect(origin: .zero, size: currentSize)
            let fullCenter = CGPoint(x: fullBounds.midX, y: fullBounds.midY)
            shadowView.bounds = fullBounds
            shadowView.center = fullCenter
            clipView.bounds = fullBounds
            clipView.center = fullCenter
            contentHost.view.bounds = fullBounds
            contentHost.view.center = fullCenter
            contentWash.bounds = fullBounds
            contentWash.center = fullCenter
            lastSyncedForegroundSize = currentSize
        }
        // 圆角取两档定值（合态 0／离位即全值），不再按
        // progress 逐帧长——旧口径在前 15% 行程里每帧
        // 改半径，圆角遮罩与阴影路径随之逐帧重设、整
        // 屏阴影被逐帧重栅格（真机侧滑起手「明显卡一
        // 下」的定因；点按开合因为模型值一次落位反而
        // 不卡）。定值后拖动每帧只写 transform 与蒙层
        // α，阴影全程复用同一路径
        let insets = view.safeAreaInsets
        let radius: CGFloat = progress > 0.001
            ? max(34, insets.top, insets.bottom, insets.left, insets.right)
            : 0
        if radius != lastCornerRadius {
            lastCornerRadius = radius
            clipView.layer.cornerRadius = radius
            shadowView.layer.cornerRadius = radius
            contentWash.layer.cornerRadius = radius
        }
        contentWash.alpha = DrawerMotion.contentWashOpacity(
            progress: progress,
            appearance: traitCollection.userInterfaceStyle == .dark ? .dark : .light
        )
        // 阴影路径显式化（§351）：按当前 bounds 与
        // 半径生成、只在帧/半径变化时重设——飞行途
        // 中 bounds 与半径（阶跃定值）恒定，路径零
        // 重设、渲染端零重栅格；关态（progress 0
        // 且无动画在途）清掉防陈旧路径残留（关飞行
        // 途中 animator 在途、路径保留到落定）
        if Self.shadowsEnabled, progress > 0 {
            if shadowPathBounds != shadowView.bounds
                || shadowPathRadius != radius {
                shadowView.layer.shadowPath = RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .path(in: shadowView.bounds).cgPath
                shadowPathBounds = shadowView.bounds
                shadowPathRadius = radius
            }
        } else if animator == nil,
                  shadowView.layer.shadowPath != nil {
            shadowView.layer.shadowPath = nil
            shadowPathBounds = .null
            shadowPathRadius = -1
        }
        // 阴影只在此写 opacity 一项；外观口径第 78
        // 条 D4：浅色走定值、深色归零，读容器当前
        // trait（随 trait 变化由 traitCollectionDid-
        // Change 以当前 offset 重派生）
        let shadowOpacity: Float = Self.shadowsEnabled && progress > 0 ? 0.28 : 0
        if shadowOpacity != lastShadowOpacity {
            lastShadowOpacity = shadowOpacity
            shadowView.layer.shadowOpacity = shadowOpacity
        }
        // 穿透防护：只要离开合位，内容本体不接触摸
        // （窄条的点/拖由前景手势承接）；全合位恢复。
        // §186.8 补修（Codex 异源复核）：归位动画在途
        // 时同样保持关闭——animator 的动画闭包在启动
        // 拍即以目标值调本函数（model 值同步落位），
        // 若只看 offset，关闭动画起始帧内容就已可点，
        // 而呈现层还在移动、舱的透传判定帧是布局快照
        // （transform 位移不触发 preference 更新）——
        // 点会落进正在移动的舱/列表。落定复位在
        // finishSettle（animator 已清零后按 offset
        // 终值重断言）；跟手拖动期 animator 恒为 nil
        // （接管时先停 animator），本条不改变拖动态
        // 语义（offset 本身即呈现事实）
        let contentInteractive = newOffset <= 0 && animator == nil
        if lastContentInteraction != contentInteractive {
            lastContentInteraction = contentInteractive
            contentHost.view.isUserInteractionEnabled = contentInteractive
        }
        let edgeHidden = semanticPresented || newOffset > 0
        if lastEdgeHidden != edgeHidden {
            lastEdgeHidden = edgeHidden
            edgeView.isHidden = edgeHidden
        }
        // 台账 147：只有确有延迟导航待办时才回写进度
        // ——旧实现拖动逐帧无条件回写，Router 的
        // @Observable 属性每帧变更、观察方整棵树重
        // 渲染，侧滑跟手卡顿的定因；无待办时进度无
        // 人消费，一律不回写
        if animator == nil, hasPendingNavigation?() == true {
            onDrawerProgress?(progress)
        }
    }

    // 只在点会话后关闭抽屉的短窗口内采样，待办交付后立即停止。
    private var navigationDisplayLink: CADisplayLink?

    private func startProgressSampling() {
        stopProgressSampling()
        guard !animatorHeadingOpen, hasPendingNavigation?() == true else { return }
        let link = CADisplayLink(target: self, selector: #selector(sampleClosingDrawer))
        navigationDisplayLink = link
        link.add(to: .main, forMode: .common)
    }

    @objc private func sampleClosingDrawer() {
        guard hasPendingNavigation?() == true else {
            stopProgressSampling()
            return
        }
        guard let layer = foreground.layer.presentation(), travel > 0 else { return }
        let progress = DrawerMotion.progress(offset: layer.affineTransform().tx, travel: travel)
        onDrawerProgress?(progress)
        if hasPendingNavigation?() != true { stopProgressSampling() }
    }

    private func stopProgressSampling() {
        navigationDisplayLink?.invalidate()
        navigationDisplayLink = nil
    }

    // MARK: - 开合

    /// 开合统一走口：语义先行回写、动画随后；打开必
    /// 先收键盘（旧纪律）；Reduce Motion/无宽时瞬时
    func setDrawer(
        _ open: Bool, animated: Bool, velocityX: CGFloat = 0
    ) {
        // 2026-12-06 交互层重写：收键盘只发生在真正开
        // 抽屉这一拍（拖动全程不动键盘），安全区不
        // 在开合口反复写——落定统一切换
        if open {
            resignKeyboard()
            if drawerRootRebuildCount == 0, travel > 0 {
                rebuildDrawerRoot()
            }
        }
        if semanticPresented != open {
            if animated { Haptics.impact(.light) }
            semanticPresented = open
            onPresentedChange?(open)
        }
        stripPan.isEnabled = open
        stripTap.isEnabled = open
        drawerClosePan.isEnabled = open
        edgePan.isEnabled = !open
        let target = open ? travel : 0
        stopAnimatorCapturingPresentation()
        guard animated, !reduceMotion, travel > 0, abs(target - offset) > 0.01 else {
            applyOffset(target)
            finishSettle(open: open)
            return
        }
        // 2026-12-06 大厂标准重做：单条系统弹簧动画。
        // 旧实现用 30 个关键帧逐帧调 applyOffset（每帧
        // 重写 transform／alpha／圆角／阴影路径＋阴影
        // 逐帧重栅格），主线程节拍一乱就掉帧。现在只在
        // 动画块里写一次目标值，由渲染进程插值
        // （UIViewPropertyAnimator＋阻尼比，与 iOS 原生
        // 抽屉同档）；拖动松手与点按同一曲线。
        // 位移距离短时按比例缩短时长，快甩不拖沓
        let distance = abs(target - offset)
        let progressFraction = travel > 0 ? distance / travel : 1
        let baseDuration: Double = 0.34
        let duration = max(0.18, baseDuration * Double(
            min(1, 0.55 + 0.45 * progressFraction)
        ))
        let animator = UIViewPropertyAnimator(
            duration: duration, dampingRatio: 0.92
        )
        animator.addAnimations { [weak self] in
            self?.applyOffset(target)
        }
        animator.addCompletion { [weak self] position in
            guard let self else { return }
            if position == .end {
                self.animator = nil
                self.finishSettle(open: open)
            }
        }
        self.animator = animator
        animatorHeadingOpen = open
        startProgressSampling()
        animator.startAnimation()
    }

    private func finishSettle(open: Bool) {
        stopProgressSampling()
#if DEBUG
        stopDragFrameProbe()
#endif
        // §318：安全区只在这一处切换——开态 .all 让
        // 抽屉内搜索聚焦时仍能避让键盘，关态锁回
        // [.container]（全程唯一写点，开合途中零写）
        drawerHost.safeAreaRegions = open ? .all : [.container]
        // 进度回写同样只在确有延迟导航时发生
        if hasPendingNavigation?() == true {
            onDrawerProgress?(
                DrawerMotion.progress(offset: offset, travel: travel)
            )
        }
        // §186.8：归位落定的交互复位——动画路径下
        // applyOffset 因 animator 在途恒置关闭，落定
        // （完成回调已先清 animator／瞬时路径本就无
        // animator）在此按 offset 终值放行；开态终值
        // >0、恒保持关闭
        let interactive = offset <= 0
        if lastContentInteraction != interactive {
            lastContentInteraction = interactive
            contentHost.view.isUserInteractionEnabled = interactive
        }
        syncAccessibility(open: open)
        // §365 D2：落定事实回写（桥接 Router 的开落
        // 定计数；DrawerView 的打开刷新自此只在此触
        // 发、退出动画窗）
        onDrawerSettled?(open)
    }

    /// VoiceOver 树切换：开态只留抽屉、关态只留内容；
    /// 焦点引导发 screenChanged（开→抽屉面、关→内容
    /// 面近似回触发侧，精确落点真机验）
    private var accessibleDrawerOpen: Bool?

    private func syncAccessibility(open: Bool) {
        let announce = accessibleDrawerOpen.map { $0 != open } ?? false
        accessibleDrawerOpen = open
        drawerHost.view.accessibilityElementsHidden = !open
        contentHost.view.accessibilityElementsHidden = open
        guard announce, UIAccessibility.isVoiceOverRunning else { return }
        UIAccessibility.post(
            notification: .screenChanged,
            argument: open ? drawerHost.view : contentHost.view
        )
    }

    private func resignKeyboard() {
        view.endEditing(true)
    }

    /// 动画中再拖/再令：停 animator 并把 presentation
    /// 层的当前 tx 收回事实源——接管无跳变帧（S7 桥
    /// 接在 UIKit 侧的等价落法）
    private func stopAnimatorCapturingPresentation() {
        guard let animator, animator.isRunning else {
            self.animator = nil
            return
        }
        let interruptedClose = !animatorHeadingOpen
        animator.pauseAnimation()
        if let presentation = foreground.layer.presentation() {
            offset = presentation.transform.m41
        }
        animator.stopAnimation(false)
        animator.finishAnimation(at: .current)
        self.animator = nil
        stopProgressSampling()
        if interruptedClose {
            onDrawerCloseInterrupted?()
        }
        applyOffset(offset)
    }

    // MARK: - 拖动帧率探针（仅 DEBUG）

#if DEBUG
    private var dragFrameMeter: DragFrameMeter?

    /// 拖动期逐刷新采样帧间隔：主线程卡顿会让
    /// CADisplayLink 整拍跳过，下一次回调的 timestamp
    /// 差值就是真实帧耗时。日志走 stderr（不缓冲），
    /// 真机侧 `devicectl --console` 可直读
    private func startDragFrameProbe() {
        stopDragFrameProbe()
        let meter = DragFrameMeter()
        let link = CADisplayLink(
            target: meter, selector: #selector(DragFrameMeter.tick(_:))
        )
        link.add(to: .main, forMode: .common)
        meter.link = link
        dragFrameMeter = meter
        dragLog("drag begin")
    }

    private func stopDragFrameProbe() {
        guard let meter = dragFrameMeter else { return }
        dragFrameMeter = nil
        meter.link?.invalidate()
        meter.link = nil
        guard meter.frames > 0 else { return }
        let average = meter.total / Double(meter.frames)
        dragLog(String(
            format: "drag end frames=%d hitches=%d maxGap=%.1fms avg=%.1fms",
            meter.frames, meter.hitches, meter.maxGap, average
        ))
    }
#endif

    // MARK: - 手势

    @objc private func handleStripTap() {
        setDrawer(false, animated: true)
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        let translation = recognizer.translation(in: view)
        switch recognizer.state {
        case .began:
            isDragging = true
            stopAnimatorCapturingPresentation()
            dragStartOffset = offset
            dragLockTranslation = nil
#if DEBUG
            startDragFrameProbe()
#endif
            // 2026-12-06 交互层重写：手势起手不碰任何宿
            // 主属性——safeAreaRegions 一赋值就触发整棵
            // 侧栏 SwiftUI 重排、resignKeyboard 连带整
            // 窗布局，两者叠在起手那一拍就是真机 85ms
            // 卡顿（日志实证）。安全区只在落定切换，
            // 键盘只在真正开抽屉那一拍收
            if recognizer === edgePan,
               drawerRootRebuildCount == 0, travel > 0 {
                rebuildDrawerRoot()
            }
        case .changed:
            if dragLockTranslation == nil {
                let dx = translation.x
                let dy = translation.y
                let opening = recognizer === edgePan
                let forward = opening ? dx : -dx
                guard abs(dy) <= (opening ? 10 : 12), forward >= -(opening ? 10 : 12) else {
                    recognizer.state = .cancelled
                    return
                }
                guard forward >= (opening ? 10 : 8) else { return }
                dragLockTranslation = dx
            }
            // 扣掉方向锁段再跟随：旧口径锁定后一次性
            // 把锁定期已走过的 10pt 补进位移，起手处
            // 面板会「跳一下」再跟手——大厂同式是从
            // 锁定点零起步，1:1 跟手
            let followed = translation.x - (dragLockTranslation ?? 0)
            let target = min(travel, max(0, dragStartOffset + followed))
            applyOffset(target)
        case .ended:
            isDragging = false
            let velocity = recognizer.velocity(in: view)
            let opens: Bool
            if dragLockTranslation != nil {
                opens = (offset + velocity.x / 6) / max(1, travel) > (semanticPresented ? 0.55 : 0.45)
            } else {
                opens = semanticPresented
            }
            dragLockTranslation = nil
            setDrawer(opens, animated: true, velocityX: velocity.x)
        case .cancelled, .failed:
            isDragging = false
            dragLockTranslation = nil
            setDrawer(semanticPresented, animated: true)
        default:
            break
        }
    }

    /// 场景门（§323，学 Simplenote shouldBegin 的
    /// C/D/F 三道场合门）：只管左缘开手势——任一侧
    /// 列表 dragging 中（C）、内容导航栈深层（D、
    /// 左缘是系统返回手势领地，与既有 require-
    /// failure 让行互为双保险）、任一侧编辑态（F）
    /// 时不开抽屉。判定走 DrawerMotion.allowsOpen-
    /// Gesture 纯谓词；事实采集＝宿主层级扫描（尽力
    /// 而为：未见对应结构按无阻碍计、深度恒 1，不
    /// 因采集不到而误锁正常开合——四场景终验归真
    /// 机手测）。窄条关手势不设门（关抽屉不许被场
    /// 合挡住）
    func gestureRecognizerShouldBegin(
        _ recognizer: UIGestureRecognizer
    ) -> Bool {
        if recognizer === drawerClosePan,
           let pan = recognizer as? UIPanGestureRecognizer {
            // 2026-12-06：只认方向、不认速度阈值——旧
            // 口径要 v.x ＜ −20 才起手，慢拖左滑整段不
            // 响应（用户报「侧滑不灵」）；方向交给开始的
            // 位移与速度共同判定，横向左移即接管，纵向
            // 滚动让行抽屉列表
            let v = pan.velocity(in: view)
            let t = pan.translation(in: view)
            let dx = abs(t.x) > 0 ? t.x : v.x
            let dy = abs(t.y) > 0 ? t.y : v.y
            return dx <= 0 && abs(dx) > abs(dy)
        }
        guard recognizer === edgePan else { return true }
        return DrawerMotion.allowsOpenGesture(scene: currentGestureScene())
    }

    /// 场景事实采集（§323）：两宿主层级递归扫描——
    /// UIScrollView.isDragging（SwiftUI List/Scroll-
    /// View 的 UIKit 底座同源）、UINavigationCont-
    /// roller 栈深（取层级内最大值）、UITableView.
    /// isEditing（SwiftUI List 编辑态的底座同源）
    private func currentGestureScene() -> DrawerMotion.GestureScene {
        // 左缘开手势只在关态触发：此刻抽屉整幅被前景
        // 盖住，不可能有列表在拖/在编辑，抽屉侧不再
        // 扫树（真机侧滑起手卡顿的第二个定因——手势
        // shouldBegin 里同步递归两棵宿主树）
        DrawerMotion.GestureScene(
            contentListDragging: Self.hierarchyHasDraggingScrollView(
                contentHost.view),
            drawerListDragging: false,
            contentNavigationDepth: Self.controllerMaxNavigationDepth(
                contentHost),
            isEditing: Self.hierarchyHasEditingList(contentHost.view)
        )
    }

    /// 沿 UIViewController 子控制器树采集最大导航栈深（O(控制器数)，避免遍历数千个 UIView）
    private static func controllerMaxNavigationDepth(_ controller: UIViewController) -> Int {
        var depth = 1
        if let navigation = controller as? UINavigationController {
            depth = max(depth, navigation.viewControllers.count)
        }
        for child in controller.children {
            depth = max(depth, controllerMaxNavigationDepth(child))
        }
        if let presented = controller.presentedViewController {
            depth = max(depth, controllerMaxNavigationDepth(presented))
        }
        return depth
    }

    /// 层级内任一滚动视图正在拖动（门 C 的采集半）
    static func hierarchyHasDraggingScrollView(_ root: UIView) -> Bool {
        if let scrollView = root as? UIScrollView, scrollView.isDragging {
            return true
        }
        if root is UICollectionViewCell || root is UITableViewCell {
            return false
        }
        return root.subviews.contains {
            hierarchyHasDraggingScrollView($0)
        }
    }

    /// 层级内导航栈最大深度（门 D 的采集半；保留静态视图遍历接口供单测使用，单步 O(1) 检查直接宿主控制器）
    static func hierarchyMaxNavigationDepth(_ root: UIView) -> Int {
        var depth = 1
        if let navigation = root.next as? UINavigationController {
            depth = max(depth, navigation.viewControllers.count)
        }
        for subview in root.subviews {
            depth = max(depth, hierarchyMaxNavigationDepth(subview))
        }
        return depth
    }

    /// 层级内任一列表处于编辑态（门 F 的采集半）
    static func hierarchyHasEditingList(_ root: UIView) -> Bool {
        if let table = root as? UITableView, table.isEditing {
            return true
        }
        if root is UICollectionViewCell || root is UITableViewCell {
            return false
        }
        return root.subviews.contains {
            hierarchyHasEditingList($0)
        }
    }

    /// 手势仲裁：左缘手势须等系统边缘返回手势先失
    /// 败（二级页返回优先）；窄条手势与点按同属前景
    /// 时点按须等拖拽失败（拖动不误触发点按关）
    func gestureRecognizer(
        _ recognizer: UIGestureRecognizer,
        shouldRequireFailureOf other: UIGestureRecognizer
    ) -> Bool {
        if recognizer === edgePan {
            return other is UIScreenEdgePanGestureRecognizer
        }
        if recognizer === stripTap {
            return other === stripPan
        }
        return false
    }

    /// 前景手势只在开态启用（stripPan/stripTap 的
    /// isEnabled 随语义切换）；左缘手势与内容滚动的
    /// 并行关系走系统默认（不声明 simultaneously，
    /// 保方向锁定语义）
    func gestureRecognizer(
        _ recognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        false
    }
}

#if DEBUG
/// 拖动期帧间隔探针：CADisplayLink 每刷新回调一次，
/// 主线程卡顿会整拍跳过——相邻回调 timestamp 差值
/// 即真实帧间隔。只在 Debug 构建存在，Release 零成本。
final class DragFrameMeter: NSObject {
    var link: CADisplayLink?
    var frames = 0
    var hitches = 0
    var maxGap: Double = 0
    var total: Double = 0
    private var lastTimestamp: CFTimeInterval = 0

    @objc func tick(_ link: CADisplayLink) {
        guard lastTimestamp > 0 else {
            lastTimestamp = link.timestamp
            return
        }
        let gap = link.timestamp - lastTimestamp
        lastTimestamp = link.timestamp
        let expected = max(link.targetTimestamp - link.timestamp, 0.001)
        let milliseconds = gap * 1000
        frames += 1
        total += milliseconds
        maxGap = max(maxGap, milliseconds)
        if gap > expected * 1.5 {
            hitches += 1
            dragLog(String(
                format: "hitch gap=%.1fms expected=%.1fms",
                milliseconds, expected * 1000
            ))
        }
    }
}

/// stderr 不缓冲，`devicectl --console` 可实时读到
func dragLog(_ message: String) {
    FileHandle.standardError.write(
        Data("[drawer-frame] \(message)\n".utf8)
    )
}
#endif
