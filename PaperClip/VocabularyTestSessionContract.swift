import Foundation

struct VocabularyPendingReviewSubmission {
    let batchIndex: Int
    let questionIndex: Int
    let submissionVersion: Int
    let hasInk: Bool
    let comment: String?
}

enum VocabularyPendingReviewLocator {
    static func first(in submissions: [VocabularyPendingReviewSubmission]) -> VocabularyPendingReviewSubmission? {
        submissions.first { $0.hasInk && $0.comment?.hasPrefix("识别失败：") == true }
    }
}

enum VocabularyTestBatchPercent: Int, Codable, CaseIterable, Identifiable {
    case ten = 10
    case thirty = 30
    case fifty = 50
    case seventy = 70
    case all = 100

    var id: Int { rawValue }

    func questionCount(totalQuestionCount: Int, availableQuestionCount: Int) -> Int {
        let total = max(0, totalQuestionCount)
        let available = max(0, availableQuestionCount)
        let requested = (total / 100) * rawValue + ((total % 100) * rawValue + 99) / 100
        return min(available, requested)
    }
}

struct VocabularyTestBatchSelection: Equatable {
    let questionIDs: [UUID]
    let totalQuestionCount: Int
    let remainingQuestionCount: Int
    let selectableQuestionCount: Int

    static func make(
        frozenQuestionIDs: [UUID],
        completedQuestionIDs: Set<UUID>,
        activeBatchQuestionIDs: [UUID] = [],
        pendingReviewQuestionIDs: Set<UUID> = [],
        percent: VocabularyTestBatchPercent
    ) -> VocabularyTestBatchSelection {
        if !activeBatchQuestionIDs.isEmpty {
            return VocabularyTestBatchSelection(
                questionIDs: activeBatchQuestionIDs,
                totalQuestionCount: frozenQuestionIDs.count,
                remainingQuestionCount: frozenQuestionIDs.filter { !completedQuestionIDs.contains($0) }.count,
                selectableQuestionCount: activeBatchQuestionIDs.count
            )
        }

        let availableIDs = frozenQuestionIDs.filter {
            !completedQuestionIDs.contains($0) && !pendingReviewQuestionIDs.contains($0)
        }
        let remainingCount = frozenQuestionIDs.filter { !completedQuestionIDs.contains($0) }.count
        let count = percent.questionCount(
            totalQuestionCount: frozenQuestionIDs.count,
            availableQuestionCount: availableIDs.count
        )
        return VocabularyTestBatchSelection(
            questionIDs: Array(availableIDs.prefix(count)),
            totalQuestionCount: frozenQuestionIDs.count,
            remainingQuestionCount: remainingCount,
            selectableQuestionCount: availableIDs.count
        )
    }
}

struct VocabularyTestQuestionSnapshot: Codable, Equatable, Identifiable {
    let id: UUID
    let cardID: UUID
    let questionNumber: Int
    let term: String
    let definition: String
    let englishDefinition: String
    let alternativeAnswersText: String

    init(
        id: UUID = UUID(),
        cardID: UUID,
        questionNumber: Int,
        term: String,
        definition: String,
        englishDefinition: String,
        alternativeAnswersText: String
    ) {
        self.id = id
        self.cardID = cardID
        self.questionNumber = questionNumber
        self.term = term
        self.definition = definition
        self.englishDefinition = englishDefinition
        self.alternativeAnswersText = alternativeAnswersText
    }

}

struct VocabularyTestCanvasLayout: Codable, Equatable {
    let width: Double
    let height: Double

    init(width: Double, height: Double) {
        self.width = max(0, width)
        self.height = max(0, height)
    }

    var isUsable: Bool { width > 0 && height > 0 }
}

struct VocabularyTestSessionSnapshot: Codable, Equatable {
    static let currentVersion = 1

    var version: Int
    var sessionID: UUID
    var deckID: UUID
    var deckKind: String
    var testKind: VocabularyHandwritingTestKind
    var matchPolicy: VocabularyAnswerMatchPolicy
    var usesChineseCharacterByCharacterRecognition: Bool
    var usesLocalChineseRecognition: Bool
    var startedAt: Date
    var questions: [VocabularyTestQuestionSnapshot]
    var selectedBatchPercent: VocabularyTestBatchPercent?
    var activeDuration: TimeInterval
    var lastActivityCheckpointAt: Date?
    var currentBatchID: Int?
    var currentQuestionID: UUID?
    var currentCanvasLayout: VocabularyTestCanvasLayout?
    var resultVersion: Int

    init(
        version: Int = currentVersion,
        sessionID: UUID = UUID(),
        deckID: UUID,
        deckKind: String = "word",
        testKind: VocabularyHandwritingTestKind,
        matchPolicy: VocabularyAnswerMatchPolicy = .spelling,
        usesChineseCharacterByCharacterRecognition: Bool = false,
        usesLocalChineseRecognition: Bool = true,
        startedAt: Date = .now,
        questions: [VocabularyTestQuestionSnapshot],
        selectedBatchPercent: VocabularyTestBatchPercent? = nil,
        activeDuration: TimeInterval = 0,
        lastActivityCheckpointAt: Date? = nil,
        currentBatchID: Int? = nil,
        currentQuestionID: UUID? = nil,
        currentCanvasLayout: VocabularyTestCanvasLayout? = nil,
        resultVersion: Int = 0
    ) {
        self.version = version
        self.sessionID = sessionID
        self.deckID = deckID
        self.deckKind = deckKind
        self.testKind = testKind
        self.matchPolicy = matchPolicy
        self.usesChineseCharacterByCharacterRecognition = usesChineseCharacterByCharacterRecognition
        self.usesLocalChineseRecognition = usesLocalChineseRecognition
        self.startedAt = startedAt
        self.questions = questions
        self.selectedBatchPercent = selectedBatchPercent
        self.activeDuration = max(0, activeDuration)
        self.lastActivityCheckpointAt = lastActivityCheckpointAt
        self.currentBatchID = currentBatchID
        self.currentQuestionID = currentQuestionID
        self.currentCanvasLayout = currentCanvasLayout
        self.resultVersion = max(0, resultVersion)
    }
}

@MainActor
final class VocabularyTestActiveDurationTracker {
    private let uptime: () -> TimeInterval
    private var accumulatedDuration: TimeInterval = 0
    private var activeSinceUptime: TimeInterval?

    init(uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.uptime = uptime
    }

    func restore(accumulatedDuration: TimeInterval) {
        self.accumulatedDuration = max(0, accumulatedDuration)
        activeSinceUptime = nil
    }

    func reset() {
        accumulatedDuration = 0
        activeSinceUptime = nil
    }

    func resume() {
        guard activeSinceUptime == nil else { return }
        activeSinceUptime = uptime()
    }

    func pause() {
        guard let activeSinceUptime else { return }
        accumulatedDuration += max(0, uptime() - activeSinceUptime)
        self.activeSinceUptime = nil
    }

    var duration: TimeInterval {
        guard let activeSinceUptime else { return accumulatedDuration }
        return accumulatedDuration + max(0, uptime() - activeSinceUptime)
    }
}

