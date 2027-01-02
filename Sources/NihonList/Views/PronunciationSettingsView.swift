import SwiftUI

struct PronunciationSettingsView: View {
    @EnvironmentObject var store: AppStore

    private var settings: AppSettings { store.settings }

    var body: some View {
        Form {
            Section {
                HStack {
                    Text("语速")
                    Slider(value: Binding(
                        get: { settings.speechRate },
                        set: { v in store.updateSettings { $0.speechRate = v } }
                    ), in: 0.25...0.65)
                    Text(String(format: "%.2f", settings.speechRate))
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .frame(width: 38, alignment: .trailing)
                        .monospacedDigit()
                }
                Button {
                    SpeechService.shared.speak("こんにちは", language: "ja-JP", rate: Float(settings.speechRate))
                } label: {
                    Label("试听系统发音（こんにちは）", systemImage: "speaker.wave.2.fill")
                }
            } header: {
                Text("系统发音")
            } footer: {
                Text("发音包含 NHK 真人发音、TTS 合成发音与系统 TTS 发音；TTS 合成发音与系统 TTS 发音受语音合成技术限制，可能存在偏差。本页语速仅影响系统 TTS 朗读。")
            }
        }
        .navigationTitle("发音")
        .navigationBarTitleDisplayMode(.inline)
    }
}
