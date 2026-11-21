import Foundation

enum VocabularyTestSessionDraftCodec {
    private struct Envelope: Codable {
        let version: Int
        let session: VocabularyTestSessionSnapshot
        let batches: [VocabularyTestDraftBatchSnapshot]
    }

    static func encode(
        session: VocabularyTestSessionSnapshot,
        batches: [VocabularyTestDraftBatchSnapshot]
    ) -> String {
        VocabularyJSONStorage.encode(Envelope(version: 1, session: session, batches: batches))
    }

    static func decodeSession(from json: String) -> VocabularyTestSessionSnapshot? {
        VocabularyJSONStorage.decodeOptional(Envelope.self, from: json)?.session
    }

    static func decodeBatches(from json: String) -> [VocabularyTestDraftBatchSnapshot] {
        if let envelope = VocabularyJSONStorage.decodeOptional(Envelope.self, from: json) {
            return envelope.batches
        }
        return VocabularyJSONStorage.decode(
            [VocabularyTestDraftBatchSnapshot].self,
            from: json,
            fallback: []
        )
    }
}
