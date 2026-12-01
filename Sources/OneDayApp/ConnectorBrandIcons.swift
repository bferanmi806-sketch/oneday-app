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

// MARK: - 原生 iOS 风格设备图标（日历实时日期 / 提醒三色圆点 / 定位；名册收敛后仅此三件，2026-12-02 删死源残分支一并清：通讯录/照片/文件/相机/闹钟/快捷指令/媒体七支随枚举删员退役，余者走 default 瓷砖兜底）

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

        // 设备侧 Google / 社交通道等非 Hermes optional-mcps 条目（保留本地中文案）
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
        if key.contains("box") && !key.contains("dropbox") {
            return Spec(displayName: "Box 云电脑", assetName: nil, domain: "simular.ai", fallbackMark: "B", bgHex: 0x1E293B, defaultDesc: "云端桌面与浏览器操作")
        }
        if key.contains("zoom") {
            return Spec(displayName: "Zoom", assetName: nil, domain: "zoom.us", fallbackMark: "Z", bgHex: 0x0B5CFF, defaultDesc: "视频会议与日程管理")
        }

        // Hermes optional-mcps 全量 66：原生 Brand* 资产优先（大厂做法：本地图标 > 远程 clearbit）
        if let brand = HermesMCPBrandCatalog.entry(for: key) {
            let mark = brand.displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                .first.map { String($0).uppercased() } ?? "M"
            let domain = brand.domain.isEmpty ? nil : brand.domain
            return Spec(
                displayName: brand.displayName,
                assetName: brand.assetName,
                domain: domain,
                fallbackMark: mark,
                bgHex: brand.bgHex,
                defaultDesc: brand.defaultDesc
            )
        }

        // GitHub 不在 Hermes optional-mcps，但精选仍用 PAT 路径
        if key.contains("github") {
            return Spec(displayName: "GitHub", assetName: "BrandGitHub", domain: "github.com", fallbackMark: "G", bgHex: 0x24292F, defaultDesc: "访问代码仓库、PR 与 Issue")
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
