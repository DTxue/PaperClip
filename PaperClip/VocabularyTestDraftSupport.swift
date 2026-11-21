import PencilKit
import UIKit

enum VocabularyTestBatchStatus: String, Equatable {
    case answering
    case grading
    case graded
    case failed
}

struct VocabularyTestBatch: Identifiable {
    let id: Int
    let startIndex: Int
    var cards: [VocabularyCard]
    var questionNumbers: [Int] = []
    var drawingLayouts: [VocabularyTestCanvasLayout] = []
    var drawings: [PKDrawing] = []
    var renderedImages: [UIImage?] = []
    var status: VocabularyTestBatchStatus = .answering
    var result: VocabularyGradingResult?
    var errorMessage: String?

}

struct VocabularyGradedQuestion: Identifiable {
    let globalIndex: Int
    let card: VocabularyCard
    let drawing: PKDrawing
    let image: UIImage?
    let item: VocabularyGradingItem?

    var id: UUID { card.id }
}

struct VocabularyTestViewSnapshot {
    let deckCards: [VocabularyCard]
    let gradedQuestions: [VocabularyGradedQuestion]
    let maximumQuestionCount: Int
    let totalQuestionCount: Int
    let completedQuestionCount: Int

    init(
        deckCards: [VocabularyCard],
        batches: [VocabularyTestBatch]
    ) {
        self.deckCards = deckCards

        gradedQuestions = VocabularyTestBatchProjection.gradedQuestions(from: batches)
        maximumQuestionCount = VocabularyTestQuestionCount.clamped(deckCards.count)
        totalQuestionCount = deckCards.count
        completedQuestionCount = batches.reduce(into: Set<UUID>()) { completed, batch in
            for (index, card) in batch.cards.enumerated() {
                guard let result = batch.result?.items.first(where: { $0.index == index + 1 }),
                      result.comment != "未作答",
                      result.comment != "未识别到答案",
                      !result.comment.hasPrefix("识别失败："),
                      result.comment != "批改结果缺失",
                      result.comment != "标准答案缺失",
                      result.isCorrect || result.comment == "人工复核错误"
                        || !result.recognizedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                else { continue }
                completed.insert(card.id)
            }
        }.count
    }
}
