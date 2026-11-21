import Foundation

@main
struct VocabularyDeckSnapshotTests {
    static func main() {
        let first = VocabularyCardRowData(
            id: UUID(), term: "apple", definition: "苹果"
        )
        let second = VocabularyCardRowData(
            id: UUID(), term: "book", definition: "书"
        )
        let snapshot = VocabularyDeckSnapshot(cards: [first, second], searchText: "苹果")
        expect(snapshot.visibleCards.map(\.id) == [first.id])
        expect(VocabularyDeckSnapshot(cards: [first, second], searchText: "").visibleCards.count == 2)
        print("VocabularyDeckSnapshotTests: 2 passed")
    }

    private static func expect(_ condition: @autoclosure () -> Bool) {
        guard condition() else { fatalError("Expectation failed") }
    }
}
