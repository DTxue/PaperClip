import Foundation

@main
struct VocabularyTestSessionContractTests {
    @MainActor
    static func main() throws {
        testFiveBatchPercentagesUseFrozenTotalAndRemainingCap()
        testRoundingAndSmallCollections()
        testBatchSelectionPreservesFrozenQueueOrderAndRestoresActiveBatch()
        testPendingReviewQuestionsStayInTheirOriginalBatch()
        testPendingReviewLocatesSubmittedInkAcrossBatches()
        try testSessionSnapshotCodableRoundTrip()
        testActivityDurationPausesAndResumesWithoutDoubleCounting()
        print("VocabularyTestSessionContractTests: 7 passed")
    }

    private static func testFiveBatchPercentagesUseFrozenTotalAndRemainingCap() {
        expect(VocabularyTestBatchPercent.ten.questionCount(totalQuestionCount: 100, availableQuestionCount: 18) == 10)
        expect(VocabularyTestBatchPercent.thirty.questionCount(totalQuestionCount: 100, availableQuestionCount: 18) == 18)
        expect(VocabularyTestBatchPercent.fifty.questionCount(totalQuestionCount: 100, availableQuestionCount: 18) == 18)
        expect(VocabularyTestBatchPercent.seventy.questionCount(totalQuestionCount: 100, availableQuestionCount: 18) == 18)
        expect(VocabularyTestBatchPercent.all.questionCount(totalQuestionCount: 100, availableQuestionCount: 18) == 18)
    }

    private static func testRoundingAndSmallCollections() {
        expect(VocabularyTestBatchPercent.ten.questionCount(totalQuestionCount: 3, availableQuestionCount: 3) == 1)
        expect(VocabularyTestBatchPercent.ten.questionCount(totalQuestionCount: 1, availableQuestionCount: 1) == 1)
        expect(VocabularyTestBatchPercent.all.questionCount(totalQuestionCount: 0, availableQuestionCount: 0) == 0)
        expect(VocabularyTestBatchPercent.all.questionCount(totalQuestionCount: 20, availableQuestionCount: 0) == 0)
    }

    private static func testBatchSelectionPreservesFrozenQueueOrderAndRestoresActiveBatch() {
        let ids = (1...6).map { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", $0))! }
        let completed: Set<UUID> = [ids[0], ids[2]]
        let next = VocabularyTestBatchSelection.make(
            frozenQuestionIDs: ids,
            completedQuestionIDs: completed,
            percent: .thirty
        )
        expect(next.questionIDs == [ids[1], ids[3]])
        expect(next.totalQuestionCount == 6 && next.remainingQuestionCount == 4)

        let activeBatch = [ids[4], ids[1]]
        let resumed = VocabularyTestBatchSelection.make(
            frozenQuestionIDs: ids,
            completedQuestionIDs: completed,
            activeBatchQuestionIDs: activeBatch,
            percent: .all
        )
        expect(resumed.questionIDs == activeBatch)
    }

    private static func testPendingReviewQuestionsStayInTheirOriginalBatch() {
        let ids = (1...5).map { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", $0))! }
        let selection = VocabularyTestBatchSelection.make(
            frozenQuestionIDs: ids,
            completedQuestionIDs: [ids[0]],
            pendingReviewQuestionIDs: [ids[1]],
            percent: .all
        )
        expect(selection.questionIDs == [ids[2], ids[3], ids[4]])
        expect(selection.remainingQuestionCount == 4)
        expect(selection.selectableQuestionCount == 3)
    }

    private static func testPendingReviewLocatesSubmittedInkAcrossBatches() {
        let submissions = [
            VocabularyPendingReviewSubmission(batchIndex: 0, questionIndex: 6, submissionVersion: 1, hasInk: false, comment: "未作答"),
            VocabularyPendingReviewSubmission(batchIndex: 1, questionIndex: 2, submissionVersion: 2, hasInk: true, comment: "识别失败：未识别到答案"),
            VocabularyPendingReviewSubmission(batchIndex: 1, questionIndex: 3, submissionVersion: 2, hasInk: true, comment: "正确")
        ]
        let target = VocabularyPendingReviewLocator.first(in: submissions)
        expect(target?.batchIndex == 1 && target?.questionIndex == 2 && target?.submissionVersion == 2)
    }

    private static func testSessionSnapshotCodableRoundTrip() throws {
        let cardID = UUID(uuidString: "10000000-0000-0000-0000-000000000001")!
        let snapshot = VocabularyTestSessionSnapshot(
            sessionID: UUID(uuidString: "20000000-0000-0000-0000-000000000001")!,
            deckID: UUID(uuidString: "30000000-0000-0000-0000-000000000001")!,
            deckKind: "dictationChinese",
            testKind: .spelling,
            matchPolicy: .chineseDictation,
            usesChineseCharacterByCharacterRecognition: true,
            usesLocalChineseRecognition: false,
            startedAt: Date(timeIntervalSince1970: 123),
            questions: [VocabularyTestQuestionSnapshot(
                id: UUID(uuidString: "40000000-0000-0000-0000-000000000001")!,
                cardID: cardID,
                questionNumber: 1,
                term: "hello",
                definition: "你好",
                englishDefinition: "a greeting",
                alternativeAnswersText: "嗨"
            )],
            selectedBatchPercent: .thirty,
            activeDuration: 32.5,
            lastActivityCheckpointAt: Date(timeIntervalSince1970: 155),
            currentBatchID: 2,
            currentQuestionID: UUID(uuidString: "40000000-0000-0000-0000-000000000001")!,
            currentCanvasLayout: VocabularyTestCanvasLayout(width: 800, height: 600),
            resultVersion: 3
        )
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(VocabularyTestSessionSnapshot.self, from: data)
        expect(decoded == snapshot)
        expect(decoded.matchPolicy == .chineseDictation)
        expect(decoded.usesChineseCharacterByCharacterRecognition && !decoded.usesLocalChineseRecognition)
        expect(decoded.currentCanvasLayout == VocabularyTestCanvasLayout(width: 800, height: 600))
    }

    @MainActor
    private static func testActivityDurationPausesAndResumesWithoutDoubleCounting() {
        var now: TimeInterval = 100
        let tracker = VocabularyTestActiveDurationTracker(uptime: { now })
        tracker.resume()
        now = 104
        expect(tracker.duration == 4)
        tracker.pause()
        now = 120
        expect(tracker.duration == 4)
        tracker.resume()
        now = 123
        tracker.pause()
        expect(tracker.duration == 7)
        tracker.restore(accumulatedDuration: 7)
        tracker.resume()
        now = 130
        tracker.pause()
        expect(tracker.duration == 14)
    }

    private static func expect(_ condition: @autoclosure () -> Bool, file: StaticString = #file, line: UInt = #line) {
        guard condition() else { fatalError("Expectation failed", file: file, line: line) }
    }
}
