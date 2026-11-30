import OneDayDesign
import OneDayCore
import SwiftUI
import UIKit

/// 版本字面单源（设置页重塑 §164）：设置页脚与关于
/// 页 hero 共用——发版五处同改时本文件一处即两面
/// （版本源第五处自此收敛为本常量，grep 校验照旧
/// 命中版本号字面）
enum OneDayVersionLabel {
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
        bundleVersion.map { "OneDay v\($0.0) (\($0.1))" }
            ?? "OneDay v1.0.0 (258)"
    }

    static var hero: String {
        bundleVersion.map { "v\($0.0) (\($0.1))" }
            ?? "v1.0.0 (258)"
    }
}

/// App 图标位图（§188）：经 Info.plist 的 CFBundleIcons
/// 取图标集文件名再 UIImage(named:)——与桌面图标同
/// 源（Assets 的 AppIcon 图标集）、换图标自动跟随，
/// 不复制位图、不占位。取不到返回 nil，消费方整件
/// 降级（只少图标、不留空框）
enum AppIconBitmap {
    static let image: UIImage? = {
        guard let icons = Bundle.main.infoDictionary?[
            "CFBundleIcons"
        ] as? [String: Any],
        let primary = icons["CFBundlePrimaryIcon"]
            as? [String: Any] else { return nil }
        if let files = primary["CFBundleIconFiles"]
            as? [String],
            let name = files.last,
            let image = UIImage(named: name) {
            return image
        }
        // §489（HIG 批 A／P2-04 连带）：图标集转单尺寸
        // 格式后 Info.plist 只写 CFBundleIconName、无
        // CFBundleIconFiles 数组；actool 仍把主尺寸位
        // 图以 AppIcon60x60 loose 文件落在包根，按约
        // 定名取（与旧通道同为包内位图、同源桌面图标）
        if primary["CFBundleIconName"] != nil {
            return UIImage(named: "AppIcon60x60")
        }
        return nil
    }()
}

/// App 图标视图（§188）：真实位图＋连续圆角裁切。
/// 消费点＝设置页脚签名行（19pt/角 5）与关于页 hero
/// （68pt/角 17），尺寸由消费点按原型口径给。图标本
/// 身自带底色，深浅色同图、不另加框；无障碍恒隐藏
/// （相邻名称文字已达意）
struct AppIconView: View {
    let size: CGFloat
    let cornerRadius: CGFloat

    var body: some View {
        if let image = AppIconBitmap.image {
            Image(uiImage: image)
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

/// 大厂级「帮助与反馈」页：顶部原生反馈主入口 + 我的反馈记录回执 +
/// 可折叠常见问题手风琴 + 一键自助诊断入口 + 社区与版本更新说明
struct HelpView: View {
    @State private var expandedFAQIDs: Set<String> = []
    @State private var feedbackHistory: [FeedbackHistoryEntry] = []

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
            question: "服务器地址应该怎么填？",
            answer: "请填写手机可直接访问的 Hermes 地址（如 https://hermes.example.com），不要带结尾斜杠，也不要填 localhost 或 127.0.0.1。"
        ),
        FAQItem(
            id: "auth-mode",
            icon: "key",
            question: "密码登录和密钥登录有什么区别？",
            answer: "密码登录使用官方 Hermes Web 面板的账号与密码，验证通过后 App 会自动换取 API 密钥并安全存入本机钥匙串；密钥登录则直接填写 API_SERVER_KEY，适合仅开启网关的场景。"
        ),
        FAQItem(
            id: "no-reply",
            icon: "sparkles",
            question: "连接成功了，但发消息没有回复怎么办？",
            answer: "通常是默认模型或服务商密钥尚未配通。前往「设置 → 个性化 → 模型」检查默认模型并点击测试连通；如果仍有问题，可以运行下方「连接自检」或直接附带诊断提交反馈。"
        ),
        FAQItem(
            id: "privacy-safe",
            icon: "lock.shield",
            question: "我的聊天记录和本机权限数据会被上传吗？",
            answer: "不会。OneDay 没有账号体系，你的对话与凭据只存在于本机和你自己的 Hermes 服务器之间；日历、提醒事项等本机权限也仅在你逐项授权后按需读取。"
        ),
    ]

    var body: some View {
        List {
            SettingsHeroCard(
                symbol: "questionmark.circle.fill",
                tint: Color(hex: 0x30B0C7),
                title: "帮助与反馈",
                subtitle: "应用内直接反馈问题与建议，或通过常见问题与自助诊断快速排查。",
                statusText: OneDayVersionLabel.hero,
                statusTone: .healthy
            )

            feedbackPrimarySection

            if !feedbackHistory.isEmpty {
                feedbackHistorySection
            }

            faqSection
            selfServiceSection
            communitySection
            releaseNotesSection
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle("帮助与反馈")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            feedbackHistory = FeedbackHistoryStore.load()
        }
    }

    private var feedbackPrimarySection: some View {
        Section {
            NavigationLink(value: SettingsRoute.feedback(.bug)) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Palette.primary.opacity(0.12))
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Palette.primary)
                    }
                    .frame(width: 36, height: 36)
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("提交意见反馈")
                            .font(.rowTitleL.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                        Text("支持问题回报、功能建议、附带截图与自动脱敏诊断")
                            .font(.caption)
                            .foregroundStyle(Palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 6)
                .contentShape(Rectangle())
            }

            NavigationLink(value: SettingsRoute.feedback(.feature)) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsGradientBadge(symbol: "lightbulb", tint: Color(hex: 0xFF9F0A), size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("提一个功能想法")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Text("告诉我们你希望 OneDay 下一步进化什么能力")
                            .font(.caption)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
        } header: {
            supportHeader("意见反馈")
        } footer: {
            Text("应用内提交免登录、免配置邮箱；附带的诊断信息会自动脱敏，不含服务器地址、密钥或聊天记录。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var feedbackHistorySection: some View {
        Section {
            ForEach(feedbackHistory.prefix(5)) { item in
                HStack(alignment: .top, spacing: OneDayMetrics.spacingSM) {
                    SettingsGradientBadge(symbol: item.category.symbol, tint: Palette.primary, size: 30)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(item.category.title)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Palette.ink)
                            Text(item.ticketID)
                                .font(.caption2.monospaced())
                                .foregroundStyle(Palette.inkSecondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Palette.fillTertiary, in: Capsule())
                            Spacer(minLength: 0)
                            Text(item.submittedAt, style: .relative)
                                .font(.caption2)
                                .foregroundStyle(Palette.inkMuted)
                        }
                        Text(item.excerpt)
                            .font(.footnote)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(2)
                    }
                }
                .padding(.vertical, 6)
            }
        } header: {
            supportHeader("最近提交记录")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var faqSection: some View {
        Section {
            ForEach(Self.faqItems) { item in
                let isExpanded = expandedFAQIDs.contains(item.id)
                Button {
                    Haptics.selection()
                    withAnimation(.snappy(duration: 0.24)) {
                        if isExpanded {
                            expandedFAQIDs.remove(item.id)
                        } else {
                            expandedFAQIDs.insert(item.id)
                        }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: OneDayMetrics.spacingSM) {
                            SettingsGradientBadge(symbol: item.icon, tint: Palette.ink, size: 30)
                            Text(item.question)
                                .font(.rowTitleL)
                                .foregroundStyle(Palette.ink)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.down")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(Palette.inkMuted)
                                .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        }
                        .frame(minHeight: 46)

                        if isExpanded {
                            Text(item.answer)
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                                .lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.leading, 42)
                                .padding(.bottom, 6)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            supportHeader("常见问题")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var selfServiceSection: some View {
        Section {
            NavigationLink(value: SettingsRoute.connectionSelfCheck) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsGradientBadge(symbol: "antenna.radiowaves.left.and.right", tint: Color(hex: 0x34C759), size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("连接自检")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Text("逐项检测域名解析、TLS 证书与网关连通性")
                            .font(.caption)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
            NavigationLink(value: SettingsRoute.healthCheck) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsGradientBadge(symbol: "stethoscope", tint: Color(hex: 0xFF2D55), size: 30)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("体检与存档")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Text("全面检查 Hermes 服务运行状态并导出诊断报告")
                            .font(.caption)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
        } header: {
            supportHeader("自助排查")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var communitySection: some View {
        Section {
            linkRow(
                icon: "text.bubble.fill",
                color: Color(hex: 0x007AFF),
                title: "GitHub 公开议题",
                subtitle: "yyyyymmmmm / oneday-app",
                url: "https://github.com/yyyyymmmmm/oneday-app/issues"
            )
            linkRow(
                icon: "book.closed.fill",
                color: Color(hex: 0x5856D6),
                title: "Hermes 官方文档",
                subtitle: "NousResearch / hermes-agent",
                url: "https://github.com/NousResearch/hermes-agent"
            )
        } header: {
            supportHeader("开发者与社区")
        } footer: {
            Text("请勿在公开议题中粘贴密钥、服务器地址或个人数据。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private func helpRow(
        icon: String, color: Color, title: String, text: String
    ) -> some View {
        HStack(alignment: .top, spacing: OneDayMetrics.spacingSM) {
            SettingsGradientBadge(symbol: icon, tint: color, size: 30)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.string(title))
                    .font(.rowTitleL)
                    .foregroundStyle(Palette.ink)
                Text(L10n.string(text))
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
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
                SettingsGradientBadge(symbol: icon, tint: color, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.string(title))
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                    if let subtitle {
                        Text(L10n.string(subtitle))
                            .font(.caption)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: OneDayMetrics.spacingS)
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
    }

    private static var appVersion: String {
        Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String ?? ""
    }

    private var releaseNotesSection: some View {
        Section {
            ForEach(
                ReleaseNotes.entries(currentVersion: Self.appVersion)
            ) { entry in
                VStack(
                    alignment: .leading,
                    spacing: OneDayMetrics.spacingXS
                ) {
                    HStack(spacing: OneDayMetrics.spacingS) {
                        Text("v\(entry.version)")
                            .font(.rowTitleL.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                        if entry.version == Self.appVersion {
                            SettingsStatusPill(text: "当前版本", tone: .healthy)
                        }
                    }
                    ForEach(entry.highlights, id: \.self) { line in
                        HStack(alignment: .top, spacing: 6) {
                            Text("·")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Palette.inkMuted)
                            Text(line)
                                .font(.footnote)
                                .foregroundStyle(Palette.inkSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.vertical, 8)
            }
        } header: {
            supportHeader("更新说明")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }
}

// MARK: - 关于

/// 大厂级「关于 OneDay」页：旗舰品牌 Hero（点按复制完整版本与系统信息）+
/// 快捷反馈与分享 + 法律与隐私承诺 + 开源署名与致谢
struct AboutView: View {
    @State private var versionCopied = false

    private var copyableVersionSummary: String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return "\(OneDayVersionLabel.full) · iOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
    }

    var body: some View {
        List {
            heroSection
            quickActionsSection
            legalSection
            openSourceSection
            creditsFooter
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle("关于 OneDay")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var heroSection: some View {
        Section {
            VStack(spacing: OneDayMetrics.spacingXS) {
                ZStack {
                    Circle()
                        .fill(Palette.primary.opacity(0.08))
                        .frame(width: 96, height: 96)
                        .blur(radius: 10)
                    AppIconView(size: 76, cornerRadius: 19)
                        .shadow(color: .black.opacity(0.10), radius: 10, y: 4)
                }
                .padding(.bottom, 6)

                Text("OneDay")
                    .font(.title2.weight(.bold))
                    .tracking(-0.3)
                    .foregroundStyle(Palette.ink)

                Text("把「总有一天」拉回今天")
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)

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
                        Text(versionCopied ? "已复制版本与系统信息" : OneDayVersionLabel.hero)
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .foregroundStyle(versionCopied ? Palette.successText : Palette.inkSecondary)
                        Image(systemName: versionCopied ? "checkmark" : "doc.on.doc")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(versionCopied ? Palette.successText : Palette.inkMuted)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 28)
                    .background(Palette.fillTertiary, in: Capsule())
                }
                .buttonStyle(.plain)
                .animation(.snappy(duration: 0.2), value: versionCopied)
                .padding(.top, 6)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var quickActionsSection: some View {
        Section {
            NavigationLink(value: SettingsRoute.feedback(.other)) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsGradientBadge(symbol: "paperplane", tint: Palette.primary, size: 30)
                    Text("意见反馈")
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: OneDayMetrics.spacingS)
                }
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
            NavigationLink(value: SettingsRoute.help) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsGradientBadge(symbol: "sparkles", tint: Color(hex: 0xFF9F0A), size: 30)
                    Text("更新说明与帮助")
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: OneDayMetrics.spacingS)
                }
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
            ShareLink(
                item: URL(string: "https://github.com/yyyyymmmmm/oneday-app")!,
                subject: Text("OneDay — 连接你的个人 Hermes 智能体"),
                message: Text("推荐一款把「总有一天」拉回今天的原生 iOS 个人智能体客户端 OneDay：")
            ) {
                HStack(spacing: OneDayMetrics.spacingSM) {
                    SettingsGradientBadge(symbol: "square.and.arrow.up", tint: Palette.primary, size: 30)
                    Text("分享 OneDay 给朋友")
                        .font(.rowTitleL)
                        .foregroundStyle(Palette.ink)
                    Spacer(minLength: OneDayMetrics.spacingS)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Palette.inkMuted)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
        } header: {
            supportHeader("互动与支持")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var legalSection: some View {
        Section {
            legalRow(icon: "lock.shield.fill", color: Color(hex: 0x34C759), title: "隐私政策", route: .privacy)
            legalRow(icon: "doc.text.fill", color: Color(hex: 0x007AFF), title: "用户协议", route: .terms)
        } header: {
            supportHeader("法律与隐私")
        } footer: {
            Text("无账号追踪、无广告 SDK，凭据仅存本机钥匙串，对话只在你与自有服务器间流转。")
                .font(.footnote)
                .foregroundStyle(Palette.inkSecondary)
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private func legalRow(
        icon: String, color: Color, title: String, route: SettingsRoute
    ) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: OneDayMetrics.spacingSM) {
                SettingsGradientBadge(symbol: icon, tint: color, size: 30)
                Text(L10n.string(title))
                    .font(.rowTitleL)
                    .foregroundStyle(Palette.ink)
                Spacer(minLength: OneDayMetrics.spacingS)
            }
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
    }

    private var openSourceSection: some View {
        Section {
            linkRow(
                icon: "chevron.left.forwardslash.chevron.right",
                color: Color(hex: 0x2F3640),
                title: "OneDay 开源项目",
                url: "https://github.com/yyyyymmmmm/oneday-app"
            )
            linkRow(
                icon: "cpu.fill",
                color: Color(hex: 0x5856D6),
                title: "Hermes 开源项目",
                url: "https://github.com/NousResearch/hermes-agent"
            )
        } header: {
            supportHeader("开源与署名")
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }

    private var creditsFooter: some View {
        Section {
            VStack(spacing: 4) {
                Text("由知和数智设计并维护")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Palette.inkSecondary)
                Text("© 2026 OneDay · Built for your own Hermes")
                    .font(.caption2)
                    .foregroundStyle(Palette.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.vertical, 6)
            .listRowBackground(Color.clear)
        }
    }

    private func linkRow(icon: String, color: Color, title: String, url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: OneDayMetrics.spacingSM) {
                SettingsGradientBadge(symbol: icon, tint: color, size: 30)
                Text(L10n.string(title))
                    .font(.rowTitleL)
                    .foregroundStyle(Palette.ink)
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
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
            case .privacy: return "隐私政策"
            case .terms: return "用户协议"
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
                "运营方与联系方式",
                "OneDay 由知和数智（下称「我们」）开发并维护。本政策说明 OneDay 在你使用过程中如何处理信息。如有疑问或建议，可通过 App 内「设置 → 帮助与反馈 → 提交意见反馈」或项目 GitHub 仓库的 Issues 页面联系我们。"
            ),
            (
                "没有账号，也不静默收集使用数据",
                "OneDay 没有账号体系，不要求注册，也不在后台静默回传你的对话、文件、设备数据或使用行为；App 内不集成广告 SDK，也不集成第三方统计追踪 SDK。"
            ),
            (
                "意见反馈（仅在你主动提交时发送）",
                "当你主动在 App 内使用「意见反馈」提交问题或建议时，你填写的描述、可选截图与联系方式，以及你主动勾选附带的脱敏诊断摘要（仅含 App 版本、系统版本、设备型号与脱敏留痕，不含服务器地址、密钥或聊天正文）会发送至我们的反馈接收服务，仅用于定位问题与改进产品。"
            ),
            (
                "服务器地址与凭据只存本机",
                "你填写的服务器地址与登录凭据（Hermes 面板密码或 API 密钥）只保存在这台设备的系统钥匙串中，用于直连你自己的 Hermes 服务器。凭据不上传给我们，也不同步到任何第三方云服务。"
            ),
            (
                "对话与文件只在你与你的服务器之间流转",
                "你的对话内容，以及你上传、智能体生成的文件，只在这台设备与你自己的 Hermes 服务器之间直接传输，不经过我们或任何第三方的中转。对话与文件的保留时长由你决定，可随时在设备与服务器上删除。"
            ),
            (
                "设备权限：逐项授权、按需调用",
                "日历、提醒事项、通讯录、照片与步数等本机数据，只有在你逐项授予 iOS 系统权限并在「设置 → 扩展 → 连接器」中主动开启后才会被按需读取，不会回传给我们。你可随时在该页逐项关闭，或前往 iOS 系统设置撤回权限。"
            ),
            (
                "你配置的第三方服务",
                "你在 App 中自行添加的模型服务商、MCP 连接器等第三方服务，由你提供地址与密钥；经这些服务处理的数据适用对应服务商的隐私政策，我们无法查看或控制。"
            ),
            (
                "你的权利",
                "你的数据完全保存在你的设备与你自己的 Hermes 服务器上。你可随时在「设置 → 账户与服务 → 当前服务器」断开连接以清除本机凭据，在「设置 → 扩展 → 连接器」关闭本机权限，或卸载 App 以清除本机全部聊天记录。"
            ),
            (
                "未成年人",
                "OneDay 面向能够自行部署与管理服务器的用户。未成年人应在监护人指导下使用；监护人如发现未成年人未经同意使用并产生了数据，可按上文路径在设备与服务器上删除，或联系我们获取操作说明。"
            ),
            (
                "政策变更与生效",
                "本政策自 2026 年 11 月 11 日起生效。如我们变更信息的处理方式，会先更新本页并注明新的生效日期；涉及重大变化时，会在 App 内显著提示。更新后继续使用，即视为接受变更后的政策。"
            ),
        ]

        private static let termsSections: [(heading: String, body: String)] = [
            (
                "服务定位",
                "OneDay 是客户端软件，用于连接你自己部署的 Hermes 服务。Hermes 是由 Nous Research 维护的开源项目。OneDay 本身不提供云服务：没有我们的服务器承接你的对话、文件或设备数据。"
            ),
            (
                "自托管与责任划分",
                "服务器的部署、运行、可用性与安全维护，由你或你的服务器提供方负责；对话、文件与同步副本等数据的保管、备份与删除也在你一侧。我们提供的是客户端软件及其更新，无法保证你的服务器持续可用，也不为服务器故障、第三方服务中断造成的数据损失负责。"
            ),
            (
                "可接受使用",
                "你承诺遵守所在地法律法规，不利用 OneDay 从事违法活动，不侵害他人合法权益，不攻击或干扰你无权访问的系统与服务。因你使用 OneDay 的方式产生的后果由你承担。"
            ),
            (
                "AI 输出与操作确认",
                "智能体的回复由模型生成，可能不准确或不完整，不构成医疗、法律、财务等专业建议，重要决定请自行核实。通过智能体执行的操作（包括发送消息、修改文件、调用设备能力等），应由你在执行前确认；你对已确认执行的操作及其结果负责。涉及审批的写入操作会在聊天中请你批准，请勿批准你不理解的操作。"
            ),
            (
                "知识产权",
                "OneDay 客户端以开源形式发布于 GitHub 仓库，其使用与分发遵循仓库内所附的许可证。Hermes 为 Nous Research 的开源项目，权利归其权利人所有。本协议提及的其他名称与标识归各自权利人所有，不表示隶属或背书关系。"
            ),
            (
                "责任限制",
                "在法律允许的最大范围内，OneDay 按「现状」提供，我们不对软件无错误、无中断作出明示或默示保证；对于因使用或无法使用 OneDay 引起的间接、偶然或后果性损失，我们不承担责任。本条不排除依法不得排除的责任。"
            ),
            (
                "终止",
                "你可以随时停止使用并卸载 OneDay，凭据与本地数据的清除方式见隐私政策。我们如停止维护，会在 GitHub 仓库公告；已安装的客户端与你的服务器之间的数据不受影响。"
            ),
            (
                "适用法律与协议变更",
                "本协议适用中华人民共和国法律，自 2026 年 11 月 11 日起生效。我们更新协议时，会先更新本页并注明新的生效日期；重大变更会在 App 内显著提示，更新后继续使用即视为接受。"
            ),
        ]
    }

    let kind: Kind

    var body: some View {
        List {
            Section {
                Text("生效日期：2026 年 11 月 11 日")
                    .font(.rowSubtitle)
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.vertical, OneDayMetrics.spacingXS)
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            ForEach(
                Array(kind.sections.enumerated()), id: \.offset
            ) { _, section in
                bodySection(heading: section.heading, body: section.body)
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func bodySection(heading: String, body: String) -> some View {
        let paragraphs = L10n.string(body)
            .components(separatedBy: "\n\n")
            .filter { !$0.isEmpty }
        return Section {
            VStack(alignment: .leading, spacing: OneDayMetrics.spacingSM) {
                ForEach(
                    Array(paragraphs.enumerated()), id: \.offset
                ) { _, paragraph in
                    Text(paragraph)
                        .font(.rowSubtitle)
                        .foregroundStyle(Palette.ink)
                }
            }
            .padding(.vertical, OneDayMetrics.spacingS)
        } header: {
            supportHeader(L10n.string(heading))
        }
        .listRowBackground(Palette.surface)
        .listRowInsets(OneDayMetrics.settingsRowInsets)
    }
}
