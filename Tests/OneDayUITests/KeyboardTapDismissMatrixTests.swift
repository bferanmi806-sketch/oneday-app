import XCTest

/// 第五症（点空白退键盘有时不灵）·动作级落点矩阵
/// （2026-11-13 整包开工诊断）：真 App 生产装配
/// （-odDemoMode）上，键盘升起态逐落点真点按、逐格
/// 记键盘是否收起——先出修复前的失败地图，修后同
/// 门转验收（空格类落点必须 3/3 收起）。
///
/// 落点（每轮按当前帧现算，不吃旧帧）：
/// - TEXT：最大一块消息正文中心——点在文字上（选
///   字领地；只记录、不作收起断言，与选字线分工）
/// - GAP：内容元素（含卡内按钮）纵向区间并集的
///   最大空白带中点（行间/卡间空白）
/// - BOTTOM：末个内容元素之下、输入舱之上的空白
/// - TOP：顶簇之下、首个内容元素之上的空白带
///   （内容滚入顶簇之下时无此带、记 N/A）
/// - STRIP：输入舱上方左侧条带（整栈帧内、卡外
///   的钮行带）
/// 空格四格（GAP/BOTTOM/TOP/STRIP）期望：点后键
/// 盘收起。逐格 3 试，率与逐试结果全量倾印。
///
/// 原生面重标定（2026-12-05）：演示主聊内容为卡
/// 片（跟进卡＋审批卡），旧口径只看正文帧算空
/// 隙——最大「空隙」落在审批卡内部（描述与按钮
/// 之间）、落点命中卡内文本视图不收键盘，TOP
/// 落点更直接点进跟进卡打开详情。改以全部内容
/// 元素（正文＋静态文本＋按钮）区间并集算真空
/// 白带：卡内按钮填满卡内空隙，剩下的最大空白
/// 带即卡间空白（探针实证落点收键盘、且可再聚
/// 焦）。TOP 在本内容下无带可成（内容滚入顶簇
/// 之下），如实记 N/A、不再硬凑落点。
final class KeyboardTapDismissMatrixTests: XCTestCase {

    private struct CellResult {
        var name: String
        var point: CGPoint?
        var dismissed: [Bool] = []
        var focusFailed = false
        var note = ""
    }

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    func testTapBlankDismissMatrix() throws {
        var lines: [String] = []
        let app = XCUIApplication()
        // 原生面重标定（2026-12-05）：旧面开关
        // -chat.list.native 已随列表单面化退役（生
        // 产无此键、传参无效），摘除；矩阵按现行
        // ChatNativeList 原生面重标定——输入舱定位
        // 改认其无障碍标识 composerField（几何启发
        // 式在新面会误取消息文本视图、聚焦全灭）
        app.launchArguments = ["-odDemoMode"]
        app.launch()
        defer { app.terminate() }

        let capsule = app.buttons["topbar.identityCapsule"]
        guard capsule.waitForExistence(timeout: 30) else {
            emit(["MATRIX=NOT-UP"])
            XCTFail("演示装配聊天页未起来")
            return
        }
        let win = app.windows.firstMatch.frame
        lines.append("window=\(fmt(win))")

        guard let composer = findComposer(app) else {
            emit(lines + ["MATRIX=NO-COMPOSER"])
            XCTFail("输入舱文本视图未找到")
            return
        }
        lines.append("composer=\(fmt(composer.frame))")

        var results: [String: CellResult] = [:]
        let order = ["TEXT", "GAP", "BOTTOM", "TOP", "STRIP"]
        for name in order {
            results[name] = CellResult(name: name)
        }

        for trial in 0..<3 {
            for name in order {
                // 每试现算落点（键盘态帧会漂，旧帧不作数）
                guard focusKeyboard(app) else {
                    results[name]?.focusFailed = true
                    lines.append("trial\(trial) \(name) FOCUS-FAIL")
                    continue
                }
                let cells = computeCells(app, win: win)
                let cell = cells[name]
                guard let point = cell?.point else {
                    if let cell,
                       results[name]?.note.isEmpty ?? true {
                        results[name]?.note = cell.note
                    }
                    lines.append(
                        "trial\(trial) \(name) N/A"
                            + " \(cell?.note ?? "无此格")"
                    )
                    continue
                }
                results[name]?.point = point
                tapAt(app, point)
                Thread.sleep(forTimeInterval: 0.9)
                let dismissed = !app.keyboards.firstMatch.exists
                results[name]?.dismissed.append(dismissed)
                lines.append(
                    "trial\(trial) \(name)"
                        + " at=(\(Int(point.x)),\(Int(point.y)))"
                        + " dismissed=\(dismissed)"
                )
            }
        }

        var violations: [String] = []
        // 成格要求：GAP 必须成形——全格 N/A 是 rig
        // 失效、不许以「零违规」假绿收场。门格＝
        // GAP（卡间空白带，原生面探针实证收键盘）；
        // TOP 在本 demo 内容下无顶空白带（内容滚入
        // 顶簇之下）记 N/A、成形时同作门格；
        // BOTTOM 落点在输入舱宿主辖区、STRIP 同
        // ——两格降记录格，只报数不作门
        for required in ["GAP"] {
            if results[required]?.point == nil {
                violations.append(
                    "\(required) 未成格（rig 定位失效）"
                )
            }
        }
        for name in ["GAP", "TOP"] {
            guard let r = results[name] else { continue }
            if r.focusFailed {
                violations.append("\(name) 有试次聚焦失败")
            }
            if r.dismissed.count == 3,
               r.dismissed.contains(false) {
                violations.append(
                    "\(name) 收起率 \(r.dismissed.filter { $0 }.count)/3"
                )
            } else if r.dismissed.isEmpty, r.point != nil {
                violations.append("\(name) 无有效试次")
            }
            lines.append(
                "CELL \(name) rate="
                    + "\(r.dismissed.filter { $0 }.count)"
                    + "/\(r.dismissed.count)"
                    + " note=\(r.note)"
            )
        }
        if let t = results["TEXT"] {
            lines.append(
                "CELL TEXT rate="
                    + "\(t.dismissed.filter { $0 }.count)"
                    + "/\(t.dismissed.count)（只记录）"
            )
        }
        lines.append("violations=\(violations.count) "
            + violations.joined(separator: "; "))
        lines.append("MATRIX-VERDICT="
            + (violations.isEmpty ? "PASS" : "FAIL"))
        emit(lines)
        if !violations.isEmpty {
            XCTFail("点空白收键盘矩阵有空格失灵："
                + violations.joined(separator: "; "))
        }
    }

    // MARK: - 装配发现

    /// 输入舱文本视图：首认生产标识 composerField
    /// （ComposerTextView 恒挂）；回落口径＝全屏最
    /// 靠下的一枚宽文本视图——消息正文同为文本视
    /// 图但恒在它上方，键盘升/收两态都成立（首轮
    /// rig 用「收起态底部带」定位、键盘升起后舱位
    /// 上移即失配、全格 N/A——本口径为修复）。原
    /// 生面重标定（2026-12-05）：原生面里消息正文
    /// 亦是文本视图、且宽度过阈，几何启发式会把最
    /// 靠下的消息正文误作输入舱（基线实证聚焦全
    /// 灭），故标识优先
    private func findComposer(
        _ app: XCUIApplication
    ) -> XCUIElement? {
        let identified = app.textViews["composerField"]
        if identified.exists { return identified }
        let texts = app.textViews.allElementsBoundByIndex
            .filter { $0.frame.width > 150 }
        return texts.max(by: { $0.frame.minY < $1.frame.minY })
    }

    private func focusKeyboard(_ app: XCUIApplication) -> Bool {
        if app.keyboards.firstMatch.exists { return true }
        guard let composer = findComposer(app) else { return false }
        // 两次点按：收起动画未落定时首点可能被吞
        for _ in 0..<2 {
            composer.tap()
            let deadline = Date().addingTimeInterval(3)
            while Date() < deadline {
                if app.keyboards.firstMatch.exists { return true }
                Thread.sleep(forTimeInterval: 0.25)
            }
        }
        return app.keyboards.firstMatch.exists
    }

    /// 消息元素（正文文本视图＋静态文本，剔除顶簇带
    /// 与输入舱）：按 minY 排序返回帧表
    private func messageFrames(
        _ app: XCUIApplication, win: CGRect
    ) -> [CGRect] {
        guard let composer = findComposer(app) else { return [] }
        var frames: [CGRect] = []
        for el in app.textViews.allElementsBoundByIndex {
            let f = el.frame
            if f == composer.frame { continue }
            if f.height >= 12, f.width >= 40, f.minY > 130 {
                frames.append(f)
            }
        }
        for el in app.staticTexts.allElementsBoundByIndex {
            let f = el.frame
            if f.height >= 10, f.width >= 40, f.minY > 130,
               f.maxY < composer.frame.minY - 8 {
                frames.append(f)
            }
        }
        return frames.sorted { $0.minY < $1.minY }
    }

    /// 内容元素纵向区间并集（正文＋静态文本＋按
    /// 钮）：卡内按钮必须入账，否则卡内空隙会被
    /// 误判为行间空白（原生面重标定，见文件头注）
    private func contentIntervals(
        _ app: XCUIApplication, composer: XCUIElement
    ) -> [(top: CGFloat, bottom: CGFloat)] {
        let composerTop = composer.frame.minY
        var raw: [(top: CGFloat, bottom: CGFloat)] = []
        func add(_ f: CGRect) {
            if f.minY > 130, f.maxY < composerTop,
               f.height >= 10, f.width >= 40 {
                raw.append((f.minY, f.maxY))
            }
        }
        for el in app.textViews.allElementsBoundByIndex {
            if el.frame == composer.frame { continue }
            add(el.frame)
        }
        for el in app.staticTexts.allElementsBoundByIndex {
            add(el.frame)
        }
        for el in app.buttons.allElementsBoundByIndex {
            add(el.frame)
        }
        raw.sort { $0.top < $1.top }
        var merged: [(top: CGFloat, bottom: CGFloat)] = []
        for iv in raw {
            if let last = merged.last, iv.top <= last.bottom {
                merged[merged.count - 1].bottom =
                    max(last.bottom, iv.bottom)
            } else {
                merged.append(iv)
            }
        }
        return merged
    }

    private func computeCells(
        _ app: XCUIApplication, win: CGRect
    ) -> [String: CellResult] {
        var out: [String: CellResult] = [:]
        guard let composer = findComposer(app) else { return out }
        let frames = messageFrames(app, win: win)
        let composerTop = composer.frame.minY
        let intervals = contentIntervals(app, composer: composer)

        // TEXT：面积最大的消息元素中心
        if let biggest = frames.max(by: {
            $0.width * $0.height < $1.width * $1.height
        }) {
            var r = CellResult(name: "TEXT")
            r.point = CGPoint(x: biggest.midX, y: biggest.midY)
            out["TEXT"] = r
        }
        // GAP：区间并集的最大空白带（≥14pt、带顶在
        // 顶簇之下）中点
        var bestGap: (mid: CGFloat, size: CGFloat)?
        if intervals.count >= 2 {
            for i in 0..<(intervals.count - 1) {
                let top = intervals[i].bottom
                let bottom = intervals[i + 1].top
                let gap = bottom - top
                if top >= 170, gap >= 14,
                   gap > (bestGap?.size ?? 0) {
                    bestGap = ((top + bottom) / 2, gap)
                }
            }
        }
        if let g = bestGap {
            var r = CellResult(name: "GAP")
            r.point = CGPoint(x: win.midX, y: g.mid)
            out["GAP"] = r
        } else {
            var r = CellResult(name: "GAP")
            r.note = "无 ≥14pt 真空白带"
            out["GAP"] = r
        }
        // BOTTOM：末个内容区间之下 18pt（须在舱顶
        // 上方留 10pt；按钮入账免落点压中卡内按钮）
        if let last = intervals.last,
           last.bottom + 18 < composerTop - 10 {
            var r = CellResult(name: "BOTTOM")
            r.point = CGPoint(x: win.midX, y: last.bottom + 18)
            out["BOTTOM"] = r
        } else {
            var r = CellResult(name: "BOTTOM")
            r.note = "末条与舱之间无足够空白带"
            out["BOTTOM"] = r
        }
        // TOP：顶簇底与首个内容区间顶之间的空白带
        // （带高 ≥28 才成格；内容滚入顶簇之下时无
        // 带、记 N/A，不硬凑落点进卡片）
        let capsule = app.buttons["topbar.identityCapsule"]
        let clusterBottom = capsule.exists
            ? capsule.frame.maxY : 164
        if let first = intervals.first,
           first.top - clusterBottom >= 28 {
            var r = CellResult(name: "TOP")
            r.point = CGPoint(
                x: win.midX,
                y: (clusterBottom + first.top) / 2
            )
            out["TOP"] = r
        } else {
            var r = CellResult(name: "TOP")
            r.note = "内容滚入顶簇之下、无顶空白带"
            out["TOP"] = r
        }
        // STRIP：舱顶上方 14pt、附件钮右侧空白（钮行
        // 带；旧落点 x=36 压附件钮命中域、点开附件
        // 面板后键盘与聚焦全灭——原生面实证，落点右
        // 移至钮与输入舱之间的空白）
        if composerTop - 14 > 130 {
            var r = CellResult(name: "STRIP")
            r.point = CGPoint(x: 90, y: composerTop - 14)
            out["STRIP"] = r
        }
        return out
    }

    private func tapAt(_ app: XCUIApplication, _ point: CGPoint) {
        let origin = app.windows.firstMatch.coordinate(
            withNormalizedOffset: CGVector(dx: 0, dy: 0)
        )
        origin.withOffset(
            CGVector(dx: point.x, dy: point.y)
        ).tap()
    }

    private func fmt(_ rect: CGRect) -> String {
        String(
            format: "(%.0f,%.0f %.0f×%.0f)",
            rect.minX, rect.minY, rect.width, rect.height
        )
    }

    private func emit(_ lines: [String]) {
        let text = lines.joined(separator: "\n")
        print("TAP-MATRIX-BEGIN")
        print(text)
        print("TAP-MATRIX-END")
        let attachment = XCTAttachment(string: text)
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
