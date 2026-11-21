import Foundation

struct VocabularyTestAIReportSource {
    let id: UUID
    let deckID: UUID
    let kind: VocabularyFormalTestKind
    let completedAt: Date
    let totalCount: Int
    let correctCount: Int
    let duration: TimeInterval?
    let items: [VocabularyStudySessionItem]
    let completionEvidence: VocabularyStudySessionCompletionEvidence?
}

enum VocabularyTestAIReportBuilder {
    static func request(
        deckID: UUID,
        kind: VocabularyFormalTestKind,
        sources: [VocabularyTestAIReportSource],
        includeAnswerText: Bool
    ) -> VocabularyTestAIReportRequest? {
        let complete = sources.filter { isProvablyComplete($0, deckID: deckID, kind: kind) }
            .sorted {
                if $0.completedAt != $1.completedAt { return $0.completedAt > $1.completedAt }
                return $0.id.uuidString > $1.id.uuidString
            }
        let selected = Array(complete.prefix(3).reversed())
        guard !selected.isEmpty else { return nil }

        let maps = selected.map { source in
            Dictionary(uniqueKeysWithValues: source.items.enumerated().map { ($0.element.cardID, ($0.offset + 1, $0.element)) })
        }
        let comparableCardIDs: Set<UUID>
        if maps.count >= 2 {
            let previous = maps[maps.count - 2]
            let latest = maps[maps.count - 1]
            comparableCardIDs = Set(previous.keys).intersection(latest.keys).filter { cardID in
                guard let lhs = previous[cardID]?.1, let rhs = latest[cardID]?.1,
                      let lhsFingerprint = fingerprint(for: cardID, in: selected[maps.count - 2]),
                      let rhsFingerprint = fingerprint(for: cardID, in: selected[maps.count - 1]) else { return false }
                return lhsFingerprint == rhsFingerprint && lhs.prompt == rhs.prompt && lhs.expectedAnswer == rhs.expectedAnswer
            }
        } else {
            comparableCardIDs = []
        }

        var evidence: [VocabularyTestAIReportRequest.Evidence] = []
        for (sessionOffset, source) in selected.enumerated() {
            let wrongItems = source.items.enumerated().filter { $0.element.resolvedTestJudgement == .incorrect }
            for (itemOffset, item) in source.items.enumerated() {
                guard let judgement = item.resolvedTestJudgement else { continue }
                let questionNumber = itemOffset + 1
                if judgement == .incorrect {
                    evidence.append(makeEvidence(
                        category: .singleSessionError, source: source, item: item,
                        questionNumber: questionNumber, priorID: nil, includeAnswerText: includeAnswerText,
                        note: "本地判定答错"
                    ))
                    let incorrectComparableSessionCount = maps.enumerated().filter { earlierOffset, map in
                        guard let earlier = map[item.cardID]?.1,
                              earlier.resolvedTestJudgement == .incorrect,
                              let earlierFingerprint = fingerprint(for: item.cardID, in: selected[earlierOffset]),
                              let currentFingerprint = fingerprint(for: item.cardID, in: source) else { return false }
                        return earlierFingerprint == currentFingerprint
                    }.count
                    if selected.count == 3, sessionOffset == 2, incorrectComparableSessionCount >= 2 {
                        evidence.append(makeEvidence(
                            category: .repeatedError, source: source, item: item,
                            questionNumber: questionNumber, priorID: nil,
                            includeAnswerText: includeAnswerText, note: "至少两场判错，最新场仍判错"
                        ))
                    }
                    let matchingPatternSessions = maps.enumerated().filter { patternOffset, map in
                        map.values.contains { _, patternItem in
                            guard patternItem.resolvedTestJudgement == .incorrect,
                                  errorTag(patternItem) == errorTag(item),
                                  source.items.contains(where: { $0.cardID == patternItem.cardID }),
                                  fingerprint(for: patternItem.cardID, in: selected[patternOffset])
                                    == fingerprint(for: patternItem.cardID, in: source) else { return false }
                            return true
                        }
                    }.count
                    if selected.count == 3, sessionOffset == 2,
                       errorTag(item) != nil, matchingPatternSessions >= 2 {
                        evidence.append(makeEvidence(
                            category: .repeatedPattern, source: source, item: item,
                            questionNumber: questionNumber, priorID: nil,
                            includeAnswerText: includeAnswerText, note: "同类本地错因标签至少两场出现"
                        ))
                    }
                }

                if sessionOffset > 0,
                   let previous = maps[sessionOffset - 1][item.cardID]?.1,
                   fingerprint(for: item.cardID, in: selected[sessionOffset - 1])
                    == fingerprint(for: item.cardID, in: source) {
                    let priorJudgement = previous.resolvedTestJudgement
                    let category: VocabularyTestAIReportRequest.Evidence.Category?
                    if priorJudgement == .incorrect && judgement == .correct { category = .improved }
                    else if priorJudgement == .correct && judgement == .incorrect { category = .regressed }
                    else { category = nil }
                    if let category {
                        evidence.append(makeEvidence(
                            category: category, source: source, item: item,
                            questionNumber: questionNumber, priorID: selected[sessionOffset - 1].id,
                            includeAnswerText: includeAnswerText, note: nil
                        ))
                    }
                }

                if selected.count == 3, sessionOffset == 2,
                   maps.enumerated().allSatisfy({ index, map in
                       map[item.cardID]?.1.resolvedTestJudgement == .correct
                           && fingerprint(for: item.cardID, in: selected[index]) == fingerprint(for: item.cardID, in: source)
                   }) {
                    evidence.append(makeEvidence(
                        category: .stable, source: source, item: item,
                        questionNumber: questionNumber, priorID: nil,
                        includeAnswerText: includeAnswerText, note: "三场共同判定答对"
                    ))
                }
            }

            let repeatedComments = Dictionary(grouping: wrongItems.compactMap { _, item -> (String, UUID)? in
                guard let tag = errorTag(item) else { return nil }
                return (tag, item.cardID)
            }, by: \.0)
            let repeatedCardIDs = Set(repeatedComments.values.flatMap { $0.map(\.1) })
            for item in source.items where repeatedCardIDs.contains(item.cardID) {
                guard let tag = errorTag(item) else { continue }
                guard let grouped = repeatedComments[tag], Set(grouped.map(\.1)).count >= 2 else { continue }
                evidence.append(makeEvidence(
                    category: .localErrorPattern, source: source, item: item,
                    questionNumber: (source.items.firstIndex(where: { $0.id == item.id }) ?? 0) + 1,
                    priorID: nil, includeAnswerText: includeAnswerText,
                    note: includeAnswerText ? tag : "同类本地错因标签"
                ))
            }
        }

        let sessions = selected.map { source in
            VocabularyTestAIReportRequest.Session(
                id: source.id,
                completedAt: source.completedAt,
                questionCount: source.totalCount,
                correctCount: source.correctCount,
                incorrectCount: source.totalCount - source.correctCount,
                durationSeconds: source.completionEvidence?.durationMeasured == true
                    ? source.duration.map { Int(max(0, $0).rounded()) }
                    : nil,
                batchCount: source.completionEvidence?.batchCount ?? 0,
                resultVersion: source.completionEvidence?.resultVersion
            )
        }
        return VocabularyTestAIReportRequest(
            deckID: deckID,
            testKind: kind,
            promptVersion: DictationAIPromptCatalog.completedReportVersion,
            resultVersion: selected.compactMap { $0.completionEvidence?.resultVersion }.max() ?? 1,
            sessions: sessions,
            comparableQuestionCount: comparableCardIDs.count,
            evidence: evidence
        )
    }

    static func isProvablyComplete(
        _ source: VocabularyTestAIReportSource,
        deckID: UUID,
        kind: VocabularyFormalTestKind
    ) -> Bool {
        guard source.deckID == deckID, source.kind == kind,
              let proof = source.completionEvidence,
              proof.version == 1, proof.testKind == kind.rawValue,
              proof.batchCount > 0, proof.resultVersion > 0,
              source.totalCount > 0, source.correctCount >= 0, source.correctCount <= source.totalCount,
              proof.frozenCardIDs.count == source.totalCount,
              Set(proof.frozenCardIDs).count == proof.frozenCardIDs.count,
              proof.questionFingerprints.count == source.totalCount,
              source.items.count == source.totalCount,
              Set(source.items.map(\.cardID)) == Set(proof.frozenCardIDs),
              source.items.allSatisfy({
                  $0.resolvedTestJudgement == .correct || $0.resolvedTestJudgement == .incorrect
              }) else { return false }
        return source.items.filter { $0.resolvedTestJudgement == .correct }.count == source.correctCount
    }

    private static func fingerprint(for cardID: UUID, in source: VocabularyTestAIReportSource) -> String? {
        guard let index = source.completionEvidence?.frozenCardIDs.firstIndex(of: cardID),
              source.completionEvidence?.questionFingerprints.indices.contains(index) == true else { return nil }
        return source.completionEvidence?.questionFingerprints[index]
    }

    private static func errorTag(_ item: VocabularyStudySessionItem) -> String? {
        guard item.resolvedTestJudgement == .incorrect else { return nil }
        return VocabularyErrorPatternExtractor.extract(
            observed: item.recognizedText, expected: item.expectedAnswer
        ).first?.key
    }

    private static func makeEvidence(
        category: VocabularyTestAIReportRequest.Evidence.Category,
        source: VocabularyTestAIReportSource,
        item: VocabularyStudySessionItem,
        questionNumber: Int,
        priorID: UUID?,
        includeAnswerText: Bool,
        note: String?
    ) -> VocabularyTestAIReportRequest.Evidence {
        let suffix = priorID.map { ":\($0.uuidString)" } ?? ""
        return VocabularyTestAIReportRequest.Evidence(
            id: "\(source.id.uuidString):\(item.cardID.uuidString):\(category.rawValue)\(suffix)",
            category: category,
            sessionID: source.id,
            questionNumber: questionNumber,
            cardID: item.cardID,
            observed: includeAnswerText ? item.recognizedText : nil,
            expected: includeAnswerText ? item.expectedAnswer : nil,
            note: note
        )
    }
}
