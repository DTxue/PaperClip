import Foundation

@main
enum VocabularyStudySessionDraftTests {
    static func main() {
        testEmptyDraftIsNotRecordable()
        testMakesSessionFromItems()
        testExplicitActivityDurationOverridesWallClock()
        testSelectionDescriptionRoundTripsAndKeepsLegacyItems()
        print("VocabularyStudySessionDraftTests: 4 passed")
    }

    private static func testEmptyDraftIsNotRecordable() {
        let draft = VocabularyStudySessionDraft(
            deckID: UUID(),
            kind: "学习",
            startedAt: Date(timeIntervalSince1970: 100),
            endedAt: Date(timeIntervalSince1970: 140),
            items: []
        )

        expect(!draft.isRecordable)
        expect(draft.makeSession() == nil)
    }

    private static func testMakesSessionFromItems() {
        let deckID = UUID()
        let cardID = UUID()
        let startedAt = Date(timeIntervalSince1970: 100)
        let endedAt = Date(timeIntervalSince1970: 160)
        let draft = VocabularyStudySessionDraft(
            deckID: deckID,
            kind: "闪卡",
            startedAt: startedAt,
            endedAt: endedAt,
            items: [
                VocabularyStudySessionItem(
                    cardID: cardID,
                    prompt: "meaning",
                    expectedAnswer: "term",
                    isCorrect: true
                )
            ]
        )

        let session = draft.makeSession()
        expect(session != nil)
        expect(session?.deckID == deckID)
        expect(session?.kind == "闪卡")
        expect(session?.startedAt == startedAt)
        expect(session?.endedAt == endedAt)
        expect(session?.duration == 60)
        expect(session?.totalCount == 1)
        expect(session?.correctCount == 1)
    }

    private static func testSelectionDescriptionRoundTripsAndKeepsLegacyItems() {
        let item = VocabularyStudySessionItem(
            cardID: UUID(),
            prompt: "meaning",
            expectedAnswer: "term",
            isCorrect: true
        )
        let session = VocabularyStudySession(
            deckID: UUID(),
            kind: "测验",
            startedAt: .now,
            items: [item],
            testSelectionDescription: "按顺序 · 第 5–12 题"
        )

        expect(session.items.count == 1)
        expect(session.items.first?.id == item.id)
        expect(session.testSelectionDescription == "按顺序 · 第 5–12 题")

        session.itemsJSON = VocabularyJSONStorage.encode([item])
        expect(session.items.count == 1)
        expect(session.items.first?.id == item.id)
        expect(session.testSelectionDescription == nil)
    }

    private static func testExplicitActivityDurationOverridesWallClock() {
        let sessionID = UUID(uuidString: "50000000-0000-0000-0000-000000000001")!
        let draft = VocabularyStudySessionDraft(
            id: sessionID,
            deckID: UUID(),
            kind: "测验",
            startedAt: Date(timeIntervalSince1970: 100),
            endedAt: Date(timeIntervalSince1970: 1_000),
            items: [VocabularyStudySessionItem(
                cardID: UUID(),
                prompt: "提示",
                expectedAnswer: "答案",
                isCorrect: true
            )],
            duration: 12.5
        )
        let session = draft.makeSession()
        expect(session?.id == sessionID)
        expect(session?.duration == 12.5)
    }

    private static func expect(
        _ condition: @autoclosure () -> Bool,
        file: StaticString = #file,
        line: UInt = #line
    ) {
        guard condition() else {
            fatalError("Expectation failed", file: file, line: line)
        }
    }
}
