import Foundation

/// 聊天主题（323 接回）：一款主题＝一整套聊天呈现——用户气泡底/字、
/// AI 底衬卡面、聊天背景、强调色、弱面（tint）全由本表一处辖；呈现层
/// 只读解析结果。主题只是给同一套令牌（DesignTokens）换值，不另起
/// 第二套令牌。
///
/// 用户可调参数收敛为 6 维：基主题（本表）、强调色、用户泡色（随基主
/// 题）、AI 卡色（随基主题）、背景（跟随主题档读本表背景行）、圆角
/// （气泡样式键）；其余细节色锁入骨架令牌、不散成开关。
///
/// 值的出处纪律：有取样出处的逐值标明；无取样处沿用在册令牌并标明，
/// 不自调新色。对比闸由 ChatThemeTests 全款钉住（泡字/卡字/强调多面
/// ≥4.5 等）。象牙用户泡 323 重定：旧 #E9E5DC 铺纸底 #FAF8F3 对比
/// 仅 1.18、近乎隐形；现浅 #B5A98C（泡/页 2.19、泡字 7.16）、暗
/// #524D46（泡/页 2.15、泡字 7.23），WCAG 实算。
public struct ChatTheme: Equatable, Identifiable, Sendable {
    public let id: String
    public let displayName: String
    /// 用户气泡底（浅/暗）
    public let bubbleLight: UInt32
    public let bubbleDark: UInt32
    /// 用户气泡字（浅/暗）
    public let bubbleTextLight: UInt32
    public let bubbleTextDark: UInt32
    /// 强调色（浅/暗）：链接、引用竖线、选中态、胶囊状态点等全 App 强调面的单源
    public let accentLight: UInt32
    public let accentDark: UInt32
    /// 弱面（浅/暗）：强调的低强度版本——图标盒底、胶囊信息底、选中行底一类「强调弱面」的单源
    public let tintLight: UInt32
    public let tintDark: UInt32
    /// AI 底衬卡面（浅/暗）：助手消息全宽卡的底色
    public let aiCardLight: UInt32
    public let aiCardDark: UInt32
    /// 聊天背景（浅/暗）：背景选择取「跟随主题」时消费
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

    /// 9 套整包。用户泡是实色加高对比字，AI 卡只比页面底
    /// 移开一档。浅暗两档泡字对比均 ≥4.5。
    public static let all: [ChatTheme] = [
        /// 象牙：Ivory Tide（默认款）。强调＝墨 #1F1E1B／暗档反转为象牙
        /// #F2EEE6；用户泡＝浅 #B5A98C／暗 #524D46、墨字（泡字对比浅
        /// 7.16／暗 7.23，泡/页浅 2.19／暗 2.15）；AI 卡与背景＝纸
        /// #FAF8F3／暗 #17161A，助手的话直接落在纸上、无卡面；
        /// 弱面沿用旧发丝线 #E9E5DC／暗 #2C2A27。
        ChatTheme(
            id: "ivoryTide", displayName: "象牙",
            bubbleLight: 0xB5A98C, bubbleDark: 0x524D46,
            bubbleTextLight: 0x1F1E1B, bubbleTextDark: 0xF2EEE6,
            accentLight: 0x1F1E1B, accentDark: 0xF2EEE6,
            tintLight: 0xE9E5DC, tintDark: 0x2C2A27,
            aiCardLight: 0xFAF8F3, aiCardDark: 0x17161A,
            backgroundLight: 0xFAF8F3, backgroundDark: 0x17161A
        ),
        /// 系统蓝：iMessage / Apple 蓝。泡 #0052D9 白字（6.54:1），
        /// 浅底白、暗底纯黑，浅卡系统分组灰、暗卡 #212121。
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
        /// 蔷薇：粉色整包。浅泡 #C2255C 白字（对比约 5.6:1），暗泡淡粉加深字。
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

extension ChatTheme {
    /// 用户泡底解析（明暗的唯一出口）：浅档＝同款 bubbleLight；暗档＝同款 bubbleDark
    public func bubbleFill(dark: Bool) -> UInt32 {
        dark ? bubbleDark : bubbleLight
    }

    /// 用户泡字解析（与 bubbleFill 同出口成对）
    public func bubbleText(dark: Bool) -> UInt32 {
        dark ? bubbleTextDark : bubbleTextLight
    }

    /// AI 卡面解析：浅档＝同款 aiCardLight；暗档＝同款 aiCardDark
    public func aiCardFill(dark: Bool) -> UInt32 {
        dark ? aiCardDark : aiCardLight
    }

    /// 主题背景解析：背景选择取「跟随主题」档时消费本出口
    public func chatBackground(dark: Bool) -> UInt32 {
        dark ? backgroundDark : backgroundLight
    }
}
