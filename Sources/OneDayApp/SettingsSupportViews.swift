import OneDayDesign
import OneDayCore
import SwiftUI
import UIKit

/// 版本字面单源（设置页重塑 §164）：设置页脚与关于
/// 页 hero 共用——发版五处同改时本文件一处即两面
/// （版本源第五处自此收敛为本常量，grep 校验照旧
/// 命中版本号字面）
enum OneDayVersionLabel {
    static var productName: String { L10n.string("有天") }
    /// 现读 Bundle 真值（台账 175/§391 纠偏：旧字面量
    /// 停在 v0.50.78、与发货版本脱节——版本显示自此只
    /// 认包内 CFBundle 值，读不到才回落字面量兜底）
    private static var bundleVersion: (String, String)? {
        guard let info = Bundle.main.infoDictionary,
              let short = info["CFBundleShortVersionString"]
                as? String,
              let build = info["CFBundleVersion"] as? String
        else { return nil }
        return (short, build)
    }

    static var full: String {
        bundleVersion.map { "\(productName) v\($0.0) (\($0.1))" }
            ?? "\(productName) v1.0.0 (258)"
    }

    static var hero: String {
        bundleVersion.map { "v\($0.0) (\($0.1))" }
            ?? "v1.0.0 (258)"
    }
}

/// App 图标位图（§188）：优先走桌面图标同源通道
/// （CFBundleIcons → AppIcon60x60），Xcode 27 单尺寸
/// AppIcon 在模拟器常不再落 loose 文件——再回落
/// 到 Assets 的 `BrandOneDay` 品牌图集（与母版同源），
/// 保证关于页／设置页脚不会静默缺图标。
enum AppIconBitmap {
    /// 与桌面图标同源的品牌图集名（普通 imageset，
    /// UIImage(named:) 稳定可取）
    static let brandAssetName = "BrandOneDay"

    static let image: UIImage? = {
        if let fromBundleIcons = imageFromBundleIcons() {
            return fromBundleIcons
        }
        if let branded = UIImage(named: brandAssetName) {
            return branded
        }
        return nil
    }()

    private static func imageFromBundleIcons() -> UIImage? {
        guard let icons = Bundle.main.infoDictionary?[
            "CFBundleIcons"
        ] as? [String: Any],
        let primary = icons["CFBundlePrimaryIcon"]
            as? [String: Any] else { return nil }
        if let files = primary["CFBundleIconFiles"]
            as? [String] {
            for name in files.reversed() {
                if let image = UIImage(named: name)
                    ?? UIImage(
                        contentsOfFile: Bundle.main
                            .bundlePath + "/\(name)@2x.png"
                    )
                    ?? UIImage(
                        contentsOfFile: Bundle.main
                            .bundlePath + "/\(name)@3x.png"
                    )
                    ?? UIImage(
                        contentsOfFile: Bundle.main
                            .bundlePath + "/\(name).png"
                    ) {
                    return image
                }
            }
        }
        // §489：单尺寸格式只写 CFBundleIconName 时，
        // 真机仍可能有 AppIcon60x60 loose；模拟器常无
        if primary["CFBundleIconName"] != nil {
            return UIImage(named: "AppIcon60x60")
                ?? UIImage(
                    contentsOfFile: Bundle.main.bundlePath
                        + "/AppIcon60x60@2x.png"
                )
                ?? UIImage(
                    contentsOfFile: Bundle.main.bundlePath
                        + "/AppIcon60x60@3x.png"
                )
        }
        return nil
    }
}

/// App 图标视图（§188）：真实位图＋连续圆角裁切。
/// 消费点＝关于页 hero（68pt/角 17）。设置页脚签名行
/// 的 logo 已按 Apple 设计审计 M5 去掉（品牌让位于内容）。
/// 身自带底色，深浅色同图、不另加框；无障碍恒隐藏
/// （相邻名称文字已达意）。位图通道全失败时仍用
/// `BrandOneDay` 资产名兜底，避免只剩光晕空圈。
struct AppIconView: View {
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        iconImage
            .resizable()
            .interpolation(.high)
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(
                RoundedRectangle(
                    cornerRadius: cornerRadius,
                    style: .continuous
                )
            )
            .accessibilityHidden(true)
    }

    private var iconImage: Image {
        if let image = AppIconBitmap.image {
            Image(uiImage: image)
        } else {
            Image(AppIconBitmap.brandAssetName)
        }
    }
}

// 支持组行盒已于台账 198 收敛 B7 上收设计层
// OneDayMetrics.settingsRowInsets 单源（口径不变）

/// 支持组组头（台账 198 收敛 B7：走设计层共用件
/// SettingsSectionHeader，本文件只留转发壳保既有
/// 调用点不动；题在此处先经 L10n 取词）
private func supportHeader(_ title: String) -> some View {
    SettingsSectionHeader(L10n.string(title))
}

// MARK: - 帮助与反馈

/// 帮助以常见问题、自助诊断和反馈为主。版本更新记录不放在求助路径。
struct HelpView: View {
    @Environment(AppState.self) private var appState
    private enum Topic: String, CaseIterable { case guide = "使用指南", support = "反馈与支持" }
    @State private var topic = Topic.guide
    @State private var feedbackHistory: [FeedbackHistoryEntry] = []
    @State private var faqQuery = ""
    /// 正在重发的留底条目 id（防重复点＋行内进度）
    @State private var resendingEntryIDs: Set<String> = []

    private struct FAQItem: Identifiable {
        let id: String
        let icon: String
        let question: String
        let answer: String
    }

    private static let faqItems: [FAQItem] = [
        FAQItem(
            id: "server-url",
            icon: "server.rack",
            question: L10n.string("服务器地址应该怎么填？"),
            answer: L10n.string("请填写手机可直接访问的 Hermes 地址（如 https://hermes.example.com），不要带结尾斜杠，也不要填 localhost 或 127.0.0.1。")
        ),
        FAQItem(
            id: "auth-mode",
            icon: "person.crop.circle",
            question: L10n.string("登录后还要填密钥吗？"),
            answer: L10n.string("不用。推荐用面板账号密码登录：密码正确即完成登录，之后一切以密码为准。高级「直连」仅供开发者/自动化，日常请忽略。")
        ),
        FAQItem(
            id: "no-reply",
            icon: "sparkles",
            question: L10n.string("连接成功了，但发消息没有回复怎么办？"),
            answer: L10n.string("通常是默认模型或服务商密钥尚未配通。前往「设置 → 智能体 → 模型」检查默认模型并点击测试连通；如果仍有问题，可以运行下方「连接自检」或直接附带诊断提交反馈。")
        ),
        FAQItem(
            id: "privacy-safe",
            icon: "lock.shield",
            question: L10n.string("我的聊天记录和本机权限数据会被上传吗？"),
            answer: L10n.string("不会。有天 没有账号体系，你的对话与凭据只存在于本机和你自己的 Hermes 服务器之间；日历、提醒事项等本机权限也仅在你逐项授权后按需读取。")
        ),
    ]

    private var filteredFAQItems: [FAQItem] {
        let needle = faqQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return Self.faqItems }
        return Self.faqItems.filter {
            $0.question.lowercased().contains(needle)
                || $0.answer.lowercased().contains(needle)
        }
    }

    /// 未确认的状态变化（留底未读标记派生，与记录
    /// 节红点同源）：横幅只由此驱动，用户确认后同消
    private var unseenStatusChanges: [FeedbackStatusSync.Change] {
        feedbackHistory.filter(\.hasUnseenStatusChange).map {
            FeedbackStatusSync.Change(
                ticketID: $0.ticketID, newStatus: $0.lastStatus
            )
        }
    }

    var body: some View {
        List {
            if faqQuery.isEmpty {
                Section {
                    Picker(L10n.string("帮助"), selection: $topic) {
                        ForEach(Topic.allCases, id: \.self) { topic in Text(LocalizedStringKey(topic.rawValue)).tag(topic) }
                    }.pickerStyle(.segmented)
                }.listRowBackground(Color.clear)
            }
            if !faqQuery.isEmpty || topic == .guide {
                faqSection
                if faqQuery.isEmpty { selfServiceSection }
            } else {
                statusChangeBannerSection
                feedbackPrimarySection
                if !feedbackHistory.isEmpty { feedbackHistorySection }
                communitySection
            }
        }
        .settingsListLayout()
        .searchable(text: $faqQuery, prompt: Text("搜索问题"))
        .pageSelectionMotion(topic)
        .navigationTitle("帮助")
        .modifier(SettingsDetailTitle())
        .onAppear {
            feedbackHistory = FeedbackHistoryStore.load()
        }
        .task {
            // 页面出现即刷新未关闭工单状态（2026-12-02
            // 闭环最小版）：对账在 FeedbackStatusSync，
            // 有推进才落盘；404/离线保持留底状态兜底
            let outcome = await FeedbackStatusService.refresh(
                entries: FeedbackHistoryStore.load()
            )
            feedbackHistory = outcome.entries
        }
    }

    /// 状态变化横幅（降级送达面，2026-12-02 闭环最
    /// 小版）：通知条目全由服务端简报下发、本机存档
    /// 只留存桥条目、无本地落条入口（OverviewBridge-
    /// Store.absorbIntoArchive 只吸收服务端条目），
    /// 故不造平行通知系统——状态推进在此页顶横幅＋
    /// 记录节红点送达，用户点「知道了」确认后同消
    @ViewBuilder
    private var statusChangeBannerSection: some View {
        if !unseenStatusChanges.isEmpty {
            Section {
                ForEach(unseenStatusChanges, id: \.ticketID) { change in
                    HStack(alignment: .top, spacing: OneDayMetrics.spacingSM) {
                        SettingsRowIcon(
                            symbol: change.newStatus == .fixed
                                ? "checkmark.circle" : "archivebox"
                        )
                        .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(change.newStatus == .fixed ? L10n.string("反馈已修复") : L10n.string("反馈已关闭"))
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(DesignTokens.primaryText)
                            Text("\(change.ticketID) · \(change.newStatus.changeMessage)")
                                .font(.caption)
                                .foregroundStyle(DesignTokens.secondaryText)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
                }
                Button {
                    acknowledgeStatusChanges()
                } label: {
                    Text("知道了")
                        .font(.footnote.weight(.semibold))
                }
            } header: {
                supportHeader(L10n.string("反馈状态更新"))
            }
            .listRowBackground(DesignTokens.rowBackground)
            .listRowInsets(OneDayMetrics.settingsRowInsets)
        }
    }

    private func acknowledgeStatusChanges() {
        let acknowledged = FeedbackStatusSync.acknowledge(
            entries: feedbackHistory
        )
        feedbackHistory = acknowledged
        FeedbackHistoryStore.save(acknowledged)
    }

    /// 未确认送达条目的同 id 重发（2026-12-02 幂等）：
    /// 流转全在 FeedbackService（留底已由其 upsert 更
    /// 新），这里只回读留底刷新列表——重发确认后该行
    /// 换真工单号，仍未确认则保留重发钮
    private func resendFeedback(_ item: FeedbackHistoryEntry) async {
        resendingEntryIDs.insert(item.id)
        _ = await FeedbackService.resend(entry: item, appState: appState)
        resendingEntryIDs.remove(item.id)
        feedbackHistory = FeedbackHistoryStore.load()
    }

    private func statusBadgeColor(
        _ status: FeedbackTicketStatus
    ) -> Color {
        switch status {
        case .received: return DesignTokens.secondaryText
        case .fixed: return DesignTokens.successText
        case .closed: return DesignTokens.tertiaryText
        }
    }

    private var feedbackPrimarySection: some View {
        Section {
            NavigationLink(value: SettingsRoute.feedback(.bug)) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "paperplane")
                    Text("提交反馈")
                        .font(.rowTitleL)
                        .foregroundStyle(DesignTokens.primaryText)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
                .contentShape(Rectangle())
            }

            NavigationLink(value: SettingsRoute.feedback(.feature)) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "lightbulb")
                    Text("功能建议")
                        .font(.rowTitleL)
                        .foregroundStyle(DesignTokens.primaryText)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
                .contentShape(Rectangle())
            }
        } header: {
            supportHeader(L10n.string("反馈"))
        }
        .listRowBackground(DesignTokens.rowBackground)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var faqSearchSection: some View {
        Section {
            SettingsCapsuleSearchBar(placeholder: L10n.string("搜索常见问题"), text: $faqQuery)
                .padding(.vertical, 4)
        }
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
        .listRowSeparator(.hidden)
    }

    private var feedbackHistorySection: some View {
        Section {
            ForEach(feedbackHistory.prefix(5)) { item in
                HStack(alignment: .top, spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: item.category.symbol)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(item.category.title)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(DesignTokens.primaryText)
                            Text(item.ticketID)
                                .font(.caption2.monospaced())
                                .foregroundStyle(DesignTokens.secondaryText)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(DesignTokens.cardSurface, in: Capsule())
                            if item.deliveryState == .confirmed {
                                Text(item.lastStatus.displayName)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(statusBadgeColor(item.lastStatus))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(DesignTokens.cardSurface, in: Capsule())
                            } else {
                                // 未确认送达/确认中：送达状态
                                // 优先于工单状态（工单号还是
                                // 占位、状态无从谈起）
                                Text(item.deliveryState.displayName)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(
                                        item.deliveryState == .unconfirmed
                                            ? DesignTokens.danger
                                            : DesignTokens.secondaryText
                                    )
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(DesignTokens.cardSurface, in: Capsule())
                            }
                            Spacer(minLength: 0)
                            Text(item.submittedAt, style: .relative)
                                .font(.caption2)
                                .foregroundStyle(DesignTokens.secondaryText)
                        }
                        Text(item.excerpt)
                            .font(.footnote)
                            .foregroundStyle(DesignTokens.secondaryText)
                            .lineLimit(2)
                        if item.canResend {
                            HStack(spacing: 8) {
                                Button {
                                    Task { await resendFeedback(item) }
                                } label: {
                                    if resendingEntryIDs.contains(item.id) {
                                        ProgressView()
                                            .controlSize(.small)
                                    } else {
                                        Text("一键重发")
                                            .font(.caption.weight(.semibold))
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .disabled(resendingEntryIDs.contains(item.id))
                                Text("用原提交编号重发，不会重复建单")
                                    .font(.caption2)
                                    .foregroundStyle(DesignTokens.secondaryText)
                            }
                            .padding(.top, 2)
                        }
                    }
                }
                .padding(.vertical, 6)
            }
        } header: {
            HStack(spacing: 6) {
                supportHeader(L10n.string("最近提交记录"))
                if !unseenStatusChanges.isEmpty {
                    Circle()
                        .fill(DesignTokens.danger)
                        .frame(width: 7, height: 7)
                    Text("\(unseenStatusChanges.count) 条状态更新")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(DesignTokens.danger)
                        .textCase(nil)
                }
                Spacer(minLength: 0)
            }
        }
        .listRowBackground(DesignTokens.rowBackground)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var faqSection: some View {
        Section {
            if filteredFAQItems.isEmpty {
                Text("没有匹配的问题，试试别的关键词，或直接提交反馈。")
                    .font(.footnote)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                ForEach(filteredFAQItems) { item in
                    NavigationLink {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                Text(item.question).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                                Text(item.answer).textSelection(.enabled)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
                        }.navigationTitle("使用指南").navigationBarTitleDisplayMode(.inline)
                    } label: {
                        Label(item.question, systemImage: item.icon).foregroundStyle(DesignTokens.primaryText)
                    }
                }
            }
        } header: {
            supportHeader(L10n.string("常见问题"))
        }
        .listRowBackground(DesignTokens.rowBackground)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var selfServiceSection: some View {
        Section {
            NavigationLink(value: SettingsRoute.connectionSelfCheck) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "antenna.radiowaves.left.and.right")
                    Text("连接自检")
                        .font(.rowTitleL)
                        .foregroundStyle(DesignTokens.primaryText)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
                .contentShape(Rectangle())
            }
            NavigationLink(value: SettingsRoute.healthCheck) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsRowIcon(symbol: "stethoscope")
                    Text("体检")
                        .font(.rowTitleL)
                        .foregroundStyle(DesignTokens.primaryText)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: OneDayMetrics.settingsRowHeight)
                .contentShape(Rectangle())
            }
        } header: {
            supportHeader(L10n.string("排查"))
        }
        .listRowBackground(DesignTokens.rowBackground)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var communitySection: some View {
        Section {
            linkRow(icon: "envelope", color: DesignTokens.primaryText, title: L10n.string("邮件"), subtitle: nil, url: "mailto:\(FeedbackEndpointConfig.supportEmail)")
            brandLinkRow(mark: .telegram, title: "Telegram", url: "https://t.me/threedog03")
            brandLinkRow(mark: .x, title: "X", url: "https://x.com/inkroot001")
            linkRow(icon: "text.bubble", color: DesignTokens.primaryText, title: "GitHub", subtitle: nil, url: "https://github.com/yyyyymmmmm/oneday-app/issues")
            linkRow(icon: "book.closed", color: DesignTokens.primaryText, title: L10n.string("文档"), subtitle: nil, url: "https://github.com/NousResearch/hermes-agent")
        } header: {
            supportHeader(L10n.string("联系"))
        }
        .listRowBackground(DesignTokens.rowBackground)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private func helpRow(
        icon: String, color: Color, title: String, text: String
    ) -> some View {
        HStack(alignment: .top, spacing: OneDayMetrics.spacingSM) {
            SettingsRowIcon(symbol: icon)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.string(title))
                    .font(.rowTitleL)
                    .foregroundStyle(DesignTokens.primaryText)
                Text(L10n.string(text))
                    .font(.footnote)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private func linkRow(
        icon: String, color: Color, title: String, subtitle: String?, url: String
    ) -> some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: OneDayMetrics.spacingSM) {
                SettingsRowIcon(symbol: icon)
                Text(L10n.string(title))
                    .font(.rowTitleL)
                    .foregroundStyle(DesignTokens.primaryText)
                Spacer(minLength: OneDayMetrics.spacingS)
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DesignTokens.tertiaryText)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: OneDayMetrics.settingsRowHeight)
            .contentShape(Rectangle())
        }
    }


}


// MARK: - 品牌标行图标（X / Telegram）

/// X 与 Telegram 的真实品牌形：矢量路径手写（X 为官方 24×24 标志路径；
/// Telegram 为纸飞机品牌形），单色填充行墨色，与 SF 符号行图标同槽（28×28、
/// 形体约 20pt），不许彩色大 logo 破坏列表统一。不从网上拖图。
private enum BrandMark {
    case x
    case telegram
}

/// X 官方标志（24×24 视口，几何取自品牌标志路径）。
private struct XBrandShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let s = min(rect.width, rect.height) / 24
        let ox = rect.minX + (rect.width - 24 * s) / 2
        let oy = rect.minY + (rect.height - 24 * s) / 2
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
        path.move(to: p(18.244, 2.25))
        path.addLine(to: p(21.552, 2.25))
        path.addLine(to: p(14.325, 10.51))
        path.addLine(to: p(22.827, 21.75))
        path.addLine(to: p(16.17, 21.75))
        path.addLine(to: p(10.956, 14.933))
        path.addLine(to: p(4.99, 21.75))
        path.addLine(to: p(1.68, 21.75))
        path.addLine(to: p(9.41, 12.915))
        path.addLine(to: p(1.254, 2.25))
        path.addLine(to: p(8.08, 2.25))
        path.addLine(to: p(12.793, 8.481))
        path.closeSubpath()
        path.move(to: p(17.083, 19.77))
        path.addLine(to: p(18.916, 19.77))
        path.addLine(to: p(7.084, 4.126))
        path.addLine(to: p(5.117, 4.126))
        path.closeSubpath()
        return path
    }
}

/// Telegram 纸飞机品牌形（448×512 视口，几何取自品牌纸飞机剪影路径；
/// 仅飞机本身，不带圆形底——小尺寸行图标里圆底会糊成实心盘）。
private struct TelegramBrandShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let s = min(rect.width / 448, rect.height / 512)
        let ox = rect.minX + (rect.width - 448 * s) / 2
        let oy = rect.minY + (rect.height - 512 * s) / 2
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * s, y: oy + y * s) }
        path.move(to: p(446.7, 98.6))
        path.addLine(to: p(379.1, 417.4))
        path.addCurve(to: p(341.8, 434.8), control1: p(374.0, 439.9), control2: p(360.7, 445.4))
        path.addLine(to: p(238.8, 358.9))
        path.addLine(to: p(189.1, 406.7))
        path.addCurve(to: p(168.3, 416.8), control1: p(183.6, 412.2), control2: p(179.0, 416.8))
        path.addLine(to: p(175.7, 311.9))
        path.addLine(to: p(366.6, 139.4))
        path.addCurve(to: p(353.7, 135.3), control1: p(374.9, 132.0), control2: p(364.8, 127.9))
        path.addLine(to: p(117.8, 284.0))
        path.addLine(to: p(16.2, 252.2))
        path.addCurve(to: p(20.8, 219.5), control1: p(-5.9, 245.3), control2: p(-6.3, 230.1))
        path.addLine(to: p(418.2, 1.2))
        path.addCurve(to: p(446.7, 98.6), control1: p(436.7, -4.5), control2: p(448.2, 6.4))
        path.closeSubpath()
        return path
    }
}

private struct BrandMarkIcon: View {
    let mark: BrandMark

    var body: some View {
        Group {
            switch mark {
            case .x: XBrandShape().frame(width: 20, height: 20)
            case .telegram: TelegramBrandShape().frame(width: 20, height: 20)
            }
        }
        .foregroundStyle(DesignTokens.primaryText)
        .frame(width: 28, height: 28)
        .accessibilityHidden(true)
    }
}

/// 品牌标链接行：与同文件 linkRow 同形态（图标槽＋标题＋右上箭头），只把图标换成真实品牌形。
private func brandLinkRow(mark: BrandMark, title: String, url: String) -> some View {
    Link(destination: URL(string: url)!) {
        HStack(spacing: OneDayMetrics.spacingSM) {
            BrandMarkIcon(mark: mark)
            Text(L10n.string(title))
                .font(.rowTitleL)
                .foregroundStyle(DesignTokens.primaryText)
            Spacer()
            Image(systemName: "arrow.up.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(DesignTokens.tertiaryText)
                .accessibilityHidden(true)
        }
        .frame(minHeight: OneDayMetrics.settingsRowHeight)
        .contentShape(Rectangle())
    }
}

// MARK: - 关于

/// 大厂级「关于 OneDay」页：旗舰品牌 Hero（点按复制完整版本与系统信息）+
/// 快捷反馈与分享 + 法律与隐私承诺 + 开源署名与致谢
struct AboutView: View {
    @State private var versionCopied = false
    @State private var releaseCardPresented = false

    private var copyableVersionSummary: String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return "\(OneDayVersionLabel.full) · iOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
    }

    var body: some View {
        List {
            heroSection
            Section {
                Button { releaseCardPresented = true } label: {
                    Label(L10n.string("最新发布"), systemImage: "doc.text").foregroundStyle(DesignTokens.primaryText)
                }
                ShareLink(item: URL(string: "https://github.com/yyyyymmmmm/oneday-app")!) {
                    Label(L10n.string("分享 Hodie"), systemImage: "square.and.arrow.up").foregroundStyle(DesignTokens.primaryText)
                }
            }
            .listRowBackground(DesignTokens.rowBackground)
            .listRowInsets(OneDayMetrics.settingsRowInsets)
            legalSection
            openSourceSection
            Section {
                NavigationLink(value: SettingsRoute.help) { Label(L10n.string("帮助"), systemImage: "questionmark.circle") }
                NavigationLink(value: SettingsRoute.feedback(.other)) { Label(L10n.string("意见反馈"), systemImage: "paperplane") }
            }.foregroundStyle(DesignTokens.primaryText)
            .listRowBackground(DesignTokens.rowBackground)
            .listRowInsets(OneDayMetrics.settingsRowInsets)
            creditsFooter
        }
        .settingsListLayout()
        .listRowSeparatorTint(DesignTokens.separator)
        .toolbarBackground(DesignTokens.pageBackground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .navigationTitle("关于")
        .modifier(SettingsDetailTitle())
        .sheet(isPresented: $releaseCardPresented) {
            ReleaseEvidenceCardView()
        }
    }

    private var heroSection: some View {
        Section {
            VStack(alignment: .center, spacing: 10) {
                AppIconView(size: 68, cornerRadius: 17)
                Text(OneDayVersionLabel.productName).font(.title.weight(.bold))
                Text("基于 Hermes Agent 的原生应用").font(.subheadline).foregroundStyle(DesignTokens.secondaryText)
                Button {
                    UIPasteboard.general.string = copyableVersionSummary
                    Haptics.success()
                    versionCopied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.6))
                        versionCopied = false
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(versionCopied ? L10n.string("已复制") : OneDayVersionLabel.hero)
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(versionCopied ? DesignTokens.successText : DesignTokens.secondaryText)
                        Image(systemName: versionCopied ? "checkmark" : "doc.on.doc")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(versionCopied ? DesignTokens.successText : DesignTokens.tertiaryText)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 28)
                    .background(DesignTokens.cardSurface, in: Capsule())
                }
                .buttonStyle(.plain)
                .animation(.snappy(duration: 0.2), value: versionCopied)
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        }
        .listRowBackground(DesignTokens.rowBackground)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var legalSection: some View {
        Section {
            legalRow(icon: "lock.shield", color: DesignTokens.primaryText, title: L10n.string("隐私政策"), route: .privacy)
            legalRow(icon: "doc.text", color: DesignTokens.primaryText, title: L10n.string("用户协议"), route: .terms)
        } header: {
            supportHeader(L10n.string("条款"))
        }
        .listRowBackground(DesignTokens.rowBackground)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private func legalRow(
        icon: String, color: Color, title: String, route: SettingsRoute
    ) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: OneDayMetrics.spacingSM) {
                SettingsRowIcon(symbol: icon)
                Text(L10n.string(title))
                    .font(.rowTitleL)
                    .foregroundStyle(DesignTokens.primaryText)
                Spacer(minLength: OneDayMetrics.spacingS)
            }
            .frame(minHeight: OneDayMetrics.settingsRowHeight)
            .contentShape(Rectangle())
        }
    }

    private var openSourceSection: some View {
        Section {
            linkRow(icon: "envelope", color: DesignTokens.primaryText, title: L10n.string("邮件"), url: "mailto:\(FeedbackEndpointConfig.supportEmail)")
            brandLinkRow(mark: .telegram, title: "Telegram", url: "https://t.me/threedog03")
            brandLinkRow(mark: .x, title: "X", url: "https://x.com/inkroot001")
            linkRow(icon: "chevron.left.forwardslash.chevron.right", color: DesignTokens.primaryText, title: L10n.string("OneDay 开源"), url: "https://github.com/yyyyymmmmm/oneday-app")
            linkRow(icon: "cpu", color: DesignTokens.primaryText, title: L10n.string("Hermes 开源"), url: "https://github.com/NousResearch/hermes-agent")
        } header: {
            supportHeader(L10n.string("联系与开源"))
        }
        .listRowBackground(DesignTokens.rowBackground)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var creditsFooter: some View {
        Section {
            Text("© 2026 Hodie")
                .font(.caption2)
                .foregroundStyle(DesignTokens.secondaryText)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 6)
                .listRowBackground(Color.clear)
        }
    }

    private func linkRow(icon: String, color: Color, title: String, url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: OneDayMetrics.spacingSM) {
                SettingsRowIcon(symbol: icon)
                Text(L10n.string(title))
                    .font(.rowTitleL)
                    .foregroundStyle(DesignTokens.primaryText)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DesignTokens.tertiaryText)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: OneDayMetrics.settingsRowHeight)
            .contentShape(Rectangle())
        }
    }

}

// MARK: - 发布卡（试版）

/// 随安装包发布的交付证据。首版只呈现已验收的本次发布，
/// 不伪造在线状态；后续再接入发布记录与例行模板。
private enum ReleaseEvidence {
    static let version = "1.0.4"
    static let build = "295"
    static let sourceRevision = "d1c90748"
    static let bundleID = "site.didichou.oneday"
    static let sha256 = "f53425f0f3bae89a7e3ffc4823867c126785623f1fb879bbe1e368db0f4165fa"
    static let archivePath = "OneDay/Releases/iOS/1.0.4 (295)"
    static let latestPath = "OneDay/Releases/iOS/latest"
}

private struct ReleaseEvidenceCardView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("发布卡")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(DesignTokens.primaryText)
                        Text("把每次出包的版本、校验、签名与归档证据收在一起，发布前后一眼核验。")
                            .font(.body)
                            .foregroundStyle(DesignTokens.secondaryText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 8)
                }
                .listRowBackground(DesignTokens.rowBackground)

                Section(L10n.string("验收")) {
                    evidenceRow(L10n.string("版本与构建"), value: "v\(ReleaseEvidence.version) (\(ReleaseEvidence.build))")
                    evidenceRow(L10n.string("包名"), value: ReleaseEvidence.bundleID)
                    evidenceRow(L10n.string("签名"), value: "未签名 · 已核验")
                    evidenceRow("SHA-256", value: ReleaseEvidence.sha256, monospaced: true)
                }
                .listRowBackground(DesignTokens.rowBackground)

                Section(L10n.string("归档")) {
                    evidenceRow(L10n.string("主线基线"), value: ReleaseEvidence.sourceRevision, monospaced: true)
                    evidenceRow(L10n.string("NAS 发布目录"), value: ReleaseEvidence.archivePath)
                    evidenceRow(L10n.string("latest 入口"), value: ReleaseEvidence.latestPath + L10n.string(" · 校验一致"))
                }
                .listRowBackground(DesignTokens.rowBackground)

                Section(L10n.string("说明")) {
                    Label(L10n.string("本卡随包固化当前发布证据；后续可建为例行，自动收集构建、验包、归档与读取结果。"), systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(DesignTokens.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .listRowBackground(DesignTokens.rowBackground)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(DesignTokens.pageBackground)
            .navigationTitle("最新发布")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func evidenceRow(_ title: String, value: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .top, spacing: OneDayMetrics.spacingSM) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.rowTitleL)
                    .foregroundStyle(DesignTokens.primaryText)
                Text(value)
                    .font(monospaced ? .footnote.monospaced() : .footnote)
                    .foregroundStyle(DesignTokens.secondaryText)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(DesignTokens.accent)
                .accessibilityLabel("已核验")
        }
        .padding(.vertical, 5)
    }
}

// MARK: - 法律文档页

/// 隐私政策／用户协议正式全文（设置页重塑 §164；
/// 用户 2026-11-11 亲口授权「隐私和协议你自己给咱
/// 们写好」——由开发方自拟全文，替代原型亲递的草
/// 稿结构稿，草稿标记随之撤销）：正文与仓内
/// docs/PRIVACY-POLICY.md／docs/USER-AGREEMENT.md
/// 同文，简体中文为正文，繁体与英文经本地化词条同
/// 文跟随。条款只述已成立的真实数据流（无账号体系、
/// 无中转服务器、凭据只存本机钥匙串、设备数据副本
/// 只在用户自己的服务器），生效日期 2026-11-11
struct LegalDocumentView: View {
    enum Kind: String, Identifiable {
        case privacy, terms

        var id: String { rawValue }

        var title: String {
            switch self {
            case .privacy: return L10n.string("隐私政策")
            case .terms: return L10n.string("用户协议")
            }
        }

        /// 章节（标题＋正文，正文段落以空行分隔）：
        /// 标题与正文都是中文源串，经本地化词条取词
        var sections: [(heading: String, body: String)] {
            switch self {
            case .privacy: return Self.privacySections
            case .terms: return Self.termsSections
            }
        }

        private static let privacySections: [(heading: String, body: String)] = [
            (
                L10n.string("运营方与联系方式"),
                L10n.string("有天 由知和数智（下称「我们」）开发并维护。本政策说明 有天 在你使用过程中如何处理、存储与保护信息。如有疑问或建议，可通过 App 内「设置 → 帮助与反馈 → 提交意见反馈」、发送邮件至 inkroot001@gmail.com，或访问官网 oneday.didichou.site/support 联系我们。")
            ),
            (
                L10n.string("核心原则：无账号、无追踪、数据归你所有"),
                L10n.string("有天 没有账号体系，不要求注册，也不建立与你个人身份绑定的云端档案；App 内不集成任何广告 SDK、跨应用追踪 SDK（不申请 IDFA）或静默统计分析 SDK。")
            ),
            (
                L10n.string("服务器地址与凭据仅存本机钥匙串"),
                L10n.string("你填写的 Hermes 服务器地址与登录凭据（面板账号密码或 API 密钥）仅保存在这台设备的系统钥匙串（Keychain）中，用于直连你自己的 Hermes 服务器。我们无法读取你的凭据，凭据也不会同步至我们的服务器或任何第三方云服务。")
            ),
            (
                L10n.string("对话与文件只在你与你的服务器之间流转"),
                L10n.string("你的对话内容，以及你上传、智能体生成的文件，均在这台设备与你自己的 Hermes 服务器之间直接传输，不经过我们或任何第三方的中转。本地缓存仅保存在设备沙盒内，你可随时在设备与服务器上删除。")
            ),
            (
                L10n.string("设备权限：逐项授权、拒绝可用、按需调用"),
                L10n.string("日历、提醒事项、通讯录、照片、定位与媒体库等本机数据，仅在你逐项授予 iOS 系统权限并主动开启后才会被按需读取，不会回传给我们。麦克风与语音识别仅在语音输入时于本机完成；相机仅在你主动拍照时开启；面容 ID 仅用于本地本人确认。你可随时在「设置 → 扩展 → 连接器」关闭开关，或前往 iOS 系统设置撤回权限。")
            ),
            (
                L10n.string("意见反馈（仅在你主动提交时发送）"),
                L10n.string("当你主动在 App 内使用「意见反馈」提交问题或建议时，你填写的描述、可选截图与联系方式，以及你主动勾选附带的脱敏诊断摘要（仅含 App 版本、系统版本、设备型号与已剔除网址及邮箱的诊断留痕，不含服务器地址、密钥或聊天正文，且支持提交前预览）会经 HTTPS 发送至我们的反馈接收服务，仅用于定位故障、回复咨询与改进产品。")
            ),
            (
                L10n.string("你配置的第三方服务"),
                L10n.string("你在自己的服务器或 App 中自行添加的模型服务商、MCP 连接器与消息渠道等第三方服务，由你自行提供地址与密钥；经这些服务处理的数据适用对应服务商的隐私政策，我们无法查看或控制。")
            ),
            (
                L10n.string("你的权利与数据管理"),
                L10n.string("你的数据完全保存在你的设备与你自己的 Hermes 服务器上。你可随时在「设置 → 账户与服务 → 当前服务器」断开连接以清除本机凭据，在「设置 → 扩展 → 连接器」关闭本机权限，或卸载 App 以清除本机全部本地记录。如需删除已主动提交的意见反馈，请凭反馈编号发邮件至 inkroot001@gmail.com 联系我们。")
            ),
            (
                L10n.string("未成年人保护"),
                L10n.string("有天 面向能够自行部署与管理个人服务器的用户。未成年人应在监护人指导下使用；监护人如发现未成年人未经同意提交了反馈信息，请通过上方邮箱联系我们，我们将及时处理与删除。")
            ),
            (
                L10n.string("政策变更与生效"),
                L10n.string("本政策自 2026 年 11 月 30 日起生效，并与官网 oneday.didichou.site/privacy 保持同步。如我们变更信息处理方式，会先更新本页并注明新的生效日期；涉及重大变化时会在 App 内显著提示，更新后继续使用即视为接受变更后的政策。")
            ),
        ]

        private static let termsSections: [(heading: String, body: String)] = [
            (
                L10n.string("服务定位与范围"),
                L10n.string("有天 是由知和数智开发的原生客户端软件，用于连接你自己部署或合法授权访问的 Hermes 服务（由 Nous Research 维护的开源项目）。有天 本身不提供托管云服务或模型算力：没有我们的服务器承接你的日常对话、文件或设备数据。")
            ),
            (
                L10n.string("自托管架构与责任边界"),
                L10n.string("服务器的部署、网络安全、HTTPS 证书、运行可用性与数据备份由你或你的服务器提供方负责。因服务器故障、配置不当、密钥泄露或第三方模型服务中断造成的服务不可用或数据损失，由你或相应服务提供方承担责任。")
            ),
            (
                L10n.string("AI 生成内容与操作确认"),
                L10n.string("智能体的回复由你配置的模型自动生成，可能存在不准确、过时或虚构情形，不构成医疗、法律、投资理财等专业建议，重要决定请自行核实。通过智能体执行的写入或高敏操作（如修改文件、创建日程/提醒、调用设备能力等）须由你在执行前确认，你对已确认执行的操作及其后果负责；请勿批准你不理解的操作。")
            ),
            (
                L10n.string("可接受使用规范"),
                L10n.string("你承诺遵守所在地适用法律法规，不利用 有天 从事违法违规、侵权或危害公共安全的活动，不未经授权攻击或干扰他人系统与服务，不恶意滥用意见反馈接口。")
            ),
            (
                L10n.string("知识产权与开源署名"),
                L10n.string("有天 客户端以开源形式发布于 GitHub 仓库，其使用与分发遵循仓库所附许可证。Hermes 为 Nous Research 维护的开源项目，权利归其权利人所有。本协议提及的其他第三方名称与标识归各自权利人所有，不表示隶属或背书关系。")
            ),
            (
                L10n.string("免责声明与责任限制"),
                L10n.string("在法律允许的最大范围内，有天 按「现状」和「现有」提供，我们不对软件完全无错误或无中断作出明示或默示保证；对于因使用或无法使用 有天 引起的间接、偶然或后果性损失，我们不承担责任。本条不排除依法不得排除的责任。")
            ),
            (
                L10n.string("终止与协议变更"),
                L10n.string("你可以随时停止使用、断开连接或卸载 有天，卸载客户端不会影响你自有服务器上的数据。我们更新协议时会同步更新本页与官网 oneday.didichou.site/terms 并注明新的生效日期；重大变更会在 App 内显著提示，更新后继续使用即视为接受。")
            ),
            (
                L10n.string("适用法律与联系方式"),
                L10n.string("本协议适用中华人民共和国法律（如你所在地法律对消费者享有不可放弃的强制性保护，从其规定），自 2026 年 11 月 30 日起生效。如有疑问，可发送邮件至 inkroot001@gmail.com 或访问 oneday.didichou.site/support 联系我们。")
            ),
        ]
    }

    let kind: Kind

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("生效日期：2026 年 11 月 30 日")
                    .font(.subheadline).foregroundStyle(DesignTokens.secondaryText)
                ForEach(Array(kind.sections.enumerated()), id: \.offset) { _, section in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.string(section.heading)).font(.headline).accessibilityAddTraits(.isHeader)
                        Text(L10n.string(section.body)).font(.body).textSelection(.enabled)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .background(DesignTokens.pageBackground)
        .navigationTitle(kind.title)
        .modifier(SettingsDetailTitle())
    }


}
