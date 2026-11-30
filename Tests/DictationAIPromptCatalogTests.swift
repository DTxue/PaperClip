import Foundation

@main
struct DictationAIPromptCatalogTests {
    static func main() throws {
        let markdown = try String(contentsOfFile: "Docs/Dictation-AI-Prompts.md", encoding: .utf8)
        expect(DictationAIPromptCatalog.handwritingVersion == "dictation-handwriting-v1")
        expect(DictationAIPromptCatalog.gridCharacterVersion == "dictation-grid-character-v1")
        expect(DictationAIPromptCatalog.completedReportVersion == "dictation-completed-report-v2")
        expect(DictationAIPromptCatalog.handwritingTemplate == promptBlock(after: "## 整图笔迹转写", in: markdown))
        expect(DictationAIPromptCatalog.gridCharacterPrompt == promptBlock(after: "## 单格笔迹转写", in: markdown))
        expect(DictationAIPromptCatalog.completedReportPrompt == promptBlock(after: "## 完整测验报告", in: markdown))
        let rendered = DictationAIPromptCatalog.handwritingPrompt(count: 2, language: "简体中文")
        expect(rendered.contains("本次共有 2 题。语言提示为 简体中文。"))
        expect(!rendered.contains("{{COUNT}}") && !rendered.contains("{{LANGUAGE}}"))
        print("DictationAIPromptCatalogTests: 6 passed")
    }

    private static func promptBlock(after heading: String, in markdown: String) -> String {
        guard let headingRange = markdown.range(of: heading),
              let opening = markdown[headingRange.upperBound...].range(of: "~~~text\n"),
              let closing = markdown[opening.upperBound...].range(of: "\n~~~") else {
            fatalError("Prompt block missing after \(heading)")
        }
        return String(markdown[opening.upperBound..<closing.lowerBound])
    }

    private static func expect(_ value: @autoclosure () -> Bool) {
        if !value() { fatalError("prompt catalog does not match reviewer source") }
    }
}
