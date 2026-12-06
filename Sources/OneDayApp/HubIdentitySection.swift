import OneDayCore
import OneDayDesign
import SwiftUI

/// 枢纽页身份段：人设散文＋编辑＋SOUL/记忆双卡。
/// 页头已有大名／状态／模型／头像，段内不再重复
/// 名卡（用户标注「图二」红框即旧 headerRow）。
struct HubIdentitySection: View {
    let store: AgentHubStore
    @Environment(AppState.self) private var appState
    @State private var fields: [String: String] = [:]


    var body: some View {
        if store.identityFailed {
            ContentUnavailableView {
                Label("人设没读出来，可能是网络或服务暂时没响应", systemImage: "exclamationmark.triangle")
            } description: {
                Text("请稍后再试。")
            } actions: {
                Button("重试") {
                    Task { await store.loadIdentityIfNeeded() }
                }
                .buttonStyle(.bordered)
            }
        } else if let sections = store.soulSections {
            let presentation = SoulPresentationBuilder.build(
                from: sections, displayName: store.displayName
            )
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    NavigationLink {
                        HubMarkdownFile(path: "IDENTITY.md")
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(fields["name"] ?? store.displayName).font(.title2.bold())
                                if let intro = fields["vibe"] ?? fields["character"] ?? presentation.introParagraphs.first {
                                    Text(MemoryEntryPresentation.cleanedPlainText(intro))
                                        .font(.footnote).foregroundStyle(DesignTokens.secondaryText).lineLimit(3)
                                }
                            }
                            Spacer()
                            if let emoji = fields["emoji"] {
                                Text(emoji).font(.title3).frame(width: 44, height: 44)
                                    .background(DesignTokens.cardSurface, in: Circle())
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("hub.identityProfile")
                    .padding(.horizontal, OneDayMetrics.hubGutter)
                    .padding(.top, OneDayMetrics.spacingS)
                    if let style = fields["vibe"] ?? presentation.styleParagraphs.first {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("风格").font(.caption).foregroundStyle(DesignTokens.secondaryText)
                            Text(MemoryEntryPresentation.cleanedPlainText(style))
                                .font(.body).foregroundStyle(DesignTokens.primaryText).lineLimit(4)
                        }.padding(.horizontal, OneDayMetrics.hubGutter).padding(.top, 10)
                    }
                    editRow
                    cardsRow
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .task(id: appState.config?.baseString) {
                fields = [:]
                if let bytes = try? await appState.performAdmin({ client, config in
                    try await client.fileData(config: config, path: "IDENTITY.md")
                }), !Task.isCancelled {
                    fields = SoulSectionParser.identityFields(String(decoding: bytes, as: UTF8.self))
                }
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// 全宽编辑钮（§218：填充胶囊，系统填充色深色自适
    /// 应）：跳人设编辑面 SoulEditorView 编辑全文，保存
    /// 与确认都在那一面完成（§155 口径不变）
    private var editRow: some View {
        NavigationLink {
            SoulEditorView(store: store)
        } label: {
            HStack(spacing: OneDayMetrics.spacingXS) {
                Image(systemName: "pencil")
                Text("编辑")
            }
            // §500：编辑钮字 17 semibold → 15 semi-
            // bold（量测实测参照 ≈15 semibold）
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(DesignTokens.primaryText)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(DesignTokens.cardSurface, in: Capsule())
        }
        .buttonStyle(.odPressable)
        .padding(.horizontal, OneDayMetrics.hubGutter)
        .padding(.top, OneDayMetrics.spacingM)
        .padding(.bottom, OneDayMetrics.spacingS)
    }

    /// 双卡并列：SOUL＝核心人设全文，记忆＝长期记忆。
    /// 副题不再抄 Muse「请谨慎访问」——产品自有文案。
    private var cardsRow: some View {
        HStack(spacing: OneDayMetrics.spacingM) {
            NavigationLink {
                HubSoulDetailView(store: store)
            } label: {
                identityCard(
                    title: "人设",
                    subtitle: "核心人设",
                    date: store.soulDocument?.updatedAt,
                    glyph: "heart.fill",
                    gradient: Self.soulGradient
                )
            }
            .buttonStyle(.odPressable)

            NavigationLink {
                MemoryView()
            } label: {
                identityCard(
                    title: "记忆",
                    subtitle: "长期记忆",
                    date: nil,
                    glyph: "text.bubble.fill",
                    gradient: Self.memoryGradient
                )
            }
            .buttonStyle(.odPressable)
        }
        .padding(.horizontal, OneDayMetrics.hubGutter)
        .padding(.top, OneDayMetrics.spacingS)
        .padding(.bottom, OneDayMetrics.spacingM)
    }

    private func identityCard(
        title: String, subtitle: String, date: Date?,
        glyph: String, gradient: LinearGradient
    ) -> some View {
        VStack(alignment: .leading, spacing: OneDayMetrics.spacingXS) {
            Text(title)
                .font(.title)
                .fontWeight(.bold)
                .foregroundStyle(DesignTokens.onAccent)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(DesignTokens.onAccent.opacity(0.85))
            Spacer()
            HStack(alignment: .bottom) {
                if let date {
                    Text(Self.cardDate(date))
                        .font(.footnote)
                        .foregroundStyle(DesignTokens.onAccent.opacity(0.75))
                }
                Spacer()
                Image(systemName: glyph)
                    .font(.system(size: FrameworkIcon.identityGlyphSize, weight: .regular))
                    .foregroundStyle(DesignTokens.onAccent.opacity(0.5))
                    .accessibilityHidden(true)
            }
        }
        .padding(OneDayMetrics.spacingSM)
        .frame(maxWidth: .infinity)
        // §155（准入四问④）：最小高自适应——大字号时卡
        // 随内容长高不裁字（定高在大字号档装不下三行
        // 文本）；§222 常态高 128→150 对基准量测
        .frame(minHeight: 120)
        // §449 圆角规范核：补 .continuous——连续圆
        // 角（squircle）是 iOS 系统标准形态，Roun-
        // dedRectangle 默认 .circular 不合规范口径；
        // 半径值 23（containerCorner 梯队锚点）不动
        .background(
            ZStack {
                RoundedRectangle(
                    cornerRadius: OneDayMetrics.containerCorner,
                    style: .continuous
                )
                .fill(gradient)
                // C3（2026-12-06 对比度线）：SOUL 卡标题白
                // 字压最浅渐变端 #AB8D71 仅 3.10:1——整卡
                // 盖 0.40 黑衬底，最浅端合成 #675544：标
                // 题 7.10:1、副题 5.70:1、日期 4.82:1，
                // 深浅两档同过 4.5 文字线（记忆卡同构
                // 件，共用本函数一并收口）
                RoundedRectangle(
                    cornerRadius: OneDayMetrics.containerCorner,
                    style: .continuous
                )
                .fill(DesignTokens.scrimBlack.opacity(0.40))
            }
        )
    }

    /// 卡面日期口径（§449.8 对 Muse 参照帧采样）：
    /// MM.DD.YY（如 11.24.26）——日期是文件的更新
    /// 日期、服务端真值（SOUL＝soulDocument.
    /// updatedAt，解码键表 §449.8 补 camelCase 后
    /// 可达）；记忆卡服务端暂无文件日期字段（GET
    /// /api/memory 只给计数），date 恒 nil 省略、
    /// 待服务端补字段后接线，不编造
    private static func cardDate(_ date: Date) -> String {
        SharedFormatterPool.shared.formatCardDate(date)
    }

    /// SOUL 卡渐变（§449.8：用户 05:34 亲令与
    /// Muse 对齐，覆盖 §218 冷中性口径——本双卡
    /// 按参照帧像素采样：暖棕 #7C6B59→#AB8D71；
    /// 暗色同色系压深）
    private static let soulGradient = LinearGradient(
        colors: [
            Color(UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0x57 / 255.0, green: 0x49 / 255.0, blue: 0x3B / 255.0, alpha: 1)
                    : UIColor(red: 0x7C / 255.0, green: 0x6B / 255.0, blue: 0x59 / 255.0, alpha: 1)
            }),
            Color(UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0x77 / 255.0, green: 0x64 / 255.0, blue: 0x4C / 255.0, alpha: 1)
                    : UIColor(red: 0xAB / 255.0, green: 0x8D / 255.0, blue: 0x71 / 255.0, alpha: 1)
            }),
        ],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    /// 记忆卡渐变（§449.8：参照采样深红 #7B1C20
    /// →#962C36；暗色同色系压深）
    private static let memoryGradient = LinearGradient(
        colors: [
            Color(UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0x57 / 255.0, green: 0x12 / 255.0, blue: 0x16 / 255.0, alpha: 1)
                    : UIColor(red: 0x7B / 255.0, green: 0x1C / 255.0, blue: 0x20 / 255.0, alpha: 1)
            }),
            Color(UIColor { traits in
                traits.userInterfaceStyle == .dark
                    ? UIColor(red: 0x6E / 255.0, green: 0x1F / 255.0, blue: 0x28 / 255.0, alpha: 1)
                    : UIColor(red: 0x96 / 255.0, green: 0x2C / 255.0, blue: 0x36 / 255.0, alpha: 1)
            }),
        ],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
}

/// SOUL 全文详情（SOUL 卡点按落点，规格 #41）：只读
/// 呈现解析前的全文；编辑走身份段的编辑钮（人设编辑
/// 面 SoulEditorView）
struct HubSoulDetailView: View {
    let store: AgentHubStore

    var body: some View {
        ScrollView {
            MarkdownText(store.soulDocument?.content ?? "")
                .font(.body)
                .foregroundStyle(DesignTokens.primaryText)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(OneDayMetrics.pageGutter)
        }
        .background(DesignTokens.pageBackground)
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle("SOUL.md")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 正文按原文渲染，重载时从工作区重新读取。
struct HubMarkdownFile: View {
    let path: String
    @Environment(AppState.self) private var appState
    @State private var content: String?
    @State private var error: String?

    var body: some View {
        ScrollView {
            if let content { MarkdownText(content).frame(maxWidth: .infinity, alignment: .leading) }
            else if let error { Text(error) }
            else { ProgressView() }
        }
        .padding(.horizontal, OneDayMetrics.pageGutter)
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle(path)
        .task(id: path) { await reload() }
        .refreshable { await reload() }
    }

    private func reload() async {
        do {
            let data = try await appState.performAdmin { client, config in
                try await client.fileData(config: config, path: path)
            }
            content = String(decoding: data, as: UTF8.self)
            error = nil
        } catch { self.error = error.localizedDescription }
    }
}
