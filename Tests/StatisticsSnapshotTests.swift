import Foundation
import SwiftData

@main
struct StatisticsSnapshotTests {
    @MainActor
    static func main() throws {
        let schema = Schema([
            VocabularyDeck.self,
            VocabularyStudySession.self,
            LearningReportPublication.self
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = container.mainContext

        expect(StatisticsSnapshot.vocabularySessionPropertiesToFetch.count == 7)
        expect(StatisticsSnapshot.vocabularyDeckPropertiesToFetch.count == 2)

        try testVocabularyStudyCompletionAppearsInTodayStatistics()
        try testTestStagesAreCountedOnTheirOwnDays()
        try testPersistentStudyStoresSessionWithoutExport()
        try testFailedFlashcardSaveDoesNotLeakIntoLaterSave()
        try testFailedWordBankPreparationDoesNotLeakSessionIntoLaterSave()
        try testFailedPendingReportUpdateRestoresOriginalRevision()
        try testAIReportCacheAndPublicationUpdateRollbackTogether()
        try testAIReportWithoutPublicationDoesNotCreateDeliveryRow()
        try testPublicationConfirmationDoesNotSaveUnrelatedEdits()
        try testIdentitySwitchBeforeConfirmationSaveKeepsReportPending()

        let calendar = Calendar(identifier: .gregorian)
        let now = Date(timeIntervalSince1970: 1_735_689_600) // 2025-01-01 00:00:00 UTC
        let oldDate = try require(calendar.date(byAdding: .day, value: -1, to: now))
        let coreDeckID = UUID()
        let testDeckID = UUID()
        context.insert(VocabularyDeck(id: coreDeckID, title: "核心词集"))
        context.insert(VocabularyDeck(id: testDeckID, title: "测验词集"))
        context.insert(VocabularyStudySession(
            deckID: coreDeckID,
            kind: "学习",
            startedAt: now,
            endedAt: now,
            duration: 60,
            totalCount: 4,
            correctCount: 4,
            items: []
        ))
        context.insert(VocabularyStudySession(
            deckID: coreDeckID,
            kind: "测验",
            startedAt: now,
            endedAt: now,
            duration: 120,
            totalCount: 5,
            correctCount: 3,
            items: []
        ))
        context.insert(VocabularyStudySession(
            deckID: coreDeckID,
            kind: "闪卡",
            startedAt: now,
            endedAt: now,
            duration: 999,
            totalCount: 20,
            correctCount: 20,
            items: []
        ))
        context.insert(VocabularyStudySession(
            deckID: testDeckID,
            kind: "测验",
            startedAt: now,
            endedAt: now,
            duration: 180,
            totalCount: 4,
            correctCount: 4,
            items: []
        ))
        context.insert(VocabularyStudySession(
            deckID: testDeckID,
            kind: "英文释义手写",
            startedAt: now,
            endedAt: now,
            duration: 30,
            totalCount: 2,
            correctCount: 1,
            items: []
        ))
        context.insert(VocabularyStudySession(
            deckID: coreDeckID,
            kind: "测验",
            startedAt: oldDate,
            endedAt: oldDate,
            duration: 600,
            totalCount: 10,
            correctCount: 0,
            items: []
        ))
        try context.save()

        let snapshot = try StatisticsSnapshot.load(
            modelContext: context,
            calendar: calendar,
            now: now
        )

        expect(snapshot.vocabularySummary.hasSessions)
        expect(snapshot.vocabularySummary.rows.count == 2)
        expect(Set(snapshot.vocabularySummary.rows.map(\.deckTitle)) == ["测验词集", "核心词集"])
        let testRow = try require(snapshot.vocabularySummary.rows.first { $0.id == testDeckID })
        expect(testRow.learningDuration == 0)
        expect(testRow.learningMetrics.totalCount == 0)
        expect(!testRow.hasLearning)
        expect(testRow.testDuration == 210)
        expect(testRow.testMetrics.totalCount == 6)
        expect(testRow.testCorrectCount == 5)
        expect(testRow.testIncorrectCount == 1)
        let coreRow = try require(snapshot.vocabularySummary.rows.first { $0.id == coreDeckID })
        expect(coreRow.learningDuration == 60)
        expect(coreRow.learningMetrics.totalCount == 4)
        expect(coreRow.learningCorrectCount == 4)
        expect(coreRow.learningIncorrectCount == 0)
        expect(coreRow.testDuration == 120)
        expect(coreRow.testMetrics.totalCount == 5)
        expect(coreRow.testCorrectCount == 3)
        expect(coreRow.testIncorrectCount == 2)
        expect(abs(coreRow.testAccuracy - 0.6) < 0.0001)
        expect(snapshot.hasAnyData)

        print("StatisticsSnapshotTests: passed")
    }

    @MainActor
    private static func testVocabularyStudyCompletionAppearsInTodayStatistics() throws {
        let schema = Schema([
            VocabularyDeck.self,
            VocabularyStudySession.self,
            LearningReportPublication.self
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = container.mainContext

        let deck = VocabularyDeck(title: "今日学习词集")
        context.insert(deck)
        try context.save()

        let didRecord = try VocabularyStudySessionTransaction.recordSession(
            deckID: deck.id,
            kind: "学习",
            startedAt: Date.now.addingTimeInterval(-75),
            items: [
                VocabularyStudySessionItem(
                    cardID: UUID(),
                    prompt: "first prompt",
                    expectedAnswer: "first answer",
                    isCorrect: true
                ),
                VocabularyStudySessionItem(
                    cardID: UUID(),
                    prompt: "second prompt",
                    expectedAnswer: "second answer",
                    isCorrect: false
                )
            ],
            in: context
        )
        expect(didRecord)
        let reportRows = try context.fetch(FetchDescriptor<LearningReportPublication>())
        expect(reportRows.isEmpty)

        let snapshot = try StatisticsSnapshot.load(modelContext: context)
        expect(snapshot.vocabularySummary.hasSessions)
        expect(snapshot.vocabularySummary.rows.count == 1)

        let row = try require(snapshot.vocabularySummary.rows.first)
        expect(row.deckTitle == "今日学习词集")
        expect(row.hasLearning)
        expect(row.learningMetrics.totalCount == 2)
        expect(row.learningCorrectCount == 1)
        expect(row.learningIncorrectCount == 1)
        expect(!row.hasTest)
    }

    @MainActor
    private static func testTestStagesAreCountedOnTheirOwnDays() throws {
        let container = try reportTestContainer()
        let context = container.mainContext
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let dayTwo = Date(timeIntervalSince1970: 1_735_689_600)
        let firstStage = dayTwo.addingTimeInterval(-60)
        let secondStage = dayTwo.addingTimeInterval(60)
        let deck = VocabularyDeck(title: "跨日测验")
        context.insert(deck)
        var proof = VocabularyStudySessionCompletionEvidence(
            testKind: "spelling", frozenCardIDs: [], questionFingerprints: [],
            batchCount: 2, resultVersion: 2, isComplete: true
        )
        proof.stages = [
            VocabularyTestStage(completedAt: firstStage, totalCount: 2, correctCount: 1, duration: 20),
            VocabularyTestStage(completedAt: secondStage, totalCount: 3, correctCount: 2, duration: 30)
        ]
        context.insert(VocabularyStudySession(
            deckID: deck.id, kind: "测验", startedAt: firstStage.addingTimeInterval(-20),
            endedAt: secondStage, duration: 50, totalCount: 5, correctCount: 3, items: [],
            completionEvidence: proof
        ))
        try context.save()

        let first = try require(StatisticsSnapshot.load(modelContext: context, calendar: calendar, now: firstStage)
            .vocabularySummary.rows.first)
        let second = try require(StatisticsSnapshot.load(modelContext: context, calendar: calendar, now: secondStage)
            .vocabularySummary.rows.first)
        expect(first.testMetrics.totalCount == 2 && first.testCorrectCount == 1 && first.testDuration == 20)
        expect(second.testMetrics.totalCount == 3 && second.testCorrectCount == 2 && second.testDuration == 30)
    }

    @MainActor
    private static func testPersistentStudyStoresSessionWithoutExport() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LearningReportTransaction-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let schema = Schema([VocabularyDeck.self, VocabularyStudySession.self, LearningReportPublication.self])
        let configuration = ModelConfiguration("LearningReportTransaction", schema: schema,
                                               url: directory.appendingPathComponent("default.store"),
                                               cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = container.mainContext
        let deck = VocabularyDeck(title: "事务词集")
        context.insert(deck)
        try context.save()

        let expectedPrompt = "不应进入导出的题面内容"
        let didRecord = try VocabularyStudySessionTransaction.recordSession(
            deckID: deck.id,
            kind: "学习",
            startedAt: .now.addingTimeInterval(-30),
            items: [VocabularyStudySessionItem(
                cardID: UUID(), prompt: expectedPrompt, expectedAnswer: "答案", isCorrect: true
            )],
            in: context
        )
        expect(didRecord)
        let storedSessions = try context.fetch(FetchDescriptor<VocabularyStudySession>())
        let reports = try context.fetch(FetchDescriptor<LearningReportPublication>())
        expect(storedSessions.count == 1)
        expect(storedSessions.first?.items.first?.prompt == expectedPrompt)
        expect(reports.isEmpty)
    }

    @MainActor
    private static func testFailedFlashcardSaveDoesNotLeakIntoLaterSave() throws {
        let container = try reportTestContainer()
        let context = container.mainContext
        let summary = LearningReportSummary(
            activityID: UUID(), activity: .flashcard, completedAt: .now,
            deckName: "闪卡", totalCount: 2, correctCount: 2, incorrectCount: 0
        )
        do {
            try LearningReportQueue.commit(summary: summary, in: context, save: {
                throw ReportTransactionFailure.injected
            })
            fatalError("expected injected save failure")
        } catch ReportTransactionFailure.injected {
        } catch {
            throw error
        }

        var reports = try context.fetch(FetchDescriptor<LearningReportPublication>())
        expect(reports.isEmpty)
        try context.save() // Simulates leaving the page and saving other context work.
        reports = try context.fetch(FetchDescriptor<LearningReportPublication>())
        expect(reports.isEmpty)

        try LearningReportQueue.commit(summary: summary, in: context, save: { try context.save() })
        reports = try context.fetch(FetchDescriptor<LearningReportPublication>())
        expect(reports.count == 1)
        expect(reports[0].summary?.totalCount == 2 && reports[0].summary?.correctCount == 2)
    }

    @MainActor
    private static func testFailedWordBankPreparationDoesNotLeakSessionIntoLaterSave() throws {
        let container = try reportTestContainer()
        let context = container.mainContext
        let deckID = UUID()
        let session = try require(VocabularyStudySessionDraft(
            deckID: deckID,
            kind: "学习",
            startedAt: .now,
            items: [VocabularyStudySessionItem(cardID: UUID(), prompt: "private prompt", expectedAnswer: "private answer", isCorrect: true)]
        ).makeSession())
        let summary = LearningReportSummary(
            activityID: session.id, activity: .wordBank, completedAt: session.endedAt,
            deckName: "拼词", totalCount: 1, correctCount: 1, incorrectCount: 0
        )
        do {
            try LearningReportQueue.commit(summary: summary, session: session, in: context, prepare: {
                throw ReportTransactionFailure.injected
            }, save: { try context.save() })
            fatalError("expected injected queue preparation failure")
        } catch ReportTransactionFailure.injected {}

        try context.save() // A later page save must not commit half a learning transaction.
        let sessions = try context.fetch(FetchDescriptor<VocabularyStudySession>())
        let reports = try context.fetch(FetchDescriptor<LearningReportPublication>())
        expect(sessions.isEmpty)
        expect(reports.isEmpty)
    }

    @MainActor
    private static func testFailedPendingReportUpdateRestoresOriginalRevision() throws {
        let container = try reportTestContainer()
        let context = container.mainContext
        let activityID = UUID()
        let original = LearningReportSummary(
            activityID: activityID, activity: .flashcard, completedAt: .now,
            deckName: "闪卡", totalCount: 2, correctCount: 1, incorrectCount: 1
        )
        try LearningReportQueue.commit(summary: original, in: context, save: { try context.save() })
        let revised = LearningReportSummary(
            activityID: activityID, activity: .flashcard, completedAt: original.completedAt,
            deckName: "闪卡", totalCount: 2, correctCount: 2, incorrectCount: 0
        )
        do {
            try LearningReportQueue.commit(summary: revised, in: context, save: {
                throw ReportTransactionFailure.injected
            })
            fatalError("expected injected revision save failure")
        } catch ReportTransactionFailure.injected {}

        try context.save()
        let report = try require(context.fetch(FetchDescriptor<LearningReportPublication>()).first)
        expect(report.targetRevision == 1 && report.summary == original)
    }

    @MainActor
    private static func testAIReportCacheAndPublicationUpdateRollbackTogether() throws {
        let container = try reportTestContainer()
        let context = container.mainContext
        let sessionID = UUID()
        let session = VocabularyStudySession(
            id: sessionID, deckID: UUID(), kind: "测验", startedAt: .now, endedAt: .now,
            duration: 10, totalCount: 1, correctCount: 0, items: []
        )
        let original = LearningReportSummary(
            activityID: sessionID, activity: .vocabularyTest, completedAt: .now,
            deckName: "词集", totalCount: 1, correctCount: 0, incorrectCount: 1
        )
        let publication = try LearningReportPublication(summary: original, accountScope: "account-A")
        context.insert(session)
        context.insert(publication)
        try context.save()
        let oldItemsJSON = session.itemsJSON
        let oldRevision = publication.targetRevision
        do {
            try VocabularyTestAIReportPersistence.persist(
                responseJSON: "validated response", cacheKey: "current-key",
                aiErrorTypes: [.missingCharacter], sessionID: sessionID, in: context,
                save: { throw ReportTransactionFailure.injected }
            )
            fatalError("expected AI report save failure")
        } catch ReportTransactionFailure.injected {}

        try context.save()
        expect(session.itemsJSON == oldItemsJSON && session.aiReportCache.isEmpty)
        expect(publication.targetRevision == oldRevision && publication.summary?.aiErrorTypes == nil)

        let didSave = try VocabularyTestAIReportPersistence.persist(
            responseJSON: "validated response", cacheKey: "current-key",
            aiErrorTypes: [.missingCharacter], sessionID: sessionID, in: context,
            save: { try context.save() }
        )
        expect(didSave && session.aiReportCache.count == 1)
        expect(publication.accountScope == "account-A")
        expect(publication.targetRevision == oldRevision + 1)
        var saveCalled = false
        let duplicateChanged = try VocabularyTestAIReportPersistence.persist(
            responseJSON: "validated response", cacheKey: "current-key",
            aiErrorTypes: [.missingCharacter], sessionID: sessionID, in: context,
            save: { saveCalled = true; try context.save() }
        )
        expect(!duplicateChanged && !saveCalled && publication.targetRevision == oldRevision + 1)
    }

    @MainActor
    private static func testAIReportWithoutPublicationDoesNotCreateDeliveryRow() throws {
        let container = try reportTestContainer()
        let context = container.mainContext
        let session = VocabularyStudySession(
            id: UUID(), deckID: UUID(), kind: "测验", startedAt: .now, endedAt: .now,
            duration: 10, totalCount: 1, correctCount: 0, items: []
        )
        context.insert(session)
        try context.save()
        try VocabularyTestAIReportPersistence.persist(
            responseJSON: "validated response", cacheKey: "current-key",
            aiErrorTypes: [.missingCharacter], sessionID: session.id, in: context,
            save: { try context.save() }
        )
        let reports = try context.fetch(FetchDescriptor<LearningReportPublication>())
        expect(reports.isEmpty)
        expect(session.aiReportCache.count == 1)
    }

    @MainActor
    private static func testPublicationConfirmationDoesNotSaveUnrelatedEdits() throws {
        let container = try reportTestContainer()
        let context = container.mainContext
        context.autosaveEnabled = false
        let sessionID = UUID()
        let session = VocabularyStudySession(
            id: sessionID, deckID: UUID(), kind: "测验", startedAt: .now, endedAt: .now,
            duration: 1, totalCount: 1, correctCount: 0, items: []
        )
        let summary = LearningReportSummary(
            activityID: sessionID, activity: .vocabularyTest, completedAt: .now,
            deckName: "词集", totalCount: 1, correctCount: 0, incorrectCount: 1
        )
        let authorization = reportAuthorization()
        let publication = try LearningReportPublication(summary: summary, accountScope: authorization.scope)
        context.insert(session)
        context.insert(publication)
        try context.save()
        session.correctCount = 1 // A separate unsaved business edit in the View context.
        let snapshot = LearningReportDeliverySnapshot(
            activityID: sessionID, accountScope: authorization.scope, filename: publication.filename,
            targetRevision: 1, writtenRevision: 0, totalCount: 1, text: "safe report"
        )

        let confirmation = LearningReportPublisher.confirm(
            snapshot, in: container, authorization: authorization,
            currentAuthorization: { authorization }
        )
        if case .confirmed = confirmation {} else { fatalError("expected isolated report confirmation") }
        let verification = ModelContext(container)
        verification.autosaveEnabled = false
        let storedSession = try require(verification.fetch(FetchDescriptor<VocabularyStudySession>()).first)
        let storedReport = try require(verification.fetch(FetchDescriptor<LearningReportPublication>()).first)
        expect(storedSession.correctCount == 0)
        expect(session.correctCount == 1)
        expect(storedReport.writtenRevision == 1)
    }

    @MainActor
    private static func testIdentitySwitchBeforeConfirmationSaveKeepsReportPending() throws {
        let container = try reportTestContainer()
        let context = container.mainContext
        let sessionID = UUID()
        let summary = LearningReportSummary(
            activityID: sessionID, activity: .vocabularyTest, completedAt: .now,
            deckName: "词集", totalCount: 1, correctCount: 0, incorrectCount: 1
        )
        let authorization = reportAuthorization()
        let publication = try LearningReportPublication(summary: summary, accountScope: authorization.scope)
        context.insert(publication)
        try context.save()
        var identityReadCount = 0
        let confirmation = LearningReportPublisher.confirm(
            LearningReportDeliverySnapshot(
                activityID: sessionID, accountScope: authorization.scope, filename: publication.filename,
                targetRevision: 1, writtenRevision: 0, totalCount: 1, text: "safe report"
            ),
            in: container,
            authorization: authorization,
            currentAuthorization: {
                identityReadCount += 1
                return identityReadCount == 1 ? authorization : authorization.withNewGeneration()
            }
        )
        if case .rejected = confirmation {} else { fatalError("identity change must reject confirmation") }
        let verification = ModelContext(container)
        verification.autosaveEnabled = false
        let storedReport = try require(verification.fetch(FetchDescriptor<LearningReportPublication>()).first)
        expect(storedReport.writtenRevision == 0)
    }

    private static func reportAuthorization() -> LearningReportFolderAuthorizationState {
        LearningReportFolderAuthorizationState(
            targetID: UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!,
            generation: UUID(uuidString: "00000000-0000-0000-0000-0000000000A2")!,
            bookmarkData: Data("test-bookmark".utf8),
            resourceIdentifier: "test-resource",
            accountFingerprint: "test-account"
        )
    }

    @MainActor
    private static func reportTestContainer() throws -> ModelContainer {
        let schema = Schema([VocabularyDeck.self, VocabularyStudySession.self, LearningReportPublication.self])
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
    }

    private enum ReportTransactionFailure: Error { case injected }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else {
            throw CocoaError(.coderInvalidValue)
        }
        return value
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

private extension LearningReportFolderAuthorizationState {
    func withNewGeneration() -> Self {
        Self(
            targetID: targetID,
            generation: UUID(),
            bookmarkData: bookmarkData,
            resourceIdentifier: resourceIdentifier,
            accountFingerprint: accountFingerprint
        )
    }
}
