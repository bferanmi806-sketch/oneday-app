import Foundation

/// 底栏符号名对（0.3.1 礼记同款立，0.4.0 续）：
/// 0.4.0 底栏回原生 TabView（审计 §3.2），本表是原生
/// Tab 的 Label 符号源（数据保留，§1.2 #28）：符号由
/// 系统直渲（零预渲染，0.2.9 路线作废口径不变）。
/// selected 恒等于 normal（§22.5 禁 .fill 口径），
/// 选中态由系统玻璃坞呈现。本表是底栏符号名的单一
/// 事实源，单测钉死。0.6.0 五格 IA（移植蓝图 §4 一
/// 期）：聊天／活动／点子／目标／应用，符号按 OpenMuse
/// 五格近似对位。两处按量测止损换体（0.4.5 路线，CI
/// 42575859938 实测）：活动原定 list.bullet.rectangle
/// 名单密度 0.516/紧致 0.467、应用原定 square.grid.2x2
/// 名单密度 0.541/紧致 0.505，同出线条画法档（≤0.45/
/// ≤0.42），且应用格 .fill 变体另与 §22.5 禁 fill 冲
/// 突——活动换 list.bullet（枢纽页活动段既有符号、同
/// 源，已过闸）；应用先试 apps.iphone 又实测 0.564/
/// 0.537 出档（屏内应用小格是填充件，CI 42576592742），
/// 再换 circle.grid.2x2 仍实测 0.456/0.449 出档（网格
/// 族天生密，CI 42577679073），终换 app.badge（单圆角
/// 方轮廓＋角点徽标、字面 app 符号）；不许放宽量测闸
/// 迁就符号（选型全程实测数在 0.6.0 回执）。
/// 0.4.5 换本体（§30.7，用户 11:49 点名）：0.4.1/
/// 0.4.3 两轮「锁 outline 变体」都没过真机（文件、
/// 聊天两格仍实心观感），按止损换路——符号本体直
/// 接换线条画法：聊天 bubble.left.and.bubble.right
/// （双泡叠合轮廓）→message（单泡＋横线）；文件
/// folder（闭合轮廓）→tray（开口托盘线条）；总览
/// chart.line.uptrend.xyaxis→chart.xyaxis.line（带
/// 轴折线、三口径最轻）；设置 slider.horizontal.3
/// 留。选型以墨迹密度量测为闸（RenderMeasureTests
/// 同口径对照，数值与口径辨析见 §30.7）；变体锁
/// （.symbolVariants .none）保留作第二道防线。
/// §403（§382 B1，2026-11-23 定因后）：底栏呈现脱离
/// symbol 身份——iOS 26 宿主在条目构建层注入 fill 变
/// 体只作用于活 symbol image，三道 .none 防御全被绕
/// 过（定因 DESIGN §403）。在栏五格改走模板图资产
/// （asset 字段，资产由系统 CoreGlyphs 矢量母版按
/// 24pt light 标定生成，Scripts/make-tab-assets.
/// swift）；normal/selected 符号名保留作抽屉名单等
/// 栏外消费者的符号源（彼处无宿主构建层、fill 注入
/// 不发生），本表仍是名单单源。
public struct TabSymbolPair: Equatable, Sendable {
    /// 条目标识（与无障碍标识 tab.<id> 共用）
    public let id: String
    /// 栏内标题（礼记同款：标题随 Label 进栏）
    public let title: String
    /// 未选态符号名（线条体）
    public let normal: String
    /// 选中态符号名（官方 .fill 对；无对时与 normal 同名）
    public let selected: String
    /// 底栏模板图资产名（§403 B1；在栏五格必填、栏外条目为空）
    public let asset: String

    public init(id: String, title: String, normal: String, selected: String, asset: String = "") {
        self.id = id
        self.title = title
        self.normal = normal
        self.selected = selected
        self.asset = asset
    }

    /// 按选中态取符号名
    public func name(isSelected: Bool) -> String {
        isSelected ? selected : normal
    }
}

/// 四个纯原生 Hermes 底栏条目的符号名对（顺序与 ContentView 条目同序）
public enum TabBarSymbols {
    public static let chat = TabSymbolPair(
        id: "chat", title: "对话",
        normal: "message",
        selected: "message",
        asset: "tab.chat"
    )
    public static let agents = TabSymbolPair(
        id: "agents", title: "分身",
        normal: "person.2",
        selected: "person.2",
        asset: "tab.agents"
    )
    public static let automation = TabSymbolPair(
        id: "automation", title: "定时",
        normal: "clock",
        selected: "clock",
        asset: "tab.automation"
    )
    /// 旧动态格符号保留作兼容性数据引用
    public static let feed = TabSymbolPair(
        id: "feed", title: "动态",
        normal: "doc.text",
        selected: "doc.text",
        asset: "tab.feed"
    )
    public static let activity = TabSymbolPair(
        id: "activity", title: "活动",
        normal: "list.bullet",
        selected: "list.bullet"
    )
    public static let ideas = TabSymbolPair(
        id: "ideas", title: "点子",
        normal: "lightbulb",
        selected: "lightbulb",
        asset: "tab.ideas"
    )
    public static let goals = TabSymbolPair(
        id: "goals", title: "目标",
        normal: "checklist",
        selected: "checklist",
        asset: "tab.goals"
    )
    public static let apps = TabSymbolPair(
        id: "apps", title: "应用",
        normal: "app.badge",
        selected: "app.badge"
    )
    public static let overview = TabSymbolPair(
        id: "overview", title: "总览",
        normal: "chart.xyaxis.line",
        selected: "chart.xyaxis.line"
    )
    public static let files = TabSymbolPair(
        id: "files", title: "资料",
        normal: "tray",
        selected: "tray",
        asset: "tab.files"
    )
    public static let settings = TabSymbolPair(
        id: "settings", title: "设置",
        normal: "slider.horizontal.3",
        selected: "slider.horizontal.3"
    )

    /// 全部条目（与 ContentView 的 Tab 顺序同序）：
    /// 回归原版 5 格大厂底栏：对话 / 动态 / 点子 / 目标 / 资源库
    public static let all = [chat, feed, ideas, goals, files]
}
