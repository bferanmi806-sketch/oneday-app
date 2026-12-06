import OneDayCore
import QuartzCore
import SwiftUI

// MARK: - ExpandingSearchPill（搜索框展开）
//
// 来源：Stringers motion 索引「Morphing Search & Filter Pill Bar」
// （slug morphing-search-filter-pill，signature，tap）——
// 点搜索图标，输入框从图标处长出来。参数逐值照抄参考，
// 对照表见 ~/workspace/search-expand-20261206/PARAMS.md。
//
// 去演示脚手架：无 @main、无自动循环脚本、无 ghost 触摸点、
// 无假打字机；时序核心（自定义弹簧积分器＋CADisplayLink
// 驱动）完整保留。真输入走原生 TextField＋query binding。
//
// 落点：ChatView 对话内查找栏（findBar，D9）。无筛选时只
// 留搜索钮＋×；filters 传两个即收起态双 tab 胶囊（可选的
// filter 切换，接调用方现有筛选）。
//
// 令牌：颜色/圆角走 Palette（Ivory Tide Tokens，深浅两档），
// 阴影只许 ElevationTokens 档 F；字体走语义样式，不写死
// 字号；减弱动效直达终态；关键吸附配轻触觉。

// MARK: - 弹簧积分器（参考逐值照抄）

/// 自定义弹簧积分器：4 子步半隐式欧拉，
/// a = -k*(x-target) - c*v；CADisplayLink 60fps 驱动，
/// dt 钳制 ≤1/30s（见 ExpandingSearchPillModel）。
public struct ExpandingSearchSpring {
    public var x: Double = 0
    public var v: Double = 0
    public var target: Double = 0
    public var k: Double
    public var c: Double

    public init(_ x: Double = 0, k: Double, c: Double) {
        self.x = x
        self.target = x
        self.k = k
        self.c = c
    }

    public mutating func step(_ dt: Double) {
        let n = 4
        let h = dt / Double(n)
        for _ in 0..<n {
            let a = -k * (x - target) - c * v
            v += a * h
            x += v * h
        }
    }

    /// 减弱动效直达终态：瞬时吸附到目标。
    public mutating func snap() {
        x = target
        v = 0
    }

    /// 是否已落定（|x-target| 与 |v| 均小于 eps）。
    public var isSettled: Bool {
        abs(x - target) < 0.001 && abs(v) < 0.001
    }
}

// MARK: - 驱动模型（参考 PillModel 去脚本/打字/ghost 后的形态）

/// 显示链路驱动的弹簧状态机。CADisplayLink 只在有弹簧
/// 未落定时转动，全部落定即停（省电）；下一次 setExpanded/
/// selectFilter 会重新起链。时序核心与参考一致。
@MainActor
public final class ExpandingSearchPillModel: NSObject, ObservableObject {
    @Published public var tick: Int = 0

    /// expand：0 = 收起 tab 态，1 = 展开搜索框（k:250, c:21）
    public var expand = ExpandingSearchSpring(k: 250, c: 21)
    /// sel：0 = 第一个 tab，1 = 第二个 tab（k:300, c:25）
    public var sel = ExpandingSearchSpring(k: 300, c: 25)
    /// 按压：左钮/右钮/tab0/tab1（k:520, c:26）
    public var pressL = ExpandingSearchSpring(k: 520, c: 26)
    public var pressR = ExpandingSearchSpring(k: 520, c: 26)
    public var pressT0 = ExpandingSearchSpring(k: 520, c: 26)
    public var pressT1 = ExpandingSearchSpring(k: 520, c: 26)

    /// 减弱动效开启时，一切弹簧改瞬时吸附。
    public var reduceMotion = false

    private var link: CADisplayLink?
    private var last: Double = 0

    /// 当前展开目标（>0.5 即展开态）。
    public var isExpanded: Bool { expand.target > 0.5 }

    public func start() {
        guard link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(step(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
        l.add(to: .main, forMode: .common)
        link = l
    }

    public func stop() {
        link?.invalidate()
        link = nil
        last = 0
    }

    @objc private func step(_ l: CADisplayLink) {
        let ts = l.timestamp
        if last == 0 { last = ts }
        let dt = min(max(ts - last, 0), 1.0 / 30.0)
        last = ts
        if reduceMotion {
            expand.snap()
            sel.snap()
            pressL.snap()
            pressR.snap()
            pressT0.snap()
            pressT1.snap()
        } else {
            expand.step(dt)
            sel.step(dt)
            pressL.step(dt)
            pressR.step(dt)
            pressT0.step(dt)
            pressT1.step(dt)
        }
        tick &+= 1
        if expand.isSettled && sel.isSettled && pressL.isSettled
            && pressR.isSettled && pressT0.isSettled && pressT1.isSettled {
            expand.snap()
            sel.snap()
            pressL.snap()
            pressR.snap()
            pressT0.snap()
            pressT1.snap()
            stop()
        }
    }

    /// 展开/收起。按压初速度照抄参考：展开 pressL -2.6，
    /// 收起 pressR -2.6。kick=false 时不给初速度（入场用）。
    public func setExpanded(_ on: Bool, kick: Bool = true) {
        start()
        expand.target = on ? 1 : 0
        if reduceMotion {
            expand.snap()
        } else if kick {
            if on { pressL.v = -2.6 } else { pressR.v = -2.6 }
        }
    }

    /// 切 tab。按压初速度照抄参考：换 tab -2.2，
    /// 点已选中的 tab -1.6。
    public func selectFilter(index: Int, kick: Bool = true) {
        start()
        let target = Double(index)
        if sel.target != target {
            sel.target = target
            if reduceMotion {
                sel.snap()
            } else if kick {
                if index == 0 { pressT0.v = -2.2 } else { pressT1.v = -2.2 }
            }
        } else if kick {
            if index == 0 { pressT0.v = -1.6 } else { pressT1.v = -1.6 }
        }
    }
}

// MARK: - Filter 模型（可选的双 tab 胶囊）

/// 收起态双 tab 胶囊的一格。参考即双 tab（Discover/Saved），
/// 故 filters 只许空或恰好 2 个；图标走 SF Symbol（项目惯例，
/// 不移植参考的几何手绘形）。
public struct ExpandingSearchFilter: Identifiable, Hashable {
    public let id: String
    public let title: String
    public let systemImage: String

    public init(id: String, title: String, systemImage: String) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
    }
}

// MARK: - 组件本体

/// 点搜索图标、输入框从图标处长出来的胶囊搜索条。
///
/// 尺寸与弹簧参数与参考逐值一致（见 PARAMS.md 对照表）；
/// 宽度：fixedWidth 不传时取父级可用宽（findBar 用法），
/// 传值时用定宽（独立使用建议
/// `referenceWidth(for: screenWidth)` = min(屏宽-44, 344)）。
public struct ExpandingSearchPill: View {
    /// 尺寸（参考逐值）：H=56，gap=10，pad=5。
    public static let pillHeight: CGFloat = 56
    public static let pillGap: CGFloat = 10
    public static let pillPadding: CGFloat = 5

    /// 参考定宽：min(屏宽-44, 344)。
    public static func referenceWidth(for screenWidth: CGFloat) -> CGFloat {
        min(screenWidth - 44, 344)
    }

    @Binding private var query: String
    private let placeholder: String
    private let filters: [ExpandingSearchFilter]?
    private let selectedFilterID: Binding<String>?
    private let fixedWidth: CGFloat?
    private let initiallyExpanded: Bool
    private let expandAccessibilityLabel: String
    private let collapseAccessibilityLabel: String
    private let onSubmit: (() -> Void)?
    private let onExpandedChange: ((Bool) -> Void)?
    private let onFilterChange: ((String) -> Void)?

    @StateObject private var model = ExpandingSearchPillModel()
    @FocusState private var fieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        query: Binding<String>,
        placeholder: String,
        filters: [ExpandingSearchFilter]? = nil,
        selectedFilterID: Binding<String>? = nil,
        fixedWidth: CGFloat? = nil,
        initiallyExpanded: Bool = false,
        expandAccessibilityLabel: String,
        collapseAccessibilityLabel: String,
        onSubmit: (() -> Void)? = nil,
        onExpandedChange: ((Bool) -> Void)? = nil,
        onFilterChange: ((String) -> Void)? = nil
    ) {
        self._query = query
        self.placeholder = placeholder
        self.filters = filters
        self.selectedFilterID = selectedFilterID
        self.fixedWidth = fixedWidth
        self.initiallyExpanded = initiallyExpanded
        self.expandAccessibilityLabel = expandAccessibilityLabel
        self.collapseAccessibilityLabel = collapseAccessibilityLabel
        self.onSubmit = onSubmit
        self.onExpandedChange = onExpandedChange
        self.onFilterChange = onFilterChange
        if let filters {
            precondition(
                filters.count == 2,
                "ExpandingSearchPill: filters 须为空或恰好 2 个（参考即双 tab 胶囊）"
            )
            precondition(
                selectedFilterID != nil,
                "ExpandingSearchPill: 有 filters 时须传 selectedFilterID"
            )
        }
    }

    /// 当前选中 filter 的 id（无 filters 时为空串）。
    private var currentFilterID: String {
        selectedFilterID?.wrappedValue ?? filters?.first?.id ?? ""
    }

    public var body: some View {
        GeometryReader { geo in
            content(width: fixedWidth ?? geo.size.width)
        }
        .frame(height: Self.pillHeight)
        .odSensoryFeedback(.selection, trigger: model.isExpanded)
        .odSensoryFeedback(.selection, trigger: currentFilterID)
        .onAppear {
            model.reduceMotion = reduceMotion
            model.start()
            model.setExpanded(initiallyExpanded, kick: false)
            if let filters, filters.count == 2 {
                let index = filters.firstIndex { $0.id == currentFilterID } ?? 0
                model.sel.target = Double(index)
                if reduceMotion { model.sel.snap() }
            }
            if initiallyExpanded { fieldFocused = true }
        }
        .onDisappear {
            model.stop()
        }
        .onChange(of: reduceMotion) { _, newValue in
            model.reduceMotion = newValue
            if newValue { model.setExpanded(model.isExpanded, kick: false) }
        }
        .onChange(of: currentFilterID) { _, newValue in
            guard let filters, filters.count == 2,
                  let index = filters.firstIndex(where: { $0.id == newValue })
            else { return }
            model.selectFilter(index: index)
        }
    }

    // MARK: 布局（参考几何逐值）

    private func clamp(_ v: Double, _ a: Double = 0, _ b: Double = 1) -> Double {
        min(max(v, a), b)
    }

    private func content(width: CGFloat) -> some View {
        let e = model.expand.x
        let ec = clamp(e)
        let span = width - 2 * Self.pillHeight - Self.pillGap
        // 超调只拉长整条，不压扁圆钮（参考原注）。
        let leftW = max(Self.pillHeight, Self.pillHeight + span * CGFloat(e))
        let rightW: CGFloat
        if filters == nil {
            // 无筛选：右侧只有 ×，收起时宽为 0（只留搜索钮）。
            rightW = Self.pillHeight * CGFloat(ec)
        } else {
            rightW = max(Self.pillHeight, Self.pillHeight + span * CGFloat(1 - e))
        }
        let gap = rightW > 0.5 ? Self.pillGap : 0
        return HStack(spacing: gap) {
            searchPill(leftW: leftW, ec: ec)
                .scaleEffect(1 + CGFloat(model.pressL.x) * (1 - 0.6 * CGFloat(ec)))
            if rightW > 0.5 {
                rightCapsule(rightW: rightW, span: span, e: e, ec: ec)
                    .scaleEffect(1 + CGFloat(model.pressR.x) * CGFloat(ec))
            }
        }
        .frame(
            width: width,
            height: Self.pillHeight,
            alignment: fixedWidth == nil ? .leading : .center
        )
    }

    // MARK: 左：搜索钮 → 搜索框

    private func searchPill(leftW: CGFloat, ec: Double) -> some View {
        // 输入区透明度 clamp((ec-0.25)/0.6)（参考逐值）。
        let fieldOpacity = clamp((ec - 0.25) / 0.6)
        return ZStack(alignment: .leading) {
            Capsule(style: .continuous)
                .fill(DesignTokens.cardSurface)
                .shadow(
                    color: DesignTokens.shadowBase.opacity(ElevationTokens.floatingOpacity),
                    radius: ElevationTokens.floatingRadius,
                    x: 0,
                    y: ElevationTokens.floatingY
                )

            Image(systemName: "magnifyingglass")
                .font(DesignTokens.cardTitle.weight(.medium))
                .foregroundStyle(DesignTokens.primaryText)
                .frame(width: Self.pillHeight, height: Self.pillHeight)
                .accessibilityHidden(true)

            TextField(placeholder, text: $query)
                .font(.callout)
                .foregroundStyle(DesignTokens.primaryText)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .submitLabel(.search)
                .focused($fieldFocused)
                .onSubmit { onSubmit?() }
                .frame(
                    width: max(leftW - Self.pillHeight - 12, 1),
                    height: Self.pillHeight,
                    alignment: .leading
                )
                .clipped()
                .offset(x: Self.pillHeight - 6 - CGFloat(1 - ec) * 14)
                .opacity(fieldOpacity)
                .disabled(!model.isExpanded)
                .accessibilityIdentifier("expanding-search.field")

            // 收起态：整颗胶囊即展开钮（原生 Button，配无障碍名）。
            if !model.isExpanded {
                Button { expand() } label: {
                    Color.clear
                        .frame(width: leftW, height: Self.pillHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(expandAccessibilityLabel)
                .accessibilityIdentifier("expanding-search.expand")
            }
        }
        .frame(width: leftW, height: Self.pillHeight, alignment: .leading)
    }

    // MARK: 右：tab 胶囊 → × 关闭钮

    private func rightCapsule(rightW: CGFloat, span: CGFloat, e: Double, ec: Double) -> some View {
        // × 号透明度 clamp((ec-0.5)/0.5)，旋转 (1-e)·(-90°)，
        // 缩放 0.55+0.45·ec（参考逐值）。
        let crossOpacity = clamp((ec - 0.5) / 0.5)
        return ZStack {
            Capsule(style: .continuous)
                .fill(DesignTokens.cardSurface)
                .shadow(
                    color: DesignTokens.shadowBase.opacity(ElevationTokens.floatingOpacity),
                    radius: ElevationTokens.floatingRadius,
                    x: 0,
                    y: ElevationTokens.floatingY
                )

            if let filters, filters.count == 2 {
                tabsLayer(filters: filters, span: span, rightW: rightW, ec: ec)
            }

            Button { collapse() } label: {
                Image(systemName: "xmark")
                    .font(DesignTokens.listRowTitle.weight(.semibold))
                    .foregroundStyle(DesignTokens.primaryText)
                    .frame(width: rightW, height: Self.pillHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .rotationEffect(.degrees((1 - e) * -90))
            .scaleEffect(0.55 + 0.45 * CGFloat(ec))
            .opacity(crossOpacity)
            .disabled(!model.isExpanded)
            .accessibilityLabel(collapseAccessibilityLabel)
            .accessibilityIdentifier("expanding-search.collapse")
        }
        .frame(width: rightW, height: Self.pillHeight)
    }

    // MARK: tab 层（仅 filters 非空；参考 tabPill 几何逐值）

    private func tabsLayer(
        filters: [ExpandingSearchFilter], span: CGFloat, rightW: CGFloat, ec: Double
    ) -> some View {
        let pad = Self.pillPadding
        let pillW = span + Self.pillHeight
        let inner = pillW - pad * 2
        let w0 = inner * 0.535
        let w1 = inner - w0
        let p = clamp(model.sel.x, -0.035, 1.035)
        let pc = clamp(p)
        let stretch = CGFloat(min(abs(model.sel.v) * 3.2, 20))
        let hw = w0 + (w1 - w0) * CGFloat(p) + stretch
        let hx = pad + w0 * CGFloat(p) - stretch / 2
        // tab 层透明度 clamp(1-ec·1.9)（参考逐值）。
        let tabsOpacity = clamp(1 - ec * 1.9)
        return ZStack(alignment: .topLeading) {
            Capsule(style: .continuous)
                .fill(DesignTokens.accent.opacity(0.13))
                .frame(width: hw, height: Self.pillHeight - pad * 2)
                .offset(x: hx, y: pad)

            tabLabel(filter: filters[0], active: 1 - pc, press: model.pressT0.x)
                .frame(width: w0, height: Self.pillHeight)
                .offset(x: pad)
                .disabled(model.isExpanded)
            tabLabel(filter: filters[1], active: pc, press: model.pressT1.x)
                .frame(width: w1, height: Self.pillHeight)
                .offset(x: pad + w0)
                .disabled(model.isExpanded)
        }
        .frame(width: pillW, height: Self.pillHeight, alignment: .topLeading)
        .scaleEffect(1 - 0.14 * CGFloat(ec))
        .blur(radius: CGFloat(ec) * 5)
        .opacity(tabsOpacity)
        .frame(width: rightW, height: Self.pillHeight)
        .clipShape(Capsule(style: .continuous))
    }

    private func tabLabel(
        filter: ExpandingSearchFilter, active: Double, press: Double
    ) -> some View {
        // 参考把 ink 向 tab 专属 tint 连续混色；项目只一支强调色
        // （DesignTokens.accent），故以中点切换、滑块＋弹缩保留连续感。
        let pop = 1 + 0.16 * sin(.pi * active) + 0.04 * active
        return Button {
            selectedFilterID?.wrappedValue = filter.id
            onFilterChange?(filter.id)
        } label: {
            HStack(spacing: 7) {
                Image(systemName: filter.systemImage)
                    .font(DesignTokens.bodyText.weight(.semibold))
                    .frame(width: 17, height: 17)
                    .scaleEffect(CGFloat(pop))
                Text(filter.title)
                    .font(.callout)
                    .lineLimit(1)
                    .fixedSize()
            }
            .foregroundStyle(active >= 0.5 ? DesignTokens.accent : DesignTokens.primaryText)
            .scaleEffect(1 + CGFloat(press))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(filter.title)
    }

    // MARK: 动作

    private func expand() {
        model.setExpanded(true)
        fieldFocused = true
        onExpandedChange?(true)
    }

    private func collapse() {
        fieldFocused = false
        model.setExpanded(false)
        onExpandedChange?(false)
    }
}
