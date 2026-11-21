import Foundation
import SwiftData

@main
struct VocabularyPersistenceTests {
    @MainActor
    static func main() throws {
        let schema = Schema([
            VocabularyFolder.self,
            VocabularyDeck.self,
            VocabularyCard.self,
            VocabularyMemoryState.self,
            VocabularyReviewLog.self,
            VocabularyStudySession.self,
            VocabularyTestDraft.self,
            VocabularyHandwritingAttempt.self,
            VocabularyDistractorCache.self,
            VocabularyImportBatch.self
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = container.mainContext

        try testNewSessionDoesNotReplaceDamagedDraft(in: context, deckID: UUID())
        try testHistoryCorrectionPreservesFormalRecord(in: context, deckID: UUID())

        let deck = VocabularyDeck(title: "Vocabulary Test")
        let card = VocabularyCard(deckID: deck.id, term: "memory", definition: "记忆")
        let folder = VocabularyFolder(title: "Unit 1")
        let state = VocabularyMemoryState(
            deckID: deck.id,
            cardID: card.id,
            direction: .definitionToTerm
        )
        let missingDeckState = VocabularyMemoryState(
            deckID: nil,
            cardID: card.id,
            direction: .termToDefinition
        )
        deck.folderID = folder.id
        context.insert(folder)
        context.insert(deck)
        context.insert(card)
        context.insert(state)
        context.insert(missingDeckState)
        try context.save()

        expect(deck.kind == .word)
        deck.kind = .sentence
        try context.save()
        let sentenceDeck = try context.fetchVocabularyDeck(id: deck.id)
        expect(sentenceDeck?.kind == .sentence)
        expect(VocabularyDeckRowData(deck: deck).kind == .sentence)
        expect(VocabularyDeckKind.word.usesWordSpecificFeatures)
        expect(!VocabularyDeckKind.sentence.usesWordSpecificFeatures)
        deck.kind = .word
        try context.save()

        let createdSentenceDeck = try VocabularyImportOperations.createDeck(
            in: context,
            kind: .sentence,
            title: "Useful Sentences",
            sourceName: "sentence-fixture",
            preset: .tab,
            importResult: VocabularyImportResult(
                format: .tab,
                rows: [
                    VocabularyImportRow(
                        id: 0,
                        term: "take care",
                        definition: "当心",
                        phonetic: "/teɪk keə/",
                        example: "Take care on your way home.",
                        partOfSpeech: "phrase"
                    )
                ]
            )
        )
        expect(createdSentenceDeck.kind == .sentence)
        let createdSentenceCards = try context.fetchVocabularyCards(deckID: createdSentenceDeck.id)
        expect(createdSentenceCards.first?.term == "take care")
        expect(createdSentenceCards.first?.phonetic.isEmpty == true)
        expect(createdSentenceCards.first?.example.isEmpty == true)
        expect(createdSentenceCards.first?.partOfSpeech.isEmpty == true)
        try context.deleteVocabularyDeckCascade(deckID: createdSentenceDeck.id)
        try context.save()

        let cardRow = VocabularyCardRowData(card: card)
        expect(cardRow.matchesSearch(""))
        expect(cardRow.matchesSearch("memo"))
        expect(cardRow.matchesSearch("记忆"))
        expect(!cardRow.matchesSearch("遗忘"))

        let states = try context.fetch(FetchDescriptor<VocabularyMemoryState>())
        expect(states.count == 2)
        let folderID = folder.id
        let folderRows = try context.fetchVocabularyFolders(
            propertiesToFetch: VocabularyFolderRowData.propertiesToFetch
        ).map(VocabularyFolderRowData.init)
        let deckRows = try context.fetchVocabularyDecks(
            propertiesToFetch: VocabularyDeckRowData.propertiesToFetch
        ).map(VocabularyDeckRowData.init)
        expect(folderRows.count == 1)
        expect(folderRows.first?.title == "Unit 1")
        expect(deckRows.first?.folderID == folderID)
        expect(VocabularyFolder.deletionPropertiesToFetch.count == 1)
        expect(state.algorithmVersion == 6)
        expect(state.deckID == deck.id)
        expect(state.learningStep == 0)
        expect(state.scheduledDays == 0)
        expect(state.stability == 0)
        expect(state.difficulty == 0)
        expect(VocabularyDeck.deletionPropertiesToFetch.count == 1)
        expect(VocabularyCard.deletionPropertiesToFetch.count == 1)
        expect(VocabularyCard.homeCountPropertiesToFetch.count == 2)
        expect(VocabularyCard.deckSettingsPropertiesToFetch.count == 7)
        expect(VocabularyCard.importMergePropertiesToFetch.count == 8)
        expect(VocabularyMemoryState.deletionPropertiesToFetch.count == 1)
        expect(VocabularyReviewLog.deletionPropertiesToFetch.count == 1)
        expect(VocabularyStudySession.deletionPropertiesToFetch.count == 1)
        expect(VocabularyTestDraft.deletionPropertiesToFetch.count == 1)
        expect(VocabularyHandwritingAttempt.deletionPropertiesToFetch.count == 1)
        expect(VocabularyImportBatch.deletionPropertiesToFetch.count == 1)
        expect(VocabularyDistractorCache.freshnessPropertiesToFetch.count == 2)
        expect(VocabularyDistractorCache.deletionPropertiesToFetch.count == 1)
        expect(missingDeckState.deckID == nil)

        try context.deleteVocabularyFolderPreservingDecks(folderID: folderID)
        try context.save()
        let foldersAfterDelete = try context.fetch(FetchDescriptor<VocabularyFolder>())
        let deckAfterFolderDelete = try context.fetchVocabularyDeck(id: deck.id)
        let cardsAfterFolderDelete = try context.fetchVocabularyCards(deckID: deck.id)
        expect(foldersAfterDelete.isEmpty)
        expect(deckAfterFolderDelete?.folderID == nil)
        expect(cardsAfterFolderDelete.count == 1)

        VocabularyMaintenance.backfillMemoryStateDeckIDs(in: container)

        expect(missingDeckState.deckID == deck.id)

        let importResult = VocabularyImportResult(
            format: .tab,
            rows: [
                VocabularyImportRow(
                    id: 0,
                    term: "memory",
                    definition: "记忆",
                    phonetic: "/mem/",
                    example: "Memory matters."
                ),
                VocabularyImportRow(
                    id: 1,
                    term: "focus",
                    definition: "专注"
                ),
                VocabularyImportRow(
                    id: 2,
                    term: "",
                    definition: "invalid",
                    error: "缺少词条"
                )
            ]
        )
        try VocabularyImportOperations.importRows(
            into: deck,
            in: context,
            sourceName: "import-fixture",
            preset: .tab,
            duplicateStrategy: .merge,
            importResult: importResult
        )

        let importedCards = try context.fetchVocabularyCards(deckID: deck.id)
        let importedBatches = try context.fetch(FetchDescriptor<VocabularyImportBatch>())
        expect(importedCards.count == 2)
        expect(card.phonetic == "/mem/")
        expect(card.example == "Memory matters.")
        expect(importedBatches.count == 1)
        expect(importedBatches.first?.importedCount == 1)
        expect(importedBatches.first?.skippedCount == 1)
        expect(importedBatches.first?.failedCount == 1)

        let reviewLog = VocabularyReviewLog(
            cardID: card.id,
            deckID: deck.id,
            direction: .definitionToTerm,
            rating: .again,
            responseKind: "test",
            duration: 1,
            previousStability: 0,
            resultingStability: 0
        )
        let studySession = VocabularyStudySession(
            deckID: deck.id,
            kind: "test",
            startedAt: .now,
            items: []
        )
        let flashcardSession = VocabularyStudySession(
            deckID: deck.id,
            kind: "闪卡",
            startedAt: .now,
            items: []
        )
        let englishDefinitionHandwritingSession = VocabularyStudySession(
            deckID: deck.id,
            kind: "英文释义手写",
            startedAt: .now,
            items: []
        )
        let legacyExamSession = VocabularyStudySession(
            deckID: deck.id,
            kind: "考试",
            startedAt: .now,
            items: []
        )
        let questionSnapshot = VocabularyTestQuestionSnapshot(
            cardID: card.id,
            questionNumber: 1,
            term: card.term,
            definition: card.definition,
            englishDefinition: card.englishDefinition,
            alternativeAnswersText: card.alternativeAnswersText
        )
        let sessionSnapshot = VocabularyTestSessionSnapshot(
            sessionID: UUID(uuidString: "40000000-0000-0000-0000-000000000001")!,
            deckID: deck.id,
            testKind: .spelling,
            questions: [questionSnapshot],
            selectedBatchPercent: .thirty,
            currentBatchID: 1,
            currentQuestionID: questionSnapshot.id
        )
        let draft = VocabularyTestDraft(
            deckID: deck.id,
            mode: "regular",
            payload: VocabularyTestDraftSavePayload(
                batchSize: 1,
                currentBatchIndex: 0,
                currentQuestionIndex: 0,
                currentDrawingData: Data(),
                didFinishAnswering: false,
                startedAt: .now,
                batches: [
                    VocabularyTestDraftBatchSnapshot(
                        id: 1,
                        startIndex: 0,
                        cardIDs: [card.id],
                        drawingsData: [Data([1, 2, 3])],
                        status: "pending",
                        gradingAttempts: 2,
                        drawingLayouts: [VocabularyTestCanvasLayout(width: 800, height: 600)],
                        drawingQuestionIDs: [questionSnapshot.id],
                        result: nil,
                        errorMessage: "retry"
                    )
                ],
                sessionSnapshot: sessionSnapshot
            )
        )
        expect(draft.sessionSnapshot == sessionSnapshot)
        expect(draft.batches.count == 1)
        expect(draft.batches.first?.cardIDs == [card.id])
        expect(draft.batches.first?.drawingsData == [Data([1, 2, 3])])
        expect(draft.batches.first?.drawingLayouts == [VocabularyTestCanvasLayout(width: 800, height: 600)])
        expect(draft.batches.first?.drawingQuestionIDs == [questionSnapshot.id])
        expect(draft.batches.first?.errorMessage == "retry")
        var legacyBatch = draft.batches[0]
        legacyBatch.drawingQuestionIDs = nil
        draft.batchesJSON = VocabularyJSONStorage.encode([legacyBatch])
        expect(draft.batches.first?.drawingQuestionIDs == nil)
        draft.batchesJSON = "not-json"
        expect(draft.batches.isEmpty)
        let handwritingAttempt = VocabularyHandwritingAttempt(
            cardID: card.id,
            deckID: deck.id,
            drawingData: Data(),
            isCorrect: false
        )
        let importBatch = VocabularyImportBatch(
            deckID: deck.id,
            sourceName: "fixture",
            detectedFormat: "plain",
            importedCount: 1,
            skippedCount: 0,
            failedCount: 0
        )
        let distractorCache = VocabularyDistractorCache(
            cardID: card.id,
            deckID: deck.id,
            correctTiles: ["memory"],
            distractorTiles: ["memo"],
            cardTermSnapshot: card.term
        )
        context.insert(reviewLog)
        context.insert(studySession)
        context.insert(flashcardSession)
        context.insert(englishDefinitionHandwritingSession)
        context.insert(legacyExamSession)
        context.insert(draft)
        context.insert(handwritingAttempt)
        context.insert(importBatch)
        context.insert(distractorCache)
        try context.save()

        let scoreSessions = try context.fetchVocabularyScoreSessions(
            deckID: deck.id,
            limit: 100,
            propertiesToFetch: [\.kind]
        )
        expect(Set(scoreSessions.map(\.kind)) == ["test", "英文释义手写"])

        let resetDeck = VocabularyDeck(title: "Reset Test")
        let resetCard = VocabularyCard(deckID: resetDeck.id, term: "reset", definition: "重置")
        let otherDeck = VocabularyDeck(title: "Other Test")
        let otherCard = VocabularyCard(deckID: otherDeck.id, term: "other", definition: "其他")
        context.insert(resetDeck)
        context.insert(resetCard)
        context.insert(otherDeck)
        context.insert(otherCard)
        try context.save()

        try context.deleteVocabularyDeckCascade(deckID: deck.id)
        try context.deleteVocabularyDeckCascade(deckID: resetDeck.id)
        try context.deleteVocabularyDeckCascade(deckID: otherDeck.id)
        try context.save()

        let remainingDecks = try context.fetch(FetchDescriptor<VocabularyDeck>())
        let remainingCards = try context.fetch(FetchDescriptor<VocabularyCard>())
        let remainingStates = try context.fetch(FetchDescriptor<VocabularyMemoryState>())
        let remainingLogs = try context.fetch(FetchDescriptor<VocabularyReviewLog>())
        let remainingSessions = try context.fetch(FetchDescriptor<VocabularyStudySession>())
        let remainingDrafts = try context.fetch(FetchDescriptor<VocabularyTestDraft>())
        let remainingAttempts = try context.fetch(FetchDescriptor<VocabularyHandwritingAttempt>())
        let remainingBatches = try context.fetch(FetchDescriptor<VocabularyImportBatch>())
        let remainingCaches = try context.fetch(FetchDescriptor<VocabularyDistractorCache>())

        expect(remainingDecks.isEmpty)
        expect(remainingCards.isEmpty)
        expect(remainingStates.isEmpty)
        expect(remainingLogs.isEmpty)
        expect(remainingSessions.isEmpty)
        expect(remainingDrafts.isEmpty)
        expect(remainingAttempts.isEmpty)
        expect(remainingBatches.isEmpty)
        expect(remainingCaches.isEmpty)

        print("VocabularyPersistenceTests: passed")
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

    @MainActor
    private static func testNewSessionDoesNotReplaceDamagedDraft(
        in context: ModelContext,
        deckID: UUID
    ) throws {
        let damagedID = UUID(uuidString: "90000000-0000-0000-0000-000000000001")!
        let activeID = UUID(uuidString: "90000000-0000-0000-0000-000000000002")!
        let kind = VocabularyHandwritingTestKind.spelling
        let damaged = VocabularyTestDraft(
            id: damagedID,
            deckID: deckID,
            mode: kind.rawValue,
            payload: VocabularyTestDraftSavePayload(
                batchSize: 30, currentBatchIndex: 2, currentQuestionIndex: 4,
                currentDrawingData: Data([7, 8, 9]), didFinishAnswering: false,
                startedAt: Date(timeIntervalSince1970: 100), batches: []
            )
        )
        damaged.batchesJSON = "damaged-original-payload"
        context.insert(damaged)
        try context.save()

        let question = VocabularyTestQuestionSnapshot(
            cardID: UUID(uuidString: "90000000-0000-0000-0000-000000000003")!,
            questionNumber: 1, term: "word", definition: "提示", englishDefinition: "", alternativeAnswersText: ""
        )
        let session = VocabularyTestSessionSnapshot(
            sessionID: activeID, deckID: deckID, testKind: kind, questions: [question]
        )
        let payload = VocabularyTestDraftSavePayload(
            batchSize: 10, currentBatchIndex: 0, currentQuestionIndex: 0,
            currentDrawingData: Data([1, 2, 3]), didFinishAnswering: false,
            startedAt: session.startedAt, batches: [], sessionSnapshot: session
        )

        try VocabularyTestDraftPersistence.save(payload, modelContext: context)
        var drafts = try context.fetch(FetchDescriptor<VocabularyTestDraft>())
        expect(drafts.count == 2)
        let original = drafts.first { $0.id == damagedID }!
        expect(original.batchesJSON == "damaged-original-payload")
        expect(original.currentDrawingData == Data([7, 8, 9]))

        var updatedSession = session
        updatedSession.currentQuestionID = question.id
        let updatedPayload = VocabularyTestDraftSavePayload(
            batchSize: 70, currentBatchIndex: 1, currentQuestionIndex: 2,
            currentDrawingData: Data([4, 5, 6]), didFinishAnswering: false,
            startedAt: session.startedAt, batches: [], sessionSnapshot: updatedSession
        )
        try VocabularyTestDraftPersistence.save(updatedPayload, modelContext: context)
        drafts = try context.fetch(FetchDescriptor<VocabularyTestDraft>())
        expect(drafts.count == 2)
        let savedActive = drafts.first { $0.id == activeID }!
        expect(savedActive.currentDrawingData == Data([4, 5, 6]))
        expect(savedActive.batchSize == 70)
        let finalDamaged = try context.fetch(FetchDescriptor<VocabularyTestDraft>()).first { $0.id == damagedID }
        expect(finalDamaged?.batchesJSON == "damaged-original-payload")
        context.delete(original)
        context.delete(savedActive)
        try context.save()
    }

    @MainActor
    private static func testHistoryCorrectionPreservesFormalRecord(
        in context: ModelContext,
        deckID: UUID
    ) throws {
        let cardID = UUID()
        let originalAttemptID = UUID()
        let itemID = UUID()
        let item = VocabularyStudySessionItem(
            id: itemID, cardID: cardID, prompt: "提示", expectedAnswer: "答案",
            isCorrect: false, recognizedText: "錯字", judgement: .incorrect,
            handwritingAttemptID: originalAttemptID
        )
        let evidence = VocabularyStudySessionCompletionEvidence(
            testKind: VocabularyFormalTestKind.spelling.rawValue, frozenCardIDs: [cardID],
            questionFingerprints: ["spelling\u{0}spelling\u{0}提示\u{0}答案\u{0}"], batchCount: 1, resultVersion: 1
        )
        let session = VocabularyStudySession(
            id: UUID(), deckID: deckID, kind: "测验", startedAt: .now,
            items: [item], completionEvidence: evidence
        )
        let originalAttempt = VocabularyHandwritingAttempt(
            id: originalAttemptID, cardID: cardID, deckID: deckID,
            drawingData: Data([1, 2, 3]), isCorrect: false
        )
        context.insert(session)
        context.insert(originalAttempt)
        try context.save()

        let response = VocabularyTestAIReportResponse(
            schemaVersion: 1, promptVersion: DictationAIPromptCatalog.completedReportVersion,
            sections: VocabularyTestAIReportResponse.Kind.allCases.map {
                .init(kind: $0, summary: "无可引用证据", claims: [])
            }
        )
        let responseJSON = String(decoding: try JSONEncoder().encode(response), as: UTF8.self)
        session.storeAIReportJSON(responseJSON, for: "cache-v1")
        try context.save()

        let correctionID = UUID()
        context.insert(VocabularyHandwritingAttempt(
            id: correctionID, cardID: cardID, deckID: deckID,
            drawingData: Data([9, 8, 7]), isCorrect: false
        ))
        expect(session.appendCorrectionAttempt(correctionID, for: itemID))
        try context.save()

        let restored = try context.fetchVocabularyStudySession(id: session.id)!
        expect(restored.items.first?.id == itemID)
        expect(restored.items.first?.handwritingAttemptID == originalAttemptID)
        expect(restored.items.first?.correctionAttemptIDs == [correctionID])
        expect(restored.completionEvidence == evidence)
        expect(restored.aiReportCache.first?.key == "cache-v1")
        let cachedData = Data((restored.aiReportCache.first?.responseJSON ?? "").utf8)
        expect((try? JSONDecoder().decode(VocabularyTestAIReportResponse.self, from: cachedData)) == response)
        let savedAttempts = try context.fetch(FetchDescriptor<VocabularyHandwritingAttempt>())
        expect(savedAttempts.first { $0.id == originalAttemptID }?.drawingData == Data([1, 2, 3]))
        let savedSessions = try context.fetch(FetchDescriptor<VocabularyStudySession>())
        expect(savedSessions.first { $0.id == session.id }?.items.first?.judgement == .incorrect)
        context.delete(restored)
        for attempt in savedAttempts where attempt.cardID == cardID { context.delete(attempt) }
        try context.save()
    }
}
