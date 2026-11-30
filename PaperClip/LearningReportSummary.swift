import Foundation

enum LearningReportActivity: String, Codable {
    case flashcard
    case wordBank
    case vocabularyTest
}

enum LearningReportErrorType: String, Codable, CaseIterable {
    case missingCharacter
    case extraCharacter
    case characterSubstitution
    case orderError
}

struct VocabularyTestReportRecord: Codable, Equatable {
    struct Question: Codable, Equatable {
        let id: UUID
        let cardID: UUID
        let prompt: String
        let expectedAnswer: String
        let recognizedText: String
        let isCorrect: Bool
        let judgement: String
        let comment: String
        let drawingData: Data
    }

    let deckID: UUID
    let kind: String
    let startedAt: Date
    let duration: TimeInterval
    let selectionDescription: String?
    let questions: [Question]
    var isComplete: Bool? = nil
    var plannedQuestionCount: Int? = nil
    var stages: [VocabularyTestStage]? = nil
}

/// The data written to the authorized report folder.
struct LearningReportSummary: Codable, Equatable {
    let version: Int
    let activityID: UUID
    let activity: LearningReportActivity
    let completedAt: Date
    let deckName: String
    let totalCount: Int
    let correctCount: Int
    let incorrectCount: Int
    let durationSeconds: Int?
    let testRecord: VocabularyTestReportRecord?
    var aiErrorTypes: [LearningReportErrorType]?

    init(
        activityID: UUID,
        activity: LearningReportActivity,
        completedAt: Date,
        deckName: String,
        totalCount: Int,
        correctCount: Int,
        incorrectCount: Int,
        durationSeconds: Int? = nil,
        aiErrorTypes: [LearningReportErrorType]? = nil,
        testRecord: VocabularyTestReportRecord? = nil
    ) {
        self.version = testRecord == nil ? 1 : 2
        self.activityID = activityID
        self.activity = activity
        self.completedAt = completedAt
        self.deckName = deckName
        self.totalCount = totalCount
        self.correctCount = correctCount
        self.incorrectCount = incorrectCount
        self.durationSeconds = durationSeconds
        self.aiErrorTypes = aiErrorTypes
        self.testRecord = testRecord
    }

    var exportFilename: String {
        "\(activity.rawValue)-\(activityID.uuidString).json"
    }

    func exportJSON() throws -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(decoding: try encoder.encode(self), as: UTF8.self) + "\n"
    }
}
