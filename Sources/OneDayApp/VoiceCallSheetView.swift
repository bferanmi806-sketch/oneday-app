import AudioToolbox
import AVFAudio
import OneDayCore
import OneDayDesign
import Speech
import SwiftUI

// MARK: - 通话音效提示音（接通 / 发送 / 挂断 / 异常，对齐豆包 / 微信语音反馈）

private enum VoiceCallEarcon {
    static func playConnected() { AudioServicesPlaySystemSound(1113) }
    static func playMessageSent() { AudioServicesPlaySystemSound(1114) }
    static func playEnded() { AudioServicesPlaySystemSound(1117) }
    static func playError() { AudioServicesPlaySystemSound(1053) }
}

// MARK: - 按句流式切分器（边生成边播报，降低首音延迟）

private enum VoiceSentenceSplitter {
    private static let terminators: Set<Character> = ["。", "！", "？", "!", "?", "\n", "；", ";"]

    static func extractCompleteSentences(from fullText: String, cursor: inout Int) -> [String] {
        guard fullText.count > cursor else { return [] }
        let startIdx = fullText.index(fullText.startIndex, offsetBy: cursor)
        let slice = fullText[startIdx...]
        var results: [String] = []
        var buffer = ""
        var consumed = 0

        for ch in slice {
            buffer.append(ch)
            consumed += 1
            if terminators.contains(ch) {
                let cleaned = cleanForSpeech(buffer)
                if cleaned.count >= 2 {
                    results.append(cleaned)
                }
                cursor += consumed
                consumed = 0
                buffer = ""
            }
        }
        return results
    }

    static func flushRemainder(from fullText: String, cursor: inout Int) -> String? {
        guard fullText.count > cursor else { return nil }
        let startIdx = fullText.index(fullText.startIndex, offsetBy: cursor)
        let rem = String(fullText[startIdx...])
        cursor = fullText.count
        let cleaned = cleanForSpeech(rem)
        return cleaned.isEmpty ? nil : cleaned
    }

    static func cleanForSpeech(_ raw: String) -> String {
        var text = raw
        text = text.replacingOccurrences(of: "```[\\s\\S]*?```", with: "代码片段已略过", options: .regularExpression)
        text = text.replacingOccurrences(of: "`([^`]+)`", with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: "\\[([^\\]]+)\\]\\([^\\)]+\\)", with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: "[#*~>_]", with: "", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - 实时通话字幕条目

private struct VoiceCallTranscriptLine: Identifiable, Equatable {
    let id = UUID()
    let isUser: Bool
    var text: String
}

// MARK: - 官方流式语音播报引擎（WS /api/audio/speak-stream 实时 PCM + 系统语音兜底）

/// 对接 Hermes 官方 `WS /api/audio/speak-stream`（`hermes_cli/web_routers/audio.py`）：
/// 1. 每轮 AI 回复仅建立 1 条 WebSocket 连接，随 LLM 流式增量推送 `{"text": delta}`；
/// 2. 服务端内置 `SentenceChunker` 自动切句并持续下发 int16 mono PCM 二进制帧；
/// 3. 客户端用 `AVAudioEngine` + `AVAudioPlayerNode` 实时无逢播放 PCM，彻底取代旧版逐句发上百次 HTTP `/api/audio/speak` 的拼装方案；
/// 4. 若服务端返回 `{"type":"fallback"}` 或 WebSocket 握手不可达，自动降级本机 `AVSpeechSynthesizer` 保底有声。
@MainActor
private final class VoiceCallSpeechQueue: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var isSpeaking = false
    @Published private(set) var currentSpokenSentence = ""
    @Published private(set) var lastAudioNotice: String?

    private let synthesizer = AVSpeechSynthesizer()
    private var pendingLocalSentences: [String] = []
    private var isLocalProcessing = false
    private weak var pendingAppState: AppState?

    // 官方 WS /api/audio/speak-stream + AVAudioEngine PCM 流式播放管线
    private var wsTask: URLSessionWebSocketTask?
    private var wsListenTask: Task<Void, Never>?
    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var pcmFloatFormat: AVAudioFormat?
    private var streamGeneration = 0
    private var streamServerEnded = false
    private var scheduledBuffers = 0
    private var completedBuffers = 0
    private var receivedAnyPCM = false
    private var accumulatedTurnText = ""
    private var turnFinished = false

    var onWillStartSpeaking: (() -> Void)?
    var onAllFinished: (() -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
        synthesizer.usesApplicationAudioSession = true
    }

    /// 开始新一轮官方流式朗读会话（每轮 AI 回复调用一次）
    func beginReplyStream(appState: AppState) {
        stopAll()
        pendingAppState = appState
        accumulatedTurnText = ""
        turnFinished = false
        streamServerEnded = false
        scheduledBuffers = 0
        completedBuffers = 0
        receivedAnyPCM = false
        lastAudioNotice = nil
        streamGeneration += 1
        let gen = streamGeneration

        guard let config = appState.config,
              let wsURL = buildSpeakStreamURL(config: config) else {
            return
        }

        wsListenTask = Task { @MainActor [weak self] in
            guard let self else { return }
            // 预热 Dashboard Cookie 会话（与 HostPTYTerminalView 同口径）
            _ = try? await appState.performAdmin { client, cfg in
                try await client.status(config: cfg)
            }
            guard !Task.isCancelled, self.streamGeneration == gen else { return }

            var request = URLRequest(url: wsURL)
            request.timeoutInterval = 30
            if let apiKey = appState.apiKey, !apiKey.isEmpty {
                request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            }
            let httpBase = config.endpoint("/api/audio/speak-stream")
            if let cookies = OneDayNetworkTransport.shared.standardSession.configuration.httpCookieStorage?.cookies(for: httpBase),
               !cookies.isEmpty {
                for (k, v) in HTTPCookie.requestHeaderFields(with: cookies) {
                    request.setValue(v, forHTTPHeaderField: k)
                }
            } else if let sharedCookies = HTTPCookieStorage.shared.cookies(for: httpBase),
                      !sharedCookies.isEmpty {
                for (k, v) in HTTPCookie.requestHeaderFields(with: sharedCookies) {
                    request.setValue(v, forHTTPHeaderField: k)
                }
            }

            let task = OneDayNetworkTransport.shared.standardSession.webSocketTask(with: request)
            self.wsTask = task
            task.resume()

            // 若在连接建好前已经攒了增量文本，立即补发
            if !self.accumulatedTurnText.isEmpty {
                self.sendJSONFrame(["text": self.accumulatedTurnText], on: task)
            }
            if self.turnFinished {
                self.sendJSONFrame(["done": true], on: task)
            }

            await self.listenSpeakStream(task: task, generation: gen, appState: appState)
        }
    }

    /// 推送 LLM 流式文本增量给服务端 `SentenceChunker`
    func feedStreamDelta(_ delta: String) {
        guard !delta.isEmpty else { return }
        accumulatedTurnText.append(delta)
        if let wsTask {
            sendJSONFrame(["text": delta], on: wsTask)
        }
    }

    /// 通知服务端本轮文本已全部输出完毕
    func finishReplyStream(fullFallbackText: String, appState: AppState) {
        turnFinished = true
        pendingAppState = appState
        if accumulatedTurnText.isEmpty && !fullFallbackText.isEmpty {
            accumulatedTurnText = fullFallbackText
            if let wsTask {
                sendJSONFrame(["text": fullFallbackText], on: wsTask)
            }
        }
        if let wsTask {
            sendJSONFrame(["done": true], on: wsTask)
        } else if !fullFallbackText.isEmpty && !isSpeaking {
            // 无服务器连接时直接本地朗读保底
            enqueueLocalFallback(fullFallbackText, appState: appState)
        }
    }

    /// 短句直接本地系统语音播报（用于接通问候语等即时反馈）
    func enqueue(_ sentence: String, appState: AppState, forceLocal: Bool = false) {
        let trimmed = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        pendingAppState = appState
        if forceLocal || appState.config == nil {
            enqueueLocalFallback(trimmed, appState: appState)
            return
        }
        beginReplyStream(appState: appState)
        feedStreamDelta(trimmed)
        finishReplyStream(fullFallbackText: trimmed, appState: appState)
    }

    func stopAll() {
        streamGeneration += 1
        wsListenTask?.cancel()
        wsListenTask = nil
        if let wsTask {
            sendJSONFrame(["stop": true], on: wsTask)
            wsTask.cancel(with: .normalClosure, reason: nil)
            self.wsTask = nil
        }
        teardownPCMPlayer()
        pendingLocalSentences.removeAll()
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        isLocalProcessing = false
        isSpeaking = false
        currentSpokenSentence = ""
        VoiceCallAudioSessionManager.shared.clearAISpeechContext()
    }

    // MARK: - WS /api/audio/speak-stream 接收与 PCM 调度

    private func buildSpeakStreamURL(config: ServerConfig) -> URL? {
        let httpURL = config.endpoint("/api/audio/speak-stream")
        guard var comps = URLComponents(url: httpURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        comps.scheme = (comps.scheme == "https") ? "wss" : "ws"
        return comps.url
    }

    private func sendJSONFrame(_ dict: [String: Any], on task: URLSessionWebSocketTask) {
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let text = String(data: data, encoding: .utf8) else { return }
        task.send(.string(text)) { _ in }
    }

    private func listenSpeakStream(
        task: URLSessionWebSocketTask,
        generation gen: Int,
        appState: AppState
    ) async {
        while !Task.isCancelled && streamGeneration == gen {
            do {
                let message = try await task.receive()
                guard streamGeneration == gen else { return }
                switch message {
                case .string(let text):
                    handleControlMessage(text, generation: gen, appState: appState)
                case .data(let data):
                    handlePCMChunk(data, generation: gen)
                @unknown default:
                    break
                }
            } catch {
                guard streamGeneration == gen else { return }
                wsTask = nil
                if !receivedAnyPCM && !accumulatedTurnText.isEmpty {
                    lastAudioNotice = "已自动切换系统语音播报"
                    enqueueLocalFallback(accumulatedTurnText, appState: appState)
                } else {
                    streamServerEnded = true
                    checkStreamPlaybackCompletion(generation: gen)
                }
                return
            }
        }
    }

    private func handleControlMessage(_ text: String, generation gen: Int, appState: AppState) {
        guard let data = text.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = json["type"] as? String else { return }

        switch type {
        case "start":
            let sampleRate = (json["sample_rate"] as? Double)
                ?? Double(json["sample_rate"] as? Int ?? 24000)
            let channels = AVAudioChannelCount(max(1, json["channels"] as? Int ?? 1))
            preparePCMPlayerIfNeeded(sampleRate: sampleRate, channels: channels)
        case "end":
            streamServerEnded = true
            wsTask?.cancel(with: .normalClosure, reason: nil)
            wsTask = nil
            checkStreamPlaybackCompletion(generation: gen)
        case "fallback":
            wsTask?.cancel(with: .normalClosure, reason: nil)
            wsTask = nil
            if !receivedAnyPCM && !accumulatedTurnText.isEmpty {
                lastAudioNotice = "已自动切换系统语音播报"
                enqueueLocalFallback(accumulatedTurnText, appState: appState)
            } else {
                streamServerEnded = true
                checkStreamPlaybackCompletion(generation: gen)
            }
        default:
            break
        }
    }

    private func preparePCMPlayerIfNeeded(sampleRate: Double, channels: AVAudioChannelCount) {
        if audioEngine != nil && playerNode != nil { return }
        onWillStartSpeaking?()
        VoiceCallAudioSessionManager.shared.ensurePlaybackRoute()

        let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate > 0 ? sampleRate : 24000,
            channels: channels,
            interleaved: false
        )
        guard let format else { return }
        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.prepare()
        do {
            try engine.start()
            node.play()
            self.audioEngine = engine
            self.playerNode = node
            self.pcmFloatFormat = format
            self.isSpeaking = true
            VoiceCallAudioSessionManager.shared.markAISpeechStarted(text: accumulatedTurnText)
        } catch {
            teardownPCMPlayer()
        }
    }

    private func handlePCMChunk(_ data: Data, generation gen: Int) {
        guard data.count >= 2 else { return }
        if audioEngine == nil {
            preparePCMPlayerIfNeeded(sampleRate: 24000, channels: 1)
        }
        guard let node = playerNode, let format = pcmFloatFormat else { return }
        let sampleCount = data.count / 2
        guard sampleCount > 0,
              let buffer = AVAudioPCMBuffer(
                  pcmFormat: format,
                  frameCapacity: AVAudioFrameCount(sampleCount)
              ) else { return }
        buffer.frameLength = AVAudioFrameCount(sampleCount)
        if let floatChannel = buffer.floatChannelData?[0] {
            data.withUnsafeBytes { rawBuf in
                let int16Ptr = rawBuf.bindMemory(to: Int16.self)
                let scale: Float = 1.0 / 32768.0
                for i in 0..<sampleCount {
                    floatChannel[i] = Float(Int16(littleEndian: int16Ptr[i])) * scale
                }
            }
        }
        receivedAnyPCM = true
        isSpeaking = true
        scheduledBuffers += 1
        node.scheduleBuffer(buffer) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.streamGeneration == gen else { return }
                self.completedBuffers += 1
                self.checkStreamPlaybackCompletion(generation: gen)
            }
        }
    }

    private func checkStreamPlaybackCompletion(generation gen: Int) {
        guard streamGeneration == gen, streamServerEnded else { return }
        guard completedBuffers >= scheduledBuffers else { return }
        teardownPCMPlayer()
        isSpeaking = false
        currentSpokenSentence = ""
        VoiceCallAudioSessionManager.shared.clearAISpeechContext()
        onAllFinished?()
    }

    private func teardownPCMPlayer() {
        playerNode?.stop()
        audioEngine?.stop()
        playerNode = nil
        audioEngine = nil
        pcmFloatFormat = nil
        scheduledBuffers = 0
        completedBuffers = 0
    }

    // MARK: - 本机系统语音兜底队列

    private func enqueueLocalFallback(_ text: String, appState: AppState) {
        var cursor = 0
        let parts = VoiceSentenceSplitter.extractCompleteSentences(from: text, cursor: &cursor)
        for p in parts { pendingLocalSentences.append(p) }
        if let rem = VoiceSentenceSplitter.flushRemainder(from: text, cursor: &cursor) {
            pendingLocalSentences.append(rem)
        }
        guard !pendingLocalSentences.isEmpty else { return }
        pendingAppState = appState
        if !isLocalProcessing {
            playNextLocalSentence()
        }
    }

    private func playNextLocalSentence() {
        guard !pendingLocalSentences.isEmpty else {
            isLocalProcessing = false
            isSpeaking = false
            currentSpokenSentence = ""
            VoiceCallAudioSessionManager.shared.clearAISpeechContext()
            onAllFinished?()
            return
        }
        onWillStartSpeaking?()
        VoiceCallAudioSessionManager.shared.ensurePlaybackRoute()
        isLocalProcessing = true
        isSpeaking = true
        let next = pendingLocalSentences.removeFirst()
        currentSpokenSentence = next
        VoiceCallAudioSessionManager.shared.markAISpeechStarted(text: next)

        let utterance = AVSpeechUtterance(string: next)
        utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
            ?? AVSpeechSynthesisVoice(language: Locale.current.identifier)
        utterance.volume = 1.0
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 1.04
        utterance.pitchMultiplier = 1.0
        utterance.postUtteranceDelay = 0.05
        synthesizer.speak(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard self.isLocalProcessing else { return }
            self.playNextLocalSentence()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.isLocalProcessing = false
            self.isSpeaking = false
        }
    }
}

// MARK: - 豆包 / ChatGPT 级实时语音电话（带实时滚动文字 + 音效 + 权限明确诊断 + 100% 有声保底）

struct VoiceCallSheetView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let agentName: String
    let agentAvatar: Image
    let isAssistantStreaming: Bool
    let activityPhrase: String?
    let streamingAssistantText: String
    let latestAssistantReply: String
    let onSendMessage: (String) -> Void
    let onStopGeneration: () -> Void

    @State private var callDictation = DictationController()
    @StateObject private var audioManager = VoiceCallAudioSessionManager.shared
    @StateObject private var speechQueue = VoiceCallSpeechQueue()

    @State private var liveTranscript = ""
    @State private var callTranscriptLines: [VoiceCallTranscriptLine] = []
    @State private var showTranscriptPanel = true
    @State private var isMuted = false
    @State private var callSeconds = 0
    @State private var orbPulse = false
    @State private var silenceSendTask: Task<Void, Never>?
    @State private var spokenCursor = 0
    @State private var lastSettledReply = ""

    @State private var micPermissionIssue: String?
    @State private var speechPermissionIssue: String?

    private enum CallPhase: Equatable {
        case permissionBlocked
        case muted
        case listening
        case thinking
        case speaking
    }

    private var hasPermissionBlocker: Bool {
        micPermissionIssue != nil || speechPermissionIssue != nil
    }

    private var phase: CallPhase {
        if hasPermissionBlocker { return .permissionBlocked }
        if speechQueue.isSpeaking { return .speaking }
        if isAssistantStreaming { return .thinking }
        return isMuted ? .muted : .listening
    }

    private var humanStatusText: String {
        if let micErr = micPermissionIssue { return micErr }
        if let spErr = speechPermissionIssue { return spErr }
        if let failure = callDictation.failure {
            switch failure {
            case .permissionDenied:
                return "麦克风权限未开启"
            case .nothingHeard:
                return "没听清 · 轻点光球继续"
            case .assetDownloadFailed:
                return "端上语音模型未就绪 · 轻点光球重试"
            case .interrupted:
                return "录音被系统中断 · 轻点光球继续"
            case .engineError, .engineUnavailable:
                return "收音启动失败 · 轻点光球重试"
            }
        }
        switch phase {
        case .permissionBlocked: return "请先开启权限"
        case .muted: return "已静音"
        case .listening:
            if !liveTranscript.isEmpty { return "正在听你说…" }
            return callDictation.isRecording ? "我在听，请直接说…" : "准备收音中…"
        case .thinking: return "正在想…"
        case .speaking: return "正在说 · 轻点光球可打断"
        }
    }

    private var orbGradientColors: [Color] {
        switch phase {
        case .permissionBlocked:
            return [Color.orange, Color.red.opacity(0.85)]
        case .muted:
            return [Color.gray.opacity(0.65), Color.gray.opacity(0.45)]
        case .listening:
            return [Color(red: 0.22, green: 0.52, blue: 0.98), Color(red: 0.42, green: 0.36, blue: 0.96)]
        case .thinking:
            return [Color(red: 0.56, green: 0.36, blue: 0.96), Color(red: 0.85, green: 0.40, blue: 0.72)]
        case .speaking:
            return [Color(red: 0.14, green: 0.76, blue: 0.56), Color(red: 0.16, green: 0.58, blue: 0.94)]
        }
    }

    private var formattedDuration: String {
        String(format: "%02d:%02d", callSeconds / 60, callSeconds % 60)
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.06, green: 0.07, blue: 0.11),
                    orbGradientColors[0].opacity(0.24),
                    Color(red: 0.04, green: 0.05, blue: 0.08),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 14)
                voiceOrb
                if hasPermissionBlocker {
                    permissionFixCard
                        .padding(.top, 14)
                }
                if showTranscriptPanel {
                    liveTranscriptFeed
                        .padding(.top, 16)
                } else {
                    Spacer(minLength: 24)
                }
                Spacer(minLength: 16)
                bottomControls
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 30)
        }
        .preferredColorScheme(.dark)
        .onAppear {
            startVoiceCall()
        }
        .onDisappear {
            endVoiceCallCleanup()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                callSeconds += 1
            }
        }
        .onChange(of: streamingAssistantText) { _, newText in
            guard isAssistantStreaming, !newText.isEmpty else { return }
            if newText.count > spokenCursor {
                let startIdx = newText.index(newText.startIndex, offsetBy: spokenCursor)
                let delta = String(newText[startIdx...])
                spokenCursor = newText.count
                speechQueue.feedStreamDelta(delta)
            }
        }
        .onChange(of: isAssistantStreaming) { wasStreaming, nowStreaming in
            if !wasStreaming && nowStreaming {
                spokenCursor = 0
                speechQueue.beginReplyStream(appState: appState)
            } else if wasStreaming && !nowStreaming {
                let source = !streamingAssistantText.isEmpty ? streamingAssistantText : latestAssistantReply
                if !source.isEmpty && source != lastSettledReply {
                    callTranscriptLines.append(VoiceCallTranscriptLine(isUser: false, text: source))
                    if source.count > spokenCursor {
                        let startIdx = source.index(source.startIndex, offsetBy: spokenCursor)
                        let tail = String(source[startIdx...])
                        spokenCursor = source.count
                        speechQueue.feedStreamDelta(tail)
                    }
                    speechQueue.finishReplyStream(fullFallbackText: source, appState: appState)
                    lastSettledReply = source
                } else {
                    speechQueue.finishReplyStream(fullFallbackText: "", appState: appState)
                }
            }
        }
        .sheet(isPresented: $callDictation.showPrep) {
            DictationPrepSheet(controller: callDictation)
        }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            agentAvatar
                .resizable()
                .scaledToFill()
                .frame(width: 36, height: 36)
                .clipShape(Circle())
                .overlay(Circle().stroke(.white.opacity(0.22), lineWidth: 1))

            VStack(alignment: .leading, spacing: 2) {
                Text(agentName)
                    .font(.headline)
                    .foregroundStyle(.white)
                HStack(spacing: 6) {
                    Text(formattedDuration)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.65))
                    if let note = speechQueue.lastAudioNotice {
                        Text("· \(note)")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            Button {
                Haptics.selection()
                withAnimation(.snappy(duration: 0.2)) {
                    showTranscriptPanel.toggle()
                }
            } label: {
                Text(showTranscriptPanel ? "隐藏字幕" : "显示字幕")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(.white.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.plain)

            VoiceCallRoutePickerButton(tintColor: .white, activeTintColor: .systemTeal)
                .frame(width: 34, height: 34)
                .background(.white.opacity(0.12), in: Circle())

            Button {
                Haptics.selection()
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(.white.opacity(0.12), in: Circle())
            }
            .buttonStyle(.odPressable)
            .accessibilityLabel("返回聊天")
        }
    }

    private var voiceOrb: some View {
        VStack(spacing: 16) {
            Button {
                Haptics.impact(.light)
                handleOrbTap()
            } label: {
                ZStack {
                    // RadialGradient 替代动画态 .blur(radius: 5)，消除逐帧离屏高斯模糊
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    orbGradientColors[0].opacity(0.24),
                                    orbGradientColors[0].opacity(0.08),
                                    .clear,
                                ],
                                center: .center,
                                startRadius: 36,
                                endRadius: 96
                            )
                        )
                        .frame(width: orbPulse ? 186 : 158, height: orbPulse ? 186 : 158)
                    let voiceScale: CGFloat = (phase == .listening && callDictation.isRecording)
                        ? 1.0 + CGFloat(min(callDictation.level, 1.0)) * 0.30
                        : 1.0
                    Circle()
                        .fill(orbGradientColors[1].opacity(0.28))
                        .frame(width: orbPulse ? 138 : 118, height: orbPulse ? 138 : 118)
                        .scaleEffect(voiceScale)
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: orbGradientColors,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 102, height: 102)
                        .scaleEffect(1.0 + (voiceScale - 1.0) * 0.45)
                        .shadow(color: orbGradientColors[0].opacity(0.55), radius: 22, y: 6)

                    Image(systemName: orbSymbol)
                        .font(.system(size: 32, weight: .medium))
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                }
                .animation(
                    reduceMotion
                        ? .default
                        : .easeInOut(duration: phase == .speaking ? 0.8 : 1.4).repeatForever(autoreverses: true),
                    value: orbPulse
                )
            }
            .buttonStyle(.plain)
            .onAppear { orbPulse = true }

            Text(humanStatusText)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white.opacity(0.94))
                .multilineTextAlignment(.center)
        }
    }

    private var orbSymbol: String {
        switch phase {
        case .permissionBlocked: return "exclamationmark.triangle.fill"
        case .muted: return "mic.slash.fill"
        case .listening: return "waveform"
        case .thinking: return "sparkles"
        case .speaking: return "speaker.wave.3.fill"
        }
    }

    /// 实时滚动对话字幕面板（对齐豆包/GPT 实时文字字幕体验）
    private var liveTranscriptFeed: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if callTranscriptLines.isEmpty && liveTranscript.isEmpty && streamingAssistantText.isEmpty {
                        Text("已接通，直接开口说话即可看到实时文字；停顿约 1.2 秒自动发送，AI 回复会实时出字并朗读。")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.55))
                            .frame(maxWidth: .infinity, alignment: .center)
                            .multilineTextAlignment(.center)
                            .padding(.vertical, 20)
                    }

                    ForEach(callTranscriptLines) { line in
                        transcriptRow(isUser: line.isUser, text: line.text, isLive: false)
                    }

                    if !liveTranscript.isEmpty {
                        transcriptRow(isUser: true, text: liveTranscript, isLive: true)
                            .id("live-user")
                    }

                    if isAssistantStreaming && !streamingAssistantText.isEmpty {
                        transcriptRow(isUser: false, text: streamingAssistantText, isLive: true)
                            .id("live-ai")
                    }

                    Color.clear.frame(height: 1).id("transcript-bottom")
                }
                .padding(14)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 160, maxHeight: 260)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.white.opacity(0.12), lineWidth: 0.75)
            )
            .onChange(of: liveTranscript) { _, _ in
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo("transcript-bottom", anchor: .bottom)
                }
            }
            .onChange(of: streamingAssistantText) { _, _ in
                proxy.scrollTo("transcript-bottom", anchor: .bottom)
            }
            .onChange(of: callTranscriptLines.count) { _, _ in
                withAnimation(.easeOut(duration: 0.15)) {
                    proxy.scrollTo("transcript-bottom", anchor: .bottom)
                }
            }
        }
    }

    private func transcriptRow(isUser: Bool, text: String, isLive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(isUser ? "你" : agentName)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isUser ? Color.cyan : Color.green)
                if isLive {
                    Text("实时")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.white.opacity(0.16), in: Capsule())
                }
            }
            Text(text)
                .font(.footnote)
                .foregroundStyle(.white.opacity(isLive ? 0.98 : 0.82))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var permissionFixCard: some View {
        VStack(spacing: 8) {
            Text("当前无法收音：请在 iPhone「设置 → OneDay」中同时打开「麦克风」和「语音识别」权限。")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.85))
                .multilineTextAlignment(.center)
            Button {
                #if canImport(UIKit)
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
                #endif
            } label: {
                Text("去系统设置开启权限")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.blue, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(Color.red.opacity(0.18), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var bottomControls: some View {
        HStack(spacing: 34) {
            Button {
                Haptics.selection()
                audioManager.toggleSpeakerReceiver()
            } label: {
                VStack(spacing: 8) {
                    Image(systemName: audioManager.currentRoute.symbolName)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(audioManager.prefersSpeaker ? .black : .white)
                        .frame(width: 62, height: 62)
                        .background(audioManager.prefersSpeaker ? Color.white : Color.white.opacity(0.16), in: Circle())
                    Text(audioManager.currentRoute.displayName)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.78))
                }
            }
            .buttonStyle(.odPressable)

            Button {
                Haptics.selection()
                toggleMute()
            } label: {
                VStack(spacing: 8) {
                    Image(systemName: isMuted ? "mic.slash.fill" : "mic.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(isMuted ? .black : .white)
                        .frame(width: 62, height: 62)
                        .background(isMuted ? Color.white : Color.white.opacity(0.16), in: Circle())
                    Text(isMuted ? "已静音" : "静音")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.78))
                }
            }
            .buttonStyle(.odPressable)

            Button {
                Haptics.impact(.heavy)
                VoiceCallEarcon.playEnded()
                endVoiceCallCleanup()
                dismiss()
            } label: {
                VStack(spacing: 8) {
                    Image(systemName: "phone.down.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 62, height: 62)
                        .background(Color.red, in: Circle())
                    Text("挂断")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.78))
                }
            }
            .buttonStyle(.odPressable)
        }
    }

    // MARK: - 通话控制与权限体检

    private func startVoiceCall() {
        lastSettledReply = latestAssistantReply
        spokenCursor = 0
        audioManager.activateForVoiceCall(preferSpeaker: true)

        // 播报期间暂停外放录音，彻底避免 AVAudioEngine 压制系统语音导致无声；播完自动恢复收音
        speechQueue.onWillStartSpeaking = { [self] in
            // 一律停录音：外放/听筒都会被引擎抢会话；
            // 耳机也先停，避免双工抢麦导致 TTS 无声
            if callDictation.isRecording {
                callDictation.cancel()
            }
        }
        speechQueue.onAllFinished = { [self] in
            audioManager.ensurePlaybackRoute()
            if !isMuted && !isAssistantStreaming && !hasPermissionBlocker {
                startListeningIfAllowed()
            }
        }

        // 开启实时识别结果回调（不影响聊天输入框默认的停录落稿口径）
        callDictation.emitLiveResults = true
        callDictation.armPreheat()
        callDictation.onTextChange = { text, _ in
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            if speechQueue.isSpeaking {
                guard audioManager.shouldAcceptBargeIn(forTranscript: trimmed) else {
                    return
                }
                speechQueue.stopAll()
            }
            liveTranscript = trimmed
            scheduleSilenceAutoSend()
        }
        callDictation.onSendRequest = {
            commitCurrentTranscript()
        }

        // 权限体检（麦克风＋语音识别）守系统授权铁律：
        // 先同步读两项现态再决策——双已授权直达业务；
        // 已拒绝/受限的一项只置问题文案走降级、零请求；
        // 只有真未决定的一项才发那一次请求，已决定的
        // 不陪跑（旧写法两项无条件串联异步回调，已决定
        // 状态下回调在系统特殊线程投递、入口隔离断言
        // 即崩，礼记/听写同案实锤）
        let micStatus = Self.micPermissionStatusNow()
        let speechState = Self.speechPermissionStateNow()
        let micNeedsRequest = MicPermissionGate.action(
            for: micStatus) == .requestOnce
        // 显式限定 OneDayCore：App 层另有同名 SwiftUI
        // 视图 DevicePermissionGate（DeviceViews），
        // 不限定会被它遮蔽（275 首轮构建实证）
        let speechNeedsRequest = OneDayCore.DevicePermissionGate
            .decision(for: speechState) == .requestOnce
        if !micNeedsRequest && !speechNeedsRequest {
            settleCallPermissions(
                micGranted: micStatus == .granted,
                speechAuthorized: speechState == .granted)
        } else {
            Task { @MainActor in
                let micGranted = micNeedsRequest
                    ? await Self.requestMicPermissionOnce()
                    : micStatus == .granted
                let speechAuthorized = speechNeedsRequest
                    ? await Self.requestSpeechAuthorizationOnce()
                    : speechState == .granted
                settleCallPermissions(
                    micGranted: micGranted,
                    speechAuthorized: speechAuthorized)
            }
        }
    }

    /// 麦克风现态同步读：系统枚举 → Core 口径枚举，
    /// 判定走 MicPermissionGate 单点，不散写
    private static func micPermissionStatusNow() -> MicPermissionStatus {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return .granted
        case .denied: return .denied
        case .undetermined: return .undetermined
        @unknown default: return .undetermined
        }
    }

    /// 语音识别现态同步读：系统枚举 → Core 口径枚举，
    /// 判定走 DevicePermissionGate 单点
    private static func speechPermissionStateNow() -> DevicePermissionState {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return .granted
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .notDetermined
        }
    }

    /// 麦克风唯一一次请求（仅真未决定时调用）：
    /// nonisolated＋continuation——授权回调闭包只碰
    /// Sendable 的续体、出生地钉死在无隔离上下文，
    /// 不继承任何 actor 隔离（回调隔离铁律，与
    /// DictationController.requestMicrophonePermission
    /// 同口径）
    nonisolated private static func requestMicPermissionOnce()
        async -> Bool {
        await withCheckedContinuation { continuation in
            AVAudioApplication.requestRecordPermission { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    /// 语音识别唯一一次请求（仅真未决定时调用）：
    /// nonisolated＋continuation，回调只回 Bool 进续体
    nonisolated private static func requestSpeechAuthorizationOnce()
        async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(
                    returning: status == .authorized)
            }
        }
    }

    /// 权限体检落定：双过→接通耳标＋问候语立即验声；
    /// 任一不过→置问题文案＋异常耳标，呈现层走降级
    private func settleCallPermissions(
        micGranted: Bool, speechAuthorized: Bool
    ) {
        micPermissionIssue = micGranted ? nil : "麦克风权限未开启"
        speechPermissionIssue = speechAuthorized ? nil : "语音识别权限未开启"
        if micGranted && speechAuthorized {
            VoiceCallEarcon.playConnected()
            // 接通即播报一句简短问候，既像真人接起，又立即验证扬声器有声
            speechQueue.enqueue("已接通，我在听。", appState: appState, forceLocal: true)
            // 兜底：若系统语音问候未按时触发 onAllFinished，3.5 秒后自动确保进入收音态
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(3500))
                if !speechQueue.isSpeaking && !callDictation.isRecording && !isMuted && !hasPermissionBlocker {
                    startListeningIfAllowed()
                }
            }
        } else {
            VoiceCallEarcon.playError()
        }
    }

    private func startListeningIfAllowed() {
        guard !isMuted, !hasPermissionBlocker, !speechQueue.isSpeaking else { return }
        audioManager.ensurePlaybackRoute()
        if callDictation.failure != nil {
            callDictation.clearFailure()
        }
        if !callDictation.isRecording {
            callDictation.toggle(currentDraft: "")
        }
    }

    private func toggleMute() {
        isMuted.toggle()
        if isMuted {
            silenceSendTask?.cancel()
            if callDictation.isRecording {
                callDictation.cancel()
            }
        } else {
            audioManager.ensurePlaybackRoute()
            startListeningIfAllowed()
        }
    }

    private func handleOrbTap() {
        if speechQueue.isSpeaking {
            speechQueue.stopAll()
            audioManager.ensurePlaybackRoute()
            startListeningIfAllowed()
            return
        }
        if isAssistantStreaming {
            onStopGeneration()
            audioManager.ensurePlaybackRoute()
            startListeningIfAllowed()
            return
        }
        if !liveTranscript.isEmpty {
            commitCurrentTranscript()
        } else {
            isMuted = false
            audioManager.ensurePlaybackRoute()
            startListeningIfAllowed()
        }
    }

    private func scheduleSilenceAutoSend() {
        silenceSendTask?.cancel()
        silenceSendTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            commitCurrentTranscript()
        }
    }

    private func commitCurrentTranscript() {
        silenceSendTask?.cancel()
        let text = liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        liveTranscript = ""
        callTranscriptLines.append(VoiceCallTranscriptLine(isUser: true, text: text))
        if callDictation.isRecording {
            callDictation.cancel()
        }
        spokenCursor = 0
        VoiceCallEarcon.playMessageSent()
        onSendMessage(text)
    }

    private func endVoiceCallCleanup() {
        silenceSendTask?.cancel()
        if callDictation.isRecording {
            callDictation.cancel()
        }
        callDictation.disarmPreheat()
        speechQueue.stopAll()
        audioManager.deactivateAfterVoiceCall()
    }
}
