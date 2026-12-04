import OneDayCore
import OneDayDesign
import SwiftData
import SwiftUI

// MARK: - 顶栏状态、按钮簇、中枢入口与对话内查找（Batch 5 #53 从 ChatView.swift 拆离）

extension ChatView {
    /// 顶栏状态行（0.6.0 立；0.6.1 改短词；0.7.0 通道
    /// 口径修正）：词由 OneDayCore.OverviewStatusLine
    /// 对「桥快照＋Hermes 通道探活」双输入纯派生，只报
    /// 可证事实短词（联系不上／待审批 N／在线）
    var overviewStatusWord: String {
        overviewStore?.statusLine ?? "联系不上"
    }

    var overviewBadgeCount: Int {
        overviewStore?.badgeCount ?? 0
    }

    /// D9：对话内查找栏（对标 iOS Messages）
    var findBar: some View {
        HStack(spacing: OneDayMetrics.spacingS) {
            HStack(spacing: OneDayMetrics.spacingS) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .accessibilityHidden(true)

                TextField("在对话中搜索", text: $findController.query)
                    .font(.callout)
                    .foregroundStyle(Palette.ink)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .focused($findFieldFocused)
                    .onSubmit {
                        performFind()
                    }

                if !findController.trimmedQuery.isEmpty {
                    Text(
                        findController.session.matches.isEmpty
                            ? "无结果"
                            : "\(findController.session.currentIndex + 1)/\(findController.session.matches.count)"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Palette.fieldFill, in: Capsule())
                }

                if !findController.query.isEmpty {
                    Button {
                        findController.query = ""
                        findController.clearMatches()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 16))
                            .foregroundStyle(Palette.inkMuted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除搜索词")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
            .glassEffect(.regular, in: Capsule())

            HStack(spacing: 4) {
                Button {
                    navigateToPreviousMatch()
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(
                            findController.session.matches.isEmpty ? Palette.inkMuted : Palette.ink
                        )
                        .frame(width: 34, height: 34)
                        .glassEffect(.regular, in: Circle())
                }
                .disabled(findController.session.matches.isEmpty)
                .buttonStyle(.odPressable)
                .accessibilityLabel("上一条命中")

                Button {
                    navigateToNextMatch()
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(
                            findController.session.matches.isEmpty ? Palette.inkMuted : Palette.ink
                        )
                        .frame(width: 34, height: 34)
                        .glassEffect(.regular, in: Circle())
                }
                .disabled(findController.session.matches.isEmpty)
                .buttonStyle(.odPressable)
                .accessibilityLabel("下一条命中")

                Button {
                    closeFind()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 34, height: 34)
                        .glassEffect(.regular, in: Circle())
                }
                .buttonStyle(.odPressable)
                .accessibilityLabel("关闭搜索")
            }
        }
        .padding(.horizontal, OneDayMetrics.pageGutter)
        .padding(.vertical, OneDayMetrics.spacingXS)
        .transition(.move(edge: .top).combined(with: .opacity))
        .onAppear {
            findFieldFocused = true
        }
        .task(id: findController.query) {
            guard findController.isPresented else { return }
            guard findController.normalizedQuery != nil else {
                findController.clearMatches()
                return
            }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            recomputeFind()
        }
    }

    /// 与头像在同一托管视图内呈现，交互式缩放由系统导航转场驱动。
    var hubCover: some View {
        AgentHubView(
            onApprovalChanged: {
                Task { await overviewStore?.refresh(appState: appState) }
            },
            modelEntry: HubModelEntry(
                current: { currentChoice },
                onSelect: { choice in
                    selectCurrentChoice(choice)
                },
                onTap: {
                    showHub = true
                }
            )
        )
    }

    /// 开中枢（§502）
    func presentHub() {
        showHub = true
    }

    /// 顶簇本体（TopBarGuideHost），列表顶留位据此记账
    var topBarCluster: some View {
        VStack(spacing: OneDayMetrics.rowInnerGap) {
            topBand
            if findController.isPresented {
                findBar
            }
        }
    }

    /// 顶带（§449；2026-11-27 用户亲令改版）：
    /// 汉堡/查找/铃铛与居中身份区同带。
    /// 2026-11-27 改版：右侧查找/铃铛两按钮收进同一胶囊容器
    /// 左右按钮与头像顶缘由顶对齐容器直接对齐。
    /// 2026-12-05 身份胶囊撤下（先生亲裁）：头像＋名
    /// 称胶囊整体退出聊天页顶簇（身份的家保留在内
    /// 容页头/中枢），顶带只留居中会话标题＋两侧动
    /// 作钮——普通固定栏一行，簇高恒定、列表顶
    /// inset 随实测底缘恒定，不再有相位行变高与玻
    /// 璃胶囊压字。中枢 cover 的呈现锚改挂顶带本体
    /// （回告卡等 presentHub 入口不断）。
    var topBand: some View {
        ZStack(alignment: .top) {
            // 居中会话标题：纯文本单行截断，纵向与两
            // 侧按钮同高（minTapTarget），横向让开左右
            // 钮位——顶带自此只有一行
            Text(currentThread?.title ?? "")
                .font(.body.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(
                    maxWidth: .infinity,
                    minHeight: OneDayMetrics.minTapTarget,
                    alignment: .center
                )
                .padding(
                    .horizontal,
                    OneDayMetrics.pageGutter
                        + OneDayMetrics.minTapTarget
                        + OneDayMetrics.spacingS
                )
            HStack(alignment: .top, spacing: 0) {
                drawerButton
                Spacer(minLength: OneDayMetrics.spacingS)
                bellButton
                    .glassEffect(.regular, in: Circle())
            }
            // 从顶栏宿主顶部量到两侧按钮下沿（标题同高同值）。
            .onGeometryChange(for: CGFloat.self) { geometry in
                OneDayMetrics.spacingS + geometry.size.height
            } action: { _, height in
                reportTopBandHeight(height)
            }
            .padding(.horizontal, OneDayMetrics.pageGutter)
        }
        .padding(.vertical, OneDayMetrics.spacingS)
        // 中枢 cover 呈现锚（原挂身份区）：胶囊撤下后
        // 改挂顶带本体，zoom 来源缺席时系统转场自降
        // 级，呈现功能不断
        .hubCover(isPresented: $showHub, namespace: hubZoomNamespace) {
            hubCover
        }
    }

    /// 左钮：汉堡（开抽屉；有后台未读回复时右上角挂克制主题蓝点）
    var drawerButton: some View {
        Button {
            appState.router.drawerPresented = true
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(
                        size: HeaderButtonSpec.glyphPointSize,
                        weight: .regular
                    ))
                    .foregroundStyle(Palette.ink)
                    .frame(
                        width: HeaderButtonSpec.diameter,
                        height: HeaderButtonSpec.diameter
                    )
                    .glassEffect(.regular, in: Circle())
                if appState.hasUnreadSideChats {
                    Circle()
                        .fill(Palette.primary)
                        .frame(width: 8, height: 8)
                        .overlay {
                            Circle()
                                .stroke(Palette.surface, lineWidth: 1.5)
                        }
                        .offset(x: -1, y: 1)
                        .accessibilityHidden(true)
                }
            }
            .frame(
                width: OneDayMetrics.minTapTarget,
                height: OneDayMetrics.minTapTarget
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.odPressable)
        .accessibilityLabel(appState.hasUnreadSideChats ? "会话列表，有未读回复" : "会话列表")
        .accessibilityIdentifier("drawer.open")
    }

    /// 右钮：铃铛＋角标（角标＝未读通知＋待审批，总览桥聚合；2026-11-27 改版）
    var bellButton: some View {
        Button {
            showNotifications = true
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "bell")
                    .font(.system(
                        size: HeaderButtonSpec.glyphPointSize,
                        weight: .regular
                    ))
                    .foregroundStyle(Palette.ink)
                    .frame(
                        width: HeaderButtonSpec.diameter,
                        height: HeaderButtonSpec.diameter
                    )
                if overviewBadgeCount > 0 {
                    Text("\(overviewBadgeCount)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, OneDayMetrics.spacingXS)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Palette.dangerFill, in: Capsule())
                        .offset(x: 4, y: -4)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Circle())
            .frame(
                width: OneDayMetrics.minTapTarget,
                height: OneDayMetrics.minTapTarget
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.odPressable)
        .accessibilityLabel(
            overviewBadgeCount > 0
                ? "通知，\(overviewBadgeCount) 条待处理"
                : "通知"
        )
    }

    // MARK: - D9 对话内查找（§503 全件接线）

    /// 执行查找（键盘「搜索」键）
    func performFind() {
        recomputeFind()
    }

    /// 重算命中：计算委托给 Core ChatFind，状态与高亮生命周期归 findController
    func recomputeFind(allowHunt: Bool = true) {
        guard let thread = currentThread,
              let query = findController.normalizedQuery
        else {
            findController.clearMatches()
            return
        }
        let stubs = thread.sortedEntries.map { entry in
            ChatFind.EntryStub(
                id: entry.id, content: entry.content,
                isSearchable: entry.toolCard == nil
                    && entry.traceKey == nil
                    && entry.echoKey == nil
                    && entry.approvalKey == nil
            )
        }
        let found = ChatFind.matches(entries: stubs, query: query)
        guard !found.isEmpty else {
            findController.clearMatches()
            if allowHunt {
                huntFindWindow(query: query, thread: thread)
            }
            return
        }
        let anchorPosition = topVisibleEntryID.flatMap { anchorID in
            stubs.firstIndex { $0.id == anchorID }
        }
        let startIndex = ChatFind.nearestMatchIndex(
            matchPositions: found.map(\.position),
            anchorPosition: anchorPosition
        )
        var session = findController.session
        let target = session.recompute(
            matches: found.map(\.id), startIndex: startIndex
        )
        findController.session = session
        if let target {
            findController.applyTarget(target) { surfaceFocusEntry($0) }
        }
    }

    func findHighlightQuery(for entryID: UUID) -> String? {
        findController.highlightQuery(for: entryID)
    }

    func navigateToNextMatch() {
        findController.moveNext { surfaceFocusEntry($0) }
    }

    func navigateToPreviousMatch() {
        findController.movePrevious { surfaceFocusEntry($0) }
    }

    func closeFind() {
        findController.close()
    }

    func huntFindWindow(
        query: String, thread: ChatThread
    ) {
        guard let sessionID = thread.serverSessionID,
              !sessionID.isEmpty
        else { return }
        let huntKey = "\(thread.id.uuidString)|\(query)"
        guard findController.huntedKey != huntKey else { return }
        findController.huntedKey = huntKey
        let threadID = thread.id
        let token = UUID()
        findController.huntToken = token
        let folded = query.lowercased()
        Task { @MainActor in
            var entries: [SessionTimelineEntry] = []
            var cursor: Int64?
            for _ in 0..<10 {
                let afterCursor = cursor
                guard let page = try? await appState.performAdmin(
                    { client, config in
                        try await client.sessionTimeline(
                            config: config, id: sessionID,
                            afterRowID: afterCursor,
                            limit: AroundWindowHunt.timelineLimit
                        )
                    }
                ) else {
                    if entries.isEmpty { return }
                    break
                }
                entries.append(contentsOf: page.entries)
                guard currentThreadID == threadID,
                      findController.huntToken == token,
                      let next = page.nextCursor, next != cursor
                else { break }
                cursor = next
            }
            guard currentThreadID == threadID,
                  findController.huntToken == token,
                  findController.normalizedQuery == query
            else { return }
            let direct = entries.first { entry in
                entry.text?.lowercased().contains(folded) == true
            }?.rowID
            let order = AroundWindowHunt.probeOrder(
                promptRowIDs: entries.map(\.rowID),
                directRowID: direct
            )
            for rowID in order {
                guard currentThreadID == threadID,
                      findController.huntToken == token,
                      findController.normalizedQuery == query
                else { return }
                guard let page = try? await appState.performAdmin(
                    { client, config in
                        try await client.sessionMessagesAround(
                            config: config, id: sessionID,
                            rowID: rowID,
                            limit: AroundWindowHunt.pageLimit
                        )
                    }
                ) else { continue }
                guard page.messages.contains(where: { message in
                    message.content.lowercased().contains(folded)
                }) else { continue }
                insertHuntedWindow(page.messages, into: thread)
                recomputeFind(allowHunt: false)
                return
            }
        }
    }
}
