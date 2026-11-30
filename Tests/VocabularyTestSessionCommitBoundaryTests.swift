@main
struct VocabularyTestSessionCommitBoundaryTests {
    static func main() throws {
        try testInsertAndDeleteSaveAsOneCommit()
        try testExistingSessionSkipsSecondInsert()
        try testQueryFailureDoesNotMutate()
        try testSaveFailureRollsBackAndAllowsRetry()
        try testReportPreparationFailureKeepsDraftAndRemovesPartialRows()
        try testEmptyCommitKeepsDraft()
        print("VocabularyTestSessionCommitBoundaryTests: 6 passed")
    }

    private static func testInsertAndDeleteSaveAsOneCommit() throws {
        var persisted = false
        var draft = true
        let result = try commit(
            existing: false,
            persist: { persisted = true; return true },
            delete: { draft = false },
            save: {}, rollback: {}
        )
        expect(result && persisted && !draft)
    }

    private static func testExistingSessionSkipsSecondInsert() throws {
        var savedResult = "original result"
        var draft = true
        let result = try commit(
            existing: true,
            persist: { savedResult = "overwritten"; return true },
            delete: { draft = false },
            save: {}, rollback: {}
        )
        expect(result && !draft && savedResult == "original result")
    }

    private static func testQueryFailureDoesNotMutate() throws {
        var didPersist = false
        var didDelete = false
        var didRollback = false
        do {
            _ = try VocabularyTestSessionCommitBoundary.commit(
                sessionAlreadySaved: { throw TestFailure.injected },
                persistSessionAndHandwriting: { didPersist = true; return true },
                deleteDraft: { didDelete = true }, save: {}, rollback: { didRollback = true }
            )
            fatalError("expected injected error")
        } catch TestFailure.injected {}
        expect(!didPersist && !didDelete && !didRollback)
    }

    private static func testSaveFailureRollsBackAndAllowsRetry() throws {
        var savedSession = false
        var draftExists = true
        var rollbackCount = 0
        do {
            _ = try commit(
                existing: false,
                persist: { savedSession = true; return true },
                delete: { draftExists = false },
                save: { throw TestFailure.injected },
                rollback: { savedSession = false; draftExists = true; rollbackCount += 1 }
            )
            fatalError("expected injected error")
        } catch TestFailure.injected {}
        expect(!savedSession && draftExists && rollbackCount == 1)

        let didRetry = try commit(
            existing: false,
            persist: { savedSession = true; return true },
            delete: { draftExists = false }, save: {}, rollback: {}
        )
        expect(didRetry && savedSession && !draftExists)
    }

    private static func testReportPreparationFailureKeepsDraftAndRemovesPartialRows() throws {
        var draftExists = true
        var sessionRows = 0
        var reportRows = 0
        do {
            _ = try commit(
                existing: false,
                persist: {
                    sessionRows += 1
                    reportRows += 1
                    throw TestFailure.injected
                },
                delete: { draftExists = false },
                save: {},
                rollback: { sessionRows = 0; reportRows = 0 }
            )
            fatalError("expected report preparation failure")
        } catch TestFailure.injected {}
        expect(draftExists && sessionRows == 0 && reportRows == 0)

        var activityRows = 1
        let duplicate = try commit(
            existing: true,
            persist: { activityRows += 1; return true },
            delete: {}, save: {}, rollback: {}
        )
        expect(duplicate && activityRows == 1)
    }

    private static func testEmptyCommitKeepsDraft() throws {
        var draftExists = true
        let result = try commit(
            existing: false,
            persist: { false },
            delete: { draftExists = false }, save: {}, rollback: {}
        )
        expect(!result && draftExists)
    }

    private static func commit(
        existing: Bool,
        persist: () throws -> Bool,
        delete: () throws -> Void,
        save: () throws -> Void,
        rollback: () -> Void
    ) throws -> Bool {
        try VocabularyTestSessionCommitBoundary.commit(
            sessionAlreadySaved: { existing },
            persistSessionAndHandwriting: persist,
            deleteDraft: delete, save: save, rollback: rollback
        )
    }

    private enum TestFailure: Error { case injected }
    private static func expect(_ condition: @autoclosure () -> Bool) {
        if !condition() { fatalError("expectation failed") }
    }
}
