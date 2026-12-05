# 一日伴（Day Companion）— IP 规范

法务见 [`BRAND.md`](../../BRAND.md)。资产原稿在 [`yiriban/`](./yiriban/)。

## 大厂标准（我们按这个做）

| 原则 | 说明 |
| --- | --- |
| **一个角色** | 永远是「一日伴」，不换物种（不是猫/熊/幽灵轮换） |
| **变体 = 服饰 / 姿态 / 表情** | 同脸、同比例、同胸口日轮；只改衣服与动作 |
| **真插画资产** | 头像用烘焙 PNG，不靠 SwiftUI 圆盘拼身体 |
| **全产品复用** | 聊天头像 → 分身 → 空态/加载 → Icon 简化版 → 贴纸 |

对照：
- **Muse Jolly**：同一角色 6 态整姿（待机 / 连接 / 干活敲键盘 / 创作 / 等分身 / 达成庆祝）——不是整图晃一下。
- **Poki**：3D 熊 + 衣橱；任务进度驱动动作。
- **OpenBot**：矢量/毛绒体 + 表情与状态动画。

## 角色锁定（Character Lock）

- 暖米白毛毡体 `#F7F1E8` → `#E8DFD2`
- 大头圆润 Q 版；**头顶一对软耳（禁止光头）**；短肢
- **大眼睛**：每只约占头宽 18% 的高光椭圆眼（对标 Muse Jolly / LINE），禁止豆点小眼
- **胸口小日轮 `#C45C26` 每套服装都必须露出**
- 衣橱分区对齐 Poki：装扮 / 头饰 / 服装；头像随任务态（待机/工作/等待）轻动
- 禁止尖角、禁止紫色主调、禁止换脸换种、禁止经典 SF 图标冒充角色

角色表：[`yiriban/character-sheet.jpg`](./yiriban/character-sheet.jpg)

## 一期换装目录（App 预设）

| Preset id | 显示名 | Asset | 文件 |
| --- | --- | --- | --- |
| `yiriban` | 一日伴 · 日常 | `YiribanDefault` | `outfit-default.jpg` |
| `yiriban-work` | 一日伴 · 工作 | `YiribanWork` | `outfit-work.jpg` |
| `yiriban-focus` | 一日伴 · 专注 | `YiribanFocus` | `outfit-focus.jpg` |
| `yiriban-travel` | 一日伴 · 出行 | `YiribanTravel` | `outfit-travel.jpg` |
| `yiriban-sleep` | 一日伴 · 休息 | `YiribanSleep` | `outfit-sleep.jpg` |

默认：`yiriban`。旧 `blob-*` / `cat-*` 等 id 解析时迁到日常装。

## 用途阶梯

1. 聊天 / 分身头像（一期已接资产）  
2. 空态 / 加载（二期：用角色表姿态）  
3. ~~App Icon 简化版（二期：日轮 + 天天剪影，不塞五官）~~ —— 2026-12-01 定版作废：App 图标为蓝色几何环标（见 `BRAND.md`「品牌标记与 App 图标」），一日伴不作 App 图标  
4. 通知贴纸（二期：表情包）

## 导出尺寸

| 用途 | 边长 |
| --- | --- |
| 主稿 | 1024 |
| 头像 | 180–512 |
| 小标 | 60 |
