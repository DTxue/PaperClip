import Foundation

@main
struct VocabularyStudyQueueBuilderTests {
    static func main() {
        let deckID = UUID()
        let reinforce = VocabularyCard(deckID: deckID, term: "reinforce", definition: "待巩固")
        let mastered = VocabularyCard(deckID: deckID, term: "mastered", definition: "已掌握")
        let unmeasured = VocabularyCard(deckID: deckID, term: "unmeasured", definition: "未测")
        let otherDirectionOnly = VocabularyCard(deckID: deckID, term: "other", definition: "仅英文释义")
        let base = Date(timeIntervalSince1970: 1_000)
        let records = [
            record(day: 1, card: reinforce.id, date: base, judgement: .incorrect),
            record(day: 2, card: mastered.id, date: base, judgement: .correct),
            record(day: 3, card: mastered.id, date: base.addingTimeInterval(1), judgement: .correct),
            record(day: 4, card: mastered.id, date: base.addingTimeInterval(2), judgement: .correct),
            VocabularyTestJudgementRecord(
                sessionID: UUID(), sessionEndedAt: base, cardID: otherDirectionOnly.id,
                testKind: .englishDefinition, judgement: .incorrect
            )
        ]
        let queue = VocabularyStudyQueueBuilder.buildQueue(
            cards: [mastered, reinforce, unmeasured, otherDirectionOnly],
            records: records,
            maximumQueueCount: 10
        )
        expect(queue.map(\.id) == [reinforce.id, unmeasured.id, otherDirectionOnly.id])
        expect(VocabularyStudyQueueBuilder.buildQueue(cards: [reinforce], records: records, maximumQueueCount: 0).isEmpty)
        print("VocabularyStudyQueueBuilderTests: 2 passed")
    }

    private static func record(day: Int, card: UUID, date: Date, judgement: VocabularyTestJudgement) -> VocabularyTestJudgementRecord {
        VocabularyTestJudgementRecord(
            sessionID: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", day))!,
            sessionEndedAt: date.addingTimeInterval(TimeInterval(day)),
            cardID: card,
            testKind: .spelling,
            judgement: judgement
        )
    }

    private static func expect(_ condition: @autoclosure () -> Bool) {
        guard condition() else { fatalError("Expectation failed") }
    }
}
