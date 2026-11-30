import OneDayCore
import OneDayDesign
import SwiftUI

/// 语音与 TTS 引擎设置（大厂级 iOS 26 标准：顶部 Hero 状态卡 + 渐变徽标行 + 语速滑块 + 蓝渐变保存主按钮）
struct VoiceSettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var speechPlayer: SpeechPlayer { .shared }
    @AppStorage(VoiceSpeechPreferences.autoReadKey)
    private var autoRead = false

    private struct TTSEngineOption: Identifiable, Hashable {
        let id: String
        let name: String
        let defaultVoice: String
    }

    private static let ttsEngines: [TTSEngineOption] = [
        .init(id: "edge", name: "Edge TTS（免费）", defaultVoice: "zh-CN-XiaoxiaoNeural"),
        .init(id: "openai", name: "OpenAI TTS", defaultVoice: "alloy"),
        .init(id: "elevenlabs", name: "ElevenLabs", defaultVoice: "Rachel"),
        .init(id: "kokoro", name: "Kokoro（本地高速）", defaultVoice: "zf_xiaobei"),
        .init(id: "qwen", name: "Qwen CosyVoice", defaultVoice: "longxiaochun"),
        .init(id: "cartesia", name: "Cartesia Sonic", defaultVoice: "sonic-multilingual"),
        .init(id: "google", name: "Google Cloud TTS", defaultVoice: "cmn-CN-Wavenet-A"),
        .init(id: "azure", name: "Azure Speech", defaultVoice: "zh-CN-XiaoyiNeural"),
        .init(id: "piper", name: "Piper（离线轻量）", defaultVoice: "zh_CN-huayan-medium"),
        .init(id: "macos_say", name: "macOS Say（宿主机）", defaultVoice: "Tingting"),
    ]

    @State private var selectedEngine = "edge"
    @State private var voiceName = "zh-CN-XiaoxiaoNeural"
    @State private var speechRate: Double = 1.0
    @State private var fullDuplexEnabled = false
    @State private var vadEnabled = true
    @State private var sttEngine = "whisper"
    @State private var isSaving = false
    @State private var saveNotice: String?
    @State private var isError = false

    private var selectedEngineName: String {
        Self.ttsEngines.first(where: { $0.id == selectedEngine })?.name ?? selectedEngine
    }

    var body: some View {
        List {
            SettingsHeroCard(
                symbol: "speaker.wave.2.fill",
                tint: Color(hex: 0x5856D6),
                title: "语音播报与通话",
                subtitle: "配置 10 大 TTS 合成引擎、音色语速与全双工实时语音通话。",
                statusText: speechPlayer.availability == .unknown ? "待检测" : speechPlayer.availability.word,
                statusTone: availabilityTone
            )

            Section {
                Toggle(isOn: $autoRead) {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsGradientBadge(symbol: "waveform", tint: Color(hex: 0x007AFF), size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("自动朗读新回复")
                                .font(.rowTitleL)
                                .foregroundStyle(Palette.ink)
                            Text("回复生成完成后自动语音播报")
                                .font(.caption)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                }
                .padding(.vertical, 3)
                .frame(minHeight: 54)

                Toggle(isOn: $fullDuplexEnabled) {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsGradientBadge(symbol: "phone.wave.2.fill", tint: Color(hex: 0x34C759), size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("全双工语音通话")
                                .font(.rowTitleL)
                                .foregroundStyle(Palette.ink)
                            Text("支持边听边说与实时打断")
                                .font(.caption)
                                .foregroundStyle(Palette.inkSecondary)
                        }
                    }
                }
                .padding(.vertical, 3)
                .frame(minHeight: 54)

                if fullDuplexEnabled {
                    Toggle(isOn: $vadEnabled) {
                        HStack(spacing: OneDayMetrics.spacingSM) {
                            SettingsGradientBadge(symbol: "ear.badge.waveform", tint: Color(hex: 0x30B0C7), size: 30)
                            Text("语音活动检测（VAD）")
                                .font(.rowTitleL)
                                .foregroundStyle(Palette.ink)
                        }
                    }
                    .frame(minHeight: 52)

                    Picker(selection: $sttEngine) {
                        Text("Whisper（服务端）").tag("whisper")
                        Text("Apple 端侧识别").tag("apple_speech")
                        Text("Deepgram 实时流").tag("deepgram")
                    } label: {
                        HStack(spacing: OneDayMetrics.spacingSM) {
                            SettingsGradientBadge(symbol: "mic.fill", tint: Color(hex: 0xFF9500), size: 30)
                            Text("语音识别")
                                .font(.rowTitleL)
                                .foregroundStyle(Palette.ink)
                        }
                    }
                    .frame(minHeight: 52)
                }
            } header: {
                SettingsSectionHeader("播报与通话")
            } footer: {
                Text(availabilityFooter)
                    .font(.footnote)
                    .foregroundStyle(Palette.inkSecondary)
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            Section {
                Picker(selection: $selectedEngine) {
                    ForEach(Self.ttsEngines) { engine in
                        Text(engine.name).tag(engine.id)
                    }
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsGradientBadge(symbol: "person.wave.2.fill", tint: Color(hex: 0xAF52DE), size: 30)
                        Text("TTS 合成引擎")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                    }
                }
                .frame(minHeight: 52)
                .onChange(of: selectedEngine) { _, newID in
                    if let matched = Self.ttsEngines.first(where: { $0.id == newID }),
                       voiceName.isEmpty || Self.ttsEngines.contains(where: { $0.defaultVoice == voiceName }) {
                        voiceName = matched.defaultVoice
                    }
                }

                LabeledContent("音色 ID") {
                    TextField("输入音色标识", text: $voiceName)
                        .multilineTextAlignment(.trailing)
                        .font(.metaMonospaced)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .frame(minHeight: 50)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("语速倍率")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Spacer()
                        Text(String(format: "%.2fx", speechRate))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Palette.primary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Palette.primary.opacity(0.10), in: Capsule())
                    }
                    Slider(value: $speechRate, in: 0.75...1.5, step: 0.05)
                        .tint(Palette.primary)
                }
                .padding(.vertical, 6)

                Button {
                    persistLocalVoicePrefs()
                    Haptics.selection()
                    speechPlayer.toggle(
                        entryID: UUID(),
                        content: "你好，这是 OneDay 语音试听。当前音色为 \(voiceName)。",
                        appState: appState
                    )
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsGradientBadge(symbol: "play.fill", tint: Color(hex: 0x007AFF), size: 30)
                        Text("试听当前音色")
                            .font(.rowTitleL)
                            .foregroundStyle(Palette.ink)
                        Spacer()
                        Text(selectedEngineName)
                            .font(.caption)
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                    }
                    .frame(minHeight: 52)
                }
            } header: {
                SettingsSectionHeader("语音合成")
            } footer: {
                if let saveNotice {
                    Text(saveNotice)
                        .font(.footnote)
                        .foregroundStyle(isError ? Palette.danger : Palette.successText)
                } else {
                    Text("当前已探测服务商：\(providerText)。保存后将写入 Hermes config.yaml 的 tts / voice 配置段。")
                        .font(.footnote)
                        .foregroundStyle(Palette.inkSecondary)
                }
            }
            .listRowBackground(Palette.surface)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            Section {
                SettingsPrimaryCapsuleButton(
                    title: isSaving ? "正在保存…" : "保存语音配置",
                    symbol: "checkmark.circle.fill",
                    isLoading: isSaving,
                    isDisabled: appState.config == nil
                ) {
                    Task { await saveVoiceConfig() }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OneDayMetrics.settingsSectionSpacing)
        .scrollContentBackground(.hidden)
        .background(Palette.settingsBG)
        .animation(MotionTokens.resolved(MotionTokens.swap, reduceMotion: reduceMotion), value: fullDuplexEnabled)
        .navigationTitle("语音")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: autoRead)
        .sensoryFeedback(.selection, trigger: fullDuplexEnabled)
        .sensoryFeedback(.selection, trigger: vadEnabled)
        .sensoryFeedback(.selection, trigger: selectedEngine)
        .task {
            await speechPlayer.refreshAvailability(appState: appState, force: true)
            await loadVoiceConfig()
        }
    }

    private var availabilityTone: SettingsStatusTone {
        switch speechPlayer.availability {
        case .available: return .healthy
        case .unavailable: return .warning
        case .unknown: return .neutral
        }
    }

    private var availabilityFooter: String {
        switch speechPlayer.availability {
        case .available:
            return "长按回复可单条朗读；开启自动朗读后，新回复生成完成将自动播报。"
        case .unavailable:
            return "当前服务器尚未启用语音朗读功能，可在下方选择引擎并保存启用。"
        case .unknown:
            return "暂时无法读取语音配置，连接服务器后自动刷新。"
        }
    }

    private var providerText: String {
        SpeechProviderDisplay.name(for: speechPlayer.lastProvider)
    }

    private func loadVoiceConfig() async {
        guard appState.config != nil else { return }
        guard let raw = try? await appState.readDashboardConfig() else { return }
        if let tts = raw["tts"]?.objectValue {
            if let provider = tts["provider"]?.stringValue, !provider.isEmpty {
                selectedEngine = provider
            }
            if let voice = tts["voice"]?.stringValue, !voice.isEmpty {
                voiceName = voice
            }
            if let speed = tts["speed"]?.numberValue, speed >= 0.5, speed <= 2.0 {
                speechRate = speed
            }
        }
        if let voice = raw["voice"]?.objectValue {
            if let duplex = voice["full_duplex"]?.boolValue {
                fullDuplexEnabled = duplex
            }
            if let vad = voice["vad_enabled"]?.boolValue {
                vadEnabled = vad
            }
            if let stt = voice["stt_engine"]?.stringValue, !stt.isEmpty {
                sttEngine = stt
            }
        }
        persistLocalVoicePrefs()
    }

    private func persistLocalVoicePrefs() {
        let prefs = UserDefaults.standard
        prefs.set(selectedEngine, forKey: "voice.selectedProvider.v1")
        prefs.set(voiceName.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "voice.selectedVoice.v1")
        prefs.set((speechRate * 100).rounded() / 100, forKey: "voice.selectedSpeed.v1")
        prefs.set(fullDuplexEnabled, forKey: "voice.fullDuplexEnabled.v1")
    }

    private func saveVoiceConfig() async {
        guard appState.config != nil else { return }
        isSaving = true
        saveNotice = nil
        isError = false
        defer { isSaving = false }
        persistLocalVoicePrefs()

        let ttsPatch: [String: JSONValue] = [
            "provider": .string(selectedEngine),
            "voice": .string(voiceName.trimmingCharacters(in: .whitespacesAndNewlines)),
            "speed": .number((speechRate * 100).rounded() / 100),
        ]
        let voicePatch: [String: JSONValue] = [
            "full_duplex": .bool(fullDuplexEnabled),
            "vad_enabled": .bool(vadEnabled),
            "stt_engine": .string(sttEngine),
        ]
        do {
            try await appState.applyDashboardConfig(["tts": .object(ttsPatch), "voice": .object(voicePatch)])
            await speechPlayer.refreshAvailability(appState: appState, force: true)
            let actual = speechPlayer.lastProvider ?? ""
            if !actual.isEmpty && actual.lowercased() != selectedEngine.lowercased() {
                saveNotice = "配置已保存，但服务端当前实际生效引擎为 \(providerText)（如未生效，请检查环境变量中是否已配置 \(selectedEngine) 的 API Key）。"
            } else {
                saveNotice = "语音与全双工配置已同步，点上方「试听当前音色」即可验证效果。"
            }
            isError = false
            Haptics.success()
        } catch {
            saveNotice = (error as? HermesError)?.userMessage ?? "保存失败：\(error.localizedDescription)"
            isError = true
            Haptics.error()
        }
    }
}

private struct AutoReadToggleStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder
    func makeBody(configuration: Configuration) -> some View {
        if reduceMotion {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
        } else {
            Button {
                configuration.isOn.toggle()
            } label: {
                HStack {
                    configuration.label
                    Spacer()
                    Capsule()
                        .fill(configuration.isOn ? Palette.primary : Palette.fillPrimary)
                        .frame(width: 51, height: 31)
                        .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                            Circle()
                                .fill(.white)
                                .frame(width: 27, height: 27)
                                .keyframeAnimator(initialValue: CGFloat(1), trigger: configuration.isOn) { thumb, stretch in
                                    thumb.scaleEffect(x: stretch, y: 1 - (stretch - 1) / 2)
                                } keyframes: { _ in
                                    LinearKeyframe(1.18, duration: 0.09)
                                    SpringKeyframe(1, duration: 0.22)
                                }
                                .padding(.horizontal, 2)
                        }
                        .animation(MotionTokens.microSpring, value: configuration.isOn)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityRepresentation {
                Toggle(isOn: configuration.$isOn) { configuration.label }
                    .toggleStyle(.switch)
            }
        }
    }
}
