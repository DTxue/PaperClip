import SwiftUI

struct RedoCollectionSettingsView: View {
    @State private var type: RedoCollectionQuestionType = .choice
    @State private var prompt = ""

    var body: some View {
        Form {
            Section {
                NavigationLink("AI API 设置", destination: AISettingsView())
                LabeledContent("识别服务", value: "豆包")
            } footer: {
                Text("使用 PaperClip 中已有的豆包 API Key 和模型设置。识别时仅发送题干文字转录请求，遮挡只作用于识别副本。")
            }
            Section("题型识别提示词") {
                Picker("题型", selection: $type) {
                    ForEach(RedoCollectionQuestionType.allCases) { Text($0.rawValue).tag($0) }
                }
                TextEditor(text: $prompt)
                    .font(.system(.body, design: .monospaced)).frame(minHeight: 220)
                Button("恢复当前题型默认值") {
                    UserDefaults.standard.removeObject(forKey: key)
                    prompt = RedoCollectionPromptLibrary.defaults[type] ?? ""
                }
            }
        }
        .navigationTitle("错题收集设置")
        .onAppear { loadPrompt() }
        .onChange(of: type) { _, _ in loadPrompt() }
        .onChange(of: prompt) { _, value in
            if value == RedoCollectionPromptLibrary.defaults[type] {
                UserDefaults.standard.removeObject(forKey: key)
            } else {
                UserDefaults.standard.set(value, forKey: key)
            }
        }
    }

    private var key: String { "redoCollection.prompt.\(type.rawValue)" }
    private func loadPrompt() {
        prompt = UserDefaults.standard.string(forKey: key) ?? RedoCollectionPromptLibrary.defaults[type] ?? ""
    }
}
