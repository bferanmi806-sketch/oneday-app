# 点子页侧滑回弹手感核查（2026-12-06）

口径：先生给过的参数原件是 `~/workspace/swipe-actions-20261206/PARAMS.md`
（Stringers E18，ref.swift＋ref.mp4 同目录）。本线不重新量 iOS 原生值，
只拿表逐项对实现，找走样的项。

## 一、逐项对照（给定值 vs 点子行实际走的值）

| 表项 | 给定值（PARAMS.md / ref.swift） | 实际值 | 结论 |
|---|---|---|---|
| 松手弹开弹簧 | spring(0.36, 0.80) | `SpringSwipeMotion.open` 0.36/0.80（SpringSwipeRow.swift:109） | ✓ |
| 回弹关闭弹簧 | spring(0.36, 0.84) | `SpringSwipeMotion.close` 0.36/0.84（:110） | ✓ |
| 涨满提交弹簧 | spring(0.40, 0.86) | `commit` 0.40/0.86（:111） | ✓ |
| commit→执行间隔 | 0.34s | `commitToAction = 2.20 - 1.86`（:113） | ✓ |
| 松手打开阈值 | `v > 72`（固定，ref.swift dragEnd） | `openThreshold = 72`（:115）；release() 用 `min(72, open*0.6)`（:287） | 点子 pending 行：72 ✓（见第四节） |
| 橡皮筋 | 1:1 至 open、之后 ×0.5、反向 ×0.15 | `SpringSwipeGeometry.rubber`（:134）＋`rubbered()`（:267）逐式照抄 | ✓ |
| 胶囊 44/6/10/8 | pillH 44 / gap 6 / edge 10 / lead 8 | 同值（:121 一带） | ✓ |
| 归档蓝／删除橙红 | #2F6BFF / #FF5533 | `SpringSwipePalette` 同值 | ✓ |
| 拖动识别最小距离 | 6 | `lockDistance = 6`（:648） | ✓ |
| 全滑执行 | open＋80 超拉直达首个动作 | `fullSwipeOvershoot = 80`（:117），触发 `magnitude > open + 80*0.5`（:282，即橡皮筋后＋40，等价） | ✓ |
| 点子行接线 | trailing 动作＋pending 全滑 | IdeasView:545-547（`allowsFullSwipe: idea.status == .pending`） | ✓ |

## 二、317 识别器改动（d5894a27）有没有动到释放／回弹

没有。`git diff faae601e..HEAD -- Sources/OneDayApp/SpringSwipeRow.swift`
只有识别器挂载部分：识别器改挂宿主滚动视图、
`scrollView.panGestureRecognizer.require(toFail:)`、delegate 仲裁
（`shouldReceive` 辖区圈定、`shouldRecognizeSimultaneouslyWith=false`）、
`maximumNumberOfTouches = 1`、`translation(in: recognizer.view)`。
`release()`（:277）、`close()`（:297）、`panChanged`（:249）、
`panEnded`（:260）、`SpringSwipeMotion`、`rubber()` 一字未动。
`translation` 取 x 分量，换坐标系不影响数值。

## 三、pending 全滑直达「忽略」有没有干扰回弹

没有。`release()`（:277-295）先判全滑：
`allowsFullSwipe && magnitude > open + 40` 才 `tap(first)`。
全滑触发是往左拉过 open＋40（pending 生成行 274.5pt）；
回弹是往右拉、magnitude 减小，永远够不着这条分支。
点动作的 `tap()`（:309）与回弹互斥（`guard commit == 0`）。

## 四、实测几何（Swift 实测 13.5pt semibold 字宽，非估算）

| 行 | 动作 | open 止点 | 关要拉回的距离 |
|---|---|---|---|
| 参考 demo（ref.swift Geo.open） | 归档＋删除（定宽 86/78） | 188pt | 188 − 72 = **116pt** |
| 点子 pending 生成行 | 忽略 63.5＋太泛了 77.5＋删除 63.5 | **234.5pt** | 234.5 − 72 = **162.5pt** |
| 点子 pending 手记行 | 忽略＋删除 | 151pt | 79pt |
| 点子非 pending 行 | 仅删除 | 81.5pt | 81.5 − 48.9 = 32.6pt（阈值被 cap 压到 48.9） |

## 五、回弹弹簧数值验算（0.36/0.84，231pt 行程）

解析步进响应（与 ref.swift 的 analytic spring 同式，
w0 = 2π/0.36，ζ = 0.84）：0.20s 剩 14.2pt，0.30s 剩 −1.4pt
（过冲），最大过冲 1.78pt @0.33s，0.42s 彻底收敛到 <1pt。
弹簧本身按表走，收敛时间与参考 demo 同量级。

## 六、根因结论

**表上数值没有走样；317 没有动回弹路径；全滑没有干扰回弹。**
慢的感觉来自几何，不来自参数：点子 pending 生成行有 3 个动作，
open 止点 234.5pt（参考 demo 只有 2 个动作、188pt），关一次要把
行拉回 162.5pt——比参考 demo 的 116pt 长 40%。拉得不够（比如只
拉回 100pt）就停在阈值 72 之上，松手即按规则弹回打开。
用户体感「半天拉不回去」，是反复拉回又弹开，不是一次回弹本身慢。
参考 demo 从没有 3 动作行，表里没有 3 动作行的口径。

唯一字面偏离表的是 `release()` 的 `min(72, open*0.6)`（:287），
参考是固定 `v > 72`。但它只在单动作窄行生效（阈值 48.9），且让
窄行更容易关；pending 行阈值仍是 72，不受影响。**本线不改它**：
改回固定 72 会让单动作行开启动作需拉 72/81.5 = 88% 行程（更难开），
且对被投诉的 pending 行零影响——改了等于没修，还添回归。

## 七、待裁决（不是表内问题，需先生定）

要缩短 pending 行关的拖拽，得立新规则（非「改回表」）：
例如关方向单独阈值，或 pending 行减动作。两种都是新决定，
本线不擅自定，等先生一句话。
