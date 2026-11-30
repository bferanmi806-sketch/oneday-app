import OneDayCore
import OneDayDesign
import SwiftUI
import UIKit

// MARK: - 真实官方品牌图标加载器（内存缓存 + 统一 assetSession + 128px 高清官方 Favicon）

@MainActor
final class ConnectorBrandIconCache {
    static let shared = ConnectorBrandIconCache()
    private let cache = NSCache<NSString, UIImage>()

    func image(for domain: String) -> UIImage? {
        cache.object(forKey: domain as NSString)
    }

    func store(_ image: UIImage, for domain: String) {
        cache.setObject(image, forKey: domain as NSString)
    }
}

// MARK: - 原生 iOS 风格设备图标（日历实时日期 / 提醒三色圆点 / 通讯录四色标签 / 照片八瓣彩虹花 / 文件 / 相机 / 闹钟 / 快捷指令 / 定位 / 音乐）

struct NativeDeviceAppIcon: View {
    let descriptor: DeviceSourceDescriptor
    var size: CGFloat = 32

    private var cornerRadius: CGFloat { size * 0.25 }

    private static var todayWeekdayShort: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE"
        return formatter.string(from: Date())
    }

    private static var todayDayNumber: String {
        let day = Calendar.current.component(.day, from: Date())
        return "\(day)"
    }

    private static let photoPetalColors: [Color] = [
        Color(hex: 0xFF9500), Color(hex: 0xFFCC00), Color(hex: 0x34C759), Color(hex: 0x30B0C7),
        Color(hex: 0x007AFF), Color(hex: 0xAF52DE), Color(hex: 0xFF2D55), Color(hex: 0xFF3B30),
    ]

    var body: some View {
        Group {
            switch descriptor.sourceID {
            case .calendar:
                ZStack {
                    Color.white
                    VStack(spacing: -1) {
                        Text(Self.todayWeekdayShort)
                            .font(.system(size: size * 0.24, weight: .bold))
                            .foregroundStyle(Color(hex: 0xFF3B30))
                        Text(Self.todayDayNumber)
                            .font(.system(size: size * 0.50, weight: .regular, design: .rounded))
                            .foregroundStyle(Color(hex: 0x1C1C1E))
                    }
                }

            case .reminders:
                ZStack {
                    Color.white
                    VStack(spacing: size * 0.12) {
                        reminderRow(dotHex: 0x007AFF)
                        reminderRow(dotHex: 0xFF3B30)
                        reminderRow(dotHex: 0xFF9500)
                    }
                    .padding(.horizontal, size * 0.17)
                }

            case .contacts:
                ZStack(alignment: .trailing) {
                    LinearGradient(
                        colors: [Color(hex: 0xCFCBC3), Color(hex: 0xABA69D)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    Image(systemName: "person.fill")
                        .font(.system(size: size * 0.52, weight: .medium))
                        .foregroundStyle(.white.opacity(0.95))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.trailing, size * 0.10)
                    VStack(spacing: 0) {
                        Color(hex: 0x007AFF)
                        Color(hex: 0x34C759)
                        Color(hex: 0xFF9500)
                        Color(hex: 0xFF3B30)
                    }
                    .frame(width: size * 0.13)
                }

            case .photos:
                ZStack {
                    Color.white
                    ForEach(0..<8, id: \.self) { idx in
                        Capsule()
                            .fill(Self.photoPetalColors[idx].opacity(0.84))
                            .frame(width: size * 0.19, height: size * 0.34)
                            .offset(y: -size * 0.21)
                            .rotationEffect(.degrees(Double(idx) * 45))
                    }
                }

            case .files:
                ZStack {
                    Color.white
                    Image(systemName: "folder.fill")
                        .font(.system(size: size * 0.56, weight: .regular))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color(hex: 0x4DA6FF), Color(hex: 0x007AFF)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                }

            case .camera:
                ZStack {
                    LinearGradient(
                        colors: [Color(hex: 0xE5E5EA), Color(hex: 0xAEAEB2)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    RoundedRectangle(cornerRadius: size * 0.14, style: .continuous)
                        .fill(Color(hex: 0x2C2C2E))
                        .frame(width: size * 0.72, height: size * 0.50)
                        .offset(y: size * 0.03)
                    Circle()
                        .fill(Color(hex: 0x1C1C1E))
                        .frame(width: size * 0.32, height: size * 0.32)
                        .overlay(Circle().stroke(Color(hex: 0x636366), lineWidth: max(1, size * 0.045)))
                        .offset(y: size * 0.03)
                    Circle()
                        .fill(Color(hex: 0xFFD60A))
                        .frame(width: size * 0.08, height: size * 0.08)
                        .offset(x: size * 0.21, y: -size * 0.11)
                }

            case .alarm:
                ZStack {
                    Color(hex: 0x1C1C1E)
                    Circle()
                        .fill(Color.white)
                        .frame(width: size * 0.76, height: size * 0.76)
                    Rectangle()
                        .fill(Color(hex: 0x1C1C1E))
                        .frame(width: max(1.2, size * 0.05), height: size * 0.22)
                        .offset(y: -size * 0.09)
                        .rotationEffect(.degrees(-45))
                    Rectangle()
                        .fill(Color(hex: 0x1C1C1E))
                        .frame(width: max(1.2, size * 0.045), height: size * 0.28)
                        .offset(y: -size * 0.11)
                        .rotationEffect(.degrees(60))
                    Rectangle()
                        .fill(Color(hex: 0xFF9500))
                        .frame(width: max(1, size * 0.03), height: size * 0.30)
                        .offset(y: -size * 0.11)
                        .rotationEffect(.degrees(160))
                    Circle()
                        .fill(Color(hex: 0xFF9500))
                        .frame(width: size * 0.09, height: size * 0.09)
                }

            case .shortcuts:
                ZStack {
                    LinearGradient(
                        colors: [Color(hex: 0x1D1E42), Color(hex: 0x141533)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    RoundedRectangle(cornerRadius: size * 0.11, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: 0x38D4C9), Color(hex: 0x2F7CF6)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: size * 0.44, height: size * 0.44)
                        .rotationEffect(.degrees(45))
                        .offset(y: size * 0.11)
                    RoundedRectangle(cornerRadius: size * 0.11, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: 0xFF6B81), Color(hex: 0xFF3B6B)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: size * 0.44, height: size * 0.44)
                        .rotationEffect(.degrees(45))
                        .offset(y: -size * 0.09)
                }

            case .location:
                ZStack {
                    LinearGradient(
                        colors: [Color(hex: 0xE8F4FD), Color(hex: 0xD2E9FB)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    Image(systemName: "location.fill")
                        .font(.system(size: size * 0.48, weight: .semibold))
                        .foregroundStyle(Color(hex: 0x007AFF))
                }

            case .media:
                ZStack {
                    LinearGradient(
                        colors: [Color(hex: 0xFF5E7E), Color(hex: 0xFA243C)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.50, weight: .bold))
                        .foregroundStyle(.white)
                }

            default:
                let base = Color(hex: descriptor.tileColorHex)
                ZStack {
                    LinearGradient(
                        colors: [base.opacity(0.88), base],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    Image(systemName: descriptor.tileSymbol)
                        .font(.system(size: size * 0.48, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
        .accessibilityHidden(true)
    }

    private func reminderRow(dotHex: UInt32) -> some View {
        HStack(spacing: size * 0.10) {
            Circle()
                .fill(Color(hex: dotHex))
                .frame(width: size * 0.16, height: size * 0.16)
            Capsule()
                .fill(Color(hex: 0xC7C7CC))
                .frame(height: max(1.5, size * 0.06))
        }
    }
}

enum ConnectorBrandStyle {
    struct Spec {
        let displayName: String
        let assetName: String?
        let domain: String?
        let fallbackMark: String
        let bgHex: UInt32
        let defaultDesc: String
    }

    static func spec(for rawName: String, fallbackTitle: String? = nil) -> Spec {
        let key = rawName.lowercased()
        if key.contains("gmail") {
            return Spec(displayName: "Gmail", assetName: "BrandGmail", domain: "mail.google.com", fallbackMark: "M", bgHex: 0xEA4335, defaultDesc: "收发、搜索与整理你的 Gmail 邮件")
        }
        if key.contains("google-calendar") || key.contains("gcal") || key == "google_calendar" {
            return Spec(displayName: "Google 日历", assetName: "BrandGoogleCalendar", domain: "calendar.google.com", fallbackMark: "31", bgHex: 0x4285F4, defaultDesc: "管理日历活动和日程安排")
        }
        if key.contains("google-drive") || key.contains("gdrive") || key == "google_drive" {
            return Spec(displayName: "Google 云端硬盘", assetName: "BrandGoogleDrive", domain: "drive.google.com", fallbackMark: "D", bgHex: 0x0F9D58, defaultDesc: "查找、读取与整理 Google 云端硬盘文件")
        }
        if key.contains("google-sheets") || key.contains("gsheets") || key == "google_sheets" {
            return Spec(displayName: "Google 表格", assetName: "BrandGoogleSheets", domain: "sheets.google.com", fallbackMark: "S", bgHex: 0x0F9D58, defaultDesc: "读取与编辑 Google 表格数据")
        }
        if key.contains("notion") {
            return Spec(displayName: "Notion", assetName: "BrandNotion", domain: "notion.so", fallbackMark: "N", bgHex: 0x191919, defaultDesc: "读写 Notion 页面、数据库与知识库")
        }
        if key.contains("github") {
            return Spec(displayName: "GitHub", assetName: "BrandGitHub", domain: "github.com", fallbackMark: "G", bgHex: 0x24292F, defaultDesc: "访问代码仓库、PR 与 Issue")
        }
        if key.contains("spotify") {
            return Spec(displayName: "Spotify", assetName: "BrandSpotify", domain: "spotify.com", fallbackMark: "S", bgHex: 0x1DB954, defaultDesc: "搜索音乐、管理歌单与播放状态")
        }
        if key.contains("instagram") {
            return Spec(displayName: "Instagram", assetName: "BrandInstagram", domain: "instagram.com", fallbackMark: "I", bgHex: 0xE1306C, defaultDesc: "了解好友和你喜爱的创作者的最新动态")
        }
        if key.contains("feishu") || key.contains("lark") {
            return Spec(displayName: "飞书", assetName: "ChannelFeishu", domain: "feishu.cn", fallbackMark: "飞", bgHex: 0x00B69B, defaultDesc: "连接飞书文档、群消息与审批流")
        }
        if key.contains("slack") {
            return Spec(displayName: "Slack", assetName: "ChannelSlack", domain: "slack.com", fallbackMark: "S", bgHex: 0x4A154B, defaultDesc: "连接 Slack 团队频道、消息与通知")
        }
        if key.contains("discord") {
            return Spec(displayName: "Discord", assetName: "ChannelDiscord", domain: "discord.com", fallbackMark: "D", bgHex: 0x5865F2, defaultDesc: "连接 Discord 频道与社区消息")
        }
        if key.contains("teams") {
            return Spec(displayName: "Microsoft Teams", assetName: "ChannelTeams", domain: "teams.microsoft.com", fallbackMark: "T", bgHex: 0x6264A7, defaultDesc: "团队会议与频道消息")
        }
        if key.contains("telegram") {
            return Spec(displayName: "Telegram", assetName: "ChannelTelegram", domain: "telegram.org", fallbackMark: "T", bgHex: 0x26A5E4, defaultDesc: "即时消息与机器人通道")
        }
        if key.contains("whatsapp") {
            return Spec(displayName: "WhatsApp", assetName: "ChannelWhatsApp", domain: "whatsapp.com", fallbackMark: "W", bgHex: 0x25D366, defaultDesc: "消息与联系人通道")
        }
        if key.contains("dingtalk") {
            return Spec(displayName: "钉钉", assetName: "ChannelDingtalk", domain: "dingtalk.com", fallbackMark: "钉", bgHex: 0x0089FF, defaultDesc: "钉钉群消息与工作流")
        }
        if key.contains("wecom") {
            return Spec(displayName: "企业微信", assetName: "ChannelWecom", domain: "work.weixin.qq.com", fallbackMark: "企", bgHex: 0x2B7DE9, defaultDesc: "企业微信消息与协同")
        }
        if key.contains("linear") {
            return Spec(displayName: "Linear", assetName: nil, domain: "linear.app", fallbackMark: "L", bgHex: 0x5E6AD2, defaultDesc: "创建与追踪 Linear Issue 与项目周期")
        }
        if key.contains("figma") {
            return Spec(displayName: "Figma", assetName: nil, domain: "figma.com", fallbackMark: "F", bgHex: 0x1E1E1E, defaultDesc: "读取 Figma 设计稿节点与组件标注")
        }
        if key.contains("atlassian") || key.contains("jira") || key.contains("confluence") {
            return Spec(displayName: "Atlassian", assetName: nil, domain: "atlassian.com", fallbackMark: "A", bgHex: 0x0052CC, defaultDesc: "连接 Jira 工单与 Confluence 文档")
        }
        if key.contains("stripe") {
            return Spec(displayName: "Stripe", assetName: nil, domain: "stripe.com", fallbackMark: "S", bgHex: 0x635BFF, defaultDesc: "查询 Stripe 账单、订阅与支付状态")
        }
        if key.contains("supabase") {
            return Spec(displayName: "Supabase", assetName: nil, domain: "supabase.com", fallbackMark: "S", bgHex: 0x1C1C1C, defaultDesc: "管理 Supabase 数据库表与 SQL 查询")
        }
        if key.contains("vercel") {
            return Spec(displayName: "Vercel", assetName: nil, domain: "vercel.com", fallbackMark: "V", bgHex: 0x111111, defaultDesc: "查看 Vercel 部署记录与日志")
        }
        if key.contains("sentry") {
            return Spec(displayName: "Sentry", assetName: nil, domain: "sentry.io", fallbackMark: "S", bgHex: 0x362D59, defaultDesc: "检索 Sentry 线上报错堆栈与异常")
        }
        if key.contains("n8n") {
            return Spec(displayName: "n8n", assetName: nil, domain: "n8n.io", fallbackMark: "n", bgHex: 0xEA4B71, defaultDesc: "自动化工作流编排")
        }
        if key.contains("asana") {
            return Spec(displayName: "Asana", assetName: nil, domain: "asana.com", fallbackMark: "A", bgHex: 0xF06A6A, defaultDesc: "同步 Asana 任务清单与项目进度")
        }
        if key.contains("airtable") {
            return Spec(displayName: "Airtable", assetName: nil, domain: "airtable.com", fallbackMark: "A", bgHex: 0x18BFFF, defaultDesc: "查询与更新 Airtable 多维表格")
        }
        if key.contains("todoist") {
            return Spec(displayName: "Todoist", assetName: nil, domain: "todoist.com", fallbackMark: "T", bgHex: 0xE44332, defaultDesc: "管理 Todoist 待办事项与清单")
        }
        if key.contains("clickup") {
            return Spec(displayName: "ClickUp", assetName: nil, domain: "clickup.com", fallbackMark: "C", bgHex: 0x7B68EE, defaultDesc: "管理 ClickUp 空间与任务")
        }
        if key.contains("dropbox") {
            return Spec(displayName: "Dropbox", assetName: nil, domain: "dropbox.com", fallbackMark: "D", bgHex: 0x0061FF, defaultDesc: "访问 Dropbox 云端文件与目录")
        }
        if key.contains("miro") {
            return Spec(displayName: "Miro", assetName: nil, domain: "miro.com", fallbackMark: "M", bgHex: 0xFFD02F, defaultDesc: "读取与协作编辑 Miro 白板")
        }
        if key.contains("calendly") {
            return Spec(displayName: "Calendly", assetName: nil, domain: "calendly.com", fallbackMark: "C", bgHex: 0x006BFF, defaultDesc: "日程预约与会议排期")
        }
        if key.contains("intercom") {
            return Spec(displayName: "Intercom", assetName: nil, domain: "intercom.com", fallbackMark: "I", bgHex: 0x1F8DED, defaultDesc: "读取 Intercom 客户会话与工单")
        }
        if key.contains("paypal") {
            return Spec(displayName: "PayPal", assetName: nil, domain: "paypal.com", fallbackMark: "P", bgHex: 0x003087, defaultDesc: "查询 PayPal 订单、发票与流水")
        }
        if key.contains("webflow") {
            return Spec(displayName: "Webflow", assetName: nil, domain: "webflow.com", fallbackMark: "W", bgHex: 0x146EF5, defaultDesc: "管理 Webflow 站点 CMS 与发布")
        }
        if key.contains("microsoft") || key.contains("m365") || key.contains("outlook") {
            return Spec(displayName: "Microsoft 365", assetName: nil, domain: "microsoft.com", fallbackMark: "M", bgHex: 0x0078D4, defaultDesc: "连接 Outlook 邮件、日历与 OneDrive")
        }
        if key.contains("cloudflare") {
            return Spec(displayName: "Cloudflare", assetName: nil, domain: "cloudflare.com", fallbackMark: "C", bgHex: 0xF38020, defaultDesc: "管理域名 DNS 与边缘服务")
        }
        if key.contains("zoom") {
            return Spec(displayName: "Zoom", assetName: nil, domain: "zoom.us", fallbackMark: "Z", bgHex: 0x0B5CFF, defaultDesc: "视频会议与日程管理")
        }
        if key.contains("canva") {
            return Spec(displayName: "Canva", assetName: nil, domain: "canva.com", fallbackMark: "C", bgHex: 0x00C4CC, defaultDesc: "在线平面设计与素材模板")
        }
        if key.contains("box") {
            return Spec(displayName: "Box 云电脑", assetName: nil, domain: "simular.ai", fallbackMark: "B", bgHex: 0x1E293B, defaultDesc: "云端桌面与浏览器操作")
        }
        let title = fallbackTitle ?? rawName
        let firstChar = title.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "M"
        let guessedDomain = key.contains(".") ? key : nil
        return Spec(displayName: title, assetName: nil, domain: guessedDomain, fallbackMark: firstChar, bgHex: 0x4A5568, defaultDesc: "")
    }

    static func displayName(for rawName: String) -> String {
        spec(for: rawName).displayName
    }

    static func defaultDescription(for rawName: String) -> String {
        spec(for: rawName).defaultDesc
    }
}

struct ConnectorBrandBadge: View {
    let name: String
    var size: CGFloat = 32
    var fallbackTitle: String? = nil

    @State private var loadedImage: UIImage?

    private var spec: ConnectorBrandStyle.Spec {
        ConnectorBrandStyle.spec(for: name, fallbackTitle: fallbackTitle)
    }

    private var cornerRadius: CGFloat {
        size >= 48 ? 13 : 8
    }

    private var bundledAssetName: String? {
        guard let asset = spec.assetName, UIImage(named: asset) != nil else { return nil }
        return asset
    }

    var body: some View {
        ZStack {
            if let asset = bundledAssetName {
                Image(asset)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                Color.white
                if let image = loadedImage {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .padding(size >= 48 ? 6 : 4)
                } else {
                    Text(spec.fallbackMark)
                        .font(.system(size: size * 0.48, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hex: spec.bgHex))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.black.opacity(0.07), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.05), radius: size >= 48 ? 4 : 2, y: 1)
        .accessibilityHidden(true)
        .task(id: spec.domain ?? name) {
            if bundledAssetName == nil {
                await loadRealBrandLogo()
            }
        }
    }

    private func loadRealBrandLogo() async {
        guard let domain = spec.domain else { return }
        if let cached = ConnectorBrandIconCache.shared.image(for: domain) {
            loadedImage = cached
            return
        }
        let candidates = [
            "https://logo.clearbit.com/\(domain)?size=128",
            "https://www.google.com/s2/favicons?domain=\(domain)&sz=128",
            "https://icons.duckduckgo.com/ip3/\(domain).ico",
        ]
        for raw in candidates {
            guard let url = URL(string: raw) else { continue }
            do {
                let (data, http) = try await OneDayHTTPTransport.shared.fetchAssetData(from: url)
                guard (200...299).contains(http.statusCode),
                      let image = UIImage(data: data),
                      image.size.width >= 16 else { continue }
                ConnectorBrandIconCache.shared.store(image, for: domain)
                loadedImage = image
                return
            } catch {
                continue
            }
        }
    }
}
