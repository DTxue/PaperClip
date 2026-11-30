import Foundation

@main
struct LearningReportFolderAuthorizationTests {
    static func main() throws {
        try testBookmarkSurvivesStoreRecreationAndOpensScope()
        try testChangedDirectoryGetsNewTargetID()
        try testVerifiableSameDirectoryRenewalKeepsTargetAndChangesGeneration()
        try testUnverifiableDirectoryCannotReuseOldTarget()
        try testAccountChangeRotatesTargetAndDropsOldBookmark()
        try testFailedAuthorizationSaveKeepsPreviousSelection()
        try testStaleBookmarkRefreshInvalidatesExistingGeneration()
        try testSelectionUsesSecurityScopedURLAndCancelledPickerDoesNotChangeState()
        try testAccountChangeDuringSelectionCannotReuseOldTarget()
        try testPickerResultCannotBindAfterAccountChanges()
        try testAuthorizationLockSerializesFinalWriteAndSelection()
        try testTemporaryMissingAccountKeepsBindingAndQueuedScope()
        try testValidBookmarkSurvivesResourceIdentifierChange()
        try testExplicitFolderWorksWithoutInitialIdentityButDoesNotBindWhenIdentityAppears()
        print("LearningReportFolderAuthorizationTests: passed")
    }

    private static func testBookmarkSurvivesStoreRecreationAndOpensScope() throws {
        let storage = MemoryAuthorizationStorage()
        let firstStore = makeStore(storage)
        let initial = try firstStore.currentState()
        let selected = try firstStore.commitSelection(
            bookmarkData: Data("bookmark-A".utf8), resourceIdentifier: "resource-A",
            expectedState: initial, provenSameDirectory: false
        )
        let reopenedStore = makeStore(storage)
        let reopened = try reopenedStore.currentState()
        expect(reopened == selected && reopened.scope == selected.scope)

        let scope = makeAccess(reopenedStore, storage: storage, resourceByBookmark: ["bookmark-A": "resource-A"])
        var directory: LearningReportScopedDirectory? = try require(scope.resolveDirectory(reopened))
        expect(directory?.url.path == "/provider/A" && storage.startCount == 1)
        expect(reopenedStore.isCurrent(reopened))
        directory = nil
        expect(storage.stopCount == 1)
    }

    private static func testChangedDirectoryGetsNewTargetID() throws {
        let storage = MemoryAuthorizationStorage()
        let store = makeStore(storage)
        let initial = try store.currentState()
        let first = try store.commitSelection(
            bookmarkData: Data("bookmark-A".utf8), resourceIdentifier: "resource-A",
            expectedState: initial, provenSameDirectory: false
        )
        let changed = try store.commitSelection(
            bookmarkData: Data("bookmark-B".utf8), resourceIdentifier: "resource-B",
            expectedState: first, provenSameDirectory: false
        )
        expect(changed.targetID != first.targetID)
        expect(changed.scope != first.scope)
        expect(changed.bookmarkData == Data("bookmark-B".utf8))
    }

    private static func testVerifiableSameDirectoryRenewalKeepsTargetAndChangesGeneration() throws {
        let store = makeStore(MemoryAuthorizationStorage())
        let initial = try store.currentState()
        let first = try store.commitSelection(
            bookmarkData: Data("bookmark-A-old".utf8), resourceIdentifier: "resource-A",
            expectedState: initial, provenSameDirectory: false
        )
        let renewed = try store.commitSelection(
            bookmarkData: Data("bookmark-A-new".utf8), resourceIdentifier: "resource-A-after-restart",
            expectedState: first, provenSameDirectory: true
        )
        expect(renewed.targetID == first.targetID && renewed.scope == first.scope)
        expect(renewed.generation != first.generation)
        expect(!store.isCurrent(first) && store.isCurrent(renewed))
    }

    private static func testUnverifiableDirectoryCannotReuseOldTarget() throws {
        let store = makeStore(MemoryAuthorizationStorage())
        let initial = try store.currentState()
        let first = try store.commitSelection(
            bookmarkData: Data("bookmark-A".utf8), resourceIdentifier: "resource-A",
            expectedState: initial, provenSameDirectory: false
        )
        let changed = try store.commitSelection(
            bookmarkData: Data("bookmark-A-new".utf8), resourceIdentifier: "resource-A",
            expectedState: first, provenSameDirectory: false
        )
        expect(changed.targetID != first.targetID)
    }

    private static func testAccountChangeRotatesTargetAndDropsOldBookmark() throws {
        let storage = MemoryAuthorizationStorage()
        let account = MutableAccount("account-A")
        let store = makeStore(storage, account: account)
        let initial = try store.currentState()
        let selected = try store.commitSelection(
            bookmarkData: Data("bookmark-A".utf8), resourceIdentifier: "resource-A",
            expectedState: initial, provenSameDirectory: false
        )
        account.value = "account-B"
        let rotated = try store.currentState()
        expect(rotated.targetID != selected.targetID && rotated.scope != selected.scope)
        expect(rotated.bookmarkData == nil && rotated.resourceIdentifier == nil)
        expect(!store.isCurrent(selected))
    }

    private static func testFailedAuthorizationSaveKeepsPreviousSelection() throws {
        let storage = MemoryAuthorizationStorage()
        let store = makeStore(storage)
        let initial = try store.currentState()
        let selected = try store.commitSelection(
            bookmarkData: Data("bookmark-A".utf8), resourceIdentifier: "resource-A",
            expectedState: initial, provenSameDirectory: false
        )
        storage.failNextWrite = true
        do {
            _ = try store.commitSelection(
                bookmarkData: Data("bookmark-B".utf8), resourceIdentifier: "resource-B",
                expectedState: selected, provenSameDirectory: false
            )
            fatalError("expected authorization write failure")
        } catch FolderAuthorizationTestError.injected {}
        let persisted = try store.currentState()
        expect(persisted == selected)
    }

    private static func testStaleBookmarkRefreshInvalidatesExistingGeneration() throws {
        let storage = MemoryAuthorizationStorage()
        let store = makeStore(storage)
        let initial = try store.currentState()
        let selected = try store.commitSelection(
            bookmarkData: Data("stale-bookmark".utf8), resourceIdentifier: "resource-A",
            expectedState: initial, provenSameDirectory: false
        )
        let access = makeAccess(
            store,
            storage: storage,
            resourceByBookmark: ["stale-bookmark": "resource-A"],
            staleBookmarks: ["stale-bookmark"]
        )
        let result = access.resolveDirectory(selected)
        expect(result == nil)
        let refreshed = try store.currentState()
        expect(refreshed.targetID == selected.targetID && refreshed.generation != selected.generation)
        expect(refreshed.bookmarkData == Data("bookmark-A".utf8))
        expect(!store.isCurrent(selected))
    }

    private static func testSelectionUsesSecurityScopedURLAndCancelledPickerDoesNotChangeState() throws {
        let storage = MemoryAuthorizationStorage()
        let store = makeStore(storage)
        let initial = try store.currentState()
        let accessCounter = AccessCounter()
        let access = LearningReportFolderAccess(
            store: store,
            bookmarks: .init(
                makeBookmark: { url in
                    expect(url.path == "/provider/PaperClip Reports")
                    expect(accessCounter.starts == 1)
                    return Data("selected-bookmark".utf8)
                },
                resolveBookmark: { _ in throw FolderAuthorizationTestError.unknownBookmark },
                startAccessing: { _ in accessCounter.starts += 1; return true },
                stopAccessing: { _ in accessCounter.stops += 1 },
                isDirectory: { _ in true },
                resourceIdentifier: { _ in "selected-resource" }
            )
        )
        let selected = try access.selectDirectory(
            URL(fileURLWithPath: "/provider/PaperClip Reports", isDirectory: true),
            expectedState: initial
        )
        expect(selected.bookmarkData == Data("selected-bookmark".utf8))
        expect(accessCounter.starts == 1 && accessCounter.stops == 1)
        let unchanged = try store.currentState()
        expect(unchanged == selected && unchanged != initial)
    }

    private static func testPickerResultCannotBindAfterAccountChanges() throws {
        let storage = MemoryAuthorizationStorage()
        let account = MutableAccount("account-A")
        let store = makeStore(storage, account: account)
        let pickerAuthorization = try store.currentState()
        let access = makeAccess(store, storage: storage, resourceByBookmark: [:])

        account.value = "account-B"
        do {
            _ = try access.selectDirectory(
                URL(fileURLWithPath: "/provider/account-A-reports", isDirectory: true),
                expectedState: pickerAuthorization
            )
            fatalError("Expected a picker opened under account A to reject its result under account B")
        } catch LearningReportFolderAuthorizationError.authorizationChanged {}

        let current = try store.currentState()
        expect(current.accountFingerprint == "account-B")
        expect(current.targetID != pickerAuthorization.targetID && current.bookmarkData == nil)
    }

    private static func testAccountChangeDuringSelectionCannotReuseOldTarget() throws {
        let storage = MemoryAuthorizationStorage()
        let account = MutableAccount("account-A")
        let store = LearningReportFolderAuthorizationStore(
            persistence: .init(read: { try storage.read() }, write: { try storage.write($0) }),
            accountFingerprint: {
                if account.incrementReadCount() == 7 { account.value = "account-B" }
                return account.value
            }
        )
        let initial = try store.currentState()
        let previous = try store.commitSelection(
            bookmarkData: Data("bookmark-A".utf8), resourceIdentifier: "resource-A",
            expectedState: initial, provenSameDirectory: false
        )
        do {
            _ = try store.commitSelection(
                bookmarkData: Data("bookmark-B".utf8), resourceIdentifier: "resource-A",
                expectedState: previous, provenSameDirectory: true
            )
            fatalError("Expected selection to reject an account change")
        } catch LearningReportFolderAuthorizationError.authorizationChanged {}
        let persisted = try store.currentState()
        expect(persisted.targetID != previous.targetID)
        expect(persisted.bookmarkData == nil && persisted.accountFingerprint == "account-B")
    }

    private static func testAuthorizationLockSerializesFinalWriteAndSelection() throws {
        let storage = MemoryAuthorizationStorage()
        let store = makeStore(storage)
        let initial = try store.currentState()
        let selected = try store.commitSelection(
            bookmarkData: Data("bookmark-A".utf8), resourceIdentifier: "resource-A",
            expectedState: initial, provenSameDirectory: false
        )
        let state = WriteLockTestState()
        let writer = Thread {
            do {
                let result = try store.withCurrentAuthorization(selected) {
                    state.writeStarted.signal()
                    state.allowWrite.wait()
                    return true
                }
                state.writeResult = result
            } catch { state.writeError = error }
            state.writeFinished.signal()
        }
        writer.start()
        if state.writeStarted.wait(timeout: .now() + 1) != .success { fatalError("atomic write did not start") }
        let selection = Thread {
            state.selectionStarted.signal()
            do {
                let replacement = try store.commitSelection(
                    bookmarkData: Data("bookmark-B".utf8), resourceIdentifier: "resource-B",
                    expectedState: selected, provenSameDirectory: false
                )
                state.selectionResult = replacement
            } catch { state.selectionError = error }
            state.selectionFinished.signal()
        }
        selection.start()
        if state.selectionStarted.wait(timeout: .now() + 1) != .success { fatalError("folder selection did not start") }
        let changedBeforeWriteReleased = state.selectionFinished.wait(timeout: .now() + 0.05) == .success
        if changedBeforeWriteReleased { fatalError("directory changed inside final write boundary") }
        state.allowWrite.signal()
        if state.writeFinished.wait(timeout: .now() + 1) != .success { fatalError("atomic write did not finish") }
        if state.writeResult != true { fatalError("write rejected while authorization lock was held") }
        if state.selectionFinished.wait(timeout: .now() + 1) != .success { fatalError("selection did not resume after write") }
        if state.selectionError != nil { fatalError("folder selection failed after write") }
        if state.selectionResult?.targetID == selected.targetID { fatalError("changed folder reused old target") }
    }

    private static func testTemporaryMissingAccountKeepsBindingAndQueuedScope() throws {
        let storage = MemoryAuthorizationStorage()
        let account = MutableAccount("account-A")
        let store = makeStore(storage, account: account)
        let initial = try store.currentState()
        let selected = try store.commitSelection(
            bookmarkData: Data("bookmark-A".utf8), resourceIdentifier: "resource-A",
            expectedState: initial, provenSameDirectory: false
        )
        account.value = nil
        let unavailable = try store.currentState()
        expect(unavailable == selected)
        expect(store.scopeForNewActivity() == selected.scope)
        expect(store.authorizationForDelivery() == nil)
        account.value = "account-A"
        let restored = try store.currentState()
        expect(restored == selected)
        expect(store.authorizationForDelivery() == selected)
    }

    private static func testValidBookmarkSurvivesResourceIdentifierChange() throws {
        let storage = MemoryAuthorizationStorage()
        let store = makeStore(storage)
        let initial = try store.currentState()
        let selected = try store.commitSelection(
            bookmarkData: Data("bookmark-A".utf8), resourceIdentifier: "resource-A-before-restart",
            expectedState: initial, provenSameDirectory: false
        )
        let access = LearningReportFolderAccess(
            store: store,
            bookmarks: .init(
                makeBookmark: { _ in Data("refreshed-bookmark".utf8) },
                resolveBookmark: { _ in .init(url: URL(fileURLWithPath: "/provider/original-folder", isDirectory: true), isStale: false) },
                startAccessing: { _ in true },
                stopAccessing: { _ in },
                isDirectory: { _ in true },
                resourceIdentifier: { _ in "resource-A-after-restart" }
            )
        )
        let directory = access.resolveDirectory(selected)
        expect(directory?.url.path == "/provider/original-folder")
        expect(store.isCurrent(selected))
    }

    private static func testExplicitFolderWorksWithoutInitialIdentityButDoesNotBindWhenIdentityAppears() throws {
        let storage = MemoryAuthorizationStorage()
        let account = MutableAccount(nil)
        let store = makeStore(storage, account: account)
        let initial = try store.currentState()
        let selected = try store.commitSelection(
            bookmarkData: Data("explicit-bookmark".utf8), resourceIdentifier: "resource-A",
            expectedState: initial, provenSameDirectory: false
        )
        expect(store.authorizationForDelivery() == selected)
        account.value = "first-seen-account"
        let rotated = try store.currentState()
        expect(rotated.targetID != selected.targetID && rotated.bookmarkData == nil)
        expect(store.authorizationForDelivery() == nil)
    }

    private static func makeStore(_ storage: MemoryAuthorizationStorage, account: MutableAccount = MutableAccount("account-A")) -> LearningReportFolderAuthorizationStore {
        LearningReportFolderAuthorizationStore(
            persistence: .init(
                read: { try storage.read() },
                write: { try storage.write($0) }
            ),
            accountFingerprint: { account.value }
        )
    }

    private static func makeAccess(
        _ store: LearningReportFolderAuthorizationStore,
        storage: MemoryAuthorizationStorage,
        resourceByBookmark: [String: String],
        staleBookmarks: Set<String> = []
    ) -> LearningReportFolderAccess {
        LearningReportFolderAccess(
            store: store,
            bookmarks: .init(
                makeBookmark: { url in Data("bookmark-\(url.lastPathComponent)".utf8) },
                resolveBookmark: { data in
                    let key = String(decoding: data, as: UTF8.self)
                    guard let resource = resourceByBookmark[key] else { throw FolderAuthorizationTestError.unknownBookmark }
                    return .init(
                        url: URL(fileURLWithPath: "/provider/\(resource.suffix(1))", isDirectory: true),
                        isStale: staleBookmarks.contains(key)
                    )
                },
                startAccessing: { _ in storage.startCount += 1; return true },
                stopAccessing: { _ in storage.stopCount += 1 },
                isDirectory: { _ in true },
                resourceIdentifier: { url in
                    let leaf = url.lastPathComponent
                    if resourceByBookmark.values.contains(where: { $0.suffix(1) == leaf.suffix(1) }) {
                        return "resource-\(leaf.suffix(1))"
                    }
                    return leaf
                }
            )
        )
    }

    private static func require<T>(_ value: T?) throws -> T {
        guard let value else { throw CocoaError(.coderInvalidValue) }
        return value
    }

    private static func expect(_ value: @autoclosure () -> Bool) {
        if !value() { fatalError("expectation failed") }
    }
}

private enum FolderAuthorizationTestError: Error { case injected, unknownBookmark }

private final class WriteLockTestState: @unchecked Sendable {
    let writeStarted = DispatchSemaphore(value: 0)
    let allowWrite = DispatchSemaphore(value: 0)
    let writeFinished = DispatchSemaphore(value: 0)
    let selectionStarted = DispatchSemaphore(value: 0)
    let selectionFinished = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var storedWriteResult: Bool?
    private var storedWriteError: Error?
    private var storedSelectionResult: LearningReportFolderAuthorizationState?
    private var storedSelectionError: Error?
    var writeResult: Bool? { get { lock.lock(); defer { lock.unlock() }; return storedWriteResult } set { lock.lock(); defer { lock.unlock() }; storedWriteResult = newValue } }
    var writeError: Error? { get { lock.lock(); defer { lock.unlock() }; return storedWriteError } set { lock.lock(); defer { lock.unlock() }; storedWriteError = newValue } }
    var selectionResult: LearningReportFolderAuthorizationState? { get { lock.lock(); defer { lock.unlock() }; return storedSelectionResult } set { lock.lock(); defer { lock.unlock() }; storedSelectionResult = newValue } }
    var selectionError: Error? { get { lock.lock(); defer { lock.unlock() }; return storedSelectionError } set { lock.lock(); defer { lock.unlock() }; storedSelectionError = newValue } }
}


private final class MemoryAuthorizationStorage: @unchecked Sendable {
    private let lock = NSLock()
    private var data: Data?
    var failNextWrite = false
    var startCount = 0
    var stopCount = 0

    func read() throws -> Data? {
        lock.lock(); defer { lock.unlock() }; return data
    }

    func write(_ newData: Data) throws {
        lock.lock(); defer { lock.unlock() }
        if failNextWrite { failNextWrite = false; throw FolderAuthorizationTestError.injected }
        data = newData
    }
}

private final class MutableAccount: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: String?
    private var storedReadCount = 0
    init(_ value: String?) { stored = value }
    func incrementReadCount() -> Int {
        lock.lock(); defer { lock.unlock() }
        storedReadCount += 1
        return storedReadCount
    }
    var value: String? {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); defer { lock.unlock() }; stored = newValue }
    }
}

private final class AccessCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var storedStarts = 0
    private var storedStops = 0
    var starts: Int {
        get { lock.lock(); defer { lock.unlock() }; return storedStarts }
        set { lock.lock(); defer { lock.unlock() }; storedStarts = newValue }
    }
    var stops: Int {
        get { lock.lock(); defer { lock.unlock() }; return storedStops }
        set { lock.lock(); defer { lock.unlock() }; storedStops = newValue }
    }
}

