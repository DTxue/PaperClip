// Regression scenarios adapted from the local Redo project.
import Foundation

@main
struct RedoCollectionMarkupTests {
    static func main() throws {
        let envelope = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/Fixtures/RedoCollection/cylinder-ocr.json"))) as! [String:Any]
        let captured = envelope["markdown"] as! String
        let repairedCapture = RedoCollectionQuestionMarkup.wrappingPlainRecognition(captured, type: .fillBlank)
        let capturedContent = try RedoCollectionQuestionMarkup.parse(repairedCapture, expectedType: .fillBlank)
        precondition(capturedContent.blankIDs == ["1"])
        precondition(capturedContent.stemMarkdown.contains("{{visual:visual_1}}"))
        precondition(RedoCollectionQuestionMarkup.wrappingPlainRecognition(repairedCapture, type: .fillBlank) == repairedCapture)
        let mixed = "已有 {{blank:1}}，再填 ______，公式 $x_{__}$，图 {{visual:some__id}}"
        let mixedResult = RedoCollectionQuestionMarkup.wrappingPlainRecognition(mixed, type: .fillBlank)
        precondition(mixedResult.contains("{{blank:2}}"))
        precondition(mixedResult.contains("$x_{__}$") && mixedResult.contains("{{visual:some__id}}"))
        print("PASS: captured structured fill-blank repaired; existing IDs, math and visual placeholders preserved")
        let source = """
        :::redo-question type=choice version=1
        :::stem
        长30米、宽20米的花园，如图所示。
        :::
        :::option id=A
        3,2
        :::
        :::option id=B
        5,4
        :::
        :::end-redo-question
        """
        let placeholder = "{{visual:manual_diagram}}"
        let old = source + "\n\n" + placeholder
        precondition(!RedoCollectionQuestionMarkup.displayMarkdown(old, expectedType: .choice).contains(placeholder), "Reproduce lost trailing diagram")
        for input in [source, old] {
            let repaired = RedoCollectionQuestionMarkup.ensuringVisualPlaceholder("manual_diagram", in: input)
            let content = try RedoCollectionQuestionMarkup.parse(repaired, expectedType: .choice)
            precondition(content.stemMarkdown.contains(placeholder))
            precondition(content.options.count == 2)
            let displayed = RedoCollectionQuestionMarkup.displayMarkdown(repaired, expectedType: .choice)
            precondition(displayed.components(separatedBy: placeholder).count == 2)
            precondition(displayed.range(of: placeholder)!.lowerBound < displayed.range(of: "A. 3,2")!.lowerBound)
            precondition(RedoCollectionQuestionMarkup.ensuringVisualPlaceholder("manual_diagram", in: repaired) == repaired)
        }
        let plain = "桌子的高度是______cm.\n{{visual:visual_1}}"
        let wrapped = RedoCollectionQuestionMarkup.wrappingPlainRecognition(plain, type: .fillBlank)
        let parsed = try RedoCollectionQuestionMarkup.parse(wrapped, expectedType: .fillBlank)
        precondition(parsed.blankIDs == ["1"])
        precondition(parsed.stemMarkdown.contains("{{visual:visual_1}}"))
        precondition(RedoCollectionQuestionMarkup.wrappingPlainRecognition(wrapped, type: .fillBlank) == wrapped)
        precondition(RedoCollectionQuestionMarkup.wrappingPlainRecognition(plain, type: .choice) == plain)
        print("PASS: plain fill-blank response becomes valid markup; choice content is not guessed")
        let positioned = RedoCollectionQuestionMarkup.insertingVisualPlaceholder("clip_1", into: source, atStemLine: 0)
        let positionedContent = try RedoCollectionQuestionMarkup.parse(positioned, expectedType: .choice)
        precondition(positionedContent.stemMarkdown.hasPrefix("{{visual:clip_1}}\n"))
        precondition(positionedContent.options.count == 2)
        precondition(RedoCollectionQuestionMarkup.visualPlaceholders(in: positioned) == ["clip_1"])
        precondition(RedoCollectionQuestionMarkup.insertingVisualPlaceholder("clip_2", into: positioned, atStemLine: 1).contains("{{visual:clip_2}}"))
        print("PASS: original-image placeholders insert at selected stem lines and leave choices intact")
        print("PASS: reproduced trailing-placeholder loss; repaired diagram appears once in stem before options")
        let before = source.replacingOccurrences(of: "长30米、宽20米的花园，如图所示。", with: "长30米、宽20米的花园，如图所示。\n{{visual:drawing_a}}")
        let recognized = source.replacingOccurrences(of: "长30米、宽20米的花园，如图所示。", with: "长30米、宽20米的花园，如图所示。\n已知花园长30米。")
        let moved = RedoCollectionQuestionMarkup.relocatingVisualPlaceholders(from: before, to: recognized)
        precondition(moved.unmatchedIDs.isEmpty)
        precondition(moved.markdown.range(of: "{{visual:drawing_a}}")!.lowerBound < moved.markdown.range(of: "已知花园")!.lowerBound)
        precondition(RedoCollectionQuestionMarkup.hasOneToOneVisualAssets(moved.markdown, assetIDs: ["drawing_a"]))
        let unrelated = source.replacingOccurrences(of: "长30米、宽20米的花园，如图所示。", with: "有一个新的几何问题。")
        let unmatched = RedoCollectionQuestionMarkup.relocatingVisualPlaceholders(from: before, to: unrelated)
        precondition(unmatched.unmatchedIDs == ["drawing_a"])
        let multipleBefore = before.replacingOccurrences(of: "{{visual:drawing_a}}", with: "{{visual:drawing_a}}\n{{visual:drawing_b}}\n第二小问\n{{visual:drawing_c}}")
        let multipleRecognized = recognized.replacingOccurrences(of: "已知花园长30米。", with: "第二小问")
        let multiple = RedoCollectionQuestionMarkup.relocatingVisualPlaceholders(from: multipleBefore, to: multipleRecognized)
        precondition(multiple.unmatchedIDs.isEmpty)
        precondition(multiple.markdown.contains("{{visual:drawing_a}}\n{{visual:drawing_b}}\n第二小问\n{{visual:drawing_c}}"))
        let repeated = multipleRecognized.replacingOccurrences(of: "第二小问", with: "第二小问\n第二小问")
        let ambiguous = RedoCollectionQuestionMarkup.relocatingVisualPlaceholders(from: multipleBefore, to: repeated)
        precondition(ambiguous.unmatchedIDs == ["drawing_c"])
        precondition(RedoCollectionQuestionMarkup.visualPlaceholders(in: ambiguous.markdown) == ["drawing_a", "drawing_b"])
        print("PASS: rerecognition preserves matched placeholder position, reports unmatched assets, and validates asset/token bijection")
    }
}
