import Foundation

struct VocabularyStudySessionCompletionEvidence: Codable, Equatable {
    let version: Int
    let testKind: String
    let frozenCardIDs: [UUID]
    let questionFingerprints: [String]
    let batchCount: Int
    let resultVersion: Int
    let durationMeasured: Bool

    init(
        testKind: String,
        frozenCardIDs: [UUID],
        questionFingerprints: [String],
        batchCount: Int,
        resultVersion: Int,
        durationMeasured: Bool = true
    ) {
        self.version = 1
        self.testKind = testKind
        self.frozenCardIDs = frozenCardIDs
        self.questionFingerprints = questionFingerprints
        self.batchCount = batchCount
        self.resultVersion = resultVersion
        self.durationMeasured = durationMeasured
    }
}
