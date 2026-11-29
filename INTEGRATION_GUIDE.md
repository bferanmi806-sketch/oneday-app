# 流式组件集成指南

## 🎯 新增组件概览

### 1. StreamingText.swift
流式文字淡入组件，提供平滑的打字机效果

**核心组件**：
- `StreamingText` - 基础淡入组件
- `WordStreamingText` - 词级流式组件
- `FadingWord` - 单词淡入动画

### 2. CollapsibleCards.swift
折叠卡片组件，隐藏技术细节

**核心组件**：
- `ReasoningCard` - 思考过程折叠卡片
- `ToolCallCard` - 工具调用折叠卡片
- `ActivityIndicator` - 活动指示器

---

## 📝 集成步骤

### 步骤 1：在 ChatView 中使用流式文字

#### 当前实现（无动画）
```swift
Text(message.content)
    .font(.body)
```

#### 改进后（带淡入动画）
```swift
WordStreamingText(
    text: message.content,
    baseline: previouslyDisplayedText
)
.font(.body)
```

**关键点**：
- `text`: 完整的消息内容
- `baseline`: 上一次已显示的文字（用于识别新增部分）

---

### 步骤 2：折叠思考过程

#### 当前实现
```swift
// ChatView+SendAndOutbox.swift 中的思考显示逻辑
if let reasoning = message.reasoning {
    Text("思考中 · \(reasoning.suffix(36))")
        .foregroundColor(.secondary)
}
```

#### 改进后
```swift
if let reasoning = message.reasoning {
    ReasoningCard(
        reasoning: reasoning,
        seconds: message.reasoningSeconds
    )
    .padding(.vertical, 4)
}
```

**效果**：
- 默认显示："思考完成 · 耗时 3.5 秒"
- 点击展开：显示完整推理过程
- 自动适配无障碍

---

### 步骤 3：折叠工具调用

#### 查找工具调用的显示位置

1. 在 `ChatView+SendAndOutbox.swift` 搜索 `terminal` 或 `tool`
2. 找到类似这样的代码：
```swift
case .terminal(let kind, let output):
    // 显示终端输出
```

#### 改进后
```swift
// 收集所有工具调用
let toolCalls = collectToolCalls(from: events)

if !toolCalls.isEmpty {
    ToolCallCard(tools: toolCalls)
        .padding(.vertical, 4)
}

// 辅助函数
func collectToolCalls(from events: [Event]) -> [ToolCallInfo] {
    var tools: [ToolCallInfo] = []
    
    for event in events {
        if case .toolUse(let name, let input, let output) = event {
            tools.append(ToolCallInfo(
                id: UUID().uuidString,
                name: name,
                input: input,
                output: output,
                status: output != nil ? "完成" : "执行中"
            ))
        }
    }
    
    return tools
}
```

---

### 步骤 4：显示活动指示器

#### 正在思考时
```swift
if isThinking && !hasReasoning {
    ActivityIndicator(text: "正在思考...")
        .padding(.vertical, 4)
}
```

#### 正在执行工具时
```swift
if isExecutingTools {
    ActivityIndicator(text: "正在执行工具...")
        .padding(.vertical, 4)
}
```

---

## 🔄 完整集成示例

### ChatView 消息行的结构

```swift
VStack(alignment: .leading, spacing: 8) {
    // 1. 活动指示器（如果正在处理）
    if message.isStreaming {
        ActivityIndicator(text: "正在生成回复...")
    }
    
    // 2. 思考过程（折叠）
    if let reasoning = message.reasoning {
        ReasoningCard(
            reasoning: reasoning,
            seconds: message.reasoningSeconds
        )
    }
    
    // 3. 工具调用（折叠）
    let toolCalls = message.toolCalls
    if !toolCalls.isEmpty {
        ToolCallCard(tools: toolCalls)
    }
    
    // 4. 消息内容（流式显示）
    if !message.content.isEmpty {
        WordStreamingText(
            text: message.content,
            baseline: message.previousContent ?? ""
        )
        .font(.body)
    }
    
    // 5. 附件、引用等其他内容
    // ...
}
```

---

## 🎨 自定义样式

### 修改卡片颜色
```swift
ReasoningCard(reasoning: reasoning, seconds: seconds)
    .accentColor(.blue)  // 修改图标和文字颜色
```

### 修改动画时长
在 `StreamingText.swift` 中：
```swift
.easeOut(duration: 0.15)  // 改为 0.2 更慢，0.1 更快
```

### 修改折叠动画
在 `CollapsibleCards.swift` 中：
```swift
withAnimation(.easeInOut(duration: 0.2))  // 调整动画时长
```

---

## 🧪 测试检查清单

### StreamingText
- [ ] 文字从左到右淡入
- [ ] 无障碍模式下无动画
- [ ] 中文和英文都正常显示
- [ ] 长文本不卡顿

### ReasoningCard
- [ ] 默认折叠显示摘要
- [ ] 点击可展开/折叠
- [ ] 展开动画流畅
- [ ] 无障碍朗读正常

### ToolCallCard
- [ ] 显示工具数量
- [ ] 展开显示详情
- [ ] 工具状态正确（执行中/完成）
- [ ] 输入输出格式清晰

### ActivityIndicator
- [ ] 加载动画流畅
- [ ] 文字描述准确
- [ ] 不阻塞界面交互

---

## 🐛 常见问题

### Q1: 文字没有淡入效果
**可能原因**：
- 系统启用了"减少动效"
- `baseline` 参数传递错误
- 文字更新过快

**解决方案**：
```swift
// 检查无障碍设置
@Environment(\.accessibilityReduceMotion) var reduceMotion
print("减少动效: \(reduceMotion)")

// 验证 baseline 参数
print("text: \(text)")
print("baseline: \(baseline)")
print("hasPrefix: \(text.hasPrefix(baseline))")
```

### Q2: 卡片点击无响应
**可能原因**：
- 按钮被其他视图遮挡
- 手势冲突

**解决方案**：
```swift
.buttonStyle(.plain)  // 确保使用 plain 样式
.contentShape(Rectangle())  // 明确点击区域
```

### Q3: 性能问题（卡顿）
**可能原因**：
- 文字过长，视图更新频繁
- 动画叠加过多

**解决方案**：
```swift
// 限制流式更新频率
.drawingGroup()  // 使用离屏渲染

// 长文本分段
if text.count > 1000 {
    LazyVStack {
        // 分段显示
    }
}
```

---

## 📊 性能优化建议

### 1. 使用 LazyVStack
```swift
LazyVStack(alignment: .leading, spacing: 8) {
    ForEach(messages) { message in
        MessageRow(message: message)
    }
}
```

### 2. 避免频繁重建
```swift
// 使用 @State 缓存已显示的文字
@State private var displayedText = ""

// 只在新增文字时更新
.onChange(of: message.content) { newValue in
    if newValue.hasPrefix(displayedText) {
        // 增量更新
        displayedText = newValue
    }
}
```

### 3. 限制动画数量
```swift
// 最多同时显示 4 个淡入动画
let visibleWords = newWords.suffix(4)
```

---

## 🔗 相关文件

- `Sources/OneDayApp/StreamingText.swift` - 流式文字组件
- `Sources/OneDayApp/CollapsibleCards.swift` - 折叠卡片组件
- `Sources/OneDayApp/ChatView.swift` - 聊天视图（需要集成）
- `Sources/OneDayApp/ChatView+SendAndOutbox.swift` - 消息处理（需要修改）

---

## 📚 参考资料

### Mobile 项目参考
- `streaming-tail-text.tsx` - 词级流式渲染
- `chat-turn-steps-row.tsx` - 思考步骤折叠
- `stream-reveal-pool.ts` - 流式队列管理

### SwiftUI 文档
- [Animation](https://developer.apple.com/documentation/swiftui/animation)
- [Accessibility](https://developer.apple.com/documentation/swiftui/accessibility)
- [Transitions](https://developer.apple.com/documentation/swiftui/transitions)

---

**文档版本**：v1.0
**创建日期**：2026-11-29
**状态**：组件已创建，待集成到 ChatView
