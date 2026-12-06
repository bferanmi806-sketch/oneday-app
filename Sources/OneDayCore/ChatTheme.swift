import Foundation

/// 聊天主题（0.26.0；§503 整包化）：一款主题＝一整套
/// 聊天呈现——用户气泡底/字、AI 底衬卡面、聊天背景、
/// 强调色、弱面（tint）全由本表一处辖，呈现层（Palette）
/// 只读解析结果。§503 前本表只辖用户泡/强调/tint，文件
/// 头曾明文「界面底色/AI 泡色不在主题辖区、恒走静态令
/// 牌」——该纪律自 §503 起由整包辖区取代（用户三层框
/// 架＋18:36 终裁：架构学 TG 整包＋参数收敛、配色只取
/// 现成色值、Muse 有对应物以 Muse 为准）。
///
/// 用户可调参数收敛为 6 维（TG 同构）：基主题（本表）、
/// 强调色（预设色点覆盖，见 ChatAccentPresets）、用户泡
/// 色（随基主题）、AI 卡色（随基主题）、背景（背景选择
/// 键，含「跟随主题」档读本表背景行）、圆角（气泡样式
/// 键）；其余细节色锁入骨架令牌、不散成开关。
///
/// 值的出处纪律：有取样出处的逐值标明（§503 取样表＝
/// theme-color-samples-20261124.md）；无取样处沿用在册
/// 令牌并标明，不自调新色。对比闸由 ChatThemeTests 全
/// 款钉住（泡字/卡字/强调多面 ≥4.5 等）。
public struct ChatTheme: Equatable, Identifiable, Sendable {
    public let id: String
    public let displayName: String
    /// 用户气泡底（浅/暗）
    public let bubbleLight: UInt32
    public let bubbleDark: UInt32
    /// 用户气泡字（浅/暗）
    public let bubbleTextLight: UInt32
    public let bubbleTextDark: UInt32
    /// 强调色（浅/暗）：链接、引用竖线、选中态、胶囊
    /// 状态点等全 App 强调面的单源（0.36.1 起）
    public let accentLight: UInt32
    public let accentDark: UInt32
    /// 弱面（浅/暗）：强调的低强度版本——图标盒底、胶
    /// 囊信息底、选中行底一类「强调弱面」的单源；其上
    /// 文字走 ink/bodyInk、不走强调本体
    public let tintLight: UInt32
    public let tintDark: UInt32
    /// AI 底衬卡面（浅/暗，§503 新增辖区）：助手消息全
    /// 宽卡的底色。默认款＝Muse 实测 #E9EAEC（浅，
    /// 本 App 逐像素复验）／#2C2C2E（暗，在册助手面值）
    public let aiCardLight: UInt32
    public let aiCardDark: UInt32
    /// 聊天背景（浅/暗，§503 新增辖区）：背景选择取
    /// 「跟随主题」时消费；独立背景档（雾灰/石板等）
    /// 不读本行
    public let backgroundLight: UInt32
    public let backgroundDark: UInt32

    public init(
        id: String, displayName: String,
        bubbleLight: UInt32, bubbleDark: UInt32,
        bubbleTextLight: UInt32, bubbleTextDark: UInt32,
        accentLight: UInt32, accentDark: UInt32,
        tintLight: UInt32, tintDark: UInt32,
        aiCardLight: UInt32, aiCardDark: UInt32,
        backgroundLight: UInt32, backgroundDark: UInt32
    ) {
        self.id = id
        self.displayName = displayName
        self.bubbleLight = bubbleLight
        self.bubbleDark = bubbleDark
        self.bubbleTextLight = bubbleTextLight
        self.bubbleTextDark = bubbleTextDark
        self.accentLight = accentLight
        self.accentDark = accentDark
        self.tintLight = tintLight
        self.tintDark = tintDark
        self.aiCardLight = aiCardLight
        self.aiCardDark = aiCardDark
        self.backgroundLight = backgroundLight
        self.backgroundDark = backgroundDark
    }
}

/// 主题注册表：默认「象牙」居首（defaultTheme 取首元，
/// 顺序即外观页主题列的呈现顺序）
public enum ChatThemes {
    public static let defaultID = "ivoryTide"

    /// 8 套整包。用户泡是实色加高对比字，AI 卡只比页面底
    /// 移开一档。浅暗两档泡字对比均 ≥4.5。
    public static let all: [ChatTheme] = [
        /// 象牙：Ivory Tide（2026-12-06 配色统一，默认款）。
        /// 强调＝墨 #1F1E1B／暗档反转为象牙 #F2EEE6（DESIGN.md
        /// primary）；用户泡＝发丝线 #E9E5DC／暗 #2C2A27、墨字
        /// （泡字对比浅 13.26／暗 12.37）；AI 卡与背景＝纸
        /// #FAF8F3／暗 #17161A，助手的话直接落在纸上、无卡面；
        /// 弱面同用户泡。
        ChatTheme(
            id: "ivoryTide", displayName: "象牙",
            bubbleLight: 0xE9E5DC, bubbleDark: 0x2C2A27,
            bubbleTextLight: 0x1F1E1B, bubbleTextDark: 0xF2EEE6,
            accentLight: 0x1F1E1B, accentDark: 0xF2EEE6,
            tintLight: 0xE9E5DC, tintDark: 0x2C2A27,
            aiCardLight: 0xFAF8F3, aiCardDark: 0x17161A,
            backgroundLight: 0xFAF8F3, backgroundDark: 0x17161A
        ),
        /// 系统蓝：iMessage / Apple 蓝。泡 #0052D9 白字（6.54:1），
        /// 浅底白、暗底纯黑，浅卡系统分组灰、暗卡 #212121（泡/页对比闸抬档，2026-12-05）。
        ChatTheme(
            id: "tencentBlue", displayName: "系统蓝",
            bubbleLight: 0x0052D9, bubbleDark: 0x0052D9,
            bubbleTextLight: 0xFFFFFF, bubbleTextDark: 0xFFFFFF,
            accentLight: 0x0052D9, accentDark: 0x6BA6FF,
            tintLight: 0xE8F2FF, tintDark: 0x102240,
            aiCardLight: 0xF2F2F7, aiCardDark: 0x212121,
            backgroundLight: 0xFFFFFF, backgroundDark: 0x000000
        ),
        /// 晴空：Material 蓝。浅泡 #0B57D0 白字，暗泡淡蓝加深字。
        ChatTheme(
            id: "iceBlue", displayName: "晴空",
            bubbleLight: 0x0B57D0, bubbleDark: 0xA8C7FA,
            bubbleTextLight: 0xFFFFFF, bubbleTextDark: 0x062E6F,
            accentLight: 0x0B57D0, accentDark: 0xA8C7FA,
            tintLight: 0xE8F0FE, tintDark: 0x1B2A41,
            aiCardLight: 0xE7EEF8, aiCardDark: 0x1B2430,
            backgroundLight: 0xF8FAFD, backgroundDark: 0x0E141B
        ),
        /// 极光：Stripe 靛。浅泡 #4338CA 白字，暗泡淡靛加深字。
        ChatTheme(
            id: "obsidian", displayName: "极光",
            bubbleLight: 0x4338CA, bubbleDark: 0xC7D2FE,
            bubbleTextLight: 0xFFFFFF, bubbleTextDark: 0x1E1B4B,
            accentLight: 0x4338CA, accentDark: 0xC7D2FE,
            tintLight: 0xEEF2FF, tintDark: 0x1E1B3A,
            aiCardLight: 0xE7E9F6, aiCardDark: 0x1A1830,
            backgroundLight: 0xF6F7FB, backgroundDark: 0x0B0A14
        ),
        /// 森绿：实心绿泡，纸面只带一点绿。
        ChatTheme(
            id: "sage", displayName: "森绿",
            bubbleLight: 0x0F6B3C, bubbleDark: 0x8FDBB0,
            bubbleTextLight: 0xFFFFFF, bubbleTextDark: 0x062E18,
            accentLight: 0x0F6B3C, accentDark: 0x8FDBB0,
            tintLight: 0xE7F5EC, tintDark: 0x143024,
            aiCardLight: 0xDDECDF, aiCardDark: 0x17241C,
            backgroundLight: 0xF4F8F5, backgroundDark: 0x0C1410
        ),
        /// 暖阳：赤陶实色，不是浅米色泡。
        ChatTheme(
            id: "yiriban", displayName: "暖阳",
            bubbleLight: 0x9A3412, bubbleDark: 0xF5C59A,
            bubbleTextLight: 0xFFFFFF, bubbleTextDark: 0x3B1608,
            accentLight: 0x9A3412, accentDark: 0xF5C59A,
            tintLight: 0xFDEDE4, tintDark: 0x3A2418,
            aiCardLight: 0xF3E6D8, aiCardDark: 0x2A1C14,
            backgroundLight: 0xFBF6F1, backgroundDark: 0x140F0C
        ),
        /// 纸本：Notion 暖纸加墨字泡，强调用可读蓝。
        ChatTheme(
            id: "greige", displayName: "纸本",
            bubbleLight: 0x37352F, bubbleDark: 0xE8E6E3,
            bubbleTextLight: 0xFFFFFF, bubbleTextDark: 0x191919,
            accentLight: 0x0057B0, accentDark: 0x7EB6FF,
            tintLight: 0xE7F1FB, tintDark: 0x1A2736,
            aiCardLight: 0xE8E4DA, aiCardDark: 0x2A2926,
            backgroundLight: 0xF7F6F3, backgroundDark: 0x191919
        ),
        /// 墨色：Linear / Apple 单色。浅档黑泡白字，暗档反转。
        ChatTheme(
            id: "sangou", displayName: "墨色",
            bubbleLight: 0x171717, bubbleDark: 0xE8E8ED,
            bubbleTextLight: 0xFFFFFF, bubbleTextDark: 0x111111,
            accentLight: 0x171717, accentDark: 0xE8E8ED,
            tintLight: 0xF0F0F2, tintDark: 0x2C2C2E,
            aiCardLight: 0xF0F0F2, aiCardDark: 0x212121,
            backgroundLight: 0xFFFFFF, backgroundDark: 0x000000
        ),
        /// 蔷薇：粉色整包（2026-12-06 主题简化：截图 8 色补齐粉色）。
        /// 浅泡 #C2255C 白字（对比约 5.6:1），暗泡淡粉加深字。
        ChatTheme(
            id: "rose", displayName: "蔷薇",
            bubbleLight: 0xC2255C, bubbleDark: 0xF783AC,
            bubbleTextLight: 0xFFFFFF, bubbleTextDark: 0x3B0A1E,
            accentLight: 0xC2255C, accentDark: 0xF783AC,
            tintLight: 0xFDEEF4, tintDark: 0x33101F,
            aiCardLight: 0xFBEFF3, aiCardDark: 0x241118,
            backgroundLight: 0xFDFAFB, backgroundDark: 0x120A0D
        ),
    ]

    public static var defaultTheme: ChatTheme {
        // all 首元即默认款（注册表纪律：默认恒居首）
        all[0]
    }

    /// 按 id 查主题：nil/未注册 id 一律回默认（持久化
    /// 读口——脏值不许让界面失去颜色）
    public static func theme(forID id: String?) -> ChatTheme {
        guard let id, let found = all.first(where: { $0.id == id })
        else { return defaultTheme }
        return found
    }
}

/// 用户泡定版（台账 197／DESIGN §335，2026-11-
/// 21 用户亲点 Muse 客户端截图为样板、按推荐三
/// 项拍板）：气泡色效第五度改判——**浅档改「浅
/// 填＋深字」**：浅档恢复消费各款 bubbleLight/
/// bubbleTextLight（0.26.0 在册值、188 起被本层
/// 改判埋没）；暗档维持 188（bubbleDark 深饱实
/// 填＋现泡字）一字不动。188 的两条纪律保留：
/// ①不设浓淡开关——184 的浓淡两式仍退役、每款
/// 仍只有一个定死处理（处理内容换了、开关不许
/// 有）；②解析只在本层（令牌层）发生：视图层只
/// 读解析结果、不许硬编码颜色、不许自算混色。
/// 188 的「饱和实填＋白字」浅档半边自本版退役。
/// 逐款定值与实算对比由 ChatThemeTests 对比闸⑦
/// （197 改判口径）钉住：泡字/泡全款 ≥4.5（浅
/// 6.68–13.84／暗 4.87–6.72）、浅填款泡/页
/// ∈[1.10,1.60]（1.27–1.55）、深泡款曜黑浅档
/// 豁免带只守字闸、暗档泡/页 ≥2.9 维持（3.12–
/// 4.32），2026-11-21 逐值实算。
extension ChatTheme {
    /// 用户泡底解析（明暗的唯一出口）：浅档＝同
    /// 款 bubbleLight（浅填）；暗档＝同款
    /// bubbleDark（188 深饱实填维持）
    public func bubbleFill(dark: Bool) -> UInt32 {
        dark ? bubbleDark : bubbleLight
    }

    /// 用户泡字解析（与 bubbleFill 同出口成对）：
    /// 浅档＝同款 bubbleTextLight（深字，压浅填
    /// 实算全款 ≥7.64）；暗档＝现泡字（全款对
    /// 暗泡 ≥4.87，闸①同线钉住）
    public func bubbleText(dark: Bool) -> UInt32 {
        dark ? bubbleTextDark : bubbleTextLight
    }

    /// AI 卡面解析（§503，整包辖区新增出口）：浅
    /// 档＝同款 aiCardLight；暗档＝同款 aiCardDark
    public func aiCardFill(dark: Bool) -> UInt32 {
        dark ? aiCardDark : aiCardLight
    }

    /// 主题背景解析（§503）：背景选择取「跟随主
    /// 题」档时由 Palette 消费本出口
    public func chatBackground(dark: Bool) -> UInt32 {
        dark ? backgroundDark : backgroundLight
    }
}

/// 强调色预设盘（§503，TG 同构）：Telegram 主题参
/// 数 accent 的出厂预设 11 色（apps 源码 Accent-
/// Colors 逐值，见取样表）——外观页以色点列呈现，
/// 选中即覆盖当前主题强调（存 hex 覆盖键）；另设
/// 「跟随主题」复位（清覆盖、回基主题强调）。覆盖
/// 是用户显式自选值、不进主题对比闸（闸只辖主题
/// 在册值）；深色模式下 TG 对蓝有 #3E88F7 特例，
/// 本盘按单值呈现、特例不落（差异登记 §503）。
public enum ChatAccentPresets {
    /// 6 个大厂级克制强调色：腾讯蓝 / 极简石墨 / 钴蓝 / 松绿 / 陶土 / 玫瑰棕
    public static let values: [UInt32] = [
        0x0052D9, 0x18181B, 0x2563EB, 0x2F6F4E, 0xB85D3B, 0x9F4A65,
    ]
}

/// 虚拟形象大小三档（0.26.0）：作用面＝聊天页顶部身
/// 份胶囊头像＋聊天空态形象（枢纽大头像 110 与连接页
/// 吉祥物不在辖区——那是品牌呈现面、非聊天形象）。
/// 中档 28＝现行胶囊头像边长锚（0.22.0 定版），小
/// 24/大 34 按胶囊 ViewThatFits 布局不破落值：名字
/// 恒 fixedSize＋最高优先级、胶囊宽随内容自适应，
/// 头像 ±6 不挤断名字（构造论证见 §53）。
public enum AvatarSizeTier: String, CaseIterable, Identifiable, Sendable {
    case small
    case medium
    case large

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .small: return "小"
        case .medium: return "中"
        case .large: return "大"
        }
    }

    /// 身份胶囊头像边长（聊天胶囊与 IdentityAnchor
    /// 三面同源共用此档，见 §53 的同源顺带登记）
    public var capsulePointSize: CGFloat {
        switch self {
        case .small: return 24
        case .medium: return 28
        case .large: return 34
        }
    }

    /// 聊天空态形象边长：胶囊档的等比放大呈现
    /// （×2，同源同比例）
    public var emptyStatePointSize: CGFloat {
        capsulePointSize * 2
    }
}

/// 外观持久化键登记（0.26.0 起）：appearanceMode
/// （0.4.0 既有键、不改名不迁移，老用户已选值原样保
/// 留）、chatTheme、avatarSize；台账 179 两键（气泡
/// 样式/聊天背景）；§503 两键（文字大小/强调覆盖）。
/// 本枚举是键名的单一出处——AppStorage 与 UserDefa-
/// ults 读口都引此，不许再散写字面量。
public enum AppearanceStorageKeys {
    public static let appearanceMode = "appearanceMode"
    public static let chatTheme = "chatTheme"
    public static let avatarSize = "avatarSize"
    // 台账 179（OB-I1，DESIGN §391）：聊天个性化两键
    // ——气泡样式与聊天背景；未设/脏值一律回定版
    // （standard），无此键的老用户呈现零变化
    public static let chatBubbleStyle = "chatBubbleStyle"
    public static let chatBackground = "chatBackground"
    // 台账 188 定版（2026-11-20）：184 的气泡浓淡
    // 键 chatBubbleFillStyle 随两式机制整套退役、
    // 键名常量一并删除——设备上可能残留的存量值
    // 已无任何消费方（惰性残留，不读不写不清）
    // §503：聊天文字大小档（未设/脏值回「跟随系统」，
    // 存量用户呈现零变化）
    public static let chatTextSize = "chatTextSize"
    // §503：强调色覆盖（存 hex 整数；未设＝跟随主
    // 题。TG accent 参数同构——基主题之上的一层覆
    // 盖，选「跟随主题」即删键复位）
    public static let chatAccentOverride = "chatAccentOverride"
    /// 自定义 AI 气泡背景色覆盖（hex 整数，未设＝跟随主题）
    public static let chatAIBubbleOverride = "chatAIBubbleOverride"
    /// 自定义用户气泡背景色覆盖（hex 整数，未设＝跟随主题）
    public static let chatUserBubbleOverride = "chatUserBubbleOverride"
    /// 自定义聊天背景色覆盖（hex 整数，未设＝跟随主题/背景档）
    public static let chatBackgroundColorOverride = "chatBackgroundColorOverride"
    /// 自定义聊天字体颜色覆盖（hex 整数，未设＝跟随主题自动对比）
    public static let chatTextColorOverride = "chatTextColorOverride"
    /// 助手字体颜色覆盖（2026-12-05 双目标新键：hex
    /// 整数，未设＝按助手气泡底色自动适配可读色）
    public static let chatAITextColorOverride = "chatAITextColorOverride"
    /// 独立的聊天背景形状/纹理（none / dots / grid / diagonal）
    public static let chatBackgroundPattern = "chatBackgroundPattern"
    /// 气泡填充样式（2026-12-05 新键：solid / tint，
    /// 未设/脏值回 solid，存量用户呈现零变化）
    public static let chatBubbleFillStyle = "chatBubbleFillStyle"
    /// 深色背景样式（2026-12-05 新键：standard /
    /// pureBlack，未设/脏值回 standard）
    public static let chatDarkBackgroundStyle = "chatDarkBackgroundStyle"
    /// 消息颜色模式（2026-12-05 外观第五轮新键：
    /// none / agent / custom；未设时按用户气泡覆
    /// 盖在否派生，存量用户呈现零变化）
    public static let chatMessageColorMode = "chatMessageColorMode"
    /// 背景强度（2026-12-05 新键：Double 0.1–1.0，
    /// 未设回默认 0.55＝现行呈现）
    public static let chatBackgroundStrength = "chatBackgroundStrength"
}

/// 外观偏好读口（0.26.0）：UserDefaults 之上的类型化
/// 薄封装——未设/脏值一律回定版默认（三狗主题/中
/// 档），写入即原始值落盘。App 侧交互写走 AppStorage
/// （同键），本封装供 Palette 等非视图层与单测使用。
public enum AppearancePreferences {
    public static func chatTheme(
        in defaults: UserDefaults = .standard
    ) -> ChatTheme {
        ChatThemes.theme(
            forID: defaults.string(forKey: AppearanceStorageKeys.chatTheme)
        )
    }

    public static func setChatTheme(
        id: String, in defaults: UserDefaults = .standard
    ) {
        defaults.set(id, forKey: AppearanceStorageKeys.chatTheme)
    }

    /// 写外观模式；传 nil＝删键回跟随系统（2026-12-06 主题简化：
    /// AI 换色工具 `set_appearance` 的写口，与 UI 的 @AppStorage 直写同键）
    public static func setAppearanceMode(
        _ raw: String?, in defaults: UserDefaults = .standard
    ) {
        if let raw {
            defaults.set(raw, forKey: AppearanceStorageKeys.appearanceMode)
        } else {
            defaults.removeObject(forKey: AppearanceStorageKeys.appearanceMode)
        }
    }

    public static func avatarTier(
        in defaults: UserDefaults = .standard
    ) -> AvatarSizeTier {
        let raw = defaults.string(forKey: AppearanceStorageKeys.avatarSize)
        return AvatarSizeTier(rawValue: raw ?? "") ?? .medium
    }

    public static func setAvatarTier(
        _ tier: AvatarSizeTier, in defaults: UserDefaults = .standard
    ) {
        defaults.set(
            tier.rawValue, forKey: AppearanceStorageKeys.avatarSize
        )
    }

    /// 气泡样式（台账 179）：未设/脏值回定版 standard
    public static func bubbleStyle(
        in defaults: UserDefaults = .standard
    ) -> ChatBubbleStyle {
        let raw = defaults.string(
            forKey: AppearanceStorageKeys.chatBubbleStyle
        )
        return ChatBubbleStyle(rawValue: raw ?? "") ?? .standard
    }

    public static func setBubbleStyle(
        _ style: ChatBubbleStyle,
        in defaults: UserDefaults = .standard
    ) {
        defaults.set(
            style.rawValue,
            forKey: AppearanceStorageKeys.chatBubbleStyle
        )
    }

    /// 气泡填充样式（2026-12-05）：未设/脏值回 solid
    public static func bubbleFillStyle(
        in defaults: UserDefaults = .standard
    ) -> ChatBubbleFillStyle {
        let raw = defaults.string(
            forKey: AppearanceStorageKeys.chatBubbleFillStyle
        )
        return ChatBubbleFillStyle(rawValue: raw ?? "") ?? .solid
    }

    public static func setBubbleFillStyle(
        _ style: ChatBubbleFillStyle,
        in defaults: UserDefaults = .standard
    ) {
        defaults.set(
            style.rawValue,
            forKey: AppearanceStorageKeys.chatBubbleFillStyle
        )
    }

    /// 深色背景样式（2026-12-05）：未设/脏值回 standard
    public static func darkBackgroundStyle(
        in defaults: UserDefaults = .standard
    ) -> ChatDarkBackgroundStyle {
        let raw = defaults.string(
            forKey: AppearanceStorageKeys.chatDarkBackgroundStyle
        )
        return ChatDarkBackgroundStyle(rawValue: raw ?? "") ?? .standard
    }

    public static func setDarkBackgroundStyle(
        _ style: ChatDarkBackgroundStyle,
        in defaults: UserDefaults = .standard
    ) {
        defaults.set(
            style.rawValue,
            forKey: AppearanceStorageKeys.chatDarkBackgroundStyle
        )
    }

    /// 消息颜色模式（2026-12-05 外观第五轮）：已
    /// 设键读键；未设时派生——用户气泡覆盖在位＝
    /// custom、否则 agent（参照默认 mode＝agent，
    /// 且与咱们存量呈现逐值等价）
    public static func messageColorMode(
        in defaults: UserDefaults = .standard
    ) -> MessageColorMode {
        if let raw = defaults.string(
            forKey: AppearanceStorageKeys.chatMessageColorMode
        ), let mode = MessageColorMode(rawValue: raw) {
            return mode
        }
        return userBubbleOverride(in: defaults) != nil
            ? .custom : .agent
    }

    /// 写消息颜色模式；传 nil＝删键复位派生
    public static func setMessageColorMode(
        _ mode: MessageColorMode?,
        in defaults: UserDefaults = .standard
    ) {
        if let mode {
            defaults.set(
                mode.rawValue,
                forKey: AppearanceStorageKeys.chatMessageColorMode
            )
        } else {
            defaults.removeObject(
                forKey: AppearanceStorageKeys.chatMessageColorMode
            )
        }
    }

    /// 背景强度（2026-12-05）：未设回默认 0.55，
    /// 读出即夹回合法区间（与源码 parse 口径同）
    public static func backgroundStrength(
        in defaults: UserDefaults = .standard
    ) -> Double {
        guard defaults.object(
            forKey: AppearanceStorageKeys.chatBackgroundStrength
        ) != nil else { return ChatBackgroundStrength.default }
        return ChatBackgroundStrength.clamped(
            defaults.double(
                forKey: AppearanceStorageKeys.chatBackgroundStrength
            )
        )
    }

    public static func setBackgroundStrength(
        _ value: Double,
        in defaults: UserDefaults = .standard
    ) {
        defaults.set(
            ChatBackgroundStrength.clamped(value),
            forKey: AppearanceStorageKeys.chatBackgroundStrength
        )
    }

    /// 聊天背景（台账 179）：未设/脏值回定版 standard
    public static func backgroundStyle(
        in defaults: UserDefaults = .standard
    ) -> ChatBackgroundStyle {
        let raw = defaults.string(
            forKey: AppearanceStorageKeys.chatBackground
        )
        return ChatBackgroundStyle(rawValue: raw ?? "") ?? .standard
    }

    public static func setBackgroundStyle(
        _ style: ChatBackgroundStyle,
        in defaults: UserDefaults = .standard
    ) {
        defaults.set(
            style.rawValue,
            forKey: AppearanceStorageKeys.chatBackground
        )
    }

    /// 聊天文字大小（§503）：未设/脏值回「跟随系统」
    public static func textSizeTier(
        in defaults: UserDefaults = .standard
    ) -> ChatTextSizeTier {
        let raw = defaults.string(
            forKey: AppearanceStorageKeys.chatTextSize
        )
        return ChatTextSizeTier(rawValue: raw ?? "") ?? .system
    }

    public static func setTextSizeTier(
        _ tier: ChatTextSizeTier,
        in defaults: UserDefaults = .standard
    ) {
        defaults.set(
            tier.rawValue, forKey: AppearanceStorageKeys.chatTextSize
        )
    }

    /// 强调色覆盖（§503）：未设＝nil（跟随主题）；
    /// 存量值按 hex 整数读回（范围外脏值回 nil）
    public static func accentOverride(
        in defaults: UserDefaults = .standard
    ) -> UInt32? {
        guard defaults.object(
            forKey: AppearanceStorageKeys.chatAccentOverride
        ) != nil else { return nil }
        let value = defaults.integer(
            forKey: AppearanceStorageKeys.chatAccentOverride
        )
        guard value >= 0, value <= 0xFFFFFF else { return nil }
        return UInt32(value)
    }

    /// 写强调覆盖；传 nil＝删键复位（跟随主题）
    public static func setAccentOverride(
        _ hex: UInt32?, in defaults: UserDefaults = .standard
    ) {
        setHexOverride(hex, forKey: AppearanceStorageKeys.chatAccentOverride, in: defaults)
    }

    public static func aiBubbleOverride(
        in defaults: UserDefaults = .standard
    ) -> UInt32? {
        hexOverride(forKey: AppearanceStorageKeys.chatAIBubbleOverride, in: defaults)
    }

    public static func setAIBubbleOverride(
        _ hex: UInt32?, in defaults: UserDefaults = .standard
    ) {
        setHexOverride(hex, forKey: AppearanceStorageKeys.chatAIBubbleOverride, in: defaults)
    }

    public static func userBubbleOverride(
        in defaults: UserDefaults = .standard
    ) -> UInt32? {
        hexOverride(forKey: AppearanceStorageKeys.chatUserBubbleOverride, in: defaults)
    }

    public static func setUserBubbleOverride(
        _ hex: UInt32?, in defaults: UserDefaults = .standard
    ) {
        setHexOverride(hex, forKey: AppearanceStorageKeys.chatUserBubbleOverride, in: defaults)
    }

    public static func backgroundColorOverride(
        in defaults: UserDefaults = .standard
    ) -> UInt32? {
        hexOverride(forKey: AppearanceStorageKeys.chatBackgroundColorOverride, in: defaults)
    }

    public static func setBackgroundColorOverride(
        _ hex: UInt32?, in defaults: UserDefaults = .standard
    ) {
        setHexOverride(hex, forKey: AppearanceStorageKeys.chatBackgroundColorOverride, in: defaults)
    }

    public static func textColorOverride(
        in defaults: UserDefaults = .standard
    ) -> UInt32? {
        hexOverride(forKey: AppearanceStorageKeys.chatTextColorOverride, in: defaults)
    }

    public static func setTextColorOverride(
        _ hex: UInt32?, in defaults: UserDefaults = .standard
    ) {
        setHexOverride(hex, forKey: AppearanceStorageKeys.chatTextColorOverride, in: defaults)
    }

    /// 助手字体颜色覆盖（2026-12-05 双目标）：未设＝
    /// 自动适配，与用户字体颜色（chatTextColorOverride）
    /// 各自独立、互不串扰
    public static func aiTextColorOverride(
        in defaults: UserDefaults = .standard
    ) -> UInt32? {
        hexOverride(forKey: AppearanceStorageKeys.chatAITextColorOverride, in: defaults)
    }

    public static func setAITextColorOverride(
        _ hex: UInt32?, in defaults: UserDefaults = .standard
    ) {
        setHexOverride(hex, forKey: AppearanceStorageKeys.chatAITextColorOverride, in: defaults)
    }

    public static func backgroundPatternOverride(
        in defaults: UserDefaults = .standard
    ) -> ChatBackgroundPattern? {
        switch defaults.string(forKey: AppearanceStorageKeys.chatBackgroundPattern) {
        case "dots": return .dots
        case "grid": return .grid
        case "diagonal": return .diagonal
        default: return nil
        }
    }

    public static func backgroundPatternKey(
        in defaults: UserDefaults = .standard
    ) -> String {
        defaults.string(forKey: AppearanceStorageKeys.chatBackgroundPattern) ?? "none"
    }

    public static func setBackgroundPatternKey(
        _ key: String, in defaults: UserDefaults = .standard
    ) {
        if key == "none" || key.isEmpty {
            defaults.removeObject(forKey: AppearanceStorageKeys.chatBackgroundPattern)
        } else {
            defaults.set(key, forKey: AppearanceStorageKeys.chatBackgroundPattern)
        }
    }

    private static func hexOverride(
        forKey key: String, in defaults: UserDefaults
    ) -> UInt32? {
        guard defaults.object(forKey: key) != nil else { return nil }
        let value = defaults.integer(forKey: key)
        guard value >= 0, value <= 0xFFFFFF else { return nil }
        return UInt32(value)
    }

    private static func setHexOverride(
        _ hex: UInt32?, forKey key: String, in defaults: UserDefaults
    ) {
        if let hex {
            defaults.set(Int(hex), forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}
