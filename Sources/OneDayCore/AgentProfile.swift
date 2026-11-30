import Foundation

/// 智能体身份呈现基件（§253 身份包收敛后）：名字与
/// 头像的真值只有服务端一份（名字＝SOUL、头像＝伴
/// 生头像仓），App 只存带时间戳的缓存副本（值型在
/// IdentityCache.swift）。本文件只留呈现基件：头像
/// 选择值、预置目录、显示名解析（缓存→回落）。
///
/// 历史口径（已退役，勿复活）：0.36.22 的本机档案
/// （改名覆盖＋用户/AI 双槽头像）靠末写胜裁决
/// （AgentNameLWW/AgentAvatarChoice）维持多账一致，
/// 是复杂化审计 C-2 点名的多账病灶——裁决与覆盖语
/// 义已随 §253 全量退役，仅升级迁移裁决
/// （IdentityLegacyMigration）保留最后一判的逻辑。
public enum AgentDisplayName {
    /// 显示名解析：身份名缓存 → Hermes 回落。缓存是
    /// 服务端现行名的副本（刷新整份替换），呈现只读
    /// 这一处，不再有覆盖层短路解析链。
    public static func resolve(cachedName: String?) -> String {
        if let cachedName,
           !cachedName.trimmingCharacters(
               in: .whitespacesAndNewlines
           ).isEmpty {
            return cachedName
        }
        return AgentName.fallback
    }
}

/// 头像选择：预置（按目录 id）或相册自定义图。缓存
/// 副本与编辑器选择共用此值型（二值只记形态，图字
/// 节本体在 App 层文件/头像仓，不进本模型）。
public enum AgentAvatarSelection: Equatable, Sendable {
    case preset(id: String)
    case custom

    /// 缺省＝搭档款预置（与 0.36.22 前全 App 唯一头像
    /// 资产同源，升级用户视觉零变化）。仅作「服务端
    /// 从未设过当前头像」时的呈现回落，不是存量真值。
    public static let `default` = AgentAvatarSelection.preset(
        id: AgentAvatarPreset.defaultID
    )
}

/// 预置形象目录（对齐 Poki 衣橱）：**同一角色 IP「一日伴」**
/// 仅服饰 / 头饰 / 装扮资产图。无经典 SF 图标、无多物种。
public struct AgentAvatarPreset: Equatable, Sendable, Identifiable {
    /// 衣橱分区（对标 Poki：headwear / clothes / outfits）
    public enum WardrobeCategory: String, Sendable, CaseIterable, Identifiable {
        case outfits
        case headwear
        case clothes

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .outfits: return "装扮"
            case .headwear: return "头饰"
            case .clothes: return "服装"
            }
        }
    }

    public let id: String
    /// 选择器里给用户看的名
    public let displayName: String
    /// 资产图名（非 nil 时用资产图）
    public let assetName: String?
    /// SF 符号名（已废弃；保留字段兼容旧同步）
    public let symbolName: String?
    /// 主要出现在哪些衣橱分区（可多属）
    public let wardrobeCategories: [WardrobeCategory]

    /// 程序化毛毡族（遗留；一日伴已全部走资产）
    public var isCharacter: Bool {
        assetName == nil && symbolName == nil
    }

    /// 一日伴换装（同一 IP）
    public var isYiribanOutfit: Bool {
        id == "yiriban" || id.hasPrefix("yiriban-")
    }

    /// 顶栏 / 枢纽走 Live 姿帧动效（一日伴衣橱 + 遗留程序化角色）
    public var usesLiveAvatar: Bool {
        isYiribanOutfit || isCharacter
    }

    public static let defaultID = "yiriban"

    public static let all: [AgentAvatarPreset] = [
        AgentAvatarPreset(
            id: "yiriban",
            displayName: "日常",
            assetName: "YiribanDefault",
            symbolName: nil,
            wardrobeCategories: [.outfits]
        ),
        AgentAvatarPreset(
            id: "yiriban-work",
            displayName: "工作",
            assetName: "YiribanWork",
            symbolName: nil,
            wardrobeCategories: [.outfits, .clothes, .headwear]
        ),
        AgentAvatarPreset(
            id: "yiriban-focus",
            displayName: "专注",
            assetName: "YiribanFocus",
            symbolName: nil,
            wardrobeCategories: [.outfits, .headwear]
        ),
        AgentAvatarPreset(
            id: "yiriban-travel",
            displayName: "出行",
            assetName: "YiribanTravel",
            symbolName: nil,
            wardrobeCategories: [.outfits, .clothes]
        ),
        AgentAvatarPreset(
            id: "yiriban-sleep",
            displayName: "休息",
            assetName: "YiribanSleep",
            symbolName: nil,
            wardrobeCategories: [.outfits, .headwear]
        ),
    ]

    public static func presets(
        in category: WardrobeCategory
    ) -> [AgentAvatarPreset] {
        all.filter { $0.wardrobeCategories.contains(category) }
    }

    /// 按 id 查目录；未知 / 旧经典图标 / 旧物种 → 日常装
    public static func resolve(id: String) -> AgentAvatarPreset {
        if let hit = all.first(where: { $0.id == id }) {
            return hit
        }
        return all.first(where: { $0.id == defaultID }) ?? all[0]
    }
}

/// 分享名片的服务器域名提取：只出 host——剥 scheme/
/// userinfo/端口/路径/查询，名片红线（不带任何凭据
/// 与完整连接串）的执行点。输入是本机存的服务器地
/// 址串（可无 scheme），解析不出回 nil（名片只出名
/// 不出域名，不猜）。
public enum AgentServerHost {
    public static func extract(from baseURLString: String?) -> String? {
        guard let raw = baseURLString?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty
        else { return nil }
        let withScheme = raw.contains("://") ? raw : "https://" + raw
        guard let host = URLComponents(string: withScheme)?.host,
              !host.isEmpty
        else { return nil }
        return host
    }
}

/// 分享名片文本：名称＋域名一行（头像在名片图里）。
/// 只吃名与 host 两入参——结构上不可能漏出密钥/令
/// 牌（它们根本进不了这个函数）。
public enum AgentShareCardText {
    public static func make(name: String, host: String?) -> String {
        if let host, !host.isEmpty {
            return "\(name) · \(host)"
        }
        return name
    }
}
