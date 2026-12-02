import XCTest

/// 外观页打开卡顿治理源码钉（2026-12-02，用户真机实报
/// 「打开外观设置页非常卡」）：查实主因不在页面行数，而在
/// 预览卡里全 App 唯一带连续动画的 Live 光球——793 行双
/// 模天体树、≥3 处 shadow 离屏、约 25 处 .animation 挂载、
/// 4 条 repeatForever（呼吸 3.4s／公转 22s／闪烁／涟漪）在
/// 转场帧内由 onAppear 一齐点火；次因是主题行＋色盘行用
/// HStack 急切建全部卡（横滑 ScrollView 内不懒建）。
/// 修法只许等价性能重构、预览长相与可调项一字不动：
/// ①预览头像走 avatarStaticFrame 静帧（休止位形与离屏烘
/// 图同帧、昼夜/配色仍随环境活变）；②横滑行改 LazyHStack
/// 首帧只建可视区。本钉守接线形态，帧率终判归真机门。
final class AppearanceOpenPerf20261202Tests: XCTestCase {

    private func source(_ relative: String) throws -> String {
        let testFile = URL(fileURLWithPath: #filePath)
        let srcURL = testFile
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(relative)
        return try String(contentsOf: srcURL, encoding: .utf8)
    }

    private func occurrences(of needle: String, in haystack: String) -> Int {
        haystack.components(separatedBy: needle).count - 1
    }

    /// 静帧环境位：默认关（全 App Live 口径不动），键定义
    /// 只此一处；外观页预览是首个、也是当前唯一置位点
    func testStaticFrameKeyDefaultsOffAndSingleOptIn() throws {
        let avatar = try source(
            "Sources/OneDayApp/BotCharacterAvatarView.swift"
        )
        XCTAssertTrue(avatar.contains("private struct AvatarStaticFrameKey"))
        XCTAssertTrue(avatar.contains("static let defaultValue = false"))
        let appearance = try source("Sources/OneDayApp/AppearanceView.swift")
        XCTAssertEqual(
            occurrences(of: ".environment(\\.avatarStaticFrame, true)", in: appearance),
            1,
            "外观页只许预览头像一处静帧置位"
        )
    }

    /// 头像三路渲染（角色／连续底板／流体光球）的启动与
    /// 重启函数都必须先过静帧闸：置位时相位恒初始值、
    /// 不许有任何一条 repeatForever 被点火
    func testAllAvatarEnginesGateOnStaticFrame() throws {
        let avatar = try source(
            "Sources/OneDayApp/BotCharacterAvatarView.swift"
        )
        // 角色 startGPUAnimation + 底板 startAnimation 各一道
        XCTAssertEqual(
            occurrences(of: "guard !avatarStaticFrame else", in: avatar), 2
        )
        // 角色 restartGPUAnimation + 底板 restartAnimation 各一道
        XCTAssertEqual(
            occurrences(of: "guard !avatarStaticFrame, !reduceMotion", in: avatar), 2
        )
        let orb = try source("Sources/OneDayApp/DynamicPresenceOrbView.swift")
        XCTAssertEqual(
            occurrences(of: "guard !avatarStaticFrame else", in: orb), 1
        )
        XCTAssertEqual(
            occurrences(of: "guard !avatarStaticFrame, !reduceMotion", in: orb), 1
        )
        // 三路都必须真读环境位（只声明不读＝闸是假的）
        XCTAssertEqual(
            occurrences(of: "@Environment(\\.avatarStaticFrame)", in: avatar), 2
        )
        XCTAssertEqual(
            occurrences(of: "@Environment(\\.avatarStaticFrame)", in: orb), 1
        )
    }

    /// 预览头像仍走单入口 AgentPresenceAvatar（跟档案换装
    /// 不变），外观页不许直连光球/角色本体另起呈现路
    func testPreviewAvatarStaysOnSingleEntry() throws {
        let appearance = try source("Sources/OneDayApp/AppearanceView.swift")
        XCTAssertEqual(
            occurrences(of: "AgentPresenceAvatar(", in: appearance), 1
        )
        XCTAssertFalse(appearance.contains("DynamicPresenceOrbView("))
        XCTAssertFalse(appearance.contains("BotCharacterAvatarView("))
    }

    /// 横滑行懒建区划：主题行与色盘行首帧只建可视区，
    /// 急切 HStack 形态不许回潮（间距字面量逐值保留）
    func testHorizontalRowsAreLazy() throws {
        let appearance = try source("Sources/OneDayApp/AppearanceView.swift")
        XCTAssertTrue(
            appearance.contains("LazyHStack(spacing: OneDayMetrics.spacingSM)")
        )
        XCTAssertTrue(appearance.contains("LazyHStack(spacing: 12)"))
        // 「HStack(」是「LazyHStack(」的子串，须以差值判急切
        // 形态零残留：同名 HStack 出现次数与 Lazy 版逐一相等
        XCTAssertEqual(
            occurrences(of: "HStack(spacing: OneDayMetrics.spacingSM)", in: appearance),
            occurrences(of: "LazyHStack(spacing: OneDayMetrics.spacingSM)", in: appearance)
        )
        XCTAssertEqual(
            occurrences(of: "HStack(spacing: 12)", in: appearance),
            occurrences(of: "LazyHStack(spacing: 12)", in: appearance)
        )
    }

    /// 红线守护：预览长相一字不动——样例文案两句与头像
    /// 尺寸 28 逐字在位（性能重构不许顺手改预览内容）
    func testPreviewContentUnchanged() throws {
        let appearance = try source("Sources/OneDayApp/AppearanceView.swift")
        XCTAssertTrue(appearance.contains("帮我看下明早去车站的高铁票"))
        XCTAssertTrue(appearance.contains("订好了，9:05 发车，提前 40 分钟到站就行。"))
        XCTAssertTrue(
            appearance.contains("AgentPresenceAvatar(diameter: 28, motion: .idle)")
        )
    }
}
