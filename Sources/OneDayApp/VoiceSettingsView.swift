import OneDayCore
import OneDayDesign
import SwiftUI

/// 语音与 TTS 引擎设置（大厂级 iOS 26 标准：顶部 Hero 状态卡 + 渐变徽标行 + 语速滑块 + 蓝渐变保存主按钮）
struct VoiceSettingsView: View {
    @Environment(AppState.self) private var appState
    private var speechPlayer: SpeechPlayer { .shared }
    @AppStorage(VoiceSpeechPreferences.autoReadKey)
    private var autoRead = false

    private struct TTSEngineOption: Identifiable, Hashable {
        let id: String
        let name: String
        let defaultVoice: String
    }

    private static let ttsEngines: [TTSEngineOption] = [
        .init(id: "edge", name: L10n.string("Edge TTS（免费）"), defaultVoice: "zh-CN-XiaoxiaoNeural"),
        .init(id: "openai", name: "OpenAI TTS", defaultVoice: "alloy"),
        .init(id: "elevenlabs", name: "ElevenLabs", defaultVoice: "Rachel"),
        .init(id: "kokoro", name: L10n.string("Kokoro（本地高速）"), defaultVoice: "zf_xiaobei"),
        .init(id: "qwen", name: "Qwen CosyVoice", defaultVoice: "longxiaochun"),
        .init(id: "cartesia", name: "Cartesia Sonic", defaultVoice: "sonic-multilingual"),
        .init(id: "google", name: "Google Cloud TTS", defaultVoice: "cmn-CN-Wavenet-A"),
        .init(id: "azure", name: "Azure Speech", defaultVoice: "zh-CN-XiaoyiNeural"),
        .init(id: "piper", name: L10n.string("Piper（离线轻量）"), defaultVoice: "zh_CN-huayan-medium"),
        .init(id: "macos_say", name: L10n.string("macOS Say（宿主机）"), defaultVoice: "Tingting"),
    ]

    @State private var selectedEngine = "edge"
    @State private var voiceName = "zh-CN-XiaoxiaoNeural"
    @State private var speechRate: Double = 1.0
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
                tint: DesignTokens.accent,
                title: L10n.string("语音播报"),
                subtitle: L10n.string("选择朗读音色与语速。"),
                statusText: speechPlayer.availability == .unknown ? L10n.string("待检测") : speechPlayer.availability.word,
                statusTone: availabilityTone
            )

            Section {
                Toggle(isOn: $autoRead) {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsRowIcon(symbol: "waveform")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("自动朗读新回复")
                                .font(.rowTitleL)
                                .foregroundStyle(DesignTokens.primaryText)
                            Text("回复生成完成后自动语音播报")
                                .font(.caption)
                                .foregroundStyle(DesignTokens.secondaryText)
                        }
                    }
                }
                .padding(.vertical, 3)
                .frame(minHeight: 54)

            } header: {
                SettingsSectionHeader(L10n.string("自动朗读"))
            } footer: {
                Text(availabilityFooter)
                    .font(.footnote)
                    .foregroundStyle(DesignTokens.secondaryText)
            }
            .listRowBackground(DesignTokens.rowBackground)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

            Section {
                Picker(selection: $selectedEngine) {
                    ForEach(Self.ttsEngines) { engine in
                        Text(engine.name).tag(engine.id)
                    }
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsRowIcon(symbol: "person.wave.2")
                        Text("TTS 合成引擎")
                            .font(.rowTitleL)
                            .foregroundStyle(DesignTokens.primaryText)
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
                    TextField(L10n.string("输入音色标识"), text: $voiceName)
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
                            .foregroundStyle(DesignTokens.primaryText)
                        Spacer()
                        Text(String(format: "%.2fx", speechRate))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(DesignTokens.accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(DesignTokens.accent.opacity(0.10), in: Capsule())
                    }
                    Slider(value: $speechRate, in: 0.75...1.5, step: 0.05)
                        .tint(DesignTokens.accent)
                }
                .padding(.vertical, 6)

                Button {
                    persistLocalVoicePrefs()
                    Haptics.impact(.soft)
                    speechPlayer.toggle(
                        entryID: UUID(),
                        content: L10n.format("你好，这是 有天 语音试听。当前音色为 %@。", voiceName),
                        appState: appState
                    )
                } label: {
                    HStack(spacing: OneDayMetrics.spacingSM) {
                        SettingsRowIcon(symbol: "play")
                        Text("试听当前音色")
                            .font(.rowTitleL)
                            .foregroundStyle(DesignTokens.primaryText)
                        Spacer()
                        Text(selectedEngineName)
                            .font(.caption)
                            .foregroundStyle(DesignTokens.secondaryText)
                            .lineLimit(1)
                    }
                    .frame(minHeight: 52)
                }
            } header: {
                SettingsSectionHeader(L10n.string("语音合成"))
            } footer: {
                if let saveNotice {
                    Text(saveNotice)
                        .font(.footnote)
                        .foregroundStyle(isError ? DesignTokens.danger : DesignTokens.successText)
                } else {
                    Text("当前服务商：\(providerText)。保存后更新 Hermes 的朗读设置。")
                        .font(.footnote)
                        .foregroundStyle(DesignTokens.secondaryText)
                }
            }
            .listRowBackground(DesignTokens.rowBackground)
            .listRowInsets(OneDayMetrics.settingsRowInsets)

        }
        .settingsListLayout()
        .navigationTitle("语音")
        .modifier(SettingsDetailTitle())
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(isSaving ? L10n.string("正在保存…") : L10n.string("保存")) { Task { await saveVoiceConfig() } }
                    .disabled(isSaving || appState.config == nil)
            }
        }
        .odSensoryFeedback(.selection, trigger: autoRead)
        .odSensoryFeedback(.selection, trigger: selectedEngine)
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
            return L10n.string("长按回复可单条朗读；开启自动朗读后，新回复生成完成将自动播报。")
        case .unavailable:
            return L10n.string("当前服务器尚未启用语音朗读功能，可在下方选择引擎并保存启用。")
        case .unknown:
            return L10n.string("暂时无法读取语音配置，连接服务器后自动刷新。")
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
        persistLocalVoicePrefs()
    }

    private func persistLocalVoicePrefs() {
        let prefs = UserDefaults.standard
        prefs.set(selectedEngine, forKey: "voice.selectedProvider.v1")
        prefs.set(voiceName.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "voice.selectedVoice.v1")
        prefs.set((speechRate * 100).rounded() / 100, forKey: "voice.selectedSpeed.v1")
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
        do {
            try await appState.applyDashboardConfig(["tts": .object(ttsPatch)])
            await speechPlayer.refreshAvailability(appState: appState, force: true)
            let actual = speechPlayer.lastProvider ?? ""
            if !actual.isEmpty && actual.lowercased() != selectedEngine.lowercased() {
                saveNotice = L10n.format("配置已保存，但服务端当前实际生效引擎为 %@（如未生效，请检查环境变量中是否已配置 %@ 的 API Key）。", providerText, selectedEngine)
            } else {
                saveNotice = L10n.string("朗读配置已同步，点上方「试听当前音色」即可验证效果。")
            }
            isError = false
            Haptics.success()
        } catch {
            saveNotice = (error as? HermesError)?.userMessage ?? L10n.format("保存失败：%@", error.localizedDescription)
            isError = true
            Haptics.error()
        }
    }
}

