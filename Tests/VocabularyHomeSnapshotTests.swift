import Foundation

@main
struct VocabularyHomeSnapshotTests {
    static func main() {
        let deckID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let otherDeckID = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
        let masteredID = UUID(uuidString: "00000000-0000-0000-0000-000000000101")!
        let reinforceID = UUID(uuidString: "00000000-0000-0000-0000-000000000102")!
        let unmeasuredID = UUID(uuidString: "00000000-0000-0000-0000-000000000103")!
        let now = Date(timeIntervalSince1970: 1_000)
        let records = [
            record(session: 1, card: masteredID, end: now, judgement: .correct),
            record(session: 2, card: masteredID, end: now.addingTimeInterval(1), judgement: .correct),
            record(session: 3, card: masteredID, end: now.addingTimeInterval(2), judgement: .correct),
            record(session: 4, card: reinforceID, end: now, judgement: .incorrect),
            record(session: 5, card: UUID(), end: now, judgement: .incorrect)
        ]
        let snapshot = VocabularyHomeSnapshot(
            deckIDs: [deckID],
            cards: [
                VocabularyHomeCardCountInput(id: masteredID, deckID: deckID),
                VocabularyHomeCardCountInput(id: reinforceID, deckID: deckID),
                VocabularyHomeCardCountInput(id: unmeasuredID, deckID: deckID),
                VocabularyHomeCardCountInput(id: UUID(), deckID: otherDeckID)
            ],
            records: records
        )
        expect(snapshot.totalCardCount == 3)
        expect(snapshot.cardCountByDeckID[deckID] == 3)
        expect(snapshot.cardCountByDeckID[otherDeckID] == nil)
        expect(snapshot.masteryCandidateCount == 2)
        expect(VocabularyHomeSnapshot.empty.totalCardCount == 0)
        print("VocabularyHomeSnapshotTests: 1 passed")
    }

    private static func record(session: Int, card: UUID, end: Date, judgement: VocabularyTestJudgement) -> VocabularyTestJudgementRecord {
        VocabularyTestJudgementRecord(
            sessionID: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", session))!,
            sessionEndedAt: end,
            cardID: card,
            testKind: .spelling,
            judgement: judgement
        )
    }

    private static func expect(_ condition: @autoclosure () -> Bool) {
        guard condition() else { fatalError("Expectation failed") }
    }
}
