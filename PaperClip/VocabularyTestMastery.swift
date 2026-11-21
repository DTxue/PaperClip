import Foundation

enum VocabularyFormalTestKind: String, Codable, CaseIterable, Hashable {
    case spelling
    case englishDefinition
}

struct VocabularyTestJudgementRecord: Equatable {
    let sessionID: UUID
    let sessionEndedAt: Date
    let cardID: UUID
    let testKind: VocabularyFormalTestKind
    let judgement: VocabularyTestJudgement
}

struct VocabularyTestMasterySessionInput {
    let sessionID: UUID
    let endedAt: Date
    let kind: String
    let totalCount: Int
    let items: [VocabularyStudySessionItem]
}

struct VocabularyTestMasteryKey: Hashable {
    let cardID: UUID
    let testKind: VocabularyFormalTestKind
}

enum VocabularyTestMasteryStatus: Equatable {
    case unmeasured
    case reinforce
    case mastered
}

struct VocabularyTestMastery: Equatable {
    let correctCount: Int
    let incorrectCount: Int
    let consecutiveCorrectCount: Int

    var status: VocabularyTestMasteryStatus {
        guard correctCount + incorrectCount > 0 else { return .unmeasured }
        return consecutiveCorrectCount >= 3 ? .mastered : .reinforce
    }

    static let unmeasured = VocabularyTestMastery(
        correctCount: 0,
        incorrectCount: 0,
        consecutiveCorrectCount: 0
    )
}

enum VocabularyTestMasteryCalculator {
    private struct SessionCardKey: Hashable {
        let sessionID: UUID
        let key: VocabularyTestMasteryKey
    }

    static func calculate(
        records: [VocabularyTestJudgementRecord]
    ) -> [VocabularyTestMasteryKey: VocabularyTestMastery] {
        let grouped = Dictionary(grouping: records) {
            SessionCardKey(
                sessionID: $0.sessionID,
                key: VocabularyTestMasteryKey(cardID: $0.cardID, testKind: $0.testKind)
            )
        }

        // A card can contribute no more than once per session and test kind.
        // Conflicting duplicate judgements are ambiguous and therefore ignored.
        let events = grouped.compactMap { key, duplicates -> VocabularyTestJudgementRecord? in
            let judgements = Set(duplicates.map(\.judgement))
            guard judgements.count == 1,
                  let record = duplicates.first,
                  record.judgement == .correct || record.judgement == .incorrect
            else { return nil }
            return record
        }

        let byCard = Dictionary(grouping: events) {
            VocabularyTestMasteryKey(cardID: $0.cardID, testKind: $0.testKind)
        }
        return byCard.mapValues { values in
            let sorted = values.sorted {
                if $0.sessionEndedAt != $1.sessionEndedAt {
                    return $0.sessionEndedAt < $1.sessionEndedAt
                }
                return $0.sessionID.uuidString < $1.sessionID.uuidString
            }
            var correctCount = 0
            var incorrectCount = 0
            var streak = 0
            for record in sorted {
                switch record.judgement {
                case .correct:
                    correctCount += 1
                    streak += 1
                case .incorrect:
                    incorrectCount += 1
                    streak = 0
                case .unanswered, .recognitionFailed:
                    break
                }
            }
            return VocabularyTestMastery(
                correctCount: correctCount,
                incorrectCount: incorrectCount,
                consecutiveCorrectCount: streak
            )
        }
    }

    static func records(from sessions: [VocabularyTestMasterySessionInput]) -> [VocabularyTestJudgementRecord] {
        var records: [VocabularyTestJudgementRecord] = []
        for session in sessions {
            guard let testKind = VocabularyFormalTestKind(sessionKind: session.kind) else { continue }

            // Legacy partial batches and ambiguous records remain visible in history,
            // but are excluded from formal mastery totals.
            guard session.totalCount > 0,
                  session.items.count == session.totalCount,
                  session.items.allSatisfy({
                      $0.resolvedTestJudgement == .correct || $0.resolvedTestJudgement == .incorrect
                  }) else { continue }

            for item in session.items {
                guard let judgement = item.resolvedTestJudgement else { continue }
                records.append(VocabularyTestJudgementRecord(
                    sessionID: session.sessionID,
                    sessionEndedAt: session.endedAt,
                    cardID: item.cardID,
                    testKind: testKind,
                    judgement: judgement
                ))
            }
        }
        return records
    }
}

private extension VocabularyFormalTestKind {
    init?(sessionKind: String) {
        switch sessionKind {
        case "测验", "test": self = .spelling
        case "英文释义手写": self = .englishDefinition
        default: return nil
        }
    }
}
