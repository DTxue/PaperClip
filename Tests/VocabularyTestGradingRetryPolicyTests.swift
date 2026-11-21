import Foundation

@main
struct VocabularyTestGradingRetryPolicyTests {
    static func main() {
        let prior = VocabularyGradingResult(items: [
            item(1, correct: true, comment: "正确", text: "A"),
            item(2, correct: false, comment: "识别失败：未识别到答案", text: "�"),
            item(3, correct: false, comment: "人工复核错误", text: "C"),
            item(4, correct: false, comment: "未作答", text: "")
        ])
        // Question offsets are zero-based because the grading request indexes
        // the selected cards and drawings using Array indices.
        let pendingOffsets = VocabularyTestGradingRetryPolicy.pendingQuestionOffsets(
            existingResult: prior, hasVisibleAnswers: [true, true, true, false, true]
        )
        expect(pendingOffsets == [1, 4])
        expect(VocabularyTestGradingRetryPolicy.pendingQuestionOffsets(
            existingResult: prior, hasVisibleAnswers: [true, true, true, false], supportsRecognitionRetry: false
        ).isEmpty)

        let merged = VocabularyTestGradingRetryPolicy.merge(
            existingResult: prior,
            retriedItems: [item(2, correct: false, comment: "识别失败：含有无法辨认字符", text: "�"),
                           item(5, correct: true, comment: "正确", text: "E")],
            targetQuestionOffsets: pendingOffsets, totalQuestionCount: 5
        )
        expect(merged.items.map(\.index) == [1, 2, 3, 4, 5])
        expect(merged.items[0].isCorrect && merged.items[0].recognizedText == "A")
        expect(merged.items[2].comment == "人工复核错误")
        expect(merged.items[4].isCorrect)

        expect(!VocabularyTestGradingRetryPolicy.mayRevealReferenceAnswer(for: nil))
        expect(!VocabularyTestGradingRetryPolicy.mayRevealReferenceAnswer(for: item(1, correct: false, comment: "未作答", text: "")))
        expect(!VocabularyTestGradingRetryPolicy.mayRevealReferenceAnswer(for: item(1, correct: false, comment: "识别失败：待确认", text: "�")))
        expect(VocabularyTestGradingRetryPolicy.mayRevealReferenceAnswer(for: item(1, correct: true, comment: "正确", text: "A")))
        expect(VocabularyTestGradingRetryPolicy.mayRevealReferenceAnswer(for: item(1, correct: false, comment: "答案不一致", text: "B")))
        print("VocabularyTestGradingRetryPolicyTests: 5 passed")
    }

    private static func item(_ index: Int, correct: Bool, comment: String, text: String) -> VocabularyGradingItem {
        VocabularyGradingItem(index: index, isCorrect: correct, comment: comment, recognizedText: text)
    }
    private static func expect(_ condition: @autoclosure () -> Bool) { if !condition() { fatalError("expectation failed") } }
}
