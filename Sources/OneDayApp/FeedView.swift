import NukeUI
import OneDayCore
import OneDayDesign
import SwiftData
import SwiftUI

/// 动态格（P3，0.35.0；0.38.0 换代）：形态按设计档
/// 第三章向 Muse 动态页收——帖子扁平排版（kind
/// 瓷砖＋标题＋正文摘＋真图缩略＋refs 蓝字内链＋相
/// 对时间）、单条时间流（§177 撤日期分组：无「今
/// 天/昨天」小节、纯发布时间序，与 Muse 一致）。
/// 紧凑化（§126，用户 2026-11-11 13:24/13:37 拍
/// 板）：顶部简报胶囊行整行删除（§117 胶囊口径作
/// 废），简报设置只归工具栏滑杆钮；一切未读提醒面
/// 撤下（底栏角标/行内蓝点/动作行未读文字，§104/
/// §117 未读口径作废）——已读回写与 readAt 保留为
/// 静默账本，只停提醒面、不停账本；搜索改工具栏
/// 点开式（.toolbar 落点，不再常驻一行）；列表顶
/// 距改条件化（见 topMargin）。
/// §486（2026-11-24，三页审计全抄）：页头安排再
/// 换代——§126 的「简报胶囊行删除＋工具栏点开搜
/// 索」口径就此作废：页内自持页头簇（身份簇＋34
/// 大标题＋标题下字段槽），字段槽静止态＝简报胶
/// 囊（胶囊行以此形态回归，与 §126 删的旧行不同
/// 件）、滚过阈值后＝搜索字段顶替【推定待真机帧
/// 翻案】；链接改 OG 式预览卡、链接出处图不再整
/// 幅渲染。细则见 DESIGN §486 与 feedPageHead。§177：帖面不单独设
/// 色——根 List 与点子页同口径隐藏系统滚动底、透
/// 出页面底 pageBG，帖行同色（此前本页根 List 没
/// 隐藏系统滚动底，列表区被系统默认底罩住、与页
/// 底 #FCFCFC 两色；同为 List 形态的点子页早有此
/// 口径，本页此前独缺）。
/// 数据口径：双生产者在桥端（段一确定性汇编＋段二
/// 简报驱动的调研五步链），App 只读＋已读回写；已
/// 读以服务端 readAt 为真源。简报两层在编辑器里分
/// 开存分开改（兴趣层用户原话、执行层 AI 整理）。
/// 空态二分如实（从未产出/今日无素材），不许假帖
/// 填充。refs 点达对象详情走本栈复用各详情页。
struct FeedView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var store: FeedStore { appState.sessionScope.feedStore }
    /// refs 点达与标题解析的数据源（与点子/目标格同
    /// 一套 Store）：台账 199 改走 AppState 共享单例
    /// （§259 先例补齐），与点子格／目标格／目标详
    /// 情同一份，不再自持实例
    private var ideasStore: IdeasStore {
        appState.sharedIdeasStore()
    }
    private var goalsStore: GoalsStore {
        appState.sharedGoalsStore()
    }
    /// §259 三店合一：任务/监测两店走 AppState 共享
    /// 单例，与枢纽/目标/点子各面同一份，不再私建
    private var kanban: KanbanStore {
        appState.sharedKanbanStore()
    }
    private var monitorsStore: MonitorsStore {
        appState.sharedMonitorsStore()
    }
    @State private var path = NavigationPath()
    /// 318 横扫：动态栈防重入队。NavigationPath 塞重复值同样是未定义
    /// 行为（连续点同一帖/同一引用时第二下会再塞一个）；NavigationPath
    /// 不可按元素比对，改用 0.6s 窗口防抖：同一路由 0.6s 内第二下直接
    /// 拦，合法往返（返回再点至少 1s 后）不受影响。
    @State private var lastFeedAppend: (route: Route, at: Date)?
    @State private var imageViewerSession: ImageViewerSession?
    /// 单图快看（Stringers B32 变形查看器）：单张照片走它，多张仍走图库会话
    @State private var imageZoomItem: ImageZoomItem?
    /// 快看变形进度（0→1）：根内容据此同步模糊＋后退
    @State private var imageZoomProgress: CGFloat = 0

    /// 单张照片快看：取到图开变形查看器，取不到回落图库。
    private func openSingleImage(_ item: ChatImageViewerItem) {
        Task {
            if let image = await ImageZoomResolver.resolve(item: item, appState: appState) {
                await MainActor.run {
                    imageZoomItem = ImageZoomItem(
                        image: image, sourceRect: nil,
                        accessibilityLabel: ImageZoomResolver.label(for: item)
                    )
                }
            } else {
                await MainActor.run {
                    imageViewerSession = ImageViewerSession(items: [item], initialIndex: 0)
                }
            }
        }
    }
    /// 简报编辑器（0.38.0 两层制）呈现
    @State private var briefEditorShown = false
    /// 页头身份簇开中枢（§486：簇自聊天页同件接入
    /// 本页，落点与聊天页同为本栈推 AgentHubView）
    @State private var showHub = false
    /// 页头字段槽切换态（§498）：列表内容偏移驱动
    /// （onScrollGeometryChange）——过阈值字段槽由简
    /// 报胶囊换搜索入口；共同簇与大标题行恒常驻（§
    /// 486.4 的整簇收起已废止，本状态不再触碰簇）
    @State private var fieldSlotSwapped = false

    /// 字段槽切换阈值（§486.2 翻案单点之一）：内容
    /// 上滚超此值字段槽换搜索形态（§498：只动字段
    /// 槽，不再收簇）
    private static let collapseThreshold: CGFloat = 24
    /// 搜索（0.47.0 §117；§126 改点开式；§486 改
    /// 页头字段槽）：激活态由标题下字段槽的搜索行
    /// 承载（FileSearchField 单源件），不再走 .sea-
    /// rchable 工具栏落点；按标题＋正文过滤当前已
    /// 载帖，收起即清过滤态（见 body 的 onChange）
    @State private var searchText = ""
    @State private var isSearching = false
    /// 「关于」展开节当前展开的帖 id（§453：动作
    /// 行 ⓘ 原地 toggle，一次至多一帖展开）
    @State private var expandedAboutID: String?
    /// §208 原帖回跳挂起中的帖 id：回跳请求已消费、
    /// 帖名单未就绪时先挂起，posts 到达后再判（见
    /// resolveFeedOpen）
    @State private var pendingFeedOpenPostID: String?
    /// §208 回跳查无此帖的诚实提示（帖已过期/删除；
    /// 引用块里的快照仍可读，提示只管原帖不在）
    @State private var feedPostGoneNotice = false
    /// 胶囊底部液态水滴下拉刷新控制器（work/pull-refresh-fix；
    /// 与聊天页已摘的挂载同口径）
    @StateObject private var capsuleDripController = CapsuleDripController()
    /// 动态列表滚动视图句柄（标题块里的登记锚喂入，供水滴控制器读越界量）
    @State private var listScrollHandle = ChatListScrollViewHandle()
    /// 顶簇（ContentPageHeader 身份胶囊）底缘 Y（页坐标系，实测回写）
    @State private var topHeaderBottomY: CGFloat = 0
    /// 2026-12-06 动态删除：非种子帖动作行删除钮的
    /// 二次确认待决帖（种子帖走既有 deleteSeed）
    @State private var deletePostCandidate: BridgeFeedPost?

    /// 页顶浮层的实测重叠高度（§126）：顶距改条件
    /// 化——§122 的无条件 64pt（spacingXXL＋spacingM）
    /// 在浮层不在场时照收、压出搜索框下约 80pt 死空
    /// （调研量测实证），本包废止。现行壳层没有覆盖
    /// 本页的浮层（全仓核查：任务进展胶囊只在聊天页
    /// safeAreaBar 内，本页工具栏由导航栏安全区托
    /// 管），故本值恒为 nil、顶距恒 0；壳层将来在本
    /// 页上方挂浮层时，把其实测高度写进此处，顶距
    /// 即按 FeedBoard.topClearance 政策（重叠高＋
    /// spacingS）生效。不许再回到无条件写死
    @State private var topOverlayHeight: CGFloat?

    /// §415：派生快照指纹缓存（visiblePosts 收口，
    /// 照资源库 LibrarySnapshotCache 模板）
    @State private var snapshotCache = FeedSnapshotCache()
    @State private var pendingReadPosts: [String: BridgeFeedPost] = [:]
    @State private var readDebounceTask: Task<Void, Never>?

    /// 列表顶部边距（§126）：政策收口在 Core
    /// FeedBoard.topClearance——无重叠恒 0，真重叠
    /// ＝实测重叠高度＋spacingS
    private var topMargin: CGFloat {
        FeedBoard.topClearance(
            overlayHeight: topOverlayHeight,
            gap: OneDayMetrics.spacingS
        )
    }

    enum Route: Hashable {
        case post(String)
        case ref(BridgeFeedRef)
    }

    var body: some View {
        // §415：派生快照一趟算齐下传（旧 visiblePosts
        // 计算属性＋readyContent 内 sorted 每趟重排
        // 已退役，派生收口 FeedListSnapshot）
        let snapshot = snapshotCache.snapshot(
            posts: store.posts, searchText: searchText,
            isSearching: isSearching
        )
        return NavigationStack(path: $path) {
            feedRootStack(snapshot)
        }
        .fullscreenPopBridge()
        .blur(radius: 14 * imageZoomProgress)
        .scaleEffect(1 - 0.07 * imageZoomProgress)
        .overlay {
            if let item = imageZoomItem {
                ImageZoomViewer(
                    image: item.image,
                    sourceRect: item.sourceRect,
                    imageLabel: item.accessibilityLabel,
                    closeLabel: L10n.string("关闭"),
                    zoomHint: L10n.string("双击放大，再次双击还原"),
                    progressBinding: $imageZoomProgress,
                    onDismiss: { imageZoomItem = nil }
                )
            }
        }
        .fullScreenCover(item: $imageViewerSession) { session in
            ImageViewerView(items: session.items, initialIndex: session.initialIndex)
        }
        .topAnchoredPanel(isPresented: $briefEditorShown) { size in
            FeedBriefEditorView(
                store: store,
                screenHeight: size.height,
                onClose: { briefEditorShown = false }
            )
        }
        .onDisappear {
            flushPendingReads()
        }
    }

    /// 动态页根栈：自 body 抽出——整段单表达式令类型检查器超时
    /// （315 构建实证），拆段各自求解；内容与修饰顺序逐字不变
    private func feedRootStackBase(_ snapshot: FeedListSnapshot, dripActive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if store.loadState != .ready {
                Text("动态")
                    .font(.ivoryPageTitle)
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, OneDayMetrics.pageGutter)
                    .padding(.vertical, OneDayMetrics.spacingS)
            }
            loadStateContent(snapshot)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaBar(edge: .top, spacing: 0) { feedTopBar(dripActive: dripActive) }
        .coordinateSpace(name: "feedPage")
        .overlay(alignment: .topLeading) {
            // 胶囊底部液态水滴下拉刷新（与聊天页已摘的挂载同口径，
            // 只留点子/动态页）：挂在页根，顶簇画在其上，水滴颈部
            // 藏进胶囊底缘之后；不接命中。
            CapsuleDripOverlay(
                controller: capsuleDripController,
                capsuleBottomY: topHeaderBottomY,
                scrollHandle: listScrollHandle,
                onRefresh: { await capsuleRefresh() }
            )
        }
        .background {
            ZStack(alignment: .bottom) {
                IvoryTideColors.paper
                    .ignoresSafeArea()
                TideBackgroundView(state: .idle, heightFraction: 0.16)
            }
            .ignoresSafeArea()
        }
        // §486：页头整簇改页内自持（ContentPage-
        // Header＋大标题＋字段槽，见 feedPageHead），
        // 系统导航栏在本页根隐藏——推入的详情页
        // 各自声明栏可见性（与文件页同式）；§126
        // 的工具栏滑杆钮与 .searchable 工具栏落点
        // 随之退役（滑杆进页头簇、搜索进字段槽）
        .toolbar(.hidden, for: .navigationBar)
    }

    /// 动态页顶栏（safeAreaBar 内）：自 feedRootStack 抽出——
    /// 整链单表达式令类型检查器超时，拆段各自求解。
    private func feedTopBar(dripActive: Bool) -> some View {
        VStack(spacing: 0) {
            feedTopHeader
            ContentRefreshNotice(feedback: store.refreshFeedback, onRetry: { store.startPullRefresh(appState: appState) }, suppressInProgress: dripActive)
        }
    }

    /// 动态页根栈后半：事件与弹窗修饰——与 feedRootStackBase
    /// 拆段（315 chatScaffold 拆分同式），各段独自求解。
    private func feedRootStack(_ snapshot: FeedListSnapshot) -> some View {
        let dripActive = capsuleDripController.isActive
        return feedRootStackBase(snapshot, dripActive: dripActive)
        .onChange(of: isSearching) { _, searching in
            if !searching {
                searchText = ""
            }
        }
        // §208：聊天里点动态引用块的原帖回跳——请
        // 求在此消费（清零先行防重入），落点判定走
        // resolveFeedOpen（在名单直达详情、名单就
        // 绪而查无给诚实提示、未就绪挂起等名单）
        .onChange(of: appState.router.feedOpenPostRequest) { _, id in
            if let id {
                appState.router.feedOpenPostRequest = nil
                pendingFeedOpenPostID = id
                resolveFeedOpen()
            }
        }
        .onChange(of: store.posts) { _, _ in
            resolveFeedOpen()
        }
        .alert(
            "这篇动态已不在了",
            isPresented: $feedPostGoneNotice
        ) {
            Button("好", role: .cancel) {}
        }
        // 2026-12-06 动态删除二次确认：只删这篇
        // 动态本身；已转成的讨论不受影响；不可逆
        // 才写「无法撤销」（见 ConfirmAction 规矩）
        .confirmAlert(
            isPresented: Binding(
                get: { deletePostCandidate != nil },
                set: { if !$0 { deletePostCandidate = nil } }
            ),
            title: L10n.string("删除这篇动态？"),
            message: L10n.string("只删这篇动态；已经转成的讨论不受影响。此操作无法撤销。"),
            actionTitle: L10n.string("删除")
        ) {
            if let post = deletePostCandidate {
                // 触感矩阵：删除确认落锤＝impact heavy
                //（与点子删除同式）
                Haptics.impact(.heavy)
                Task {
                    await store.deletePost(
                        appState: appState, post: post
                    )
                }
            }
        }
        // §233：点赞乐观翻心被后台否掉的轻提醒
        // （心已恢复原状，这里只告知一声；此通道
        // 只装点赞失败，删除失败走下面的 deleteNotice）
        .alert(
            "点赞没成功，请稍后再试。",
            isPresented: Binding(
                get: { store.likeNotice != nil },
                set: { if !$0 { store.clearLikeNotice() } }
            )
        ) {
            Button("好", role: .cancel) {
                store.clearLikeNotice()
            }
        }
        // 2026-12-06 删除失败轻提醒：与点赞通道分开
        // ——删失败只报删除失败，不许再顶「点赞没成功」
        .alert(
            "删除没成功，请稍后再试。",
            isPresented: Binding(
                get: { store.deleteNotice != nil },
                set: { if !$0 { store.clearDeleteNotice() } }
            )
        ) {
            Button("好", role: .cancel) {
                store.clearDeleteNotice()
            }
        }
        .task {
            async let feedTask: Void = loadIfNeeded()
            async let proactiveTask: Void = ProactiveAutomationStore.shared.refreshIfNeeded(appState: appState)
            _ = await (feedTask, proactiveTask)
        }
        .onChange(of: store.posts.count) { oldCount, newCount in
            if newCount > oldCount {
                ProactiveAutomationStore.shared.markGenerationCompleted(for: .feed)
            }
        }
        .onChange(of: appState.serverTruthGeneration) { _, _ in
            store.discardLocalProjection()
            Task { await store.load(appState: appState) }
        }
        .navigationDestination(for: Route.self) { route in
            routeDestination(route)
        }
    }


    /// 强制重拉（下拉刷新/错误态重试专用）：只拉本
    /// 面——跨面联动已拆（§367.5）：点子/目标/看板/
    /// 监测各面按自己的触发自治，refs 标题解析改读
    /// 各店已载数据、缺数降级类别文案（既有口径）
    private func reload() async {
        await store.load(appState: appState)
    }

    /// 下拉刷新（267）：先请服务端起一轮新调研，
    /// 再重拉本面——定时轮之外的人手动刷新口
    private func pullRefresh() async {
        store.startPullRefresh(appState: appState)
    }

    /// 胶囊水滴刷新（与四处原生 .refreshable 同口径）：
    /// 生成中空态只重拉（不另起一轮生成）；其余态走
    /// startPullRefresh，并等本轮落点再收指示（店侧
    /// 生成上限 30 秒＋重拉，指示最长约 30 秒必消失）。
    private func capsuleRefresh() async {
        if store.posts.isEmpty,
           ProactiveAutomationStore.shared.isGenerating(.feed),
           store.refreshFeedback.phase == nil {
            await reload()
        } else {
            await pullRefresh()
            await store.refreshFeedback.waitUntilSettled()
        }
    }

    /// 读触发入口（.task）：过新鲜度门，TTL 内零请求
    private func loadIfNeeded() async {
        await store.loadIfNeeded(appState: appState)
    }

    // MARK: - 页头（§486）

    /// 顶部固定身份簇：只固定圆钮、头像与身份胶囊，
    /// 大标题与简报/搜索槽随列表上下滑动
    private var feedTopHeader: some View {
        ContentPageHeader(showHub: $showHub) {
            PageHeaderCircleButton(
                symbol: "slider.horizontal.3",
                label: "编辑简报"
            ) {
                briefEditorShown = true
            }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.frame(in: .named("feedPage")).maxY
        } action: { _, newValue in
            // 布局拍内同步写状态会撞警告，下一拍写、变化 >0.5 才写（顶栏宿主同纪律）
            DispatchQueue.main.async {
                if abs(topHeaderBottomY - newValue) > 0.5 {
                    topHeaderBottomY = newValue
                }
            }
        }
    }

    /// 随列表滑动的大标题与字段槽
    private var feedScrollTitleBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("动态")
                .font(.pageTitle)
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, OneDayMetrics.pageGutter)
                .padding(.top, OneDayMetrics.spacingS)
            fieldSlot
                .padding(.horizontal, OneDayMetrics.pageGutter)
                .padding(.top, OneDayMetrics.spacingM)
                .padding(.bottom, OneDayMetrics.spacingM)
        }
        // 滚动视图登记锚：四分支（生成中空态／种子态／
        // 空态／列表）都以本块为首行／首子，锚坐内容里
        // 沿祖先链把列表本体登记进句柄，供水滴控制器读越界量。
        .background(
            ScrollViewAnchorRegistration(handle: listScrollHandle)
                .frame(width: 0, height: 0)
        )
        .id("feed-top")
    }

    /// 字段槽切换判定：过阈值换搜索入口、回阈值内
    /// 还简报胶囊（状态不变不重写，免无谓重绘）
    private func updateFieldSlot(_ offset: CGFloat) {
        let swapped = offset > Self.collapseThreshold
        if swapped != fieldSlotSwapped {
            fieldSlotSwapped = swapped
        }
    }

    /// 标题下字段槽的形态（§486.2【推定待真机帧翻
    /// 案】）：静止态＝简报胶囊首行、滚过阈值＝搜索
    /// 字段顶替、搜索激活中＝真搜索行。依据＝审计
    /// §1.3 槽位推定（静止帧见简报胶囊、滚动帧同位
    /// 见搜索字段）；翻案时只改本判定与 collapse-
    /// Threshold，两形态件本体不动。§498：本切换是
    /// 全 App 唯一保留的滚动形态变化——整行交互件
    /// 互换、非收起（簇与标题不动、编辑简报另有滑
    /// 杆钮常驻入口）
    private enum FieldMode {
        case brief
        case searchEntry
        case searching
    }

    private var fieldMode: FieldMode {
        if isSearching { return .searching }
        return fieldSlotSwapped ? .searchEntry : .brief
    }

    @ViewBuilder
    private var fieldSlot: some View {
        switch fieldMode {
        case .searching:
            // 真搜索行：内嵌搜索件单源 FileSearchField
            // （第 88 条对账）＋取消，与资源库页同式；
            // 过滤仍走既有快照（searchText/isSearching）
            HStack(spacing: OneDayMetrics.spacingS) {
                FileSearchField(
                    query: $searchText,
                    placeholder: "搜索动态",
                    autoFocus: true
                )
                Button("取消") {
                    isSearching = false
                }
                .font(.body)
                .foregroundStyle(Palette.primary)
                .buttonStyle(.odPressable)
            }
        case .searchEntry:
            // 滚动帧的搜索字段形态：浅灰填充、高 44、
            // 大圆角、占位「搜索动态」——点按进真搜索行
            Button {
                isSearching = true
            } label: {
                HStack(spacing: OneDayMetrics.spacingS) {
                    Image(systemName: "magnifyingglass")
                        .font(.subheadline)
                    Text("搜索动态")
                    Spacer(minLength: 0)
                }
                .font(.body)
                .foregroundStyle(Palette.inkSecondary)
                .padding(.horizontal, OneDayMetrics.spacingM)
                .frame(height: 44)
                .background(
                    Palette.fieldFill,
                    in: Capsule()
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.odPressable)
            .accessibilityLabel("搜索动态")
        case .brief:
            // 简报胶囊（静止帧形态）：当前生效简报首
            // 行单行省略；点按开简报编辑器（与滑杆钮
            // 同落点）。简报未载/为空显引导文案（与空
            // 态同句），不假造内容。形态＝白面轻描边卡
            // （与链接卡同族），首尾各一枚弱字形把「可
            // 点开编辑」写实
            Button {
                briefEditorShown = true
            } label: {
                HStack(spacing: OneDayMetrics.spacingS) {
                    Image(systemName: "text.quote")
                        .font(.caption)
                        .foregroundStyle(Palette.primary)
                        .accessibilityHidden(true)
                    Text(briefPillText)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Palette.inkMuted)
                        .accessibilityHidden(true)
                }
                .font(.subheadline)
                .foregroundStyle(Palette.inkSecondary)
                .padding(.horizontal, OneDayMetrics.spacingM)
                .frame(height: 44)
                .background(
                    Palette.surface,
                    in: RoundedRectangle(
                        cornerRadius: OneDayMetrics.radiusCard,
                        style: .continuous
                    )
                )
                .overlay {
                    RoundedRectangle(
                        cornerRadius: OneDayMetrics.radiusCard,
                        style: .continuous
                    )
                    .strokeBorder(Palette.hairline, lineWidth: 1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.odPressable)
            .accessibilityLabel("编辑简报")
        }
    }

    /// 简报胶囊文案：生效全文（FeedBriefBoard 单源
    /// 口径，与编辑器同读）的首行
    private var briefPillText: String {
        let raw = store.briefDoc
            .map(FeedBriefBoard.effectiveText) ?? ""
        // S1：取首行前先剥 Markdown 标记——不再把偏好
        // 文件的标题行（# …）原样端上简报胶囊
        let text = FeedBriefBoard.displayText(raw)
        let firstLine = text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .first.map(String.init) ?? ""
        let trimmed = firstLine.trimmingCharacters(
            in: .whitespaces
        )
        return trimmed.isEmpty
            ? "写下你感兴趣什么，我每天替你去看" : trimmed
    }

    // MARK: - 就绪内容

    @ViewBuilder
    /// 加载态分发：自 body 抽出——整段单表达式令类型检查器超时
    /// （315 构建实证），拆段各自求解；分支与语义逐字不变
    private func loadStateContent(_ snapshot: FeedListSnapshot) -> some View {
        switch store.loadState {
        case .loading:
            ListSkeletonPlaceholder(rows: 5, showsAvatar: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, OneDayMetrics.pageGutter)
        case .notConnected(let message):
            ContentUnavailableView {
                Label("还没连上你的服务", systemImage: "link.badge.plus")
            } description: {
                Text(message)
            } actions: {
                Button("重新检查") {
                    Task { await reload() }
                }
                .buttonStyle(.bordered)
            }
        case .failed(let message):
            ContentUnavailableView {
                Label("动态没读出来，可能是网络或服务暂时没响应", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("重试") {
                    Task { await reload() }
                }
                .buttonStyle(.bordered)
            }
        case .ready:
            readyContent(snapshot)
        }
    }

    /// 路由目的地：自 body 的 navigationDestination 抽出——整段单表达式
    /// 令类型检查器超时（315 构建实证），拆段各自求解；分支与语义逐字不变
    @ViewBuilder
    private func routeDestination(_ route: Route) -> some View {
        switch route {
        case .post(let id):
            FeedPostDetailView(
                store: store, postID: id,
                refInfo: { ref in
                    // §459：事件帖来源行存亡判据
                    // 与列表同源（就绪＋解析不到
                    // 才算已删除）
                    guard let type = ref.refType
                    else { return (nil, false) }
                    let title = refResolvedTitle(ref)
                    return (
                        title,
                        refSourceReady(type)
                            && title == nil
                    )
                },
                onOpenImageGallery: {
                    imageViewerSession = $0
                }
            ) { ref in
                appendFeedRoute(.ref(ref))
            }
        case .ref(let ref):
            refDestination(ref)
        }
    }

    @ViewBuilder
    private func readyContent(
        _ snapshot: FeedListSnapshot
    ) -> some View {
        ScrollViewReader { proxy in
            readyContentBody(snapshot)
                .onChange(of: appState.tabRetapTick) { _, _ in
                    guard appState.tabRetapTarget == .feed else { return }
                    Haptics.selection()
                    if !path.isEmpty {
                        path = NavigationPath()
                    } else {
                        withAnimation(MotionTokens.resolved(MotionTokens.swap, reduceMotion: reduceMotion)) {
                            proxy.scrollTo("feed-top", anchor: .top)
                        }
                    }
                }
        }
    }

    @ViewBuilder
    private func readyContentBody(
        _ snapshot: FeedListSnapshot
    ) -> some View {
        let proactive = ProactiveAutomationStore.shared
        let isFeedGenerating = proactive.isGenerating(.feed)
        let isFeedEnabled = proactive.isEnabled(.feed)

        if store.posts.isEmpty, isFeedGenerating && store.refreshFeedback.phase == nil {
            ScrollView {
                VStack(spacing: 0) {
                    feedScrollTitleBlock
                    ProactiveGeneratingEmptyCard(
                        kind: .feed,
                        isRefreshing: store.loadState == .loading,
                        onRefresh: { Task { await reload() } },
                        onManage: {
                            appState.router.pendingSettingsRoute = .proactiveAutomation
                            appState.router.settingsSheetRequested = true
                        }
                    )
                    .padding(.top, OneDayMetrics.spacingM)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.posts.isEmpty, !store.seedPosts.isEmpty {
            List {
                Section {
                    feedScrollTitleBlock
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    ForEach(store.seedPosts) { post in
                        postRow(post)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.clear)
            .listSectionSpacing(OneDayMetrics.spacingL)
            .contentMargins(.top, topMargin, for: .scrollContent)
            .contentMargins(.bottom, OneDayMetrics.spacingL, for: .scrollContent)
            .scrollEdgeEffectStyle(.soft, for: .top)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, newValue in
                updateFieldSlot(newValue)
            }
        } else if store.posts.isEmpty {
            ScrollView {
                VStack(spacing: 0) {
                    feedScrollTitleBlock
                    VStack(spacing: OneDayMetrics.spacingL) {
                        if isFeedEnabled {
                            ODEmptyState(
                                "每日主动动态已开启",
                                systemImage: "sparkles",
                                description: "将按计划（\(proactive.scheduleSummary(for: .feed))）自动更新；也可以现在立即生成一轮。"
                            )
                        } else {
                            switch store.emptyKind {
                            case .neverProduced:
                                ODEmptyState(
                                    "还没有动态",
                                    systemImage: "newspaper",
                                    description: "在上方写下你关注的主题，或一键开启「每日主动动态」，让天天每天按时替你调研整理。"
                                )
                            case .quiet:
                                ODEmptyState(
                                    "近来没有新动态",
                                    systemImage: "moon.zzz",
                                    description: "下拉可刷新工作区最新简报，或前往偏好设置手动触发一轮生成。"
                                )
                            }
                        }
                        VStack(spacing: OneDayMetrics.spacingS) {
                            if isFeedEnabled {
                                Button {
                                    Task { await proactive.triggerNow(kind: .feed, appState: appState) }
                                } label: {
                                    Label("立即生成一轮", systemImage: "bolt.fill")
                                        .font(.callout.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.odPrimary)

                                Button {
                                    appState.router.pendingSettingsRoute = .proactiveAutomation
                                    appState.router.settingsSheetRequested = true
                                } label: {
                                    Text("管理定时计划")
                                        .font(.callout.weight(.medium))
                                        .foregroundStyle(Palette.primary)
                                        .frame(maxWidth: .infinity)
                                        .frame(minHeight: OneDayMetrics.minTapTarget)
                                }
                                .buttonStyle(.odPressable)
                            } else {
                                Button {
                                    appState.router.pendingSettingsRoute = .proactiveAutomation
                                    appState.router.settingsSheetRequested = true
                                } label: {
                                    Label("开启每日主动动态", systemImage: "sparkles")
                                        .font(.callout.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.odPrimary)

                                Button {
                                    briefEditorShown = true
                                } label: {
                                    Text("编辑我的关注主题")
                                        .font(.callout.weight(.medium))
                                        .foregroundStyle(Palette.primary)
                                        .frame(maxWidth: .infinity)
                                        .frame(minHeight: OneDayMetrics.minTapTarget)
                                }
                                .buttonStyle(.odPressable)
                            }
                        }
                        .padding(.horizontal, OneDayMetrics.pageGutter)
                    }
                    .padding(.top, OneDayMetrics.spacingL)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                Section {
                    feedScrollTitleBlock
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    if isFeedGenerating {
                        ProactiveGeneratingBanner(kind: .feed) {
                            Task { await reload() }
                        }
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                }
                if isSearching, snapshot.visiblePosts.isEmpty {
                    Section {
                        ContentUnavailableView(
                            "没有找到相关动态",
                            systemImage: "magnifyingglass"
                        )
                        .listRowBackground(Color.clear)
                    }
                }

                if !snapshot.visiblePosts.isEmpty {
                    Section {
                        ForEach(snapshot.visiblePosts) { post in
                            postRow(post)
                        }
                    }
                }
                if let notice = store.staleNoticeText {
                    Text(notice)
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .listRowInsets(EdgeInsets(top: 2, leading: 20, bottom: 2, trailing: 20))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.clear)
            .listSectionSpacing(OneDayMetrics.spacingL)
            .contentMargins(.top, topMargin, for: .scrollContent)
            .contentMargins(.bottom, OneDayMetrics.spacingL, for: .scrollContent)
            .scrollEdgeEffectStyle(.soft, for: .top)
            // §498：滚动偏移只驱动字段槽切换（归一
            // 化偏移＝offset＋顶 inset，静止恒 0）
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { _, newValue in
                updateFieldSlot(newValue)
            }
            // §170（用户 2026-11-11 23:28 亲定「底部导航
            // 栏上边、下边都加上同款朦胧收边，与输入框下
            // 边那套同档」）：本页根 List 底缘挂 .hard——
            // 系统在原生 TabView 坞高内发放与输入框下方收边
            // 同档的均匀收边（坞浮于带内、带的上沿即坞
            // 的上边、下沿即坞的下边；原生坞无独立的上/
            // 下缘 API，映射口径见 DESIGN §170.2）
            // §185 按裁决改 .soft：该边缘内容可流到坞下、.hard 官方定义近乎不透明本身制造色带（solidband 裁决第四节）；§170 的 .hard 口径就此点被 §185 覆盖。
            .scrollEdgeEffectStyle(.soft, for: .bottom)
        }
    }

    /// 列表与详情共用正文和图集，时间在标题上方，互动入口在媒体下方。
    private func postRow(_ post: BridgeFeedPost) -> some View {
        VStack(alignment: .leading, spacing: OneDayMetrics.spacingSM) {
            postMetaLine(post)

            SharedElementCard(
                accessibilityLabel: post.title
            ) {
                VStack(alignment: .leading, spacing: OneDayMetrics.spacingSM) {
                    Text(post.title)
                        .font(.contentListTitle)
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                        .a11yLineLimit(3, ax: 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // 正文＋图集只在此处渲染一次（卡外旧的一套已删，见下）
                    ArticleBody(
                        post: post, compact: true,
                        onOpen: { session in
                            markRead(post)
                            imageViewerSession = session
                        },
                        onOpenArticle: nil,
                        onOpenSingleImage: { item in
                            markRead(post)
                            openSingleImage(item)
                        }
                    )
                    if !post.refs.isEmpty { refsRow(post) }
                }
            } detail: { dismiss in
                VStack(alignment: .leading, spacing: OneDayMetrics.spacingSM) {
                    Text(post.title)
                        .font(.contentListTitle)
                        .foregroundStyle(Palette.ink)
                        .multilineTextAlignment(.leading)
                    ArticleBody(
                        post: post, compact: false,
                        onOpen: { session in
                            dismiss()
                            Task { @MainActor in
                                try? await Task.sleep(nanoseconds: 600_000_000)
                                imageViewerSession = session
                            }
                        },
                        onOpenArticle: { dismiss(); openPost(post) }
                    )
                    if !post.refs.isEmpty { refsRow(post) }
                    Button("查看详情") {
                        dismiss()
                        openPost(post)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, OneDayMetrics.pageGutter)
                .padding(.vertical, OneDayMetrics.spacingSM)
            }
            .buttonStyle(.odPressable)

            if expandedAboutID == post.id { aboutSection(post) }
            actionRow(post)
        }
        .padding(.vertical, OneDayMetrics.spacingS)
        .listRowInsets(EdgeInsets(
            top: OneDayMetrics.spacingS,
            leading: OneDayMetrics.pageGutter,
            bottom: OneDayMetrics.spacingS,
            trailing: OneDayMetrics.pageGutter
        ))
        // 行底显式铺页面底色：与点子页同口径——列表底
        // 不再靠透传，避免容器默认底色（浅档白）从行
        // 下漏出来（2026-12-06 先生截图实证：帖区
        // 呈 #FFFFFF，与页底象牙纸 #FAF8F3 两色）
        .listRowBackground(Palette.pageBG)
        .listRowSeparatorTint(Palette.separator)
        // 2026-12-06 左滑操作（E18 参考）：行左滑出删除
        // （与动作行删除钮同口径——只挂二次确认，种子帖
        // 直接删）；动态无置顶接口，不给置顶动作
        .springSwipeActions(trailing: [feedDeleteSwipeAction(for: post)])
        .onAppear {
            markRead(post)
        }
    }

    /// 动态行左滑删除：与动作行删除钮同口径——实帖挂
    /// 二次确认（deletePostCandidate → confirmAlert →
    /// store.deletePost 乐观删＋失败回滚），种子帖直接
    /// 走既有 deleteSeed；无 doneTitle，行先回弹关闭
    /// 再执行（SpringSwipeRow 约定）
    private func feedDeleteSwipeAction(for post: BridgeFeedPost) -> SpringSwipeAction {
        .destructive {
            if FeedSeedPosts.isSeed(post.id) {
                store.deleteSeed(post)
            } else {
                deletePostCandidate = post
            }
        }
    }

    /// 帖头元信息行：类别 chip 收左、相对时间收右。
    /// 2026-12-06 先生亲令去色：chip 无底色——墨色
    /// 字＋发丝线描边，分类靠图标＋文案辨识，不靠
    /// 色块；§462 kicker 色族映射表随之退役删除。
    /// 种子帖无产出时刻，不摆时间。
    private func postMetaLine(_ post: BridgeFeedPost) -> some View {
        let category = post.category?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let label = category.flatMap { $0.isEmpty ? nil : $0 }
            ?? post.kind.label
        return HStack(spacing: OneDayMetrics.spacingS) {
            HStack(spacing: OneDayMetrics.spacingXS) {
                Image(systemName: post.kind.symbolName)
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
                Text(label)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .overlay {
                Capsule()
                    .strokeBorder(Palette.hairline, lineWidth: 1)
            }
            .accessibilityElement(children: .combine)

            Spacer(minLength: OneDayMetrics.spacingS)

            if !FeedSeedPosts.isSeed(post.id) {
                Text(FeedBoard.relativeShortText(for: post.createdAt, now: Date()))
                    .font(.caption)
                    .foregroundStyle(Palette.inkMuted)
                    .monospacedDigit()
            }
        }
    }

    /// 动作行（0.47.0；§453 收简约对 Muse 卡底
    /// 定版）：♡＋讨论＋短相对时间＋ⓘ 四件——类别
    /// 与方向撤出卡底归详情头，精确时刻搬进 ⓘ 的
    /// 「关于」展开节。行内含真按钮，0.43.0 的「动
    /// 作行合并元素」自此退役——合并吞按钮可达性
    @ViewBuilder
    private func actionRow(_ post: BridgeFeedPost) -> some View {
        if FeedSeedPosts.isSeed(post.id) {
            // FA-2 种子动作行：讨论（同真帖，带原文开
            // 旁聊）＋删除（本地标记、删了不复活）＋
            // 「上手指南」kicker 明示；无点赞/来源/时间
            // （不在桥上，没有这些账）
            HStack(spacing: OneDayMetrics.spacingM) {
                Button {
                    discuss(post)
                } label: {
                    HStack(spacing: OneDayMetrics.spacingXS) {
                        Image(systemName: "text.bubble")
                        Text("讨论")
                    }
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                }
                .buttonStyle(.plain)
                Button {
                    store.deleteSeed(post)
                } label: {
                    HStack(spacing: OneDayMetrics.spacingXS) {
                        Image(systemName: "trash")
                        Text("删除")
                    }
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
                }
                .buttonStyle(.plain)
                Spacer()
            }
        } else {
            seedlessActionRow(post)
        }
    }

    private func seedlessActionRow(_ post: BridgeFeedPost) -> some View {
        HStack(spacing: OneDayMetrics.spacingM) {
            // 爱心（FA-1；§233 改乐观时序）：填充态读
            // likedAt、点按当拍先翻本地呈现，后台走
            // FeedStore.toggleLiked 幂等写＋回执对账，
            // 失败恢复原状＋轻提醒；行面只加一钮，
            // 不新增 why/edition 字样（守 §126 行面栈
            // 与 rev2 §1.9 冻结契约）
            FeedLikeButton(isLiked: post.isLiked) { onOptimisticChange in
                await store.toggleLiked(
                    appState: appState, post: post, onOptimisticChange: onOptimisticChange
                )
            }
            Button {
                discuss(post)
            } label: {
                HStack(spacing: OneDayMetrics.spacingXS) {
                    Image(systemName: "text.bubble")
                    Text("讨论")
                        .lineLimit(1)
                }
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: true, vertical: false)
                // 第 83 条同式：命中域高外扩到 44、负内边
                // 距抵消布局——行高仍由字形主导
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, -14)
            // 2026-12-06 动态删除：非种子帖动作行加删
            // 除钮（与讨论钮同式同命中域），点按只挂
            // 二次确认、确认后走 store.deletePost 乐
            // 观删帖＋失败回滚；种子帖仍走既有 deleteSeed
            Button {
                deletePostCandidate = post
            } label: {
                HStack(spacing: OneDayMetrics.spacingXS) {
                    Image(systemName: "trash")
                    Text(L10n.string("删除"))
                        .lineLimit(1)
                }
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, -14)
            // §453：类别（kind.label）与方向撤出卡
            // 底——归详情页头部（类别原已在详情头，
            // 本包补方向），卡面只留四件
            // 动作行「未读」文字已撤（§126）：与底栏
            // 角标、行内蓝点同批取消未读提醒面
            Spacer()
            Button {
                // 2026-12-04：此处不再顺带写已读——行出现时
                // 已记账，展开动作里再写会在动画收尾时触发
                // 整份 posts 替换，把 List 的行高动画打断成
                // 跳动（录屏实证）。展开只做展开
                withAnimation(MotionTokens.resolved(
                    MotionTokens.swap, reduceMotion: reduceMotion
                )) {
                    expandedAboutID =
                        expandedAboutID == post.id ? nil : post.id
                }
            } label: {
                Image(systemName: expandedAboutID == post.id
                      ? "info.circle.fill" : "info.circle")
                    .font(.footnote)
                    .foregroundStyle(
                        expandedAboutID == post.id
                            ? Palette.ink : Palette.inkSecondary
                    )
                    // 第 83 条（命中域收口）：字形不变、命
                    // 中域外扩 44；负内边距按字形名义 15 抵
                    // 消（(44−15)/2），帖头行高由同排脚注文
                    // 本主导、布局不动
                    .frame(
                        width: OneDayMetrics.minTapTarget,
                        height: OneDayMetrics.minTapTarget
                    )
                    .contentShape(Rectangle())
                    .padding(-(OneDayMetrics.minTapTarget - 15) / 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                expandedAboutID == post.id ? "收起关于" : "关于"
            )
        }
    }

    /// 「关于」展开节（§453 对 Muse 定版）：ⓘ 在
    /// 卡内原地展开——标题「为何我创建这篇帖子」＋
    /// 生成理由（why 真字段）＋节底精确时刻；无理
    /// 由的帖只给时刻、不编理由。内容裁决在 Core
    /// FeedBoard.aboutSection，展开态与 ⓘ 实心态绑定
    @ViewBuilder
    private func aboutSection(_ post: BridgeFeedPost) -> some View {
        let about = FeedBoard.aboutSection(for: post)
        VStack(alignment: .leading, spacing: OneDayMetrics.spacingS) {
            Divider()
            if about.showsHeading {
                Text("为何我创建这篇帖子")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.inkSecondary)
                if let reason = about.reason {
                    Text(reason)
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                }
            }
            Text(about.preciseTime)
                .font(.subheadline)
                .foregroundStyle(Palette.inkSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // 2026-12-04：撤掉 .transition(.opacity)。List 行的
        // 高度动画与内容交叉淡入各走一套时序，展开/收起时
        // 会与下一行重叠一帧（录屏：鬼影与文字叠压）。高度
        // 变化交给 List 单线负责，内容随高度即时就位
    }

    /// 318：动态栈唯一入队口（除整段重置外），见 lastFeedAppend。
    private func appendFeedRoute(_ route: Route) {
        let now = Date()
        if let last = lastFeedAppend, last.route == route,
           now.timeIntervalSince(last.at) < 0.6 { return }
        lastFeedAppend = (route, now)
        path.append(route)
    }

    private func openPost(_ post: BridgeFeedPost) {
        markRead(post)
        appendFeedRoute(.post(post.id))
    }

    /// §208 回跳落点判定：挂起帖在已载名单里→直达
    /// 详情并销挂起；名单已就绪（.ready）而查无→帖
    /// 真不在了，诚实提示并销挂起；名单未就绪→继
    /// 续挂起，等 posts 变更时由 onChange 再判
    private func resolveFeedOpen() {
        guard let id = pendingFeedOpenPostID else { return }
        if store.post(id: id) != nil {
            pendingFeedOpenPostID = nil
            appendFeedRoute(.post(id))
        } else if case .ready = store.loadState {
            pendingFeedOpenPostID = nil
            feedPostGoneNotice = true
        }
    }

    /// 已读回写：未读才发（§233 本地先行——markRead
    /// 先落本地已读再向桥确认，失败静默留下轮名单纠正）
    private func markRead(_ post: BridgeFeedPost) {
        // 2026-12-04：双重守卫——快照里的帖可能带旧
        // readAt（快照命中不重算），以 store 现行值为
        // 准再判一次，避免同一帖反复排队、每 350ms 触
        // 发一次整份 posts 替换把列表重绘打断
        guard !post.isRead,
              store.post(id: post.id)?.isRead != true else { return }
        pendingReadPosts[post.id] = post
        readDebounceTask?.cancel()
        readDebounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            flushPendingReads()
        }
    }

    private func flushPendingReads() {
        readDebounceTask?.cancel()
        readDebounceTask = nil
        guard !pendingReadPosts.isEmpty else { return }
        let batch = Array(pendingReadPosts.values)
        pendingReadPosts.removeAll()
        Task { @MainActor in
            for item in batch where !item.isRead {
                await store.markRead(appState: appState, post: item)
            }
        }
    }

    /// 讨论（0.47.0；§208 引用化）：以本帖为引用开
    /// 一条对话——帖以引用卡挂发送舱（FeedPostQuote
    /// 值快照），输入框恒空、亲笔才是草稿；引用直
    /// 写目标线程的待发状态（AppState.pendingFeed-
    /// QuotesByThread，§210 改挂、ChatView 派生呈
    /// 现），永不进草稿账。
    /// §208 前旧形（预填经 setDraft 直写草稿账）已
    /// 退役：预填文与亲笔在草稿账里同形、被防丢稿
    /// 保活永久保护，没发就赖着不走（用户
    /// 2026-11-13 点名）；存量旧预填由包 3 清扫。
    /// 去重：同帖已有讨论线程复用（FA-1 关联反
    /// 查，threadID(forFeedDiscussPostID:)），不
    /// 再堆空会话；复用不覆盖其草稿（本路根本不
    /// 写草稿账），关联在但线程已删则补建并改写
    /// 关联（与点子流 openIdeaChat 同形）
    /// FA-1：建聊同时登记待发信号关联——该线程
    /// 第一条用户消息发出后，ChatView 据此发一记
    /// discuss 信号（契约 rev2 §1.9；本钮仍不代
    /// 发消息）
    private func discuss(_ post: BridgeFeedPost) {
        markRead(post)
        // 新本体：服务端建会话派 run 后直接打开该
        // 会话线程；旧工作区回 nil 走本地引用线程。
        Task {
            if let receipt = try? await store.discussNative(
                appState: appState, post: post
            ) {
                let thread = ChatThread()
                thread.serverSessionID = receipt.sessionID
                modelContext.insert(thread)
                try? modelContext.save()
                appState.sessionLedger.linkFeedDiscussThread(
                    thread.id, postID: post.id
                )
                appState.router.drawerThreadSelection = thread.id
                appState.router.mainTabSwitchRequest = .chat
                return
            }
            discussLocally(post)
        }
    }

    private func discussLocally(_ post: BridgeFeedPost) {
        let thread: ChatThread
        if let linkedID = appState.sessionLedger.threadID(
            forFeedDiscussPostID: post.id
        ), let existing = fetchThread(linkedID) {
            thread = existing
        } else {
            let fresh = ChatThread()
            modelContext.insert(fresh)
            try? modelContext.save()
            appState.sessionLedger.linkFeedDiscussThread(
                fresh.id, postID: post.id
            )
            thread = fresh
        }
        // §210：引用直写目标线程的待发状态（落点决定
        // 与引用写入同动作完成），不再经全局种子
        appState.pendingQuotes.feedQuotesByThread[thread.id] =
            FeedPostQuote(post: post)
        appState.router.drawerThreadSelection = thread.id
        appState.router.mainTabSwitchRequest = .chat
    }

    /// 按 id 取本地线程（点子流 fetchThread 同形）
    private func fetchThread(_ id: UUID) -> ChatThread? {
        var descriptor = FetchDescriptor<ChatThread>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }

    /// refs 内链：行内自然折行的芯片流——旧横滑小链把
    /// 第二屏引用藏进不可见区（可发现性差）；现按可用
    /// 宽度折行、一次看全。芯片走 primary 淡底、点达对
    /// 象详情（标题解析不到回类别文案，不编名）；事件
    /// 帖源头已删除的芯片置灰、不给假链接（§459 口径
    /// 不变）
    private func refsRow(_ post: BridgeFeedPost) -> some View {
        FeedChipFlowLayout(spacing: OneDayMetrics.spacingS) {
            ForEach(
                Array(post.refs.enumerated()), id: \.offset
            ) { _, ref in
                if let type = ref.refType {
                    if post.kind == .event,
                       refSourceReady(type),
                       refResolvedTitle(ref) == nil {
                        refChip(
                            type: type,
                            title: "\(type.label) · 已删除",
                            enabled: false
                        )
                    } else {
                        Button {
                            appendFeedRoute(.ref(ref))
                        } label: {
                            refChip(
                                type: type,
                                title: refLabel(ref),
                                enabled: true
                            )
                        }
                        .buttonStyle(.odPressable)
                        .accessibilityLabel("\(type.label)：\(refLabel(ref))")
                    }
                }
            }
        }
    }

    /// 引用芯片（行面与详情共用视觉）：小字形＋单行题，
    /// 无底色＋发丝线描边（2026-12-06 去色令：淡底
    /// primaryPale／fieldFill 退役）；启用态与禁用态
    /// 只靠字色区分（蓝／灰）；命中域随字形外扩
    /// （mín 44 高由外层补，见 chip 内边距）
    private func refChip(
        type: FeedRefType, title: String, enabled: Bool
    ) -> some View {
        HStack(spacing: OneDayMetrics.spacingXS) {
            Image(systemName: type.symbolName)
                .font(.caption2)
            Text(title)
                .font(.footnote.weight(.medium))
                .lineLimit(1)
        }
        .foregroundStyle(
            enabled ? Palette.primary : Palette.inkSecondary
        )
        .padding(.horizontal, OneDayMetrics.spacingSM)
        .padding(.vertical, 6)
        .overlay {
            Capsule()
                .strokeBorder(Palette.hairline, lineWidth: 1)
        }
    }

    /// ref 源名单就绪判据（§459）：对应 store 已成
    /// 功加载过才许下「已删除」结论；未就绪（本会话
    /// 还没去过那个面）时存亡未知，事件帖来源行回
    /// 既有中性呈现（蓝链＋类别文案，点达后详情自
    /// 带懒拉见真章），不许把没加载冒充已删除
    private func refSourceReady(_ type: FeedRefType) -> Bool {
        switch type {
        case .idea:
            return ideasStore.loadState == .ready
        case .goal, .briefing:
            return goalsStore.loadState == .ready
        case .task:
            return kanban.snapshot != nil
        case .monitor:
            return monitorsStore.loadState == .ready
        }
    }

    /// ref 标题真解析：实体在对应名单里才有标题；
    /// 解析不到回 nil（与 refLabel 的类别文案兜底分
    /// 工——那是呈现兜底、这是存亡判据，不许混用）
    private func refResolvedTitle(
        _ ref: BridgeFeedRef
    ) -> String? {
        switch ref.refType {
        case .idea:
            return ideasStore.ideas
                .first { $0.id == ref.id }?.title
        case .goal:
            return goalsStore.goals
                .first { $0.id == ref.id }?.title
        case .task:
            return kanban.snapshot?.tasks
                .first { $0.id == ref.id }?.title
        case .monitor:
            return monitorsStore.monitors
                .first { $0.id == ref.id }?.name
        case .briefing:
            guard let gid = ref.goalId,
                  let goal = goalsStore.goals
                    .first(where: { $0.id == gid })
            else { return nil }
            return "《\(goal.title)》的简报"
        case nil:
            return nil
        }
    }

    private func refLabel(_ ref: BridgeFeedRef) -> String {
        switch ref.refType {
        case .idea:
            return ideasStore.ideas.first { $0.id == ref.id }?.title
                ?? "点子"
        case .goal:
            return goalsStore.goals.first { $0.id == ref.id }?.title
                ?? "目标"
        case .task:
            return kanban.snapshot?.tasks.first { $0.id == ref.id }?.title
                ?? "任务"
        case .monitor:
            return monitorsStore.monitors
                .first { $0.id == ref.id }?.name ?? "监测"
        case .briefing:
            if let gid = ref.goalId,
               let goal = goalsStore.goals.first(where: { $0.id == gid }) {
                return "《\(goal.title)》的简报"
            }
            return "目标简报"
        case nil:
            return "引用"
        }
    }

    // MARK: - refs 点达

    @ViewBuilder
    private func refDestination(_ ref: BridgeFeedRef) -> some View {
        switch ref.refType {
        case .idea:
            IdeaDetailView(
                store: ideasStore, kanban: kanban, ideaID: ref.id
            )
        case .goal:
            GoalDetailView(store: goalsStore, goalID: ref.id)
        case .briefing:
            if let gid = ref.goalId {
                GoalDetailView(store: goalsStore, goalID: gid)
            } else {
                ContentUnavailableView(
                    "简报所属目标已不在",
                    systemImage: "envelope.badge"
                )
            }
        case .task:
            KanbanTaskDetailView(store: kanban, taskID: ref.id)
        case .monitor:
            MonitorDetailView(store: monitorsStore, monitorID: ref.id)
        case nil:
            ContentUnavailableView(
                "引用已失效", systemImage: "link.badge.plus"
            )
        }
    }
}

/// 帖子详情：正文 Markdown 全文＋why＋链接清单＋引用
/// 列表；打开即已读（服务端真源，FeedStore.markRead
/// 以桥回执对账）
struct FeedPostDetailView: View {
    @Environment(AppState.self) private var appState
    let store: FeedStore
    let postID: String
    /// ref 呈现信息（§459）：标题真解析＋已删除判据
    /// 由列表面注入（与卡面来源行同源）；缺省＝无标
    /// 题、不断言已删除（独立呈现时不断言存亡）
    var refInfo: (BridgeFeedRef) -> (
        title: String?, isDeleted: Bool
    ) = { _ in (nil, false) }
    let onOpenImageGallery: (ImageViewerSession) -> Void
    let onOpenRef: (BridgeFeedRef) -> Void

    var body: some View {
        Group {
            if let post = store.post(id: postID) {
                ScrollView {
                    VStack(alignment: .leading, spacing: OneDayMetrics.spacingM) {
                        HStack(spacing: OneDayMetrics.spacingS) {
                            Image(systemName: post.kind.symbolName)
                                .font(.subheadline)
                                .foregroundStyle(Palette.inkSecondary)
                            Text(post.kind.label)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Palette.inkSecondary)
                            // §453：方向自卡底撤出后归
                            // 此（类别原已在详情头）
                            if let direction = post.direction,
                               !direction.isEmpty {
                                Text(direction)
                                    .font(.footnote.weight(.medium))
                                    .foregroundStyle(Palette.inkSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            // FA-2：种子帖无产出时刻，
                            // 详情头不显相对时间
                            if !FeedSeedPosts.isSeed(post.id) {
                                Text(FeedBoard.relativeText(
                                    for: post.createdAt, now: Date()
                                ))
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                            }
                        }
                        // §459：有用度只作弱提示——详情
                        // 头下一行小字，不进卡面主视觉、
                        // 不参与任何本地排序
                        if let usefulness = post.usefulness {
                            Text("有用度 \(Int(usefulness.rounded()))")
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        Text(post.title)
                            // 0.41.0（C14/P5）：字面量收编
                            // 内容标题定点 FontRoles
                            // .contentTitle（值不变）
                            .font(.contentTitle)
                            .foregroundStyle(Palette.ink)
                        // why 一行（FA-1，契约 rev2
                        // §1.9 冻结）：正文上方一行
                        // 「为什么选这篇 · {why}」——
                        // 此前形态是正文下方的卡片块
                        // （标题＋正文＋底色），与冻结
                        // 契约的一行口径不符，本包归位
                        if let why = post.why, !why.isEmpty {
                            HStack(alignment: .firstTextBaseline, spacing: 0) {
                                // 标题走既有目录键；后段
                                // 是分隔符＋桥下发原文，
                                // 以变量入 Text 走原文呈
                                // 现，不造新本地化键
                                Text("为什么选这篇")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Palette.inkSecondary)
                                Text(" · " + why)
                                    .font(.footnote)
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ArticleBody(post: post, compact: false, onOpen: onOpenImageGallery)
                        if let card = post.sourceCard {
                            FeedSourceCardView(card: card)
                        }
                        if !post.links.isEmpty {
                            VStack(alignment: .leading, spacing: OneDayMetrics.spacingS) {
                                Text("链接")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Palette.inkSecondary)
                                ForEach(
                                    Array(post.links.enumerated()),
                                    id: \.offset
                                ) { _, link in
                                    FeedLinkPreviewCard(link: link)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if !post.refs.isEmpty {
                            VStack(alignment: .leading, spacing: OneDayMetrics.spacingS) {
                                Text("引用")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Palette.inkSecondary)
                                ForEach(
                                    Array(post.refs.enumerated()),
                                    id: \.offset
                                ) { _, ref in
                                    if let type = ref.refType {
                                        let info = refInfo(ref)
                                        if post.kind == .event,
                                           info.isDeleted {
                                            // §459：源头已删除
                                            // ——置灰、不给假链接
                                            HStack(spacing: OneDayMetrics.rowInnerGap) {
                                                Image(
                                                    systemName: type.symbolName
                                                )
                                                .font(.caption)
                                                Text("\(type.label) · 已删除")
                                                Spacer()
                                            }
                                            .font(.subheadline)
                                            .foregroundStyle(Palette.inkSecondary)
                                        } else {
                                            Button {
                                                onOpenRef(ref)
                                            } label: {
                                                HStack(spacing: OneDayMetrics.rowInnerGap) {
                                                    Image(
                                                        systemName: type.symbolName
                                                    )
                                                    .font(.caption)
                                                    Text(
                                                        post.kind == .event
                                                            ? (info.title ?? type.label)
                                                            : type.label
                                                    )
                                                    Spacer()
                                                    Image(
                                                        systemName: "chevron.right"
                                                    )
                                                    .font(.caption2.weight(.semibold))
                                                }
                                                .font(.subheadline)
                                                .foregroundStyle(Palette.primary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(OneDayMetrics.spacingM)
                }
                .background(Palette.pageBG)
                .task {
                    await store.markRead(appState: appState, post: post)
                }
            } else {
                ContentUnavailableView(
                    "帖子已不在",
                    systemImage: "doc.text",
                    description: Text("可能已过期或被删除。")
                )
            }
        }
        // 0.41.0（收口批 P5，随 C9 先例）：栏题「动态」
        // 与帖子自身大标题并存属标题冗余（宪法 §5）——
        // 撤栏题、内容领头；回退靠系统返回钮自明
    }
}

/// 信息流与内容详情共用的正文排版：摘要用于行内按钮，全文支持 Markdown 和看图。
struct ArticleBody: View {
    let text: String
    var attachments: [BridgeFeedImage] = []
    var compact = false
    var summaryLines: Int?
    /// 行内摘要字阶（缺省 Footnote；点子/目标行可传
    /// Subheadline 放大阅读密度，正文全文不读本值）
    var summaryFont: Font = .footnote
    var onOpen: ((ImageViewerSession) -> Void)?
    var onOpenArticle: (() -> Void)?
    /// 单张照片快看回调（nil＝未接，单张也走图库）
    var onOpenSingleImage: ((ChatImageViewerItem) -> Void)?

    init(_ text: String, summaryLines: Int? = nil,
         summaryFont: Font = .footnote,
         onOpen: ((ImageViewerSession) -> Void)? = nil) {
        self.text = text
        self.summaryLines = summaryLines
        self.summaryFont = summaryFont
        self.onOpen = onOpen
        compact = summaryLines != nil
    }

    init(post: BridgeFeedPost, compact: Bool,
         onOpen: @escaping (ImageViewerSession) -> Void,
         onOpenArticle: (() -> Void)? = nil,
         onOpenSingleImage: ((ChatImageViewerItem) -> Void)? = nil) {
        text = post.body
        self.compact = compact
        self.onOpen = onOpen
        self.onOpenArticle = onOpenArticle
        self.onOpenSingleImage = onOpenSingleImage
        attachments = post.images.filter { image in
            !compact || image.sourceUrl.isEmpty ||
                (post.sourceCard?.url != image.sourceUrl && !post.links.contains { $0.url == image.sourceUrl })
        }
    }

    var body: some View {
        let media = MarkdownText.articleContent(text)
        let photos = photoItems(inline: media.images)
        VStack(alignment: .leading, spacing: 8) {
            if !media.text.isEmpty {
                if let summaryLines {
                    Text(media.text)
                        .font(summaryFont)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(summaryLines)
                        .lineSpacing(2)
                        .multilineTextAlignment(.leading)
                } else if compact {
                    Button { onOpenArticle?() } label: {
                        // §392：行内解析走 Core 管线（articleAttributed 整篇块拼装），App 层不再自带系统解析
                        Text(MarkdownText.articleAttributed(media.text, strongFont: .subheadline.weight(.bold)))
                            .font(.subheadline)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(3)
                            .lineSpacing(2)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                } else {
                    MarkdownText(text, showsInlineImages: false)
                }
            }
            if !photos.isEmpty {
                let allWebPhotos = photos.allSatisfy { if case .remoteURL = $0.source { return true }; return false }
                let columns = compact && photos.count > 1 && allWebPhotos ? 2 : 1
                let visiblePhotos = compact ? Array(photos.prefix(3)) : photos
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) {
                    ForEach(Array(visiblePhotos.enumerated()), id: \.element.id) { index, photo in
                        let open = {
                            let items = photos.map { photo -> ChatImageViewerItem in
                                if case .remoteURL(let url) = photo.source {
                                    return ChatImageViewerItem(source: .publicURL(url, previewLongEdge: compact ? 1200 : 1600))
                                }
                                return photo.viewerItem
                            }
                            if photos.count == 1,
                               let single = items.first,
                               let openSingle = onOpenSingleImage {
                                openSingle(single)
                            } else {
                                onOpen?(ImageViewerSession(items: items, initialIndex: index))
                            }
                        }
                        ZStack {
                            if case .remoteURL(let url) = photo.source {
                                FeedPostImagePreview(url: url, longEdgeCap: compact ? 1200 : 1600,
                                                     cornerRadius: OneDayMetrics.radiusPreview, onOpen: open)
                            } else {
                                MarkdownInlineImageView(image: photo, onOpen: open)
                            }
                        }
                        .overlay {
                            if compact && index == 2 && photos.count > visiblePhotos.count {
                                Text("+\(photos.count - visiblePhotos.count)")
                                    .font(.title3.weight(.semibold))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .background(.black.opacity(0.46))
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                }
                .allowsHitTesting(onOpen != nil)
                .accessibilityHidden(onOpen == nil)
            }
        }
    }

    func photoItems(inline: [MarkdownInlineImage]) -> [MarkdownInlineImage] {
        var seen = Set<String>()
        var result = inline.filter { seen.insert($0.viewerItem.id).inserted }
        for item in attachments {
            guard let url = item.galleryURL else { continue }
            let image = MarkdownInlineImage(id: url.absoluteString, alt: "", source: .remoteURL(url))
            if seen.insert(image.viewerItem.id).inserted { result.append(image) }
        }
        return result
    }
}

private struct FeedPostImagePreview: View {
    let url: URL
    let longEdgeCap: Int
    let cornerRadius: CGFloat
    let onOpen: () -> Void

    /// 实测比例（2026-12-04「只显示中间一块」根治）：
    /// 原口径恒 16:9 出框＋scaledToFill——3:4 竖图要裁
    /// 掉五成多高，横长图两端也各裁一截，真机读作
    /// 「只显示中间」。现改为：装载前按 16:9 骨架占
    /// 位，图到即换「原图比例钳进 [3:4, 1.91]」的卡
    /// 比（X／Instagram 同口径），钳制内完整呈现、只
    /// 在极端比例处裁
    @State private var aspect: CGFloat = FeedImageAspect.placeholder
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onOpen) {
            Rectangle().fill(Palette.pageBG)
                .aspectRatio(aspect, contentMode: .fit)
                .overlay {
                    LazyImage(request: RemoteImageRequestFactory.publicRequest(url: url, longEdgeCap: longEdgeCap)) { state in
                        if let image = state.image {
                            image.resizable().scaledToFill()
                        } else if state.error != nil {
                            Image(systemName: "photo").foregroundStyle(.secondary)
                        }
                    }
                    .pipeline(OneDayImagePipelines.remote)
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
                .contentShape(RoundedRectangle(cornerRadius: cornerRadius))
        }
        .buttonStyle(.odPressable)
        .animation(
            MotionTokens.resolved(
                MotionTokens.swap, reduceMotion: reduceMotion
            ),
            value: aspect
        )
        // 比例量测（2026-12-04）：NukeUI 的 state.image 是
        // SwiftUI Image、取不到尺寸——同请求再走一次管线
        // （与 LazyImage 同键同缓存，命中即返回、不额外发
        // 网络），量出原图宽高比再定卡比
        .task(id: url) {
            let request = RemoteImageRequestFactory.publicRequest(
                url: url, longEdgeCap: longEdgeCap
            )
            if let image = try? await OneDayImagePipelines.remote
                .image(for: request), !Task.isCancelled {
                adopt(image.size)
            }
        }
        .overlay {
            ZoomSourceAnchor(
                sourceID: ChatImageViewerItem(
                    source: .publicURL(url, previewLongEdge: longEdgeCap)
                ).id
            )
            .allowsHitTesting(false)
        }
        .accessibilityLabel(A11yText.imageLabel(fileName: url.lastPathComponent))
        .accessibilityHint(L10n.string("查看大图"))
    }

    /// 图到即换卡比（同比例重复到达不触发动画）
    private func adopt(_ size: CGSize) {
        guard let ratio = FeedImageAspect.clamped(
            width: size.width, height: size.height
        ) else { return }
        guard abs(ratio - aspect) > 0.01 else { return }
        aspect = ratio
    }
}

private extension BridgeFeedImage {
    var galleryURL: URL? {
        guard let url = URL(string: self.url),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              url.host != nil
        else { return nil }
        return url
    }
}

/// 来源嵌入卡（0.38.0；0.47.0 抽为共享组件，帖行
/// 与详情页同用一份）：头像＋名＋简介＋事实行，整
/// 卡点开来源原页；数据全是桥侧真抓，App 只摆
struct FeedSourceCardView: View {
    let card: BridgeFeedSourceCard

    var body: some View {
        let content = HStack(alignment: .top, spacing: OneDayMetrics.cardInnerGap) {
            if let imageUrl = card.imageUrl,
               let url = URL(string: imageUrl) {
                // §418：同口径换 LazyImage；未成/失败显
                // selectionFill 的旧回落由 else 分支保留
                LazyImage(
                    request: RemoteImageRequestFactory
                        .publicRequest(
                            url: url, longEdgeCap: 160)
                ) { state in
                    if let image = state.image {
                        image
                            .resizable()
                            .scaledToFill()
                    } else {
                        Palette.selectionFill
                    }
                }
                .pipeline(OneDayImagePipelines.remote)
                .id(url)
                .frame(width: 40, height: 40)
                .clipShape(Circle())
            }
            VStack(alignment: .leading, spacing: OneDayMetrics.stackGap) {
                Text(card.name)
                    // 0.41.0（C14 同账）：副题级加粗回收
                    // 角色——来源名走 rowSubtitle regular，
                    // 与行题单轨同理
                    .font(.rowSubtitle)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                if !card.description.isEmpty {
                    Text(card.description)
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(2)
                }
                if !card.facts.isEmpty {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        ForEach(
                            Array(card.facts.enumerated()),
                            id: \.offset
                        ) { _, fact in
                            Text("\(fact.label) \(fact.value)")
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                }
            }
            Spacer()
            Image(systemName: "arrow.up.forward")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Palette.inkSecondary)
        }
        .padding(OneDayMetrics.spacingSM)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Palette.surface,
            in: RoundedRectangle(
                cornerRadius: OneDayMetrics.radiusCard,
                style: .continuous
            )
        )
        .overlay {
            RoundedRectangle(
                cornerRadius: OneDayMetrics.radiusCard,
                style: .continuous
            )
            .strokeBorder(Palette.hairline, lineWidth: 1)
        }
        if let url = URL(string: card.url) {
            Link(destination: url) { content }
        } else {
            content
        }
    }
}

/// 链接预览卡（§486.3）：照 Muse 动态页 OG 卡形
/// 态——站点名（小字，顶）＋标题（大字 semibold）
/// ＋域名（小字，底），整卡点开链接。数据只用桥下
/// 发的 link{title, url}：桥不下发 og:site_name／
/// og:description，App 不自拼不假造（来源卡 §0.38
/// 同旨）——站点名位与域名位同由 url 的 host 派生
/// （去 www.），域名位在路径非根时带路径以与站点
/// 名位区分；根路径时域名位与站点名位同值、只显
/// 站点名位一行。卡面与来源卡同族（surface 底＋
/// radiusCard）
struct FeedLinkPreviewCard: View {
    let link: BridgeFeedLink

    @Environment(\.openURL) private var openURL

    private var url: URL? { URL(string: link.url) }

    /// 站点标识：host 去 www.（URL 事实派生，非编造）
    private var host: String {
        guard let host = url?.host(percentEncoded: false)
        else { return "" }
        return host.hasPrefix("www.")
            ? String(host.dropFirst(4)) : host
    }

    /// 域名行：host＋非根路径；根路径返回 nil（不与
    /// 站点名行重复）
    private var domainLine: String? {
        guard let url, !host.isEmpty else { return nil }
        let path = url.path(percentEncoded: false)
        guard !path.isEmpty, path != "/" else { return nil }
        return host + path
    }

    var body: some View {
        Button {
            if let url { openURL(url) }
        } label: {
            VStack(
                alignment: .leading,
                spacing: OneDayMetrics.spacingS
            ) {
                if !host.isEmpty {
                    Text(host)
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
                Text(link.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if let domainLine {
                    Text(domainLine)
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(OneDayMetrics.spacingM)
            .background(
                Palette.surface,
                in: RoundedRectangle(
                    cornerRadius: OneDayMetrics.radiusCard,
                    style: .continuous
                )
            )
            .overlay {
                RoundedRectangle(
                    cornerRadius: OneDayMetrics.radiusCard,
                    style: .continuous
                )
                .strokeBorder(Palette.hairline, lineWidth: 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.odPressable)
        .accessibilityLabel("链接：\(link.title)")
    }
}

/// 来源小 sheet 已退役（§453）：ⓘ 改 Muse 式
/// 「关于」原地展开节——why 归展开节，links/refs
/// 归详情页（详情头与正文区已全量呈现），卡面不
/// 再开 sheet

/// 简报编辑器（§459 单层制，推翻 0.38.0 两层制）：
/// 只有一个文本框绑服务端 text——打开见当前生效
/// 全文（润色稿仅在与原文逐字对齐时才由服务端出
/// 数，见 FeedBriefBoard.effectiveText），保存只发
/// PUT /meta/brief {"text"} 原样落盘；润色状态以
/// 极小提示如实呈现，不许假装已润色。本地未保存
/// 草稿与服务端不一致时打开先弹问、不许静默吞
/// 简报编辑器（§487 呈现换轨）：内容逻辑沿 §473
/// 件一定版（打开必回读／pending 轻轮询／已改字不
/// 覆盖／保存恒可用，逻辑一字未动）；呈现弃底部全
/// 屏 sheet，改顶部锚定覆盖面板（TopAnchoredPanel
/// 组件，几何与主题照参照录屏量测抄，DESIGN
/// §487）。页头只剩两行——标题＋一句说明（用户
/// 2026-11-24 12:09 亲令简化）；其余说明性文字全
/// 删（清点见 §487），只留错误回执（保存失败／上
/// 次整理失败）——回执不是说明。
struct FeedBriefEditorView: View {
    @Environment(AppState.self) private var appState
    let store: FeedStore
    /// 呈现根层屏高（TopAnchoredPanel 闭包下传）：
    /// 卡高按 TopPanelMetrics 占比取
    let screenHeight: CGFloat
    /// 关闭呈现（代旧 sheet 的 dismiss 环境值）
    let onClose: () -> Void

    @State private var text = ""
    @State private var initialized = false
    /// 回读基线（§473 件一）：打开时回读到的服务端生
    /// 效全文——变更判定与草稿对账以它为准；轮询换
    /// 新时仅在用户未改字时让编辑框跟随、已改字只换
    /// 基线不动编辑框；保存成功后随回执更新
    @State private var baselineText = ""
    @State private var draftConflictShown = false

    /// 未改字判定（与草稿对账同源 FeedBriefBoard）：
    /// 保存钮灰置档位以此为准——仅视觉档位，钮恒可
    /// 用（§473 定版：禁用只剩 briefSaving 一因）
    private var textUnchanged: Bool {
        !FeedBriefBoard.textChanged(baselineText, text)
    }

    var body: some View {
        VStack(spacing: TopPanelMetrics.cardButtonGap) {
            card
            buttonRow
        }
        .task {
            // 打开必回读最新 briefDoc（§473 件一）：
            // 不许再以「已有缓存」跳过——服务端润
            // 色写回的专业稿靠本回读进编辑器（简报
            // 定版第 3 条的 App 侧断链就此接上）
            await store.loadBrief(appState: appState)
            if !initialized {
                let server = serverText
                baselineText = server
                if let draft = store.briefDraftText,
                   FeedBriefBoard.textChanged(server, draft) {
                    // 未保存草稿与服务端回读不一致：先以
                    // 草稿占位并弹问，不许静默吞（§459）
                    text = draft
                    draftConflictShown = true
                } else {
                    text = server
                }
                initialized = true
            }
            // pending 期轻轮询（§473 件一）：约 10s
            // 回读一次、done/error 即停；只换基线，
            // 编辑框跟随与否在 onChange(briefDoc)
            // 按「未改字才跟随」口径处理
            while !Task.isCancelled,
                  let doc = store.briefDoc,
                  Self.polishInFlight(doc) {
                try? await Task.sleep(for: .seconds(10))
                if Task.isCancelled { break }
                await store.loadBrief(appState: appState)
            }
        }
        .onAppear {
            // 面板落位触感（用户 2026-11-25 裁定）：
            // 顶部锚定面板入位（内容挂载＝状态真翻转）
            // 即震 impact .light，表 D 既有语义，只接线
            Haptics.impact(.light)
        }
        .onChange(of: store.briefDoc) { _, newDoc in
            // 轮询换新（§473 件一）：编辑框仍等于旧
            // 基线（用户未改字）时跟随新全文；已改
            // 字只换基线、不覆盖编辑框
            guard initialized, let newDoc else { return }
            let newServer = FeedBriefBoard.displayText(
                FeedBriefBoard.effectiveText(newDoc)
            )
            if !FeedBriefBoard.textChanged(baselineText, text) {
                text = newServer
            }
            baselineText = newServer
        }
        .onChange(of: text) { _, newValue in
            if initialized {
                store.noteBriefDraft(
                    newValue, serverText: baselineText
                )
            }
        }
        .confirmationDialog(
            "有未保存的修改",
            isPresented: $draftConflictShown,
            titleVisibility: .visible
        ) {
            Button("继续编辑未保存的内容") {}
            Button(
                "用服务器上的版本", role: .destructive
            ) {
                text = baselineText
                store.discardBriefDraft()
            }
        } message: {
            Text("上次写的内容还没保存，和服务器上的简报不一样。")
        }
    }

    /// 编辑卡：页头两行钉住（标题＋一句说明，错误回
    /// 执随页头同钉）＋正文卡内滚动、上下缘淡出遮罩
    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            FeedBriefPanelHeader(
                briefError: store.briefError,
                expandError: store.briefDoc?.expandError
            )
            TextEditor(text: $text)
                .font(.body)
                .foregroundStyle(.white)
                .tint(.white)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
                // TextEditor 内建 5pt 行首缩进补偿：
                // 正文左缘与页头标题对齐（参照同形）
                .padding(.leading, -5)
                .padding(.top, 6)
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black, location: 0.07),
                            .init(color: .black, location: 0.93),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .top, endPoint: .bottom
                    )
                }
        }
        .padding(
            .horizontal, TopPanelMetrics.contentHorizontalInset
        )
        .padding(.top, 24)
        .padding(.bottom, 14)
        .frame(
            height: TopPanelMetrics.cardHeight(
                screenHeight: screenHeight
            )
        )
        .frame(maxWidth: .infinity)
        .background(
            TopPanelMetrics.cardFill,
            in: RoundedRectangle(
                cornerRadius: TopPanelMetrics.cornerRadius,
                style: .continuous
            )
        )
        .padding(
            .horizontal, TopPanelMetrics.cardHorizontalInset
        )
    }

    /// 双钮出卡固定（§487 照参照）：卡下 10pt、黑底
    /// 上等宽胶囊；保存未改字呈灰置观感（仅视觉档
    /// 位、恒可用，见 textUnchanged）
    private var buttonRow: some View {
        HStack(spacing: TopPanelMetrics.buttonSpacing) {
            Button {
                onClose()
            } label: {
                Text("取消")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: TopPanelMetrics.buttonHeight)
                    .background(
                        TopPanelMetrics.cardFill, in: Capsule()
                    )
                    .contentShape(Capsule())
            }
            .buttonStyle(.odPressable)
            Button {
                Task { await save() }
            } label: {
                ZStack {
                    Text("保存")
                        .font(.headline)
                        .foregroundStyle(
                            textUnchanged
                                ? TopPanelMetrics.saveIdleLabel
                                : .white
                        )
                    if store.briefSaving {
                        HStack {
                            Spacer()
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        }
                        .padding(
                            .trailing, OneDayMetrics.spacingM
                        )
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: TopPanelMetrics.buttonHeight)
                .background(
                    TopPanelMetrics.cardFill, in: Capsule()
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.odPressable)
            .disabled(store.briefSaving)
        }
        .padding(
            .horizontal,
            TopPanelMetrics.buttonRowHorizontalInset
        )
    }

    /// 服务端生效全文（store 回读口径；baselineText
    /// 是打开时定格的基线快照，本口只在初始化时用）
    private var serverText: String {
        // S4：编辑器以剥标记形态打开与保存（基线、草稿
        // 对账都在此形态内比较；存回仍是技能可读的偏
        // 好文档，分段靠空行与条目行、不靠标记符号）
        store.briefDoc
            .map(FeedBriefBoard.effectiveText)
            .map(FeedBriefBoard.displayText) ?? ""
    }

    /// 润色在飞判定（新契约 pending／旧桥 idle 且
    /// expanding 同义，§459 旧口径）：轮询口径
    private static func polishInFlight(
        _ doc: BridgeBriefDoc
    ) -> Bool {
        doc.polishState == .pending
            || (doc.polishState == .idle && doc.expanding)
    }

    private func save() async {
        // 保存成功即关页（对齐参照表单形态：保存＝
        // 落盘＋离开）；失败留在页内看 briefError
        // 触感补接线（§487）：走全 App 单源表 D 既
        // 有语义（保存＝任务成功／操作失败），只接
        // 线不新造；失败震以 briefError 回执在案为
        // 准——无回执的静默 false（如未连接时保存
        // 守卫）不震
        if await store.saveBriefText(appState: appState, text) {
            baselineText = serverText
            Haptics.success()
            onClose()
        } else if store.briefError != nil {
            Haptics.error()
        }
    }
}
/// 简报面板页头（§487）：只剩两行——标题「动态说
/// 明」＋一句说明，钉在卡顶不随正文滚；错误回执
/// （保存失败／上次整理失败）随页头同钉、恒可见。
/// 独立成件以便钉测实测其高（见 §487 钉测）。
struct FeedBriefPanelHeader: View {
    let briefError: String?
    let expandError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("动态说明")
                .font(.title2.bold())
                .foregroundStyle(.white)
            Text("你的动态版块由以下指示驱动。"
                 + "你对此说明做出的任何编辑，"
                 + "都将应用于今后的动态帖子。")
                .font(.subheadline)
                .foregroundStyle(
                    TopPanelMetrics.textSecondary
                )
            // 错误回执（功能必需，§487 清点留）：
            // 保存失败即时回执
            if let briefError {
                Text(briefError)
                    .font(.footnote)
                    .foregroundStyle(
                        TopPanelMetrics.errorText
                    )
            }
            // 错误回执（同上）：上次整理失败的服务
            // 端回执（旧 weakPolishHint 的 expandError
            // 分支——其余弱提示文案已按 §487 全删）
            if let expandError, !expandError.isEmpty {
                Text("上次整理没成功：\(expandError)")
                    .font(.footnote)
                    .foregroundStyle(
                        TopPanelMetrics.errorText
                    )
            }
        }
    }
}

/// 芯片自动折行布局：引用芯片数量不定，旧横滑把超出一
/// 屏的引用藏进不可见区；本布局按可用宽度自然换行，行
/// 内可发现性优先（Layout 协议，iOS 16+；本 App 下限
/// iOS 26）
private struct FeedChipFlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        var width: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + spacing + size.width > maxWidth {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            x += (x > 0 ? spacing : 0) + size.width
            width = max(width, x)
            lineHeight = max(lineHeight, size.height)
        }
        return CGSize(
            width: min(width, maxWidth),
            height: y + lineHeight
        )
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize,
        subviews: Subviews, cache: inout ()
    ) {
        var x = bounds.minX
        var y = bounds.minY
        var lineHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX,
               x + spacing + size.width > bounds.maxX {
                x = bounds.minX
                y += lineHeight + spacing
                lineHeight = 0
            }
            subview.place(
                at: CGPoint(x: x, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(size)
            )
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }
}

private struct FeedLikeButton: View {
    let isLiked: Bool
    let toggle: @MainActor (@escaping (Bool) -> Void) async -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 红心粒子喷射（HeartSprayBurst.swift，2026-12-06 取代
    /// 旧 8 点环）：每次点亮记一个起爆时刻，层内按时间函数画
    @State private var bursts: [Double] = []

    /// .footnote 下心形字形半宽约 7pt（13pt 字号的 SF 心形）
    private static let heartHalfWidth: CGFloat = 7

    var body: some View {
        Button {
            Task { @MainActor in
                await toggle { liked in
                    guard liked, !reduceMotion else { return }
                    let now = Date().timeIntervalSinceReferenceDate
                    bursts.removeAll { now - $0 >= HeartSprayMotion.burstLife }
                    bursts.append(now)
                }
            }
        } label: {
            Image(systemName: isLiked ? "heart.fill" : "heart")
                .font(.footnote)
                .foregroundStyle(isLiked ? Palette.primary : Palette.inkSecondary)
                .modifier(HeartSprayPop(burstAt: isLiked ? bursts.last : nil))
                // 第 83 条同式：字形不动、命中域外扩 44
                .frame(width: 28, height: 28)
                .background {
                    // 粒子层在心形之下（参考绘制序），画布放大
                    // 到喷射半径，不参与布局与命中
                    if !reduceMotion, isLiked, !bursts.isEmpty {
                        HeartSprayBurstLayer(
                            bursts: bursts,
                            heartHalfWidth: Self.heartHalfWidth
                        )
                        .frame(width: 240, height: 240)
                    }
                }
                .contentShape(Rectangle())
                .padding(.vertical, 8)
                .padding(.horizontal, 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.odPressable)
        .padding(.vertical, -8)
        .zIndex(isLiked && !bursts.isEmpty ? 1 : 0)
        .accessibilityLabel(isLiked ? "取消点赞" : "点赞")
    }
}
