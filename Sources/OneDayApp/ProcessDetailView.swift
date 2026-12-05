import OneDayCore
import OneDayDesign
import SwiftUI

/// 全轮时长文案（2026-12-05 思考呈现二修，照参照
/// turnDuration 构成）：<60 秒给「N 秒」，≥60 秒给
/// 「M 分 SS 秒」（秒两位补零）。摘要行与详情页头共用
enum ProcessDurationText {
    static func format(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        if total < 60 { return "\(total) 秒" }
        let rest = total % 60
        return "\(total / 60) 分 \(rest < 10 ? "0" : "")\(rest) 秒"
    }
}

/// 过程详情步（2026-12-05 思考呈现二修）：落定摘要行
/// 与直播活动行点开的详情页共用一步模型——思考步
/// （原文）与进度步（工具/留痕）两类。呈现对标大厂
/// （ChatGPT／Claude，2026-12-05 先生定版）：思考＝
/// 分段弱化文字、进度＝紧凑灰行；无项目符、无红色
/// 失败（失败以留痕文本本身呈现）
struct ProcessDetailStep: Identifiable, Equatable {
    enum Kind: Equatable {
        case thought
        case progress
    }

    let id: String
    let kind: Kind
    /// 思考原文／进度标题
    let text: String
    /// 进度副文（留痕结果文），思考步恒 nil
    let detail: String?
    /// 步骤时刻（落定交错序与全轮总时长派生用）
    let at: Date?
}

/// 过程详情页载荷：落定走步快照；直播走 token（页内
/// 直读 liveTurnStore 时间线，步随回合生长）
struct ProcessDetailPayload: Identifiable {
    let id: String
    let agentName: String
    /// 非 nil＝活态（本轮用户条目 id 串）
    let liveToken: String?
    /// 落定步快照（活态为空、页内派生）
    let steps: [ProcessDetailStep]
    /// 落定全轮总时长（秒）；活态为 nil（页头现算已用时）
    let totalSeconds: Double?
}

/// 过程详情呈现口：行内点按只够得着引用型呈现口
/// （与 liveTurnStore 同法），ChatView 持一口、行只写它
@Observable
@MainActor
final class ProcessDetailPresenter {
    var payload: ProcessDetailPayload?
}

/// 过程详情页（2026-12-05 新建；同日呈现重做，对标
/// 大厂 ChatGPT／Claude 思考展开态，先生定版）：页头
/// 只给一行摘要（落定「思考了 Xs · N 步」、活态
/// 「思考中 · N 步 · 已用时」1 秒跳动），内容整段收
/// 进浅容器降级呈现——思考原文分段、次墨、小一档字
/// 阶，进度步紧凑灰行；无项目符、无竖轨、不以正文
/// 强度平铺。咱们管线只有推理原文、无摘要生成环节：
/// 本页只做呈现降级与分段，不改内容。咱们留痕只有
/// 时间戳、无 after 字段：落定步序按时间戳派生交错，
/// 不改事件协议
struct ProcessDetailView: View {
    let payload: ProcessDetailPayload
    /// 活态时在席：步骤与已用时直读时间线
    let liveStore: ChatLiveTurnStore?

    @Environment(\.dismiss) private var dismiss

    private var isLive: Bool { payload.liveToken != nil }

    private var steps: [ProcessDetailStep] {
        guard isLive, let liveStore else { return payload.steps }
        return Self.steps(from: liveStore.timeline.parts)
    }

    private var liveStartedAt: Date? {
        guard isLive, let liveStore,
              let first = liveStore.timeline.parts.first
        else { return nil }
        return Date(timeIntervalSinceReferenceDate: first.startedAt)
    }

    /// 直播时间线 → 详情步（到达序原样：思考→thought、
    /// 工具→progress、正文不入页）
    static func steps(from parts: [LiveTurnPart]) -> [ProcessDetailStep] {
        var result: [ProcessDetailStep] = []
        for part in parts {
            let at = Date(timeIntervalSinceReferenceDate: part.startedAt)
            switch part.kind {
            case .reasoning:
                guard !part.text.isEmpty else { continue }
                result.append(ProcessDetailStep(
                    id: part.id, kind: .thought,
                    text: part.text, detail: nil, at: at
                ))
            case .tool:
                result.append(ProcessDetailStep(
                    id: part.id, kind: .progress,
                    text: part.toolTitle ?? part.toolName ?? "工具",
                    detail: (part.toolSummary?.isEmpty == false)
                        ? part.toolSummary : nil,
                    at: at
                ))
            case .text:
                continue
            }
        }
        return result
    }

    /// 导航标题只给页名：时长与步数收进页头摘要行一
    /// 处（大厂头部只给一行摘要），不在两处重复
    private var title: String {
        isLive ? "思考中" : "思考过程"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: OneDayMetrics.spacingM) {
                statusLine
                if steps.isEmpty {
                    Text(isLive ? "思考中…" : "暂无过程记录")
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkSecondary)
                } else {
                    VStack(
                        alignment: .leading,
                        spacing: OneDayMetrics.spacingM
                    ) {
                        ForEach(steps) { step in
                            ProcessDetailStepBlock(step: step)
                        }
                    }
                    .padding(OneDayMetrics.spacingM)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        Palette.fillSecondary,
                        in: RoundedRectangle(
                            cornerRadius: OneDayMetrics.radiusCard,
                            style: .continuous
                        )
                    )
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Palette.pageBG)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") { dismiss() }
            }
        }
    }

    /// 页头摘要行（大厂头部口径）：落定「思考了 Xs ·
    /// N 步」（无全轮时长只给步数）；活态绿点＋「思考
    /// 中 · N 步 · 已用时」（1 秒跳动）
    @ViewBuilder
    private var statusLine: some View {
        HStack(spacing: OneDayMetrics.spacingS) {
            if isLive {
                Circle()
                    .fill(Palette.success)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
            }
            Group {
                if isLive, let liveStartedAt {
                    TimelineView(.periodic(from: liveStartedAt, by: 1)) { context in
                        Text(
                            "思考中 · \(steps.count) 步 · 已用时 "
                                + ProcessDurationText.format(
                                    context.date.timeIntervalSince(liveStartedAt)
                                )
                        )
                    }
                } else if let totalSeconds = payload.totalSeconds {
                    Text(
                        "思考了 "
                            + ProcessDurationText.format(totalSeconds)
                            + " · \(steps.count) 步"
                    )
                } else {
                    Text("\(steps.count) 步")
                }
            }
            .font(.footnote)
            .foregroundStyle(Palette.inkSecondary)
        }
    }
}

/// 详情页一步块（大厂展开态口径）：思考步＝原文按空
/// 行分段、段距 spacingS，次墨（填充面次墨令牌）＋
/// footnote 一档降级，无项目符；进度步＝12pt Puzzle
/// 弱图标＋紧凑灰行（标题次墨、副文弱墨），失败只以
/// 副文文字呈现、不标红
private struct ProcessDetailStepBlock: View {
    let step: ProcessDetailStep

    var body: some View {
        if step.kind == .thought {
            VStack(alignment: .leading, spacing: OneDayMetrics.spacingS) {
                ForEach(
                    Array(Self.paragraphs(step.text).enumerated()),
                    id: \.offset
                ) { _, paragraph in
                    Text(paragraph)
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondaryOnFill)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else {
            HStack(alignment: .top, spacing: OneDayMetrics.spacingS) {
                Image(systemName: "puzzlepiece")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.inkMuted)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(step.text)
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondaryOnFill)
                    if let detail = step.detail, !detail.isEmpty {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(Palette.inkMuted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    /// 推理原文按空行分段：连续空行收成一段界、段首
    /// 尾空白裁掉、段内单换行保留；无空行即整段一块。
    /// 只分段不改字——内容摘要化不在呈现层
    static func paragraphs(_ text: String) -> [String] {
        text.components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

/// 落定过程摘要行（2026-12-05 二修）：脑图标 14pt＋
/// 时长＋步数＋chevron，点按开过程详情页——主流不
/// 再内联展开（照参照 chat-turn-steps-row 构成）
struct ProcessSummaryRowView: View {
    let label: String
    let meta: String?
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: OneDayMetrics.spacingS) {
                Image(systemName: "brain")
                    .font(.system(size: 14))
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
                Text(label)
                    .font(.subheadline)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                if let meta {
                    Text(meta)
                        .font(.subheadline)
                        .foregroundStyle(Palette.inkMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.inkMuted)
                    .accessibilityHidden(true)
            }
            .padding(.leading, OneDayMetrics.bubblePaddingH)
            .frame(minHeight: OneDayMetrics.minTapTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.odPressable)
        .accessibilityLabel("过程摘要：\(label)\(meta.map { "，\($0)" } ?? "")")
        .accessibilityHint("打开过程详情")
    }
}

/// 直播活动行本体（2026-12-05 二修）：尾部活态的唯
/// 一出口。文案派生（derive）——正文在流「正在回
/// 复…」／最新思考原文（折叠空白、两行截断）／
/// 相位词；回复·思考态走微光、等待
/// 相位（发送/同步/发件箱）平文（照参照 shimmer 门
/// 控）。行内直读 liveTurnStore：思考原文逐字增长只
/// 重绘本行、不惊动列表（行高在行构建拍按结构快照
/// 定档，见 ChatView.livePlaceholderRow）
struct LiveActivityRowView: View {
    /// 文案派生结果（行构建拍定行高、行内定文案共用）
    enum Label: Equatable {
        case replying
        case reasoning(String)
        case phase

        /// 行修订标签（模式切换即换修订、驱动行高更新）
        var revisionTag: String {
            switch self {
            case .replying: return "replying"
            case .reasoning: return "reasoning"
            case .phase: return "phase"
            }
        }
    }

    let store: ChatLiveTurnStore
    /// 相位词（agentActivity 派生、行构建拍快照）：思
    /// 考相位为「思考中…」，其余为发送/同步/发件箱文案
    let phaseLabel: String
    /// 相位词是否走微光（思考相位 true；等待相位 false）
    let phaseShimmers: Bool
    /// 点按开活态详情页（无过程段时行内自关）
    let onOpen: (() -> Void)?

    /// 文案派生（规格三级，照参照 activitySpec 口
    /// 径）：正文在流先行；否则取**最新一条**思考段
    /// 原文（自尾向前找，空白折叠成单空格，与参照
    /// replace(/\s+/g) 同口径）；再否则归相位词。
    /// 工具步不单独成文案——参照三级无工具档，工具
    /// 在跑而有旧思考原文时仍显思考原文（接棒修
    /// 正：前棒以末段为工具时改显工具类名，偏离规
    /// 格三级，已按规格收回）
    static func derive(
        parts: [LiveTurnPart], publishedTextEmpty: Bool
    ) -> Label {
        if !publishedTextEmpty { return .replying }
        for part in parts.reversed() where part.kind == .reasoning {
            let collapsed = part.text
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: " ")
            if !collapsed.isEmpty { return .reasoning(collapsed) }
        }
        return .phase
    }

    private var hasProcess: Bool {
        store.timeline.parts.contains { $0.kind != .text }
    }

    var body: some View {
        let label = Self.derive(
            parts: store.timeline.parts,
            publishedTextEmpty: store.publishedText.isEmpty
        )
        Group {
            if let onOpen, hasProcess {
                Button(action: onOpen) { content(label) }
                    .buttonStyle(.plain)
            } else {
                content(label)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func content(_ label: Label) -> some View {
        HStack(spacing: OneDayMetrics.spacingS) {
            Group {
                switch label {
                case .replying:
                    LiveShimmerText(
                        text: "正在回复…", bandColor: Palette.inkMuted
                    )
                case .reasoning(let text):
                    LiveShimmerText(
                        text: text, bandColor: Palette.inkMuted,
                        lineLimit: 2
                    )
                case .phase:
                    if phaseShimmers {
                        LiveShimmerText(
                            text: phaseLabel, bandColor: Palette.inkMuted
                        )
                    } else {
                        Text(phaseLabel)
                    }
                }
            }
            .font(.subheadline)
            .foregroundStyle(Palette.inkSecondary)
            Spacer(minLength: 0)
        }
        .padding(.leading, OneDayMetrics.bubblePaddingH)
        .frame(minHeight: OneDayMetrics.minTapTarget)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
