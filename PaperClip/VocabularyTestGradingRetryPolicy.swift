import Foundation

enum VocabularyTestGradingRetryPolicy {
    static func pendingQuestionIndices(
        existingResult: VocabularyGradingResult?,
        hasVisibleAnswers: [Bool],
        supportsRecognitionRetry: Bool = true
    ) -> [Int] {
        guard supportsRecognitionRetry else { return [] }
        let itemsByIndex = Dictionary(existingResult?.items.map { ($0.index, $0) } ?? [], uniquingKeysWith: { first, _ in first })
        return hasVisibleAnswers.indices.compactMap { offset in
            guard hasVisibleAnswers[offset] else { return nil }
            let questionIndex = offset + 1
            guard let item = itemsByIndex[questionIndex] else { return questionIndex }
            if item.comment.hasPrefix("识别失败：") {
                return item.comment.contains("此默写类型需人工确认") ? nil : questionIndex
            }
            if item.comment == "批改结果缺失" { return questionIndex }
            return nil
        }
    }

    static func merge(
        existingResult: VocabularyGradingResult?,
        retriedItems: [VocabularyGradingItem],
        targetQuestionIndices: [Int],
        totalQuestionCount: Int
    ) -> VocabularyGradingResult {
        var itemsByIndex = Dictionary(existingResult?.items.map { ($0.index, $0) } ?? [], uniquingKeysWith: { first, _ in first })
        let targets = Set(targetQuestionIndices)
        for item in retriedItems where targets.contains(item.index)
            && item.index > 0 && item.index <= totalQuestionCount {
            itemsByIndex[item.index] = item
        }
        let items = totalQuestionCount > 0
            ? (1...totalQuestionCount).compactMap { itemsByIndex[$0] }
            : []
        return VocabularyGradingResult(items: items)
    }

    static func mayRevealReferenceAnswer(for item: VocabularyGradingItem?) -> Bool {
        guard let item else { return false }
        if item.comment == "未作答" || item.comment == "未识别到答案"
            || item.comment == "批改结果缺失" || item.comment == "标准答案缺失"
            || item.comment.hasPrefix("识别失败：") {
            return false
        }
        return item.isCorrect || item.comment == "人工复核错误"
            || !item.recognizedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
