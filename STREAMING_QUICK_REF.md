# 流式体验快速参考

## 🎯 核心改动

### 修改的文件
```
Sources/OneDayCore/StreamingPublishGate.swift
```

### 修改的参数
```swift
// 时间间隔：20ms → 32ms
intervalThreshold: 0.032

// 步进大小：36字符 → 15字符  
maxStep: 15

// 积压阈值：48字符 → 60字符
backlogSkipThreshold: 60
```

---

## 📊 效果对比

| 参数 | 原值 | 新值 | 说明 |
|------|------|------|------|
| **间隔** | 20ms | **32ms** | 与 Mobile 项目一致 |
| **步进** | 36字符 | **15字符** | 更细腻的显示 |
| **积压** | 48字符 | **60字符** | 约10个中文词 |

---

## 🧪 快速测试

### 1. 启动应用
```bash
xcrun simctl install <UDID> <App.app>
xcrun simctl launch <UDID> site.didichou.oneday
```

### 2. 发送测试消息
```
短消息："你好"
中等消息："介绍一下你自己"
长消息："详细解释 SwiftUI"
```

### 3. 观察重点
- ✅ 是否有逐字显示
- ✅ 首字延迟（应 < 100ms）
- ✅ 整体流畅度
- ❌ 是否还有"攒一堆"

---

## 🔧 如果需要调整

### 更快的流式（更激进）
```swift
intervalThreshold: 0.020  // 恢复 20ms
maxStep: 10              // 更小步进
backlogSkipThreshold: 100 // 更高阈值
```

### 更保守的流式
```swift
intervalThreshold: 0.050  // 50ms
maxStep: 20              // 较大步进
backlogSkipThreshold: 40  // 更早跳跃
```

---

## 📝 记录模板

```
测试时间：____
场景：____
首字延迟：___ ms
主观评分：___/10
问题：____
```

---

## 🚀 下一步优化

1. **添加淡入动画**
   - 参考：`STREAMING_UX_IMPROVEMENTS.md` 阶段 2

2. **折叠技术细节**
   - 参考：`STREAMING_UX_IMPROVEMENTS.md` 阶段 3

3. **性能优化**
   - 参考：`STREAMING_UX_IMPROVEMENTS.md` 阶段 4

---

## 🔗 相关文档

- `STREAMING_UX_IMPROVEMENTS.md` - 完整优化方案
- `STREAMING_TEST_PLAN.md` - 详细测试计划
- `/tmp/streaming-changes.patch` - 参数改动备份

---

## 🆘 回滚方法

```bash
cd /Users/yangminjie/build/oneday
git apply /tmp/streaming-changes.patch --reverse
```

或手动恢复：
```swift
intervalThreshold: 0.020
maxStep: 36
backlogSkipThreshold: 48
```
