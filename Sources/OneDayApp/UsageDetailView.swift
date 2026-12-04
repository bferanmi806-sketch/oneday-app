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

/// 用量详情（P1-1 重构：原生 iOS 26 List(.insetGrouped) + 核心 KPI + Swift Charts + 预算预警 + 分模型占比）
struct UsageDetailView: View {
    @Environment(AppState.self) private var appState

    @State private var days: Int = 7
    private var cache: UsageSnapshots { appState.sessionScope.usageSnapshots }
    @State private var startDate = Calendar.current.date(byAdding: .day, value: -6, to: Date()) ?? Date()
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

    var body: some View {
        List {
            Section {
                Picker("周期", selection: $days) {
                    Text("今日").tag(1)
                    Text("近 7 天").tag(7)
                    Text("近 30 天").tag(30)
                    Text("自定义").tag(0)
                }
                .pickerStyle(.segmented)

            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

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
            reportSection(usage)
            if let usage {
                breakdownSection(usage)
            }

            if let models, !models.models.isEmpty {
                modelsSection(models)
            }

            if let usage, !usage.daily.isEmpty || (usage.totals.totalAPICalls ?? 0) > 0 {
                NavigationLink {
                    List { insightsToolsSection(usage) }
                        .settingsListLayout()
                        .navigationTitle("用量洞察")
                } label: {
                    Label("用量洞察", systemImage: "chart.bar").foregroundStyle(Palette.ink)
                }
            }
            MonthlyTokenBudgetSection(server: appState.config?.baseString, scope: TokenBudgetPolicy.scope(appState))
            if let errorMessage {
                Section {
                    InlineError(errorMessage)
                    Button("重试") { Task { await load() } }
                        .foregroundStyle(Palette.primary)
                }
                .listRowBackground(Palette.surface)
                .listRowInsets(OneDayMetrics.settingsRowInsets)
            }


        }
        .settingsListLayout()
        .navigationTitle("用量统计")
        .modifier(SettingsDetailTitle())
        .refreshable { await load(force: true) }
        .task(id: "\(days)-\(queryDays)") { await load() }
        .onChange(of: days) { selectedDay = nil }
        .onChange(of: endDate) { selectedDay = nil }
        .onChange(of: metric) { selectedDay = nil }
    }

    private func amount(_ day: UsageAnalytics.Day) -> Double? {
        if metric == .cost { return day.estimatedCost }
        return day.inputTokens == nil && day.outputTokens == nil ? nil : day.tokens
    }

    private func formatted(_ value: Double?) -> String {
        guard let value else { return "—" }
        return metric == .cost ? AdminFormat.cost(value) : AdminFormat.count(value)
    }

    private func reportSection(_ usage: UsageAnalytics?) -> some View {
        let series = (usage?.daily ?? []).filter { amount($0) != nil }.sorted { $0.day < $1.day }
        let selected = series.first { $0.day == selectedDay }
        let totalTokens = usage?.totals.totalInput == nil && usage?.totals.totalOutput == nil ? nil : usage?.totals.tokens
        let total = metric == .tokens ? totalTokens : usage?.totals.totalEstimatedCost
        let period = days == 0 ? AdminFormat.day(startDate) + " – " + AdminFormat.day(endDate) : days == 1 ? "今日" : "近 \(days) 天"
        let labels = series.enumerated().compactMap { index, day in
            index.isMultiple(of: max(1, Int(ceil(Double(series.count) / 5)))) ? day.day : nil
        }
        return Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(selected.map { AdminFormat.usageDay($0.day) } ?? period)
                        .font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    Menu {
                        ForEach(Metric.allCases, id: \.self) { option in
                            Button {
                                metric = option
                            } label: {
                                if metric == option { Label(option.rawValue, systemImage: "checkmark") }
                                else { Text(option.rawValue) }
                            }
                            .accessibilityIdentifier(option == .cost ? "usage.metric.cost" : "usage.metric.tokens")
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(metric.rawValue)
                            Image(systemName: "chevron.up.chevron.down").font(.caption2)
                        }.font(.subheadline)
                    }
                    .accessibilityLabel("统计指标")
                    .accessibilityValue(metric.rawValue)
                }
                Text(formatted(selected.flatMap(amount) ?? total))
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.65)
                if series.isEmpty {
                    Group {
                        if usage == nil && errorMessage == nil {
                            ProgressView().accessibilityLabel("正在读取用量")
                        } else {
                            Text(usage == nil ? "暂无可显示的数据" : "当前周期暂无每日记录")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 144)
                } else {
                    Chart(series) { day in
                        BarMark(x: .value("日期", day.day), y: .value(metric.rawValue, amount(day) ?? 0))
                            .foregroundStyle(selected == nil || selected?.day == day.day ? Palette.primary : Palette.primary.opacity(0.3))
                            .cornerRadius(3)
                            .accessibilityLabel(AdminFormat.usageDay(day.day))
                            .accessibilityValue(formatted(amount(day)))
                    }
                    .chartXAxis {
                        AxisMarks(values: labels) { tick in
                            AxisValueLabel {
                                if let value = tick.as(String.self) { Text(AdminFormat.usageDayShort(value)) }
                            }
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { tick in
                            AxisGridLine().foregroundStyle(Palette.hairline)
                            AxisValueLabel {
                                if let value = tick.as(Double.self) { Text(formatted(value)) }
                            }
                        }
                    }
                    .chartXSelection(value: $selectedDay)
                    .frame(height: 144)
                }
            }.padding(.vertical, 12)
        }
    }

    private func breakdownSection(_ usage: UsageAnalytics) -> some View {
        Section("周期明细") {
            LabeledContent("输入 Token", value: usage.totals.totalInput.map(AdminFormat.count) ?? "—")
            LabeledContent("输出 Token", value: usage.totals.totalOutput.map(AdminFormat.count) ?? "—")
            LabeledContent("请求次数", value: usage.totals.totalAPICalls.map(AdminFormat.count) ?? "—")
            LabeledContent("会话数", value: usage.totals.totalSessions.map(AdminFormat.count) ?? "—")
        }.monospacedDigit()
    }

    private func insightsToolsSection(_ usage: UsageAnalytics) -> some View {
        Section {
            if let calls = usage.totals.totalAPICalls, let sessions = usage.totals.totalSessions, sessions > 0 {
                LabeledContent("每会话平均请求", value: (Double(calls) / Double(sessions)).formatted(.number.precision(.fractionLength(1))))
            }
            if let calls = usage.totals.totalAPICalls, calls > 0, usage.totals.totalInput != nil || usage.totals.totalOutput != nil {
                LabeledContent("每次请求平均 Token", value: AdminFormat.count(usage.totals.tokens / Double(calls)))
            }
            if let peak = usage.daily.filter({ $0.inputTokens != nil || $0.outputTokens != nil }).max(by: { $0.tokens < $1.tokens }) {
                LabeledContent("用量最高的一天", value: AdminFormat.usageDay(peak.day))
                LabeledContent("当日 Token", value: AdminFormat.count(peak.tokens))
            }
        }.monospacedDigit()
    }

    // MARK: - 按模型分布（横向占比条）

    private func modelsSection(_ models: ModelAnalytics) -> some View {
        let dedupedModels = models.deduplicated.sorted { $0.tokens > $1.tokens }
        let total = max(dedupedModels.map(\.tokens).reduce(0, +), 1)
        return Section {
            ForEach(dedupedModels) { model in
                let ratio = min(max(model.tokens / total, 0), 1)
                VStack(alignment: .leading, spacing: OneDayMetrics.spacingXS) {
                    HStack(alignment: .firstTextBaseline, spacing: OneDayMetrics.spacingS) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.model)
                                .font(.system(.callout, design: .monospaced))
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                            if let provider = model.provider, !provider.isEmpty {
                                Text(provider)
                                    .font(.caption)
                                    .foregroundStyle(Palette.inkSecondary)
                            }
                        }
                        Spacer(minLength: OneDayMetrics.spacingS)
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(AdminFormat.count(model.tokens))
                                .font(.system(.callout, design: .monospaced))
                                .foregroundStyle(Palette.ink)
                            Text(String(format: "%.0f%%", ratio * 100))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                    ProgressView(value: ratio)
                        .tint(Palette.primary)
                }
                .padding(.vertical, OneDayMetrics.spacingS)
            }
        } header: {
            SettingsSectionHeader("按模型分布")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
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
