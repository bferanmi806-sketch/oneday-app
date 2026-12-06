import Foundation
import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

/// 转录富文本重染（气泡全拆的文本侧）：把一段 NSAttributedString
/// 的字重/字号按统一口径重映射（用户/助手同档 .body 17 regular，
/// 粗体 run → semibold），前景色重映射为主题泡字／主色 label；
/// 链接 run 的颜色不动（仍走 payload 的 linkColor），搜索高亮底色不动。
/// 颜色口径（大厂标准）：AI 正文用主色 label，不用次色灰；
/// 用户正文用主题泡字（与用户泡底同源）。
/// 非 UIKit 平台原样返回。
public enum IvoryTideTranscript {
    public static func restyled(
        _ attributed: NSAttributedString, isUser: Bool
    ) -> NSAttributedString {
        #if canImport(UIKit)
        let result = NSMutableAttributedString(attributedString: attributed)
        let fullRange = NSRange(location: 0, length: result.length)
        guard fullRange.length > 0 else { return result }
        // 字号统一：用户/助手同档 17（App 现行字阶 .body 单源）。
        let roleSize: CGFloat = 17
        let roleColor: UIColor = isUser
            ? DesignTokens.UI.userBubbleText
            : DesignTokens.UI.aiMessageText
        result.enumerateAttributes(in: fullRange, options: []) { attributes, range, _ in
            let oldFont = attributes[.font] as? UIFont
            let traits = oldFont?.fontDescriptor.symbolicTraits ?? []
            let weight: UIFont.Weight = traits.contains(.traitBold) ? .semibold : .regular
            var font = UIFontMetrics(forTextStyle: .body).scaledFont(
                for: .systemFont(ofSize: roleSize, weight: weight)
            )
            if traits.contains(.traitItalic),
               let italicDescriptor = font.fontDescriptor.withSymbolicTraits(
                   font.fontDescriptor.symbolicTraits.union(.traitItalic)
               ) {
                font = UIFont(descriptor: italicDescriptor, size: 0)
            }
            result.addAttribute(.font, value: font, range: range)
            if attributes[.link] == nil {
                result.addAttribute(.foregroundColor, value: roleColor, range: range)
            }
        }
        return result
        #else
        return attributed
        #endif
    }
}
