import OneDayCore
import XCTest
@testable import OneDayApp

/// 点子回写标记三分验核钉测（2026-12-02，用户真机
/// 截图实报）：详情页亮「已建成，但点子的『已落地』
/// 标记回写后没确认上，请刷新核对。」——查实三断
/// 点：①taskId 不在 ideas/INBOX.md 格式里（render
/// 不写、parse 不读），「已转」回读恒判没确认上；
/// ②回读只有一拍且读失败被 try? 吞掉拿内存旧值
/// 验，「读不到／读到旧值」与「真没落地」混成一
/// 个提示（实证：服务端文件里标记已落、提示仍
/// 亮）；③提示亮后刷新从不对账，数据自愈了警告
/// 还永久挂着。本套钉住：格式单源往返、三分判定
/// （确认／没落地重写一次／判不出挂待核账）、待
/// 核账下轮刷新自愈、落盘快照不得作回读判据
@MainActor
final class IdeaMarkerReadbackTests: XCTestCase {

    private func makeAppState() -> AppState {
        AppState(client: DemoHermesClient(), demoMode: .connected)
    }

    private func tempSnapshotURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "oneday-ideamark-\(UUID().uuidString).json"
            )
    }

    private func makeIdea(
        id: String = "idea-mark-1",
        status: IdeaStatus = .pending,
        taskId: String? = nil
    ) -> BridgeIdea {
        BridgeIdea(
            id: id, title: "把出包证据收成发布卡",
            detail: "固化版本与校验值", goalId: nil,
            createdAt: 1_700_000_000, status: status,
            taskId: taskId, category: "career", kind: .routine
        )
    }

    private func waitForCondition(
        _ condition: () -> Bool
    ) async -> Bool {
        for _ in 0..<150 {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return condition()
    }

    // MARK: - 格式单源（render 写／parse 读同一份格式）

    /// 理由（2026-12-02）：taskId 此前不在行格式
    /// 里——render 不写、parse 不读，转任务回读拿
    /// 到的 taskId 恒为 nil。钉死满配往返：状态靠
    /// 分节、taskId 靠「任务：」键段，写读同源
    func testTaskIDSurvivesRenderParseRoundTrip() {
        let idea = makeIdea(status: .adopted, taskId: "task-123")
        let rendered = NativeWorkspaceBridgeClient
            .renderIdeasMarkdown([idea])
        XCTAssertTrue(rendered.contains("任务：task-123"))
        let parsed = NativeWorkspaceBridgeClient
            .parseIdeasMarkdown(rendered)
        let after = parsed.first { $0.id == idea.id }
        XCTAssertEqual(after?.status, .adopted)
        XCTAssertEqual(after?.taskId, "task-123")
        XCTAssertEqual(after?.detail, idea.detail)
    }

    /// 理由（2026-12-02）：没转任务的点子不得长出
    /// 任务键段（防标记噪声污染技能包同读的文件），
    /// parse 回 taskId 恒 nil、状态仍 pending
    func testPendingIdeaHasNoTaskSegment() {
        let idea = makeIdea()
        let rendered = NativeWorkspaceBridgeClient
            .renderIdeasMarkdown([idea])
        XCTAssertFalse(rendered.contains("任务："))
        let parsed = NativeWorkspaceBridgeClient
            .parseIdeasMarkdown(rendered)
        let after = parsed.first { $0.id == idea.id }
        XCTAssertEqual(after?.status, .pending)
        XCTAssertNil(after?.taskId)
    }

    /// 理由（2026-12-02）：外来行（技能包按 v2 格
    /// 式手写）的任务键段要被提取、且不许漏进说明
    /// 文本冒充正文
    func testParseExtractsTaskSegmentWithoutPollutingDetail() {
        let content = """
        # 灵感收集箱（ideas/INBOX.md）

        ## 待评估灵感
        - [2026-12-01] #career 标题甲 ｜ 说明乙 ｜ 任务：task-xyz <!-- id:idea-h1 -->
        """
        let parsed = NativeWorkspaceBridgeClient
            .parseIdeasMarkdown(content)
        let idea = parsed.first { $0.id == "idea-h1" }
        XCTAssertEqual(idea?.taskId, "task-xyz")
        XCTAssertEqual(idea?.detail, "说明乙")
    }

    /// 理由（2026-12-02）：状态往返靠规范分节（结
    /// 算段的 adopted 判据就建立在这条往返上），钉
    /// 死防格式漂移把已落地的点子读回 pending
    func testAdoptedStatusRoundTripsViaCanonicalSection() {
        let idea = makeIdea(status: .adopted)
        let rendered = NativeWorkspaceBridgeClient
            .renderIdeasMarkdown([idea])
        XCTAssertTrue(rendered.contains("## 已转为调研或目标"))
        let parsed = NativeWorkspaceBridgeClient
            .parseIdeasMarkdown(rendered)
        XCTAssertEqual(
            parsed.first { $0.id == idea.id }?.status, .adopted
        )
    }

    /// 理由（2026-12-02）：技能包手写的异名节头
    /// （如「已采纳」）仍按子串启发判状态——单源
    /// 化只许收紧自家写口，不许把外来文件读瞎
    func testForeignSectionHeadersStillClassify() {
        let content = """
        # 灵感收集箱（ideas/INBOX.md）

        ## 已采纳
        - [2026-12-01] #career 标题甲 ｜ 说明乙 <!-- id:idea-h2 -->
        """
        let parsed = NativeWorkspaceBridgeClient
            .parseIdeasMarkdown(content)
        XCTAssertEqual(
            parsed.first { $0.id == "idea-h2" }?.status, .adopted
        )
    }

    // MARK: - 判据语义

    /// 理由（2026-12-02）：三分验核的判据单点——
    /// adopted 只认状态、task 只认 taskId 逐字相
    /// 等，错一位即没落地（防拿「已采纳」冒充「已
    /// 转」蒙混过关）
    func testMarkerExpectationSemantics() {
        let pending = makeIdea()
        let adopted = makeIdea(status: .adopted)
        let converted = makeIdea(
            status: .adopted, taskId: "task-9"
        )
        XCTAssertFalse(
            IdeasStore.MarkerExpectation.adopted.isMet(by: pending)
        )
        XCTAssertTrue(
            IdeasStore.MarkerExpectation.adopted.isMet(by: adopted)
        )
        XCTAssertTrue(
            IdeasStore.MarkerExpectation
                .task("task-9").isMet(by: converted)
        )
        XCTAssertFalse(
            IdeasStore.MarkerExpectation
                .task("task-9").isMet(by: adopted)
        )
        XCTAssertFalse(
            IdeasStore.MarkerExpectation
                .task("task-8").isMet(by: converted)
        )
    }

    // MARK: - 三分判定（经 markAdoptedForRoutine 入口）

    /// 理由（2026-12-02）：回读一拍命中＝静默成
    /// 功——不亮提示、不挂账、不多写一次（patch
    /// 恰好一次）
    func testAdoptedConfirmedOnFirstReadback() async {
        let script = BridgeScript()
        let idea = makeIdea()
        script.ideasList = [idea]
        let store = IdeasStore(
            client: ScriptedBridgeClient(script: script),
            snapshotFileURL: tempSnapshotURL()
        )
        store.installLoadedIdeas([idea])

        await store.markAdoptedForRoutine(
            appState: makeAppState(), idea: idea,
            routineConfirmed: true
        )

        XCTAssertNil(store.notes[idea.id])
        XCTAssertTrue(store.pendingMarkers.isEmpty)
        XCTAssertEqual(script.patchIdeaCount, 1)
        XCTAssertEqual(store.ideas.first?.status, .adopted)
    }

    /// 理由（2026-12-02）：写可见性延迟一拍（回读
    /// 先读到旧文件）判 absent——按原回写体幂等重
    /// 写恰好一次再验即愈，不许亮假提示
    func testReadbackLagSelfHealsViaOneRewrite() async {
        let script = BridgeScript()
        let idea = makeIdea()
        script.ideasList = [idea]
        script.ideasStaleList = [idea]
        script.ideasStaleReads = 1
        let store = IdeasStore(
            client: ScriptedBridgeClient(script: script),
            snapshotFileURL: tempSnapshotURL()
        )
        store.installLoadedIdeas([idea])

        await store.markAdoptedForRoutine(
            appState: makeAppState(), idea: idea,
            routineConfirmed: true
        )

        XCTAssertNil(store.notes[idea.id])
        XCTAssertTrue(store.pendingMarkers.isEmpty)
        XCTAssertEqual(script.patchIdeaCount, 2)
        XCTAssertEqual(store.ideas.first?.status, .adopted)
    }

    /// 理由（2026-12-02）：重写后回读仍是旧值＝确
    /// 认没落地——这才落提示，且文案是「待同步」
    /// 口径、不是旧「没确认上」；重写不多于一次
    func testStillAbsentAfterRewriteShowsSyncPendingNote() async {
        let script = BridgeScript()
        let idea = makeIdea()
        script.ideasList = [idea]
        script.ideasStaleList = [idea]
        script.ideasStaleReads = 10
        let store = IdeasStore(
            client: ScriptedBridgeClient(script: script),
            snapshotFileURL: tempSnapshotURL()
        )
        store.installLoadedIdeas([idea])

        await store.markAdoptedForRoutine(
            appState: makeAppState(), idea: idea,
            routineConfirmed: true
        )

        XCTAssertEqual(
            store.notes[idea.id],
            L10n.string(
                "已建成，点子的「已落地」标记待同步，稍后刷新会自动对齐。"
            )
        )
        XCTAssertEqual(script.patchIdeaCount, 2)
        XCTAssertTrue(store.pendingMarkers.isEmpty)
    }

    /// 理由（2026-12-02）：回读读失败＝判不出——
    /// 挂待核账、不亮任何提示（截图实证的惊吓文
    /// 案正是把读不到当没落地）；下轮成功刷新见
    /// 标记已落→静默销账，全程零提示
    func testReadbackFailureHangsPendingThenHealsSilently() async {
        let script = BridgeScript()
        let idea = makeIdea()
        script.ideasList = [idea]
        script.ideasError = .failed("断网")
        let store = IdeasStore(
            client: ScriptedBridgeClient(script: script),
            snapshotFileURL: tempSnapshotURL()
        )
        store.installLoadedIdeas([idea])
        let appState = makeAppState()

        await store.markAdoptedForRoutine(
            appState: appState, idea: idea,
            routineConfirmed: true
        )

        XCTAssertNil(store.notes[idea.id])
        XCTAssertNotNil(store.pendingMarkers[idea.id])
        XCTAssertEqual(
            store.pendingMarkers[idea.id]?.rewriteAttempted,
            false
        )
        XCTAssertEqual(script.patchIdeaCount, 1)

        script.ideasError = nil
        await store.load(appState: appState)

        XCTAssertTrue(store.pendingMarkers.isEmpty)
        XCTAssertNil(store.notes[idea.id])
        XCTAssertEqual(store.ideas.first?.status, .adopted)
    }

    /// 理由（2026-12-02）：落盘快照／内存旧值不得
    /// 作回读判据——内存里是写前 pending、桥端权
    /// 威名单已 adopted，验核必须以桥端为准一拍
    /// 确认（patch 恰好一次；拿旧值判会多走一次
    /// 重写或误亮提示）
    func testSnapshotIsNotReadbackSource() async {
        let url = tempSnapshotURL()
        let idea = makeIdea()

        let scriptA = BridgeScript()
        scriptA.ideasList = [idea]
        let storeA = IdeasStore(
            client: ScriptedBridgeClient(script: scriptA),
            snapshotFileURL: url
        )
        await storeA.load(appState: makeAppState())
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: url.path),
            "前置：快照已落盘（内容为写前 pending）"
        )

        let adopted = makeIdea(status: .adopted)
        let scriptB = BridgeScript()
        scriptB.ideasList = [adopted]
        let storeB = IdeasStore(
            client: ScriptedBridgeClient(script: scriptB),
            snapshotFileURL: url
        )
        storeB.installLoadedIdeas([idea])

        await storeB.markAdoptedForRoutine(
            appState: makeAppState(), idea: idea,
            routineConfirmed: true
        )

        XCTAssertEqual(scriptB.patchIdeaCount, 1)
        XCTAssertNil(storeB.notes[idea.id])
        XCTAssertTrue(storeB.pendingMarkers.isEmpty)
        XCTAssertEqual(storeB.ideas.first?.status, .adopted)
    }

    // MARK: - 待核账对账（下轮刷新自愈）

    /// 理由（2026-12-02）：挂账后服务端文件里标
    /// 记其实没落（写丢了）——下轮刷新对账要按原
    /// 回写体后台幂等重写一次并验，成了静默销账
    func testPendingReconcileRewritesOnceAndHeals() async {
        let script = BridgeScript()
        let idea = makeIdea()
        script.ideasList = [idea]
        script.ideasError = .failed("断网")
        let store = IdeasStore(
            client: ScriptedBridgeClient(script: script),
            snapshotFileURL: tempSnapshotURL()
        )
        store.installLoadedIdeas([idea])
        let appState = makeAppState()

        await store.markAdoptedForRoutine(
            appState: appState, idea: idea,
            routineConfirmed: true
        )
        XCTAssertNotNil(store.pendingMarkers[idea.id])

        // 服务端其实没落：名单回到写前状态、网络恢复
        script.ideasError = nil
        script.ideasList = [idea]
        await store.load(appState: appState)

        let healed = await waitForCondition {
            store.pendingMarkers.isEmpty
        }
        XCTAssertTrue(healed, "对账重写后应销账")
        XCTAssertNil(store.notes[idea.id])
        XCTAssertEqual(script.patchIdeaCount, 2)
        XCTAssertEqual(store.ideas.first?.status, .adopted)
    }

    /// 理由（2026-12-02）：挂账对账重写后回读仍没
    /// 落＝最终失败——这才亮「待同步」提示并销
    /// 账，不许无限挂账、也不许重复重写
    func testPendingReconcileStillAbsentShowsSyncPendingNote() async {
        let script = BridgeScript()
        let idea = makeIdea()
        script.ideasList = [idea]
        script.ideasError = .failed("断网")
        let store = IdeasStore(
            client: ScriptedBridgeClient(script: script),
            snapshotFileURL: tempSnapshotURL()
        )
        store.installLoadedIdeas([idea])
        let appState = makeAppState()

        await store.markAdoptedForRoutine(
            appState: appState, idea: idea,
            routineConfirmed: true
        )
        XCTAssertNotNil(store.pendingMarkers[idea.id])

        script.ideasError = nil
        script.ideasList = [idea]
        script.ideasStaleList = [idea]
        script.ideasStaleReads = 10
        await store.load(appState: appState)

        let noted = await waitForCondition {
            store.notes[idea.id] != nil
        }
        XCTAssertTrue(noted, "对账仍没落应落最终提示")
        XCTAssertEqual(
            store.notes[idea.id],
            L10n.string(
                "已建成，点子的「已落地」标记待同步，稍后刷新会自动对齐。"
            )
        )
        XCTAssertTrue(store.pendingMarkers.isEmpty)
        XCTAssertEqual(script.patchIdeaCount, 2)
    }
}
