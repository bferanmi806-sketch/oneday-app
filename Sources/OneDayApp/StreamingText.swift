import SwiftUI

/// 流式文字淡入组件
/// 参考 Mobile 项目的 FadingWord 实现
/// 提供平滑的打字机效果
struct StreamingText: View {
    let text: String
    let baselineLength: Int  // 已经显示过的文字长度

    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State private var revealedLength: Int

    init(text: String, baselineLength: Int = 0) {
        self.text = text
        self.baselineLength = baselineLength
        self._revealedLength = State(initialValue: baselineLength)
    }

    var body: some View {
        Text(text)
            .mask(
                LinearGradient(
                    gradient: Gradient(stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: revealProgress - 0.05),
                        .init(color: .clear, location: revealProgress)
                    ]),
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .onAppear {
                animateReveal()
            }
            .onChange(of: text) { newValue in
                animateReveal()
            }
    }

    private var revealProgress: CGFloat {
        guard text.count > 0 else { return 0 }
        return CGFloat(revealedLength) / CGFloat(text.count)
    }

    private func animateReveal() {
        guard revealedLength < text.count else { return }

        let animation: Animation? = reduceMotion ? nil : .easeOut(duration: 0.15)

        withAnimation(animation) {
            revealedLength = text.count
        }
    }
}

/// 词级流式文字组件
/// 将文字分词后逐词淡入显示
struct WordStreamingText: View {
    let text: String
    let baseline: String

    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        let (prefix, newWords) = splitWords(text: text, baseline: baseline)

        HStack(spacing: 0) {
            // 已显示的部分
            if !prefix.isEmpty {
                Text(prefix)
            }

            // 新增的词，逐个淡入
            ForEach(Array(newWords.enumerated()), id: \.offset) { index, word in
                FadingWord(word: word, delay: Double(index) * 0.032, reduceMotion: reduceMotion)
            }
        }
    }

    private func splitWords(text: String, baseline: String) -> (prefix: String, newWords: [String]) {
        guard text.hasPrefix(baseline) else {
            return (text, [])
        }

        let prefix = baseline
        let newText = String(text.dropFirst(baseline.count))

        // 分词：英文按空格，中文按3字一组
        var words: [String] = []
        var currentWord = ""

        for char in newText {
            currentWord.append(char)

            // 遇到空格或换行，切分
            if char.isWhitespace || char.isNewline {
                if !currentWord.isEmpty {
                    words.append(currentWord)
                    currentWord = ""
                }
            }
            // 中文字符，每3个切分
            else if let scalar = char.unicodeScalars.first,
                    scalar.value >= 0x4E00 && scalar.value <= 0x9FFF,
                    currentWord.count >= 3 {
                words.append(currentWord)
                currentWord = ""
            }
            // 英文单词，最多15个字符切分
            else if currentWord.count >= 15 {
                words.append(currentWord)
                currentWord = ""
            }
        }

        if !currentWord.isEmpty {
            words.append(currentWord)
        }

        // 只保留最后14个词（尾窗口）
        let tailWords = words.suffix(14)

        return (prefix, Array(tailWords))
    }
}

/// 单个词的淡入动画
private struct FadingWord: View {
    let word: String
    let delay: Double
    let reduceMotion: Bool

    @State private var opacity: Double = 0

    var body: some View {
        Text(word)
            .opacity(opacity)
            .onAppear {
                let animation: Animation? = reduceMotion ? nil : .easeOut(duration: 0.15).delay(delay)
                withAnimation(animation) {
                    opacity = 1.0
                }
            }
    }
}
