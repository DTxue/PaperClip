import Foundation

@main
struct VocabularyTestAIReportBuilderTests {
    static func main() {
        let firstEdit = VocabularyErrorPatternExtractor.extract(observed: "己然", expected: "已然")
        let secondEdit = VocabularyErrorPatternExtractor.extract(observed: "可己", expected: "可已")
        expect(firstEdit.first?.key == secondEdit.first?.key)
        expect(firstEdit.first?.position == 1 && secondEdit.first?.position == 2)
        let twoEdits = VocabularyErrorPatternExtractor.extract(observed: "己坏", expected: "已好")
        expect(twoEdits.count == 2 && Set(twoEdits.map(\.key)).count == 2)
        expect(VocabularyErrorPatternExtractor.extract(observed: "", expected: "已").isEmpty)
        expect(VocabularyErrorPatternExtractor.extract(observed: "abc", expected: "xyzq").isEmpty)
        expect(VocabularyErrorPatternExtractor.extract(observed: "abcd", expected: "abc").first?.key == "extra:d")
        expect(VocabularyErrorPatternExtractor.extract(observed: "abc", expected: "abcd").first?.key == "missing:d")
        let deckID = UUID()
        let cards = [UUID(), UUID()]
        let dates = [Date(timeIntervalSince1970: 1), Date(timeIntervalSince1970: 2), Date(timeIntervalSince1970: 3)]
        let judgements: [[Bool]] = [[false, true], [false, false], [true, false]]
        let sessions = judgements.enumerated().map { offset, results in
            makeSource(deckID: deckID, cards: cards, id: UUID(), date: dates[offset], results: results)
        }
        let request = VocabularyTestAIReportBuilder.request(
            deckID: deckID, kind: .spelling, sources: sessions, includeAnswerText: false
        )!
        expect(request.sessions.count == 3 && request.comparableQuestionCount == 2)
        expect(request.sessions.first?.id == sessions[0].id && request.sessions.last?.id == sessions[2].id)
        expect(request.evidence.contains { $0.category == .improved })
        expect(request.evidence.contains { $0.category == .repeatedError && $0.cardID == cards[1] })
        expect(!request.evidence.contains { $0.category == .repeatedError && $0.cardID == cards[0] })
        expect(request.evidence.contains { $0.category == .repeatedPattern })
        expect(Set(request.evidence.filter { $0.category == .repeatedPattern }.map(\.sessionID)).count >= 2)
        expect(request.evidence.contains { $0.category == .localErrorPattern })
        expect(request.evidence.allSatisfy { $0.observed == nil && $0.expected == nil })
        expect(Set(request.evidence.map(\.id)).count == request.evidence.count)

        let changedCard = VocabularyStudySessionItem(
            id: UUID(), cardID: cards[0], prompt: "changed", expectedAnswer: "answer A",
            isCorrect: true, recognizedText: "answer A", judgement: .correct
        )
        let ineligible = VocabularyTestAIReportSource(
            id: UUID(), deckID: deckID, kind: .spelling, completedAt: Date(timeIntervalSince1970: 4), totalCount: 1,
            correctCount: 1, duration: 10, items: [changedCard],
            completionEvidence: VocabularyStudySessionCompletionEvidence(
                testKind: VocabularyFormalTestKind.spelling.rawValue,
                frozenCardIDs: [cards[0]], questionFingerprints: ["changed"], batchCount: 1, resultVersion: 1
            )
        )
        expect(VocabularyTestAIReportBuilder.isProvablyComplete(ineligible, deckID: deckID, kind: .spelling))
        let changedRequest = VocabularyTestAIReportBuilder.request(
            deckID: deckID, kind: .spelling, sources: sessions + [ineligible], includeAnswerText: true
        )
        expect(changedRequest?.comparableQuestionCount == 0)
        expect(changedRequest?.evidence.contains(where: { $0.observed != nil && $0.expected != nil }) == true)
        let textRequest = VocabularyTestAIReportBuilder.request(
            deckID: deckID, kind: .spelling, sources: sessions, includeAnswerText: true
        )!
        expect(VocabularyTestAIReportCacheKey.make(request: request)
            != VocabularyTestAIReportCacheKey.make(request: textRequest))
        let legacy = VocabularyTestAIReportSource(
            id: UUID(), deckID: deckID, kind: .spelling, completedAt: Date(), totalCount: 1,
            correctCount: 1, duration: nil,
            items: [VocabularyStudySessionItem(
                cardID: cards[0], prompt: "提示", expectedAnswer: "答案", isCorrect: true, judgement: .correct
            )], completionEvidence: nil
        )
        expect(!VocabularyTestAIReportBuilder.isProvablyComplete(legacy, deckID: deckID, kind: .spelling))
        expect(VocabularyTestAIReportBuilder.eligibleHistoricalSources(
            sessions + [legacy], through: legacy.id, deckID: deckID, kind: .spelling
        ).isEmpty)
        expect(VocabularyTestAIReportBuilder.eligibleHistoricalSources(
            sessions, through: sessions[1].id, deckID: deckID, kind: .spelling
        ).map(\.id) == [sessions[0].id, sessions[1].id])
        let nonconsecutiveRepeat = [
            makeSource(deckID: deckID, cards: cards, id: UUID(), date: dates[0], results: [false, true]),
            makeSource(deckID: deckID, cards: cards, id: UUID(), date: dates[1], results: [true, false]),
            makeSource(deckID: deckID, cards: cards, id: UUID(), date: dates[2], results: [false, true])
        ]
        let repeatedRequest = VocabularyTestAIReportBuilder.request(
            deckID: deckID, kind: .spelling, sources: nonconsecutiveRepeat, includeAnswerText: false
        )!
        expect(repeatedRequest.evidence.contains { $0.category == .repeatedError && $0.cardID == cards[0] })
        let wrongWrongCorrect = [
            makeSource(deckID: deckID, cards: cards, id: UUID(), date: dates[0], results: [false, true]),
            makeSource(deckID: deckID, cards: cards, id: UUID(), date: dates[1], results: [false, true]),
            makeSource(deckID: deckID, cards: cards, id: UUID(), date: dates[2], results: [true, true])
        ]
        let recoveredRequest = VocabularyTestAIReportBuilder.request(
            deckID: deckID, kind: .spelling, sources: wrongWrongCorrect, includeAnswerText: false
        )!
        expect(!recoveredRequest.evidence.contains { $0.category == .repeatedError && $0.cardID == cards[0] })
        let twoSessions = VocabularyTestAIReportBuilder.request(
            deckID: deckID, kind: .spelling, sources: Array(nonconsecutiveRepeat.prefix(2)), includeAnswerText: false
        )!
        expect(!twoSessions.evidence.contains { $0.category == .repeatedError })
        let unrelatedCardIDs = cards + [UUID()]
        let unrelatedSameLabel = unrelatedCardIDs.enumerated().map { offset, cardID in
            makeSource(
                deckID: deckID, cards: [cardID], id: UUID(),
                date: dates[offset], results: [false], wrongText: "wrong"
            )
        }
        let unrelatedPatternRequest = VocabularyTestAIReportBuilder.request(
            deckID: deckID, kind: .spelling, sources: unrelatedSameLabel, includeAnswerText: false
        )!
        expect(!unrelatedPatternRequest.evidence.contains { $0.category == .repeatedPattern })
        expect(VocabularyTestAIReportBuilder.request(
            deckID: UUID(), kind: .spelling, sources: sessions, includeAnswerText: true
        ) == nil)
        print("VocabularyTestAIReportBuilderTests: passed")
    }

    private static func makeSource(
        deckID: UUID,
        cards: [UUID],
        id: UUID,
        date: Date,
        results: [Bool],
        wrongText: String? = nil
    ) -> VocabularyTestAIReportSource {
        let items = cards.enumerated().map { index, cardID in
            VocabularyStudySessionItem(
                id: UUID(), cardID: cardID, prompt: "definition \(index)",
                expectedAnswer: "answer a\(index)", isCorrect: results[index],
                recognizedText: results[index] ? "answer a\(index)" : (wrongText ?? "answer x\(index)"),
                comment: results[index] ? "正确" : "本地拼写差异", judgement: results[index] ? .correct : .incorrect
            )
        }
        return VocabularyTestAIReportSource(
            id: id, deckID: deckID, kind: .spelling, completedAt: date,
            totalCount: cards.count, correctCount: results.filter { $0 }.count,
            duration: 42, items: items,
            completionEvidence: VocabularyStudySessionCompletionEvidence(
                testKind: VocabularyFormalTestKind.spelling.rawValue,
                frozenCardIDs: cards,
                questionFingerprints: cards.enumerated().map { index, _ in "spelling\u{0}spelling\u{0}definition \(index)\u{0}answer a\(index)\u{0}" },
                batchCount: 2, resultVersion: 3
            )
        )
    }

    private static func expect(_ value: @autoclosure () -> Bool) {
        if !value() { fatalError("report evidence regression") }
    }
}
