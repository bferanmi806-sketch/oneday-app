import Foundation
import OneDayCore
import XCTest

@testable import OneDayApp

/// 身份写穿待推接通钉测（2026-12-02，审计
/// oneday-receipt-reconcile-audit-20261202.md 8a）：
/// 改名/换头像的后台写穿失败旧口径纯静默且不置待
/// 推标记，下个刷新触发点以服务端旧值整份盖回本
/// 机新值——「改名当时成功、稍后悄悄变回去」。本
/// 组钉住修复的两半：①Store 置位/清标的落盘行为
/// （置位跨进程不丢、清标真清）；②三个写口失败路
/// 径的接线（置位＋诊断留痕）与刷新消费方（adopt/
/// AgentAvatarSync 先推后读）不被回退删掉。写链本
/// 体需真服务端，端到端不在本组射程，故以结构钉
/// 把守接线、以行为测把守标记语义。
@MainActor
final class IdentityPushPendingTests: XCTestCase {

    private let touchedDefaultsKeys = [
        "identity.nameCache", "identity.avatarCache",
        "identity.namePushPending", "identity.avatarPushPending",
    ]

    override func setUp() {
        super.setUp()
        clearIdentityDefaults()
    }

    override func tearDown() {
        clearIdentityDefaults()
        super.tearDown()
    }

    private func clearIdentityDefaults() {
        let defaults = UserDefaults.standard
        for key in touchedDefaultsKeys {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: - 行为测：置位落盘、跨重建不丢

    /// 写穿失败→置位：标记必须落盘且新开一个
    /// Store（模拟进程重启）仍读得到，本机名不丢
    func testNamePendingMarkPersistsAcrossStoreRecreation() {
        let store = AgentProfileStore()
        store.applyName("新名", serverUpdatedAt: nil)
        XCTAssertFalse(store.namePushPending)
        store.markNamePushPending()
        XCTAssertTrue(store.namePushPending)
        XCTAssertTrue(
            UserDefaults.standard.bool(
                forKey: "identity.namePushPending"
            )
        )
        let recreated = AgentProfileStore()
        XCTAssertTrue(recreated.namePushPending)
        XCTAssertEqual(recreated.cachedName, "新名")
    }

    /// 头像同形：置位落盘、跨重建不丢、选择不丢
    func testAvatarPendingMarkPersistsAcrossStoreRecreation() {
        let store = AgentProfileStore()
        store.applyAvatarFromSync(
            cache: IdentityAvatarCache(
                selection: .preset(id: AgentAvatarPreset.defaultID),
                itemID: nil, serverUpdatedAt: nil, cachedAt: Date()
            ),
            imageData: nil
        )
        XCTAssertFalse(store.avatarPushPending)
        store.markAvatarPushPending()
        XCTAssertTrue(store.avatarPushPending)
        XCTAssertTrue(
            UserDefaults.standard.bool(
                forKey: "identity.avatarPushPending"
            )
        )
        let recreated = AgentProfileStore()
        XCTAssertTrue(recreated.avatarPushPending)
        XCTAssertEqual(
            recreated.currentAvatarSelection,
            .preset(id: AgentAvatarPreset.defaultID)
        )
    }

    // MARK: - 行为测：重推成功→清标

    /// 清标必须真落盘：重建 Store 后不得诈尸复活
    /// （否则每次刷新都白推一轮）
    func testNamePushedClearsPendingPersistently() {
        let store = AgentProfileStore()
        store.applyName("新名", serverUpdatedAt: nil)
        store.markNamePushPending()
        store.markNamePushed()
        XCTAssertFalse(store.namePushPending)
        XCTAssertFalse(
            UserDefaults.standard.bool(
                forKey: "identity.namePushPending"
            )
        )
        let recreated = AgentProfileStore()
        XCTAssertFalse(recreated.namePushPending)
    }

    func testAvatarPushedClearsPendingPersistently() {
        let store = AgentProfileStore()
        store.applyAvatarFromSync(
            cache: IdentityAvatarCache(
                selection: .preset(id: AgentAvatarPreset.defaultID),
                itemID: nil, serverUpdatedAt: nil, cachedAt: Date()
            ),
            imageData: nil
        )
        store.markAvatarPushPending()
        store.markAvatarPushed()
        XCTAssertFalse(store.avatarPushPending)
        XCTAssertFalse(
            UserDefaults.standard.bool(
                forKey: "identity.avatarPushPending"
            )
        )
        let recreated = AgentProfileStore()
        XCTAssertFalse(recreated.avatarPushPending)
    }

    /// 置位/清标幂等：重复置位不叠加、未置位清标
    /// 是无操作（刷新链高频调用，不得因此翻转状态）
    func testPendingMarksAreIdempotent() {
        let store = AgentProfileStore()
        store.markNamePushed()
        store.markAvatarPushed()
        XCTAssertFalse(store.namePushPending)
        XCTAssertFalse(store.avatarPushPending)
        store.markNamePushPending()
        store.markNamePushPending()
        store.markAvatarPushPending()
        store.markAvatarPushPending()
        XCTAssertTrue(store.namePushPending)
        XCTAssertTrue(store.avatarPushPending)
    }

    // MARK: - 结构钉：三个写口的失败接线

    private func repoRoot() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func source(_ relative: String) throws -> String {
        try String(
            contentsOf: repoRoot()
                .appendingPathComponent(relative),
            encoding: .utf8
        )
    }

    /// 代码行视图：剔除整行注释，防 prose 提及冒充
    /// 接线（与 BridgeConvergenceStructureTests 同口径）
    private func codeLines(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { line in
                let t = line.trimmingCharacters(
                    in: .whitespaces
                )
                return !t.hasPrefix("///") && !t.hasPrefix("//")
            }
            .joined(separator: "\n")
    }

    /// 从函数签名起截到下一个同层 func 前
    private func segment(_ code: String, from marker: String) -> String {
        guard let start = code.range(of: marker) else { return "" }
        let tail = code[start.lowerBound...]
        let afterMarker = tail.index(
            tail.startIndex, offsetBy: marker.count
        )
        if let next = tail.range(
            of: "\n    func ", range: afterMarker..<tail.endIndex
        ) {
            return String(tail[..<next.lowerBound])
        }
        return String(tail)
    }

    /// 改名写口：写失败与回读未核实两路都必须置待
    /// 推＋留痕；回读核实路必须清标（防历史待推诈尸）
    func testRenameWriterMarksPendingAndTracesOnFailure() throws {
        let code = try codeLines(source(
            "Sources/OneDayApp/AppState+Identity.swift"
        ))
        let body = segment(code, from: "func renameAgent(to newName: String)")
        XCTAssertTrue(
            body.contains("markNamePushPending()"),
            "改名写穿失败未置待推标记"
        )
        XCTAssertTrue(
            body.contains("ChatDiagTrace.record"),
            "改名写穿失败未留诊断留痕"
        )
        XCTAssertTrue(
            body.contains("markNamePushed()"),
            "改名回读核实后未清待推标记"
        )
    }

    /// 换头像两口：写穿失败必须置待推＋留痕
    func testAvatarWritersMarkPendingAndTraceOnFailure() throws {
        let code = try codeLines(source(
            "Sources/OneDayApp/AppState+Identity.swift"
        ))
        let preset = segment(
            code, from: "func selectAvatarPreset(id: String)"
        )
        XCTAssertTrue(
            preset.contains("markAvatarPushPending()"),
            "换预置头像写穿失败未置待推标记"
        )
        XCTAssertTrue(
            preset.contains("ChatDiagTrace.record"),
            "换预置头像写穿失败未留诊断留痕"
        )
        let custom = segment(
            code, from: "func setCustomAvatar(imageData: Data)"
        )
        XCTAssertTrue(
            custom.contains("markAvatarPushPending()"),
            "换图片头像写穿失败未置待推标记"
        )
        XCTAssertTrue(
            custom.contains("ChatDiagTrace.record"),
            "换图片头像写穿失败未留诊断留痕"
        )
    }

    /// 刷新消费方把守：待推在身时名字走 adopt 先推
    /// 后读、头像走 AgentAvatarSync 先推后读——这两
    /// 处是「刷新不覆盖」的本体，不许回退删掉
    func testRefreshConsumersHonorPending() throws {
        let identity = try codeLines(source(
            "Sources/OneDayApp/AppState+Identity.swift"
        ))
        let adopt = segment(
            identity, from: "func adoptFetchedIdentityName"
        )
        XCTAssertTrue(adopt.contains("namePushPending"))
        XCTAssertTrue(adopt.contains("writeAgentNameDirect"))
        XCTAssertTrue(adopt.contains("markNamePushed()"))
        let sync = try codeLines(source(
            "Sources/OneDayApp/AgentAvatarSync.swift"
        ))
        XCTAssertTrue(sync.contains("avatarPushPending"))
        XCTAssertTrue(sync.contains("markAvatarPushed()"))
    }

    /// Store 置位口本体把守：两个 setter 必须写既有
    /// 待推键（与 init 回读、resetForServerSwitch 清
    /// 账同一组键，不许另起新键造成双账）
    func testStorePendingSettersWriteExistingKeys() throws {
        let store = try codeLines(source(
            "Sources/OneDayApp/AgentProfileStore.swift"
        ))
        XCTAssertTrue(store.contains("func markNamePushPending()"))
        XCTAssertTrue(store.contains("func markAvatarPushPending()"))
        let nameSetter = segment(
            store, from: "func markNamePushPending()"
        )
        XCTAssertTrue(
            nameSetter.contains("forKey: Keys.namePushPending")
        )
        let avatarSetter = segment(
            store, from: "func markAvatarPushPending()"
        )
        XCTAssertTrue(
            avatarSetter.contains("forKey: Keys.avatarPushPending")
        )
    }
}
