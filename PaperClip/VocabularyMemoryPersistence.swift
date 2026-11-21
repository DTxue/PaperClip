import Foundation
import SwiftData

extension ModelContext {
    /// Reads only historical rows missing the deck link so legacy ownership can be backfilled.
    func fetchVocabularyMemoryStatesMissingDeckID() throws -> [VocabularyMemoryState] {
        try fetchConfigured(
            FetchDescriptor<VocabularyMemoryState>(
                predicate: #Predicate<VocabularyMemoryState> { state in state.deckID == nil }
            ),
            propertiesToFetch: [\.cardID, \.deckID]
        )
    }
}
