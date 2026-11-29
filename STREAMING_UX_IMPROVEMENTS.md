# OneDay 流式体验优化方案

> 参考 Anthropic Claude Mobile 项目的成熟实践，提升用户体验

## 📊 现状分析

### 当前实现
- ✅ 已有完整的流式渲染架构（`StreamingPublishGate`）
- ✅ 后端正确发送 `message.delta` 事件
- ⚠️ 缺少视觉过渡动画
- ⚠️ 技术细节可能过度暴露

### Mobile 项目参考
- 32ms 词级推进
- 150ms 淡入动画 + 贝塞尔曲线
- 10 词积压自动跳过
- 技术细节折叠显示

---

## 🎯 优化方案

### 阶段 1：流式参数优化（已完成）

**修改文件**：`Sources/OneDayCore/StreamingPublishGate.swift`

**改动内容**：
```swift
// 修改前
public static let intervalThreshold: TimeInterval = 0.020  // 20ms
public static let maxStep = 36                              // 36字符
private static let backlogSkipThreshold = 48               // 48字符积压

// 修改后（参考 Mobile）
public static let intervalThreshold: TimeInterval = 0.032  // 32ms（与 Mobile 一致）
public static let maxStep = 15                              // 15字符（更细腻）
private static let backlogSkipThreshold = 60               // 60字符（约10个中文词）
```

**预期效果**：
- 更自然的打字节奏（32ms ≈ 每秒 31 字符）
- 减少"大段突然出现"的感觉
- 保持长回复的流畅性（60字符积压保护）

---

### 阶段 2：添加淡入动画

#### 方案 2.1：SwiftUI 原生动画

**新增组件**：`StreamingText.swift`

```swift
import SwiftUI

/// 流式文字淡入组件
/// 参考 Mobile 的 FadingWord 实现
struct StreamingText: View {
    let text: String
    let isNew: Bool  // 是否是新增的文字
    
    @State private var opacity: Double = 0
    
    var body: some View {
        Text(text)
            .opacity(opacity)
            .onAppear {
                if isNew {
                    withAnimation(.easeOut(duration: 0.15)) {
                        opacity = 1.0
                    }
                } else {
                    opacity = 1.0
                }
            }
    }
}
```

**集成位置**：
- 修改 `ChatView.swift` 中的文字渲染逻辑
- 在 `StreamPublishGate` 发布新快照时标记新增部分
- 使用 `StreamingText` 替代普通 `Text`

**参数说明**：
- `duration: 0.15`：150ms 淡入（与 Mobile 一致）
- `.easeOut`：自然的减速曲线
- 可选：添加 `accessibility.prefersReducedMotion` 检测

#### 方案 2.2：更精细的词级动画

```swift
struct WordRevealView: View {
    let words: [String]
    let revealedCount: Int
    
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(words.enumerated()), id: \.offset) { index, word in
                Text(word)
                    .opacity(index < revealedCount ? 1.0 : 0.3)
                    .animation(
                        .easeOut(duration: 0.15),
                        value: revealedCount
                    )
            }
        }
    }
}
```

---

### 阶段 3：渐进式信息披露

#### 3.1 折叠思考过程（Reasoning）

**当前行为**：
- 思考内容直接显示在消息中
- 用户看到："思考中 · [推理文本]"

**改进后**：
```swift
/// 思考过程卡片
struct ReasoningCard: View {
    let reasoning: String
    let seconds: Double?
    @State private var isExpanded = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 折叠状态：只显示摘要
            Button(action: { isExpanded.toggle() }) {
                HStack {
                    Image(systemName: "brain")
                    Text(summaryText)
                        .foregroundColor(.secondary)
                    Spacer()
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                }
            }
            
            // 展开状态：显示完整推理
            if isExpanded {
                Text(reasoning)
                    .font(.system(.body, design: .monospaced))
                    .foregroundColor(.secondary)
                    .padding()
                    .background(Color.secondary.opacity(0.1))
                    .cornerRadius(8)
            }
        }
    }
    
    private var summaryText: String {
        if let seconds = seconds {
            return "思考完成 · 耗时 \(String(format: "%.1f", seconds))秒"
        }
        return "正在思考..."
    }
}
```

**显示策略**：
- 默认折叠，显示"思考完成 · 耗时 X 秒"
- 点击展开查看完整推理过程
- 使用等宽字体区分技术内容

#### 3.2 折叠工具调用（Tool Use）

**当前问题**：
- 可能直接显示工具名称和参数
- 终端输出可能直接显示

**改进方案**：
```swift
struct ToolCallCard: View {
    let tools: [ToolCall]
    @State private var isExpanded = false
    
    var body: some View {
        VStack(alignment: .leading) {
            Button(action: { isExpanded.toggle() }) {
                HStack {
                    Image(systemName: "wrench.and.screwdriver")
                    Text("\(tools.count) 个工具调用")
                        .foregroundColor(.secondary)
                    Spacer()
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                }
            }
            
            if isExpanded {
                ForEach(tools) { tool in
                    ToolDetailView(tool: tool)
                }
            }
        }
    }
}
```

---

### 阶段 4：性能与体验优化

#### 4.1 无障碍支持

```swift
@Environment(\.accessibilityReduceMotion) var reduceMotion

var animation: Animation? {
    reduceMotion ? nil : .easeOut(duration: 0.15)
}
```

#### 4.2 长消息优化

```swift
/// 超长消息的分段渲染
/// 避免一次渲染数千字导致卡顿
struct LazyStreamingText: View {
    let text: String
    let chunkSize = 500  // 每 500 字符一段
    
    var body: some View {
        LazyVStack(alignment: .leading) {
            ForEach(textChunks, id: \.self) { chunk in
                Text(chunk)
            }
        }
    }
    
    private var textChunks: [String] {
        stride(from: 0, to: text.count, by: chunkSize).map { start in
            let end = min(start + chunkSize, text.count)
            let startIndex = text.index(text.startIndex, offsetBy: start)
            let endIndex = text.index(text.startIndex, offsetBy: end)
            return String(text[startIndex..<endIndex])
        }
    }
}
```

---

## 📐 实施计划

### 第一周：流式参数测试
- [x] 调整 `StreamingPublishGate` 参数
- [ ] 在模拟器中测试各种场景
- [ ] 收集用户反馈

### 第二周：淡入动画
- [ ] 实现 `StreamingText` 组件
- [ ] 集成到 `ChatView`
- [ ] 添加无障碍支持

### 第三周：信息架构优化
- [ ] 实现 `ReasoningCard` 折叠组件
- [ ] 实现 `ToolCallCard` 折叠组件
- [ ] 更新 UI 布局

### 第四周：测试与调优
- [ ] 性能测试（长消息）
- [ ] 多设备测试（iPhone/iPad）
- [ ] 用户体验测试

---

## 🎨 设计规范参考

### 动画时序
```
参考 Mobile 项目：
- 淡入时长：150ms
- 缓动函数：Easing.bezier(0.23, 1, 0.32, 1)
- 流式间隔：32ms
- 积压跳过：60字符（10词）
```

### 颜色与间距
```swift
// 技术信息卡片
background: Color.secondary.opacity(0.1)
foregroundColor: .secondary
padding: 12pt
cornerRadius: 8pt

// 折叠按钮
iconSize: 16pt
spacing: 8pt
```

---

## 📊 预期效果

### 用户体验提升
- ✅ 流畅的打字机效果
- ✅ 视觉上的"逐字出现"感
- ✅ 技术细节不干扰主要内容
- ✅ 保持专业性的同时更友好

### 性能指标
- 首字延迟：≤ 32ms
- 动画帧率：60fps
- 长消息（1000字）渲染：< 100ms
- 内存占用：无明显增加

---

## 🔗 参考资源

### 代码参考
- **Mobile 项目**：`/Users/yangminjie/build/mobile/src/features/chat/components/streaming-tail-text.tsx`
- **流式池**：`/Users/yangminjie/build/mobile/src/features/chat/model/stream-reveal-pool.ts`
- **设计指南**：`/Users/yangminjie/build/mobile/DESIGN.md`

### 关键文件
- `Sources/OneDayCore/StreamingPublishGate.swift` - 流式发布门
- `Sources/OneDayApp/ChatView.swift` - 聊天视图
- `Sources/OneDayApp/ChatView+SendAndOutbox.swift` - 消息处理

---

## 💡 额外建议

### 可选优化
1. **添加打字音效**（可选，参考 Telegram）
2. **光标闪烁动画**（正在输入时）
3. **消息分段加载**（超长回复）
4. **智能换行**（代码块保持格式）

### A/B 测试建议
- 动画 vs 无动画
- 折叠 vs 展开（默认状态）
- 不同的流式速度

---

**文档版本**：v1.0
**创建日期**：2026-11-29
**作者**：基于 Mobile 项目分析
