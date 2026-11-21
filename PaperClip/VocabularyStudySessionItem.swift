import Foundation

enum VocabularyTestJudgement: String, Codable, Hashable {
    case correct
    case incorrect
    case unanswered
    case recognitionFailed
}

struct VocabularyStudySessionItem: Codable, Identifiable {
    var id: UUID
    var cardID: UUID
    var prompt: String
    var expectedAnswer: String
    var isCorrect: Bool
    var recognizedText: String
    var comment: String
    var judgement: VocabularyTestJudgement?
    var handwritingAttemptID: UUID?
    var correctionAttemptIDs: [UUID]?

    init(
        id: UUID = UUID(),
        cardID: UUID,
        prompt: String,
        expectedAnswer: String,
        isCorrect: Bool,
        recognizedText: String = "",
        comment: String = "",
        judgement: VocabularyTestJudgement? = nil,
        handwritingAttemptID: UUID? = nil,
        correctionAttemptIDs: [UUID]? = nil
    ) {
        self.id = id
        self.cardID = cardID
        self.prompt = prompt
        self.expectedAnswer = expectedAnswer
        self.isCorrect = isCorrect
        self.recognizedText = recognizedText
        self.comment = comment
        self.judgement = judgement
        self.handwritingAttemptID = handwritingAttemptID
        self.correctionAttemptIDs = correctionAttemptIDs
    }

    /// Resolves new explicit outcomes first, then only the legacy cases whose
    /// stored fields contain enough evidence to classify safely.
    var resolvedTestJudgement: VocabularyTestJudgement? {
        if let judgement { return judgement }
        if isCorrect { return .correct }
        switch comment {
        case "未作答": return .unanswered
        case "未识别到答案": return .recognitionFailed
        case "批改结果缺失", "标准答案缺失": return nil
        default:
            if comment.hasPrefix("识别失败：") { return .recognitionFailed }
            guard !recognizedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !expectedAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return nil }
            return .incorrect
        }
    }
}
