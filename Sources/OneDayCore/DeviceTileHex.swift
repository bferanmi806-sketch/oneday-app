import Foundation

/// 设备源瓷片色（数据层 UInt32 hex 常量，单一出处）。
/// OneDayCore 不可见 OneDayDesign 的 DesignTokens，故三值定于此；
/// DesignTokens.tile*Hex 只是别名。值＝323 合流前在册值。
public enum DeviceTileHex {
    /// 日历瓷片：红 #D64541。
    public static let calendar: UInt32 = 0xD64541
    /// 提醒事项瓷片：橙 #E8892B。
    public static let reminders: UInt32 = 0xE8892B
    /// 定位瓷片：蓝 #0A84FF。
    public static let location: UInt32 = 0x0A84FF
}
