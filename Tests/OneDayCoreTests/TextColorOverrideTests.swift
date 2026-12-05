import OneDayCore
import OneDayDesign
import SwiftUI
import UIKit
import XCTest

/// 第 3 问（2026-12-05）回归钉：外观「字体颜色」必须实时
/// 进预览与聊天共用的 Palette 出口。定因三层：
/// ① 存储口径一致（@AppStorage 的 Int 写法与
/// AppearancePreferences 的 integer 读法同 key 同型）；
/// ② aiBubbleText 的 adaptedTextHex 旧固定亮度跳变把鲜艳色
/// 压成近黑（已改最小步进保色相适配）；
/// ③ userBubbleText 旧对比度回落把鲜艳字色整色换回默认
/// 墨色（已改走 adaptedTextHex 适配到达标）。
/// 本测试直接解析 Palette 出口色值逐层钉住。
final class TextColorOverrideTests: XCTestCase {
    private let key = AppearanceStorageKeys.chatTextColorOverride
    private let aiKey = AppearanceStorageKeys.chatAITextColorOverride
    private var savedValue: Any?
    private var savedAIValue: Any?

    override func setUp() {
        super.setUp()
        savedValue = UserDefaults.standard.object(forKey: key)
        savedAIValue = UserDefaults.standard.object(forKey: aiKey)
    }

    override func tearDown() {
        if let savedValue {
            UserDefaults.standard.set(savedValue, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
        if let savedAIValue {
            UserDefaults.standard.set(savedAIValue, forKey: aiKey)
        } else {
            UserDefaults.standard.removeObject(forKey: aiKey)
        }
        super.tearDown()
    }

    private func channels(_ color: Color, dark: Bool) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        let resolved = UIColor(color).resolvedColor(with: traits)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b)
    }

    private func hex(_ c: (r: CGFloat, g: CGFloat, b: CGFloat)) -> UInt32 {
        UInt32(round(c.r * 255)) << 16 | UInt32(round(c.g * 255)) << 8 | UInt32(round(c.b * 255))
    }

    func testStorageWriteReadConsistent() {
        // @AppStorage 的落盘形态就是 Int；读口径必须原样读回
        UserDefaults.standard.set(0x1B4332, forKey: key)
        XCTAssertEqual(AppearancePreferences.textColorOverride(), 0x1B4332)
        UserDefaults.standard.set(-1, forKey: key)
        XCTAssertNil(AppearancePreferences.textColorOverride())
    }

    func testAIBubbleTextFollowsVividOverrideKeepingHue() {
        UserDefaults.standard.removeObject(forKey: aiKey)
        let base = channels(Palette.aiBubbleText, dark: false)
        AppearancePreferences.setAITextColorOverride(0xFF3B30)
        let vivid = channels(Palette.aiBubbleText, dark: false)
        XCTAssertNotEqual(hex(base), hex(vivid), "换字色后 AI 正文色必须变化")
        XCTAssertTrue(vivid.r > vivid.g && vivid.r > vivid.b,
                      "鲜艳红适配后仍应红色主导（保色相），实际 \(hex(vivid))")
    }

    func testUserBubbleTextVividOverrideNotSwallowedByFallback() {
        UserDefaults.standard.removeObject(forKey: key)
        let base = channels(Palette.userBubbleText, dark: false)
        AppearancePreferences.setTextColorOverride(0xFFD700)
        let gold = channels(Palette.userBubbleText, dark: false)
        XCTAssertNotEqual(hex(base), hex(gold), "金色字不许再被回落吞成默认墨色")
        XCTAssertTrue(gold.r >= gold.g && gold.g > gold.b,
                      "金色适配后仍应金黄主导，实际 \(hex(gold))")
        // 安全底线仍在：与用户泡底色的对比度 ≥ 3.2
        let fill = channels(Palette.userBubbleFill, dark: false)
        let ratio = Palette.wcagContrastRatio(hex(gold), hex(fill))
        XCTAssertGreaterThanOrEqual(ratio, 3.2, "适配后对比度必须达标，实际 \(ratio)")
    }

    func testCompliantPresetPassesThroughUnchanged() {
        AppearancePreferences.setAITextColorOverride(0x1B4332)
        let resolved = channels(Palette.aiBubbleText, dark: false)
        XCTAssertEqual(hex(resolved), 0x1B4332, "达标色应原样呈现，不许被适配改色")
    }
}
