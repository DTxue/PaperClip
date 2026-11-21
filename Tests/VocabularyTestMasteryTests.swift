import Foundation

@main
struct VocabularyTestMasteryTests {
    static func main() throws {
        try testLegacySessionItemDecodesWithoutJudgement()
        try testConfirmedItemsFromLegacyPartialFormalSessionCount()
        testMasteryThresholdAndWrongAnswerReset()
        testUnansweredAndRecognitionFailureDoNotChangeStreak()
        testTestKindsAreTrackedSeparately()
        testDuplicatePerSessionCountsAtMostOnce()
        testSameTimeSessionsUseStableIDOrder()
        print("VocabularyTestMasteryTests: 7 passed")
    }

    private static func testLegacySessionItemDecodesWithoutJudgement() throws {
        let data = Data(#"{"id":"00000000-0000-0000-0000-000000000001","cardID":"00000000-0000-0000-0000-000000000002","prompt":"提示","expectedAnswer":"答案","isCorrect":false,"recognizedText":"錯字","comment":"拼写错误"}"#.utf8)
        let item = try JSONDecoder().decode(VocabularyStudySessionItem.self, from: data)
        expect(item.judgement == nil)
        expect(item.resolvedTestJudgement == .incorrect)
    }

    private static func testConfirmedItemsFromLegacyPartialFormalSessionCount() throws {
        let cardID = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!
        let item = VocabularyStudySessionItem(
            cardID: cardID,
            prompt: "提示",
            expectedAnswer: "答案",
            isCorrect: true,
            judgement: .correct
        )
        let complete = VocabularyTestMasterySessionInput(
            sessionID: UUID(uuidString: "00000000-0000-0000-0000-000000000011")!,
            endedAt: .now,
            kind: "测验",
            totalCount: 1,
            items: [item]
        )
        let partial = VocabularyTestMasterySessionInput(
            sessionID: UUID(),
            endedAt: .now,
            kind: "测验",
            totalCount: 3,
            items: [item,
                VocabularyStudySessionItem(cardID: UUID(), prompt: "提示2", expectedAnswer: "答案2", isCorrect: false, recognizedText: "错字", comment: "拼写错误"),
                VocabularyStudySessionItem(cardID: UUID(), prompt: "提示3", expectedAnswer: "答案3", isCorrect: false, comment: "未作答")]
        )
        let learning = VocabularyTestMasterySessionInput(
            sessionID: UUID(),
            endedAt: .now,
            kind: "学习",
            totalCount: 1,
            items: [item]
        )
        let records = VocabularyTestMasteryCalculator.records(from: [complete, partial, learning])
        expect(records.count == 3)
        expect(records[0].judgement == .correct)
        expect(records[0].testKind == .spelling)
    }

    private static func testMasteryThresholdAndWrongAnswerReset() {
        let first = record(day: 1, judgement: .incorrect)
        let second = record(day: 2, judgement: .correct)
        let third = record(day: 3, judgement: .correct)
        let fourth = record(day: 4, judgement: .correct)
        let key = VocabularyTestMasteryKey(cardID: first.cardID, testKind: .spelling)

        let qualified = VocabularyTestMasteryCalculator.calculate(records: [first, second, third, fourth])[key]
        expect(qualified == VocabularyTestMastery(correctCount: 3, incorrectCount: 1, consecutiveCorrectCount: 3))
        expect(qualified?.status == .mastered)

        let wrongAfterMastery = record(day: 5, judgement: .incorrect)
        let reset = VocabularyTestMasteryCalculator.calculate(records: [first, second, third, fourth, wrongAfterMastery])[key]
        expect(reset?.status == .reinforce)
        expect(reset?.consecutiveCorrectCount == 0)
        expect(reset?.correctCount == 3 && reset?.incorrectCount == 2)
    }

    private static func testUnansweredAndRecognitionFailureDoNotChangeStreak() {
        let records = [
            record(day: 1, judgement: .incorrect),
            record(day: 2, judgement: .correct),
            record(day: 3, judgement: .unanswered),
            record(day: 4, judgement: .recognitionFailed),
            record(day: 5, judgement: .correct),
            record(day: 6, judgement: .correct)
        ]
        let result = VocabularyTestMasteryCalculator.calculate(records: records).values.first
        expect(result == VocabularyTestMastery(correctCount: 3, incorrectCount: 1, consecutiveCorrectCount: 3))
    }

    private static func testTestKindsAreTrackedSeparately() {
        let spelling = record(day: 1, judgement: .correct, kind: .spelling)
        let definition = record(day: 1, judgement: .incorrect, kind: .englishDefinition)
        let result = VocabularyTestMasteryCalculator.calculate(records: [spelling, definition])
        expect(result[VocabularyTestMasteryKey(cardID: spelling.cardID, testKind: .spelling)]?.status == .reinforce)
        expect(result[VocabularyTestMasteryKey(cardID: spelling.cardID, testKind: .englishDefinition)]?.status == .reinforce)
        expect(result.count == 2)
    }

    private static func testDuplicatePerSessionCountsAtMostOnce() {
        let duplicate = record(day: 1, judgement: .correct)
        let otherQuestion = VocabularyTestJudgementRecord(
            sessionID: duplicate.sessionID,
            sessionEndedAt: duplicate.sessionEndedAt,
            cardID: duplicate.cardID,
            testKind: duplicate.testKind,
            judgement: .correct
        )
        let key = VocabularyTestMasteryKey(cardID: duplicate.cardID, testKind: duplicate.testKind)
        let result = VocabularyTestMasteryCalculator.calculate(records: [duplicate, otherQuestion])[key]
        expect(result?.correctCount == 1)
    }

    private static func testSameTimeSessionsUseStableIDOrder() {
        let cardID = UUID()
        let lowerID = UUID(uuidString: "00000000-0000-0000-0000-000000000010")!
        let higherID = UUID(uuidString: "00000000-0000-0000-0000-000000000020")!
        let date = Date(timeIntervalSince1970: 100)
        let records = [
            VocabularyTestJudgementRecord(sessionID: higherID, sessionEndedAt: date, cardID: cardID, testKind: .spelling, judgement: .incorrect),
            VocabularyTestJudgementRecord(sessionID: lowerID, sessionEndedAt: date, cardID: cardID, testKind: .spelling, judgement: .correct)
        ]
        let key = VocabularyTestMasteryKey(cardID: cardID, testKind: .spelling)
        let result = VocabularyTestMasteryCalculator.calculate(records: records)[key]
        expect(result?.consecutiveCorrectCount == 0)
    }

    private static func record(
        day: Int,
        judgement: VocabularyTestJudgement,
        kind: VocabularyFormalTestKind = .spelling
    ) -> VocabularyTestJudgementRecord {
        VocabularyTestJudgementRecord(
            sessionID: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", day))!,
            sessionEndedAt: Date(timeIntervalSince1970: TimeInterval(day)),
            cardID: UUID(uuidString: "10000000-0000-0000-0000-000000000001")!,
            testKind: kind,
            judgement: judgement
        )
    }

    private static func expect(_ condition: @autoclosure () -> Bool, file: StaticString = #file, line: UInt = #line) {
        guard condition() else { fatalError("Expectation failed", file: file, line: line) }
    }
}
