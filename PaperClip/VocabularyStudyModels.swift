import Foundation
import SwiftData

extension PaperClipSchemaV1 {
private struct VocabularyStudySessionPayload: Codable {
    let items: [VocabularyStudySessionItem]
    let testSelectionDescription: String?
    let completionEvidence: VocabularyStudySessionCompletionEvidence?
    let aiReportCache: [VocabularyStudySessionAICacheEntry]?
}

@Model
final class VocabularyStudySession {
    static var deletionPropertiesToFetch: [PartialKeyPath<VocabularyStudySession>] {
        [\.id]
    }

    @Attribute(.unique) var id: UUID
    var deckID: UUID
    var kind: String
    var startedAt: Date
    var endedAt: Date
    var duration: Double
    var totalCount: Int
    var correctCount: Int
    var itemsJSON: String

    init(
        id: UUID = UUID(),
        deckID: UUID,
        kind: String,
        startedAt: Date,
        endedAt: Date = .now,
        duration: Double,
        totalCount: Int,
        correctCount: Int,
        items: [VocabularyStudySessionItem],
        testSelectionDescription: String? = nil,
        completionEvidence: VocabularyStudySessionCompletionEvidence? = nil
    ) {
        self.id = id
        self.deckID = deckID
        self.kind = kind
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.duration = duration
        self.totalCount = totalCount
        self.correctCount = correctCount
        self.itemsJSON = VocabularyJSONStorage.encode(
            VocabularyStudySessionPayload(
                items: items,
                testSelectionDescription: testSelectionDescription,
                completionEvidence: completionEvidence,
                aiReportCache: []
            )
        )
    }

    convenience init(
        id: UUID = UUID(),
        deckID: UUID,
        kind: String,
        startedAt: Date,
        endedAt: Date = .now,
        items: [VocabularyStudySessionItem],
        testSelectionDescription: String? = nil,
        completionEvidence: VocabularyStudySessionCompletionEvidence? = nil
    ) {
        let metrics = VocabularyStudySessionMetrics(correctness: items.map(\.isCorrect))
        self.init(
            id: id,
            deckID: deckID,
            kind: kind,
            startedAt: startedAt,
            endedAt: endedAt,
            duration: endedAt.timeIntervalSince(startedAt),
            totalCount: metrics.totalCount,
            correctCount: metrics.correctCount,
            items: items,
            testSelectionDescription: testSelectionDescription,
            completionEvidence: completionEvidence
        )
    }

    var items: [VocabularyStudySessionItem] {
        if let payload = VocabularyJSONStorage.decodeOptional(
            VocabularyStudySessionPayload.self,
            from: itemsJSON
        ) {
            return payload.items
        }
        return VocabularyJSONStorage.decode(
            [VocabularyStudySessionItem].self,
            from: itemsJSON,
            fallback: []
        )
    }

    var testSelectionDescription: String? {
        VocabularyJSONStorage.decodeOptional(
            VocabularyStudySessionPayload.self,
            from: itemsJSON
        )?.testSelectionDescription
    }

    var completionEvidence: VocabularyStudySessionCompletionEvidence? {
        VocabularyJSONStorage.decodeOptional(
            VocabularyStudySessionPayload.self,
            from: itemsJSON
        )?.completionEvidence
    }

    var aiReportCache: [VocabularyStudySessionAICacheEntry] {
        VocabularyJSONStorage.decodeOptional(VocabularyStudySessionPayload.self, from: itemsJSON)?.aiReportCache ?? []
    }

    func storeAIReportJSON(_ responseJSON: String, for key: String) {
        var caches = aiReportCache.filter { $0.key != key }
        caches.append(VocabularyStudySessionAICacheEntry(key: key, responseJSON: responseJSON))
        if caches.count > 12 { caches.removeFirst(caches.count - 12) }
        itemsJSON = VocabularyJSONStorage.encode(VocabularyStudySessionPayload(
            items: items,
            testSelectionDescription: testSelectionDescription,
            completionEvidence: completionEvidence,
            aiReportCache: caches
        ))
    }

    @discardableResult
    func appendCorrectionAttempt(_ attemptID: UUID, for itemID: UUID) -> Bool {
        var updatedItems = items
        guard let index = updatedItems.firstIndex(where: { $0.id == itemID }) else { return false }
        var correctionIDs = updatedItems[index].correctionAttemptIDs ?? []
        guard !correctionIDs.contains(attemptID) else { return true }
        correctionIDs.append(attemptID)
        updatedItems[index].correctionAttemptIDs = correctionIDs
        itemsJSON = VocabularyJSONStorage.encode(VocabularyStudySessionPayload(
            items: updatedItems,
            testSelectionDescription: testSelectionDescription,
            completionEvidence: completionEvidence,
            aiReportCache: aiReportCache
        ))
        return true
    }

    var accuracy: Double {
        metrics.accuracy
    }

    var errorRate: Double {
        metrics.errorRate
    }

    var metrics: VocabularyStudySessionMetrics {
        VocabularyStudySessionMetrics(totalCount: totalCount, correctCount: correctCount)
    }
}
}

typealias VocabularyStudySession = PaperClipSchemaV1.VocabularyStudySession
