import Charts
import OneDayCore
import OneDayDesign
import SwiftUI

/// 每个登录作用域单独保留各周期最近一次成功读数，切页不会清掉已显示的图表。
@MainActor @Observable
final class UsageSnapshots {
    struct Period {
        let usage: UsageAnalytics
        let models: ModelAnalytics?
        let refreshed: Date?
    }
    var periods: [Int: Period] = [:]
}

/// 用量详情（照参照 App 用量页 server-usage-screen 构成：内容区 LargeTitle
/// （caption＝服务器名＋大标题「用量」）→ 机器 → 限额 → 周期切换 → 报告
/// （日期行 → 总量双卡 → 每日折线 → 活动 → Token 明细 → 按模型分布 → 口径脚注）；
/// 数据仍走 Hermes 现行 analytics / status 接口，拿不到的字段如实缺席）
struct UsageDetailView: View {
    @Environment(AppState.self) private var appState

    /// 周期预设照参照：7 / 30 / 90 / 365 天＋自定义，默认近 30 天；0 = 自定义
    @State private var days: Int = 30
    private var cache: UsageSnapshots { appState.sessionScope.usageSnapshots }
    @State private var startDate = Calendar.current.date(byAdding: .day, value: -29, to: Date()) ?? Date()
    @State private var endDate = Date()
    private var earliestDate: Date {
        Calendar.current.date(byAdding: .day, value: -363, to: Calendar.current.startOfDay(for: Date()))!
    }
    private var queryDays: Int {
        guard days == 0 else { return days }
        let calendar = Calendar.current
        let age = calendar.dateComponents([.day], from: calendar.startOfDay(for: startDate), to: calendar.startOfDay(for: Date())).day ?? 0
        return min(365, max(2, age + 2))
    }
    private var usage: UsageAnalytics? {
        guard let raw = cache.periods[queryDays]?.usage else { return nil }
        return days == 0 ? raw.restricted(to: UsageAnalytics.dayKey(startDate)...UsageAnalytics.dayKey(endDate)) : raw
    }
    @State private var latestRequest: UUID?
    private enum Metric: String, CaseIterable { case tokens = "Token", cost = "估算费用" }
    @State private var metric: Metric = .tokens
    @State private var selectedDay: String?

    private var models: ModelAnalytics? { days == 0 ? nil : cache.periods[days]?.models }
    @State private var errorMessage: String?

    // MARK: 服务器状态（GET /api/status，免登录直读）

    @State private var serverStatus: ServerStatus?
    @State private var serverStatusFailed = false

    /// caption＝服务器名（参照 LargeTitle 的 caption；客户端没有服务器别名，
    /// 以当前连接的 host 为名）
    private var serverCaption: String? {
        guard let base = appState.config?.baseString,
              let host = URLComponents(string: base)?.host, !host.isEmpty else { return nil }
        return host
    }

    var body: some View {
        List {
            // LargeTitle（参照 large-title：caption＋大标题置内容区顶部，
            // 导航栏只留小标题「用量」）
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    if let serverCaption {
                        Text(serverCaption)
                            .font(.subheadline)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                    }
                    Text("用量")
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(Palette.ink)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))

            serverStatusSection
            MonthlyTokenBudgetSection(server: appState.config?.baseString, scope: TokenBudgetPolicy.scope(appState))

            Section {
                Picker("周期", selection: $days) {
                    Text("7 天").tag(7)
                    Text("30 天").tag(30)
                    Text("90 天").tag(90)
                    Text("1 年").tag(365)
                    Text("自定义").tag(0)
                }
                .pickerStyle(.segmented)
                .sensoryFeedback(.selection, trigger: days)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))

            if days == 0 {
                Section {
                    DatePicker("开始日期", selection: Binding(get: { startDate }, set: { date in
                        startDate = date
                        if endDate < date { endDate = date }
                        selectedDay = nil
                    }), in: earliestDate...Date.now, displayedComponents: .date)
                    .accessibilityIdentifier("usage.startDate")
                    DatePicker("结束日期", selection: $endDate, in: startDate...max(startDate, Date.now), displayedComponents: .date)
                        .accessibilityIdentifier("usage.endDate")
                } footer: {
                    Text("按服务端每日记录汇总，起止日期均计入。")
                }
            }

            if let errorMessage {
                Section {
                    InlineError(errorMessage)
                    Button("重试") { Task { await load(force: true) } }
                        .foregroundStyle(Palette.primary)
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            }

            if let usage {
                totalsSection(usage)
                dailySection(usage)
                activitySection(usage)
                breakdownSection(usage)
                if let models, !models.models.isEmpty {
                    modelsSection(models)
                }
                notesSection
            } else if errorMessage == nil {
                Section {
                    HStack(spacing: OneDayMetrics.spacingS) {
                        ProgressView()
                        Text("正在读取用量…")
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    .frame(minHeight: OneDayMetrics.settingsRowHeight)
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            }
        }
        .settingsListLayout()
        // 本页间距照参照用量页自身口径（server-usage-screen：内容
        // 栈 gap-4＝16、内容顶 pt-3＝12），不用设置页的大间距
        // （28/20）——在共用 settingsListLayout 之后以本页覆盖收口
        .listSectionSpacing(16)
        .contentMargins(.top, 12, for: .scrollContent)
        .navigationTitle("用量")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load(force: true); await loadServerStatus() }
        .task(id: "\(days)-\(queryDays)") { await load() }
        .task(id: appState.config?.baseString ?? "") { await loadServerStatus() }
        .onChange(of: days) { selectedDay = nil }
        .onChange(of: endDate) { selectedDay = nil }
        .onChange(of: metric) { selectedDay = nil }
    }

    // MARK: - 服务器状态（参照 MachineUsageSummary：36pt 环＋14pt 图标＋百分比＋名称）

    private var serverStatusSection: some View {
        Section {
            if appState.config == nil {
                Text("还没连上服务器，连上后这里会显示服务器状态。")
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
            } else if let status = serverStatus {
                // 参照 MachineUsageSummary：段内只有一行——每项 flex-1 居中，
                // 36pt 环＋右侧百分比/名称；无读数的项不出、不留空位
                let memoryPercent = status.memory?.resolvedUsedPercent
                let diskPercent = status.disk?.resolvedUsedPercent
                if memoryPercent != nil || diskPercent != nil {
                    HStack(spacing: 8) {
                        if let memoryPercent, let memory = status.memory {
                            metricItem(
                                percent: memoryPercent, label: "内存", icon: "memorychip",
                                detail: sizeDetail(memory)
                            )
                        }
                        if let diskPercent, let disk = status.disk {
                            metricItem(
                                percent: diskPercent, label: "磁盘", icon: "internaldrive",
                                detail: sizeDetail(disk)
                            )
                        }
                    }
                    .padding(.vertical, 12)
                } else {
                    Text("服务器没返回内存 / 磁盘读数。")
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                }
            } else if serverStatusFailed {
                HStack {
                    Text("服务器状态没读出来")
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                    Spacer()
                    Button("重试") { Task { await loadServerStatus() } }
                        .foregroundStyle(Palette.primary)
                }
            } else {
                HStack(spacing: OneDayMetrics.spacingS) {
                    ProgressView()
                    Text("正在读取服务器状态…")
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
            }
        } header: {
            SettingsSectionHeader("机器")
        }
        .listRowBackground(Palette.surface)
        // 卡内横距照参照 machine-usage-summary 的 px-2＝8（纵距 py-3＝12 在行内）
        .listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8))
    }

    /// 环色口径照 OpenBot 合同包原文 machineMetricTone
    /// （packages/contracts/src/ipc-machine-resources.ts:36-62）：
    /// 默认警戒线 level 磁盘/内存各 90；percent < level 常态，
    /// percent >= max(95, level + 10) 危险（level=90 代入即 ≥100），其余警告
    private func metricTone(_ percent: Double) -> (ring: Color, text: Color) {
        let level = 90.0
        if percent >= max(95, level + 10) { return (Palette.danger, Palette.danger) }
        if percent >= level { return (Palette.warning, Palette.warningText) }
        return (Palette.inkSecondary, Palette.ink)
    }

    private func metricItem(percent: Double, label: String, icon: String, detail: String?) -> some View {
        let tone = metricTone(percent)
        let percentText = String(format: "%.0f%%", percent)
        return HStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(Palette.ink.opacity(0.15), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: CGFloat(min(max(percent, 0), 100)) / 100)
                    .stroke(tone.ring, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: icon)
                    .font(.system(size: 14))
                    .foregroundStyle(tone.ring)
            }
            .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(percentText)
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(tone.text)
                    .lineLimit(1)
                Text(label)
                    .font(.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([label, percentText, detail].compactMap { $0 }.joined(separator: "，"))
    }

    /// 已用/总量尺寸行（磁盘走 total_mb/free_mb、内存走 system_total/available）
    private func sizeDetail(_ info: ServerStatus.PressureInfo) -> String? {
        let totalMB = info.totalMB ?? info.systemTotalMB
        let freeMB = info.freeMB ?? info.systemAvailableMB
        guard let totalMB, let freeMB, totalMB > 0 else { return nil }
        let used = max(0, totalMB - freeMB)
        let format = { (mb: Double) in
            ByteCountFormatter.string(fromByteCount: Int64(mb * 1_048_576), countStyle: .file)
        }
        return "已用 \(format(used)) / 共 \(format(totalMB))"
    }

    private func loadServerStatus() async {
        guard let config = appState.config else { return }
        do {
            serverStatus = try await appState.client.status(config: config)
            serverStatusFailed = false
        } catch {
            serverStatusFailed = true
        }
    }

    // MARK: - 总量双卡（参照 AgentUsageReport：日期行＋Token/费用两张大卡）

    /// 日期行照参照：居中、带年份＋时区（如「2026年11月6日 – 2026年12月5日 · Asia/Shanghai」）
    private var rangeCaption: String {
        let end = days == 0 ? endDate : Date()
        let start = days == 0 ? startDate
            : Calendar.current.date(byAdding: .day, value: -(days - 1), to: end) ?? end
        let day = { (date: Date) in
            date.formatted(.dateTime.year().month().day().locale(AppLocale.uiLocale))
        }
        return day(start) + " – " + day(end) + " · " + TimeZone.current.identifier
    }

    /// 费用格式照参照 money()：US$ 前缀、固定 4 位小数、不分组（US$3.0731 / US$0.0000）
    private func money(_ value: Double) -> String {
        "US$" + value.formatted(
            .number.precision(.fractionLength(4)).grouping(.never).locale(Locale(identifier: "en_US"))
        )
    }

    private func totalsSection(_ usage: UsageAnalytics) -> some View {
        let totals = usage.totals
        let tokensText = totals.totalInput == nil && totals.totalOutput == nil
            ? "—" : AdminFormat.count(totals.tokens)
        let costText = totals.totalEstimatedCost.map(money) ?? "—"
        return Section {
            VStack(alignment: .leading, spacing: 20) {
                Text(rangeCaption)
                    .font(.caption)
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                HStack(spacing: 12) {
                    totalCard(label: "不含缓存读取的 Token", value: tokensText)
                    totalCard(label: "估算费用", value: costText)
                }
            }
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
    }

    private func totalCard(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption)
                .foregroundStyle(Palette.inkSecondary)
            Text(value)
                .font(.system(size: 24, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.22), value: value)
    }

    // MARK: - 每日（参照：指标分段＋折线图＋选中日汇总行）

    private func amount(_ day: UsageAnalytics.Day) -> Double? {
        if metric == .cost { return day.estimatedCost }
        return day.inputTokens == nil && day.outputTokens == nil ? nil : day.tokens
    }

    private func formatted(_ value: Double?) -> String {
        guard let value else { return "—" }
        return metric == .cost ? money(value) : AdminFormat.count(value)
    }

    /// 纵轴刻度照参照 axisValue：Token 紧凑计数（最多 1 位小数）、
    /// 费用美元最多 2 位有效数字
    private static let axisCostFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "USD"
        formatter.usesSignificantDigits = true
        formatter.minimumSignificantDigits = 1
        formatter.maximumSignificantDigits = 2
        return formatter
    }()

    private func axisFormatted(_ value: Double) -> String {
        if metric == .cost { return Self.axisCostFormatter.string(from: value as NSNumber) ?? "—" }
        return value.formatted(
            .number.notation(.compactName).precision(.significantDigits(1...2)).locale(AppLocale.uiLocale)
        )
    }

    /// 纵轴刻度照参照 usage-chart 的 scale()：粗步长取 1/2/2.5/5/10 档，
    /// 顶格 = 步长 × 3，共 4 档（0 / step / 2step / 3step）
    private func yAxisTicks(for series: [UsageAnalytics.Day]) -> [Double] {
        let maxValue = series.compactMap(amount).max() ?? 0
        guard maxValue > 0 else { return [0] }
        let rough = maxValue / 3
        let magnitude = pow(10, floor(log10(rough)))
        let step = [1.0, 2.0, 2.5, 5.0, 10.0].first { $0 * magnitude >= rough }.map { $0 * magnitude } ?? 10 * magnitude
        return [0, step, step * 2, step * 3]
    }

    private func daySummary(_ day: UsageAnalytics.Day) -> String {
        let tokens = day.inputTokens == nil && day.outputTokens == nil
            ? "—" : AdminFormat.count(day.tokens)
        let cost = day.estimatedCost.map(money) ?? "—"
        let sessions = day.sessions.map(AdminFormat.count) ?? "—"
        return "\(AdminFormat.usageDay(day.day))：Token \(tokens) · 估算费用 \(cost) · 会话 \(sessions)"
    }

    private func dailySection(_ usage: UsageAnalytics) -> some View {
        let series = usage.daily.filter { amount($0) != nil }.sorted { $0.day < $1.day }
        let selected = series.first { $0.day == selectedDay }
        let labels = series.enumerated().compactMap { index, day in
            index.isMultiple(of: max(1, Int(ceil(Double(series.count) / 5)))) ? day.day : nil
        }
        return Section {
            VStack(alignment: .leading, spacing: 16) {
                Picker("统计指标", selection: $metric) {
                    Text("Token").tag(Metric.tokens)
                        .accessibilityIdentifier("usage.metric.tokens")
                    Text("估算费用").tag(Metric.cost)
                        .accessibilityIdentifier("usage.metric.cost")
                }
                .pickerStyle(.segmented)
                .sensoryFeedback(.selection, trigger: metric)
                .accessibilityLabel("统计指标")

                if series.isEmpty {
                    Text(metric == .cost ? "当前周期暂无每日费用记录" : "当前周期暂无每日记录")
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                } else {
                    // 折线照参照 usage-chart：单调平滑曲线＋面积填充、
                    // 右轴 4 档紧凑刻度、选中日竖线＋圆点
                    let ticks = yAxisTicks(for: series)
                    Chart(series) { day in
                        let value = amount(day) ?? 0
                        AreaMark(x: .value("日期", day.day), y: .value(metric.rawValue, value))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(Palette.primary.opacity(0.10))
                        LineMark(x: .value("日期", day.day), y: .value(metric.rawValue, value))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(Palette.primary)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                            .accessibilityLabel(AdminFormat.usageDay(day.day))
                            .accessibilityValue(formatted(amount(day)))
                        if selectedDay == day.day {
                            RuleMark(x: .value("日期", day.day))
                                .foregroundStyle(Palette.inkSecondary.opacity(0.35))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            PointMark(x: .value("日期", day.day), y: .value(metric.rawValue, value))
                                .foregroundStyle(Palette.primary)
                                .symbolSize(36)
                        }
                    }
                    .chartYScale(domain: 0...(ticks.last ?? 1))
                    .chartXAxis {
                        AxisMarks(values: labels) { tick in
                            AxisValueLabel {
                                if let value = tick.as(String.self) { Text(AdminFormat.usageDayShort(value)) }
                            }
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .trailing, values: ticks) { tick in
                            AxisGridLine().foregroundStyle(Palette.hairline)
                            AxisValueLabel {
                                if let value = tick.as(Double.self) { Text(axisFormatted(value)) }
                            }
                        }
                    }
                    .chartXSelection(value: $selectedDay)
                    .frame(height: 160)
                }

                // 汇总行照参照：选中日出合计，未选给提示行，无数据提示换周期
                Text(selected.map(daySummary) ?? (series.isEmpty ? "换个周期试试。" : "选择某一天即可查看其合计。"))
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
            }
            .padding(.vertical, 16)
        } header: {
            SettingsSectionHeader("每日用量")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    // MARK: - 活动（参照行式：会话/请求＋既有洞察均值并入同组）

    private func activitySection(_ usage: UsageAnalytics) -> some View {
        Section {
            LabeledContent("会话数", value: usage.totals.totalSessions.map(AdminFormat.count) ?? "—")
            LabeledContent("请求次数", value: usage.totals.totalAPICalls.map(AdminFormat.count) ?? "—")
            if let calls = usage.totals.totalAPICalls, let sessions = usage.totals.totalSessions, sessions > 0 {
                LabeledContent("每会话平均请求", value: (Double(calls) / Double(sessions)).formatted(.number.precision(.fractionLength(1))))
            }
            if let calls = usage.totals.totalAPICalls, calls > 0,
               usage.totals.totalInput != nil || usage.totals.totalOutput != nil {
                LabeledContent("每次请求平均 Token", value: AdminFormat.count(usage.totals.tokens / Double(calls)))
            }
            if let peak = usage.daily.filter({ $0.inputTokens != nil || $0.outputTokens != nil }).max(by: { $0.tokens < $1.tokens }) {
                LabeledContent("用量最高的一天", value: "\(AdminFormat.usageDay(peak.day)) · \(AdminFormat.count(peak.tokens))")
            }
        } header: {
            SettingsSectionHeader("活动")
        }
        .monospacedDigit()
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    // MARK: - Token 明细（Hermes analytics 只给输入/输出；缓存分项无数据源，缺席）

    private func breakdownSection(_ usage: UsageAnalytics) -> some View {
        Section {
            LabeledContent("输入 Token", value: usage.totals.totalInput.map(AdminFormat.count) ?? "—")
            LabeledContent("输出 Token", value: usage.totals.totalOutput.map(AdminFormat.count) ?? "—")
        } header: {
            SettingsSectionHeader("Token 明细")
        }
        .monospacedDigit()
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    // MARK: - 按模型分布（参照：名＋提供方·Token·费用副行＋4pt 占比条＋占比行）

    private func modelsSection(_ models: ModelAnalytics) -> some View {
        let dedupedModels = models.deduplicated.sorted { $0.tokens > $1.tokens }
        let total = max(dedupedModels.map(\.tokens).reduce(0, +), 1)
        return Section {
            ForEach(dedupedModels) { model in
                let ratio = min(max(model.tokens / total, 0), 1)
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.model)
                        .font(.callout)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                    Text(modelSubline(model))
                        .font(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                    shareBar(ratio)
                    Text("占比 \(ratio.formatted(.percent.precision(.fractionLength(1))))")
                        .font(.caption)
                        .foregroundStyle(Palette.inkSecondary)
                }
                .padding(.vertical, OneDayMetrics.spacingS)
            }
        } header: {
            SettingsSectionHeader("按模型分布")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private func modelSubline(_ model: ModelAnalytics.ModelUsage) -> String {
        var parts: [String] = []
        if let provider = model.provider, !provider.isEmpty { parts.append(provider) }
        parts.append("\(AdminFormat.count(model.tokens)) Token")
        if let cost = model.estimatedCost { parts.append(money(cost)) }
        return parts.joined(separator: " · ")
    }

    /// 占比条照参照 UsageBar：4pt 高、宽度变化 240ms 同款贝塞尔
    private func shareBar(_ ratio: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.hairline)
                Capsule()
                    .fill(Palette.primary)
                    .frame(width: geo.size.width * CGFloat(ratio))
                    .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.24), value: ratio)
            }
        }
        .frame(height: 4)
    }

    // MARK: - 口径脚注（参照页脚注组）

    private var notesSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("Token 按输入＋输出计，缓存读不并入。")
                Text("估算费用由服务端按价格表折算，仅供参考。")
                if let refreshed = cache.periods[queryDays]?.refreshed {
                    Text("数据更新于 \(refreshed.formatted(date: .abbreviated, time: .shortened))")
                }
            }
            .font(.footnote)
            .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
    }

    private func load(force: Bool = false) async {
        let requestedDays = queryDays
        let custom = days == 0
        let scope = cache
        let request = UUID()
        latestRequest = request
        errorMessage = nil
        if !force, (custom || scope.periods[requestedDays]?.models != nil), let stamp = scope.periods[requestedDays]?.refreshed,
           (0..<FreshnessGate.standardListTTL).contains(Date().timeIntervalSince(stamp)), Calendar.current.isDateInToday(stamp) { return }
        func current() -> Bool {
            !Task.isCancelled && latestRequest == request && scope === cache && queryDays == requestedDays && custom == (days == 0)
        }
        do {
            let usage = try await appState.performAdmin { client, config in
                try await client.usageAnalytics(config: config, days: requestedDays)
            }
            guard current() else { return }
            let previous = scope.periods[requestedDays]?.models
            scope.periods[requestedDays] = .init(usage: usage, models: previous, refreshed: nil)
            if custom {
                scope.periods[requestedDays] = .init(usage: usage, models: previous, refreshed: Date())
                return
            }
            let breakdown = try? await appState.performAdmin { client, config in
                try await client.modelAnalytics(config: config, days: requestedDays)
            }
            guard current() else { return }
            scope.periods[requestedDays] = .init(usage: usage, models: breakdown ?? previous,
                                                 refreshed: breakdown == nil ? nil : Date())
        } catch {
            guard current() else { return }
            errorMessage = (error as? HermesError)?.userMessage ?? "用量没读出来，可能是网络或服务暂时没响应"
        }
    }
}
