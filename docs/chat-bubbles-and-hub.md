# 聊天气泡与头像中枢转场

## 文字气泡

消息列表左右各留 16 pt。按扣除这两侧边距后的宽度计算，助手普通正文最多占 94%，用户文字最多占 84%。在 402 pt 的屏幕上，对应外框上限分别为 347.8 pt 和 310.8 pt。排版时再扣除气泡左右各 16 pt 的内距。代码块、表格和图片等宽内容有各自的布局路径。宽度定义见 [OneDayMetrics](../Sources/OneDayDesign/Palette.swift)。

原生散文单元格对单行助手回复按内容收紧。自然行宽超过可用文宽，或正文含显式换行时，单元格启用等宽约束，将助手气泡铺到 94% 上限。单元格切换为用户消息时解除该约束。正文的换行、气泡边界与列表行高按同一组排版参数计算。实现见 [ChatNativeList](../Sources/OneDayApp/ChatNativeList.swift) 和 [ChatNativeRowHeight](../Sources/OneDayApp/ChatNativeRowHeight.swift)。

## 从聊天头像打开中枢

聊天页持有一个 SwiftUI 命名空间。头像用 matchedTransitionSource 注册为 hub.avatar；没有头像时，由名字胶囊提供同一个来源。全屏呈现挂在身份控件上，使转场来源和呈现入口同处顶栏的托管视图。中枢使用 navigationTransition 的 zoom 转场并传入相同来源和命名空间。实现见 [身份控件](../Sources/OneDayApp/HubIdentityCapsule.swift) 与 [中枢呈现入口](../Sources/OneDayApp/ChatView+HeaderAndActions.swift)。

打开、关闭与可取消的交互式返回由系统协调。关闭按钮调用环境中的 dismiss；聊天页打开的中枢不再叠加自定义卡片位移、缩放或飞出动画。开启「减弱动态效果」时使用标准全屏呈现。动态、点子、目标和资源库由共同页头 ContentPageHeader 提供各自的头像来源。五个标签页统一使用 HubCoverModifier；聊天页单独注入当前会话的模型与审批回调。

iOS 26.5 模拟器的回归用例从身份胶囊进入两次，分别点击关闭和从左缘向右拖动，每次验证关闭按钮消失、聊天入口恢复可点。见 [HubPresentationProbeTests](../Tests/OneDayUITests/HubPresentationProbeTests.swift)。

## 抽屉与主页的接缝

抽屉展开到容器宽度的 79%。主页的投影层与裁切层使用相同的边界、连续圆角和变换，前景容器透明，圆角外显示抽屉底色。深色模式下两层共用同一条左边缘。

浅色阴影向左偏移 4 pt，半径 18 pt，完全打开时不透明度为 0.22。投影路径按卡片尺寸和半径缓存。主页内部另有随进度变化的白色蒙层，浅色全开为 48%，深色为 10%，关闭时为零。蒙层由卡片裁切，只影响主页的正文和控件。实现见 [DrawerContainerView.swift](../Sources/OneDayApp/DrawerContainerView.swift)。

头像和关闭按钮使用系统缩放。中枢页左缘右滑由系统交互式转场驱动。头像底缘在前景覆盖胶囊顶边 5 pt，身份胶囊和头像共享水平中心，默认状态字按 14 pt 和左右各 12 pt 内距排版，长文受宽度上限约束。


## 页签切换、会话缓存与头像

五个主页签共用原生 TabView。选中页签纳入 UIKit 桥的更新条件。点底栏时复用宿主控制器并传入新内容值，更新页面和键盘安全区。聊天历史从本机 SwiftData 读取。检查渲染计划缓存时，对每条消息的 ID、工具卡存在标记、时间单独哈希再累加，关系数组重排仍可命中。构键只遍历一次。实际列表沿用历史记录排序。文本行等集合视图请求 cell 时才解析 Markdown、构建属性文字，同一行修订复用一次排版结果。Apple 在 WWDC 的列表实践中讲解了稳定标识、局部更新和预取。[Make blazing fast lists and collection views](https://developer.apple.com/videos/play/wwdc2021/10252/)

头像选择由 OneDay 本机先保存。预设存标识，照片缩放后写入 Application Support/AgentProfile/avatar-cache.jpg。连接 Hermes 时通过文件 API 同步 OneDay 自己的 oneday/avatar_state.json 和 oneday/avatars 图片。每个服务器的头像读写按顺序进行。异步返回前复核本机选择，失败保留待同步标记；下次刷新可重试。只有创建新的远程状态时才把 404 当作尚无文件。无效 JSON、鉴权失败、网络超时均保留现有头像。

点本地会话后，抽屉在关闭行程过半时交付导航请求。只在这次带导航的关闭动画中读取呈现层位移，交付后停止采样，动画中断和落定都有兜底。头像状态文件及图片读取要求 HTTP 缓存重新验证，已确认的头像指针拒绝更早的版本。

### 2026-12-02 真机复核

底栏曾出现选中状态与正文不同步。测试逐个点击动态、点子、目标、资源库并核对页面标题，再返回聊天。最后一轮从选择变化到 onAppear 的读数依次为 37、21、24、60、18 ms。抽屉从点选到消息行组装完成通常为 139–200 ms，曾有 436 ms 的样本；这些指标的终点早于整屏绘制完成。头像复测将昼夜自动换为星星，等待后终止并重启 App，再次进入编辑器仍是星星，测试后恢复原选择。

聊天长按时，UIKit 散文直接取气泡 UIView，SwiftUI 富文本和附件在各自的菜单挂载位置提供实际边界。高亮与收回共用同一取景区域，圆角跟随连续消息的位置。资源库缩略图由外层网格分配尺寸，图片在分配到的矩形内填充裁切，文档首页在矩形内等比缩放。

### 长按为什么曾经多出一截

UICollectionView 的一行同时承载气泡、对齐用的留白，有时还有时间分隔和附件。旧实现把 cell.contentView 整体交给 UITargetedPreview。菜单抬起这一行时，气泡右侧和底部的透明区域也进入了系统投影范围。

现在打开菜单时用触点选中实际内容。UIKit 文本取绘制背景的 bubbleView；SwiftUI 富文本和附件通过 ChatPreviewBounds 报告局部边界。控制器把边界转换到 cell 坐标，只截取该矩形，按同组气泡的圆角生成 visiblePath，并把动画中心锚回原处。高亮和收回共用这个目标。验收时分别长按短回复与带列表的长回复，检查投影紧贴四边，关闭菜单后回到原气泡。
