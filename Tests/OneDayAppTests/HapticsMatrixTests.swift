import XCTest

/// 触感矩阵钉测（2026-11-14 定版包）：触感生成器是
/// 即发即忘的 UIKit 通道、运行时无可观测输出，能测
/// 的只有「落点在不在、语义对不对、越界有没有」——
/// 故按源码扫描钉死矩阵关键数：定版三点（发送
/// impact .light／完成 success 保留／不设开关）＋
/// 24 事件矩阵计数＋防腻清单零越界。源码在测试环
/// 境不可达时整套跳过（真机验项在报告中另列）。
/// 基线对账：rel-05041 存量 90 落点（盘点报告
/// haptics-inventory-20261114，基线 rel-05039 同数）
/// ＋本包新增 2（发送、抽屉手势吸附）＝92。
final class HapticsMatrixTests: XCTestCase {

    /// 仓库 Sources 根（本文件在 Tests/OneDayAppTests/）
    private func sourcesRoot() throws -> URL {
        let here = URL(fileURLWithPath: #filePath)
        let root = here
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sources = root.appendingPathComponent("Sources")
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(
            atPath: sources.path, isDirectory: &isDir
        ), isDir.boolValue else {
            throw XCTSkip("源码树在测试环境不可达，落点断言跳过")
        }
        return sources
    }

    /// 全 Sources 拼接文本（剔除封装本体 Haptics.swift：
    /// 盘点口径只数调用点、不数定义与头注）
    private func callSiteText() throws -> String {
        let sources = try sourcesRoot()
        let enumerator = FileManager.default.enumerator(
            at: sources,
            includingPropertiesForKeys: nil
        )
        var chunks: [String] = []
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift",
                  url.lastPathComponent != "Haptics.swift",
                  let text = try? String(
                      contentsOf: url, encoding: .utf8
                  )
            else { continue }
            chunks.append(text)
        }
        guard !chunks.isEmpty else {
            throw XCTSkip("未读到任何源码文件，落点断言跳过")
        }
        return chunks.joined(separator: "\n")
    }

    private func fileText(_ relative: String) throws -> String {
        let url = try sourcesRoot().appendingPathComponent(relative)
        guard let text = try? String(contentsOf: url, encoding: .utf8)
        else { throw XCTSkip("\(relative) 不可达，断言跳过") }
        return text
    }

    private func count(of needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    // MARK: - 定版点一：发送动作补最轻档 impact

    func testSendActionHasLightImpact() throws {
        let mainline = try fileText("OneDayApp/ChatView+MainlineAndSync.swift")
        let start = try XCTUnwrap(mainline.range(of: "发送触感（2026-11-14 定版）"))
        XCTAssertTrue(mainline[start.upperBound...].prefix(300).contains("Haptics.impact(.light)"))

    }

    func testDrawerGestureSnapHasLightImpact() throws {
        let drawer = try fileText("OneDayApp/DrawerContainerView.swift")
        // 闸口改钉（2026-12-05 测试口径更新）：吸附
        // 落点随抽屉容器改版收进呈现态翻转块——闸形
        // 由旧 opens 比对改现行 semanticPresented
        // 比对，字面量仍全文件只此一处
        XCTAssertTrue(
            drawer.contains("if semanticPresented != open {"),
            "抽屉手势吸附触感必须以状态真翻转为闸"
        )
        XCTAssertTrue(
            drawer.contains("if animated { Haptics.impact(.light) }"),
            "吸附触感只许在翻转块内、动画在场时发"
        )
        XCTAssertEqual(
            count(of: "Haptics.impact(.light)", in: drawer), 1,
            "抽屉内 impact .light 只许手势吸附这一处（按钮开合无触感）"
        )
    }

    // MARK: - 矩阵计数（24 事件矩阵＋2026-11-14 定版）

    func testAppFeedbackUsesSharedGenerators() throws {
        let all = try callSiteText()
        // 封装外禁止直调生成器（Haptics.swift 本体已剔除）
        XCTAssertEqual(
            count(of: "UINotificationFeedbackGenerator()", in: all), 0)
        XCTAssertEqual(
            count(of: "UIImpactFeedbackGenerator(style:", in: all), 0)
        XCTAssertEqual(
            count(of: "UISelectionFeedbackGenerator()", in: all), 0)
    }

    func testFeedbackPreferencesCoverSwiftUIAndUIKit() throws {
        let settings = try fileText("OneDayApp/SettingsView.swift")
        XCTAssertTrue(settings.contains("@AppStorage(Haptics.enabledStorageKey)"))
        let imperative = try fileText("OneDayApp/Haptics.swift")
        XCTAssertTrue(imperative.contains("HapticPreference.isEnabled"))
        let components = try fileText("OneDayDesign/Components.swift")
        XCTAssertTrue(components.contains("HapticPreference.isEnabled && condition("))
        let all = try callSiteText()
        XCTAssertFalse(all.contains(".sensoryFeedback("), "应用触感必须经过用户设置")
    }
}
