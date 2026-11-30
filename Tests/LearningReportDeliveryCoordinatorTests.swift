import Foundation

@main
struct LearningReportDeliveryCoordinatorTests {
    static func main() async throws {
        try await testConcurrentTriggersShareOneLoop()
        try await testBookmarkGenerationChangeDuringResolutionDoesNotWriteOldAuthorization()
        try await testDirectoryChangeDoesNotRerouteOldQueue()
        try await testDirectoryChangeInsideWriterDoesNotWriteOrConfirm()
        try await testMissingAuthorizationDoesNotWrite()
        try await testPermissionRecoveryCanRetry()
        try await testWriteWithoutConfirmationReplaysSamePath()
        try await testNewRevisionWinsWhileOldRevisionIsWriting()
        try await testAccountAUnavailableThenRestoredAutomaticallyPublishesQueuedWork()
        try await testAccountAUnavailableThenBDoesNotReceiveOldQueue()
        print("LearningReportDeliveryCoordinatorTests: 10 passed")
    }

    private static func testConcurrentTriggersShareOneLoop() async throws {
        let report = makeReport(scope: makeAuthorization().scope)
        let fake = FakeDelivery(report: report, authorization: makeAuthorization())
        await fake.blockNextLookup()
        let coordinator = makeCoordinator(fake)
        let first = Task { await coordinator.trigger() }
        await fake.waitForLookup()
        await coordinator.trigger()
        await fake.releaseLookup()
        await first.value
        expect(await fake.maxConcurrentLookups() == 1)
        expect(await fake.lookupCount() == 1)
        expect(await fake.writeCount() == 1)
    }

    private static func testBookmarkGenerationChangeDuringResolutionDoesNotWriteOldAuthorization() async throws {
        let authorization = makeAuthorization()
        let report = makeReport(scope: authorization.scope)
        let fake = FakeDelivery(report: report, authorization: authorization)
        let refreshedAuthorization = authorization.withNewGeneration()
        await fake.changeAuthorizationDuringNextLookup(to: refreshedAuthorization)
        let coordinator = makeCoordinator(fake)
        await coordinator.trigger()
        let filePath = "/virtual/\(authorization.targetID.uuidString)/\(refreshedAuthorization.generation.uuidString)/\(report.filename)"
        let files = await fake.files()
        expect(files[filePath] == report)
        expect(await fake.report(report.activityID)?.writtenRevision == 1)
        expect(await fake.lookupCount() == 2)
        expect(await fake.writeCount() == 1)
    }

    private static func testDirectoryChangeDoesNotRerouteOldQueue() async throws {
        let oldAuthorization = makeAuthorization()
        let report = makeReport(scope: oldAuthorization.scope)
        let newAuthorization = makeAuthorization(targetID: UUID(), bookmark: Data("folder-B".utf8))
        let fake = FakeDelivery(report: report, authorization: newAuthorization)
        let coordinator = makeCoordinator(fake)
        await coordinator.trigger()
        let oldDirectoryFiles = await fake.files()
        let oldDirectoryWrites = await fake.writeCount()
        expect(oldDirectoryFiles.isEmpty && oldDirectoryWrites == 0)
        expect(await fake.report(report.activityID)?.accountScope == oldAuthorization.scope)
    }

    private static func testMissingAuthorizationDoesNotWrite() async throws {
        let authorization = makeAuthorization(bookmark: nil)
        let report = makeReport(scope: authorization.scope)
        let fake = FakeDelivery(report: report, authorization: authorization)
        let coordinator = makeCoordinator(fake)
        await coordinator.trigger()
        let missingAuthorizationFiles = await fake.files()
        let missingAuthorizationWrites = await fake.writeCount()
        expect(missingAuthorizationFiles.isEmpty && missingAuthorizationWrites == 0)
    }

    private static func testDirectoryChangeInsideWriterDoesNotWriteOrConfirm() async throws {
        let oldAuthorization = makeAuthorization()
        let report = makeReport(scope: oldAuthorization.scope)
        let fake = FakeDelivery(report: report, authorization: oldAuthorization)
        await fake.changeAuthorizationInsideNextWrite(to: makeAuthorization(targetID: UUID(), bookmark: Data("folder-B".utf8)))
        let coordinator = makeCoordinator(fake)
        await coordinator.trigger()
        let files = await fake.files()
        let reportAfter = await fake.report(report.activityID)
        expect(files.isEmpty && reportAfter?.writtenRevision == 0)
    }

    private static func testPermissionRecoveryCanRetry() async throws {
        let authorization = makeAuthorization()
        let report = makeReport(scope: authorization.scope)
        let fake = FakeDelivery(report: report, authorization: authorization)
        await fake.setDirectoryAvailable(false)
        let coordinator = makeCoordinator(fake)
        await coordinator.trigger()
        expect(await fake.files().isEmpty)
        expect(await fake.report(report.activityID)?.writtenRevision == 0)
        await fake.setDirectoryAvailable(true)
        await coordinator.trigger()
        expect(await fake.files().count == 1)
        expect(await fake.report(report.activityID)?.writtenRevision == 1)
    }

    private static func testWriteWithoutConfirmationReplaysSamePath() async throws {
        let authorization = makeAuthorization()
        let report = makeReport(scope: authorization.scope)
        let fake = FakeDelivery(report: report, authorization: authorization)
        await fake.rejectNextConfirmation()
        let coordinator = makeCoordinator(fake)
        await coordinator.trigger()
        expect(await fake.report(report.activityID)?.writtenRevision == 0)
        await coordinator.trigger()
        expect(await fake.writeCount() == 2)
        expect(await fake.files().count == 1)
        expect(await fake.report(report.activityID)?.writtenRevision == 1)
    }

    private static func testNewRevisionWinsWhileOldRevisionIsWriting() async throws {
        let authorization = makeAuthorization()
        let first = makeReport(scope: authorization.scope, revision: 1, count: 1)
        let fake = FakeDelivery(report: first, authorization: authorization)
        await fake.reviseDuringNextWrite(to: makeReport(scope: authorization.scope, revision: 2, count: 2))
        let coordinator = makeCoordinator(fake)
        await coordinator.trigger()
        let finalFile = await fake.files()["/virtual/\(authorization.targetID.uuidString)/\(authorization.generation.uuidString)/\(first.filename)"]
        expect(finalFile?.targetRevision == 2 && finalFile?.totalCount == 2)
        expect(await fake.writeCount() == 2)
        expect(await fake.report(first.activityID)?.writtenRevision == 2)
    }

    private static func testAccountAUnavailableThenRestoredAutomaticallyPublishesQueuedWork() async throws {
        let accountA = makeAuthorization()
        let report = makeReport(scope: accountA.scope)
        let fake = FakeDelivery(report: report, authorization: accountA)
        let coordinator = makeCoordinator(fake)
        await fake.setAuthorization(nil)
        let completedWhileUnavailable = makeReport(scope: accountA.scope, activityID: UUID())
        await fake.addReport(completedWhileUnavailable)
        await coordinator.trigger()
        expect(await fake.files().isEmpty)
        expect(await fake.report(report.activityID)?.writtenRevision == 0)
        expect(await fake.report(completedWhileUnavailable.activityID)?.writtenRevision == 0)
        await fake.setAuthorization(accountA)
        await coordinator.trigger()
        expect(await fake.files().count == 2)
        expect(await fake.report(report.activityID)?.writtenRevision == 1)
        expect(await fake.report(completedWhileUnavailable.activityID)?.writtenRevision == 1)
    }

    private static func testAccountAUnavailableThenBDoesNotReceiveOldQueue() async throws {
        let accountA = makeAuthorization()
        let reportA = makeReport(scope: accountA.scope)
        let fake = FakeDelivery(report: reportA, authorization: accountA)
        let coordinator = makeCoordinator(fake)
        await fake.setAuthorization(nil)
        await coordinator.trigger()
        let accountB = makeAuthorization(targetID: UUID(), bookmark: Data("folder-B".utf8))
        let reportB = makeReport(scope: accountB.scope, activityID: UUID())
        await fake.addReport(reportB)
        await fake.setAuthorization(accountB)
        await coordinator.trigger()
        let files = await fake.files()
        expect(files.count == 1)
        expect(files.values.first?.accountScope == accountB.scope)
        expect(await fake.report(reportA.activityID)?.writtenRevision == 0)
        expect(await fake.report(reportB.activityID)?.writtenRevision == 1)
        expect(await fake.writeCount() == 1)
    }

    private static func makeCoordinator(_ fake: FakeDelivery) -> LearningReportDeliveryCoordinator {
        LearningReportDeliveryCoordinator(dependencies: .init(
            currentAuthorization: { fake.authorizationCell.value },
            locateDirectory: { authorization in await fake.locate(authorization) },
            pendingReports: { scope in await fake.pending(scope) },
            currentReport: { id, scope in await fake.report(id, scope: scope) },
            write: { report, directory, authorizationReader in
                await fake.write(report, directory: directory, currentAuthorization: authorizationReader)
            },
            confirm: { report, authorization in await fake.confirm(report, authorization: authorization) }
        ))
    }

    private static func makeAuthorization(
        targetID: UUID = UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!,
        generation: UUID = UUID(uuidString: "00000000-0000-0000-0000-0000000000BB")!,
        bookmark: Data? = Data("folder-A".utf8)
    ) -> LearningReportFolderAuthorizationState {
        LearningReportFolderAuthorizationState(
            targetID: targetID,
            generation: generation,
            bookmarkData: bookmark,
            resourceIdentifier: "resource-\(targetID.uuidString)",
            accountFingerprint: "account-A"
        )
    }

    private static func makeReport(scope: String, activityID: UUID = UUID(uuidString: "00000000-0000-0000-0000-000000000055")!, revision: Int = 1, count: Int = 4) -> LearningReportDeliverySnapshot {
        LearningReportDeliverySnapshot(
            activityID: activityID,
            accountScope: scope,
            filename: "activity-\(activityID.uuidString).json",
            targetRevision: revision,
            writtenRevision: 0,
            totalCount: count,
            text: "revision=\(revision);count=\(count)"
        )
    }

    private static func expect(_ condition: Bool, file: StaticString = #file, line: UInt = #line) {
        if !condition { fatalError("expectation failed at \(file):\(line)") }
    }
}

private actor FakeDelivery {
    nonisolated let authorizationCell: LockedAuthorization
    private var authorization: LearningReportFolderAuthorizationState?
    private var directoryAvailable = true
    private var reportByID: [UUID: LearningReportDeliverySnapshot]
    private var filesByPath: [String: LearningReportDeliverySnapshot] = [:]
    private var writes = 0
    private var lookups = 0
    private var activeLookups = 0
    private var maxActiveLookups = 0
    private var blockLookup = false
    private var lookupContinuation: CheckedContinuation<Void, Never>?
    private var lookupStartedContinuation: CheckedContinuation<Void, Never>?
    private var changeDuringLookup: LearningReportFolderAuthorizationState?
    private var changeDuringWrite: LearningReportFolderAuthorizationState?
    private var nextRevisionDuringWrite: LearningReportDeliverySnapshot?
    private var rejectConfirmations = 0

    init(report: LearningReportDeliverySnapshot, authorization: LearningReportFolderAuthorizationState?) {
        self.authorization = authorization
        authorizationCell = LockedAuthorization(authorization)
        reportByID = [report.activityID: report]
    }

    func locate(_ expected: LearningReportFolderAuthorizationState) async -> LearningReportScopedDirectory? {
        lookups += 1
        activeLookups += 1
        maxActiveLookups = max(maxActiveLookups, activeLookups)
        if let lookupStartedContinuation {
            self.lookupStartedContinuation = nil
            lookupStartedContinuation.resume()
        }
        if blockLookup {
            await withCheckedContinuation { lookupContinuation = $0 }
            blockLookup = false
        }
        if let changeDuringLookup {
            authorization = changeDuringLookup
            authorizationCell.value = changeDuringLookup
            self.changeDuringLookup = nil
        }
        activeLookups -= 1
        guard directoryAvailable, authorization == expected, expected.bookmarkData != nil else { return nil }
        return LearningReportScopedDirectory(
            url: URL(fileURLWithPath: "/virtual/\(expected.targetID.uuidString)/\(expected.generation.uuidString)", isDirectory: true),
            authorization: expected,
            stopAccessing: { _ in }
        )
    }

    func pending(_ scope: String) -> [LearningReportDeliverySnapshot] {
        reportByID.values.filter { $0.accountScope == scope && $0.isPending }
    }

    func report(_ id: UUID, scope: String? = nil) -> LearningReportDeliverySnapshot? {
        guard let report = reportByID[id], scope == nil || report.accountScope == scope else { return nil }
        return report
    }

    func write(
        _ report: LearningReportDeliverySnapshot,
        directory: LearningReportScopedDirectory,
        currentAuthorization: @Sendable () -> LearningReportFolderAuthorizationState?
    ) async -> Bool {
        if let changeDuringWrite {
            authorization = changeDuringWrite
            authorizationCell.value = changeDuringWrite
            self.changeDuringWrite = nil
        }
        if let nextRevisionDuringWrite {
            reportByID[report.activityID] = nextRevisionDuringWrite
            self.nextRevisionDuringWrite = nil
        }
        guard authorization == directory.authorization,
              currentAuthorization() == directory.authorization,
              report.accountScope == directory.authorization.scope else { return false }
        filesByPath[directory.url.appendingPathComponent(report.filename).path] = report
        writes += 1
        return true
    }

    func confirm(
        _ report: LearningReportDeliverySnapshot,
        authorization: LearningReportFolderAuthorizationState
    ) -> LearningReportDeliveryConfirmation {
        guard self.authorization == authorization,
              let current = reportByID[report.activityID],
              current.accountScope == authorization.scope else { return .rejected }
        if rejectConfirmations > 0 {
            rejectConfirmations -= 1
            return .rejected
        }
        guard current.targetRevision == report.targetRevision else { return .superseded }
        reportByID[report.activityID] = current.withWrittenRevision(report.targetRevision)
        return .confirmed
    }

    func blockNextLookup() { blockLookup = true }
    func waitForLookup() async {
        if lookups > 0 { return }
        await withCheckedContinuation { lookupStartedContinuation = $0 }
    }
    func releaseLookup() {
        let continuation = lookupContinuation
        lookupContinuation = nil
        continuation?.resume()
    }
    func changeAuthorizationDuringNextLookup(to state: LearningReportFolderAuthorizationState) { changeDuringLookup = state }
    func changeAuthorizationInsideNextWrite(to state: LearningReportFolderAuthorizationState) { changeDuringWrite = state }
    func setDirectoryAvailable(_ available: Bool) { directoryAvailable = available }
    func addReport(_ report: LearningReportDeliverySnapshot) { reportByID[report.activityID] = report }
    func setAuthorization(_ authorization: LearningReportFolderAuthorizationState?) {
        self.authorization = authorization
        authorizationCell.value = authorization
    }
    func rejectNextConfirmation() { rejectConfirmations += 1 }
    func reviseDuringNextWrite(to snapshot: LearningReportDeliverySnapshot) { nextRevisionDuringWrite = snapshot }
    func files() -> [String: LearningReportDeliverySnapshot] { filesByPath }
    func writeCount() -> Int { writes }
    func lookupCount() -> Int { lookups }
    func maxConcurrentLookups() -> Int { maxActiveLookups }
}

private final class LockedAuthorization: @unchecked Sendable {
    private let lock = NSLock()
    private var storedValue: LearningReportFolderAuthorizationState?
    init(_ value: LearningReportFolderAuthorizationState?) { storedValue = value }
    var value: LearningReportFolderAuthorizationState? {
        get { lock.lock(); defer { lock.unlock() }; return storedValue }
        set { lock.lock(); defer { lock.unlock() }; storedValue = newValue }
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
