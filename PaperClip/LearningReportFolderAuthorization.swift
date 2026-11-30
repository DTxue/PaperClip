import Foundation
import CryptoKit

struct LearningReportFolderAuthorizationState: Codable, Equatable, Sendable {
    let targetID: UUID
    let generation: UUID
    let bookmarkData: Data?
    let resourceIdentifier: String?
    let accountFingerprint: String?

    var scope: String { "folder-v1:\(targetID.uuidString)" }
}

final class LearningReportFolderAuthorizationStore: @unchecked Sendable {
    struct Persistence: Sendable {
        let read: @Sendable () throws -> Data?
        let write: @Sendable (Data) throws -> Void
    }

    static let shared = LearningReportFolderAuthorizationStore(
        persistence: Persistence(
            read: { UserDefaults.standard.data(forKey: "paperClip.learningReportFolderAuthorization") },
            write: { UserDefaults.standard.set($0, forKey: "paperClip.learningReportFolderAuthorization") }
        ),
        accountFingerprint: { currentCloudAccountFingerprint() }
    )

    private let lock = NSRecursiveLock()
    private let persistence: Persistence
    private let accountFingerprint: @Sendable () -> String?

    init(persistence: Persistence, accountFingerprint: @escaping @Sendable () -> String?) {
        self.persistence = persistence
        self.accountFingerprint = accountFingerprint
    }

    func currentState() throws -> LearningReportFolderAuthorizationState {
        lock.lock(); defer { lock.unlock() }
        return try currentStateLocked()
    }

    func authorizationForDelivery() -> LearningReportFolderAuthorizationState? {
        guard let state = try? currentState(),
              state.bookmarkData != nil,
              accountIsAvailable(for: state) else { return nil }
        return state
    }

    func scopeForNewActivity() -> String? {
        try? currentState().scope
    }

    func isCurrent(_ expected: LearningReportFolderAuthorizationState) -> Bool {
        guard let current = try? currentState() else { return false }
        return current == expected && accountIsAvailable(for: expected)
    }

    func withCurrentAuthorization<T>(
        _ expected: LearningReportFolderAuthorizationState,
        perform operation: () throws -> T
    ) throws -> T? {
        lock.lock(); defer { lock.unlock() }
        guard try currentStateLocked() == expected,
              accountIsAvailableLocked(for: expected) else { return nil }
        return try operation()
    }

    func commitSelection(
        bookmarkData: Data,
        resourceIdentifier: String,
        expectedState: LearningReportFolderAuthorizationState,
        provenSameDirectory: Bool
    ) throws -> LearningReportFolderAuthorizationState {
        lock.lock(); defer { lock.unlock() }
        let current = try currentStateLocked()
        guard current == expectedState else { throw LearningReportFolderAuthorizationError.authorizationChanged }
        let operationAccount = current.accountFingerprint
        guard accountFingerprint() == operationAccount else {
            throw LearningReportFolderAuthorizationError.authorizationChanged
        }
        let sameExistingTarget = current.bookmarkData != nil
            && provenSameDirectory
            && current.accountFingerprint == operationAccount
        let targetID = current.bookmarkData == nil || sameExistingTarget ? current.targetID : UUID()
        let replacement = LearningReportFolderAuthorizationState(
            targetID: targetID,
            generation: UUID(),
            bookmarkData: bookmarkData,
            resourceIdentifier: resourceIdentifier,
            accountFingerprint: operationAccount
        )
        guard accountFingerprint() == operationAccount else {
            throw LearningReportFolderAuthorizationError.authorizationChanged
        }
        try persist(replacement)
        return replacement
    }

    @discardableResult
    func refreshBookmark(
        bookmarkData: Data,
        resourceIdentifier: String,
        expectedState: LearningReportFolderAuthorizationState
    ) throws -> LearningReportFolderAuthorizationState? {
        lock.lock(); defer { lock.unlock() }
        let current = try currentStateLocked()
        guard current == expectedState,
              current.bookmarkData != nil,
              current.accountFingerprint == accountFingerprint() else { return nil }
        let refreshed = LearningReportFolderAuthorizationState(
            targetID: current.targetID,
            generation: UUID(),
            bookmarkData: bookmarkData,
            resourceIdentifier: resourceIdentifier,
            accountFingerprint: current.accountFingerprint
        )
        try persist(refreshed)
        return refreshed
    }

    private func currentStateLocked() throws -> LearningReportFolderAuthorizationState {
        if let data = try persistence.read() {
            let stored = try JSONDecoder().decode(LearningReportFolderAuthorizationState.self, from: data)
            let currentAccount = accountFingerprint()
            // A missing token pauses a previously verified binding without destroying it.
            // A never-verified folder may be used only while it remains unverified; when a
            // token later appears, force an explicit selection instead of guessing its owner.
            if currentAccount == nil { return stored }
            guard stored.accountFingerprint != currentAccount else { return stored }
            let rotated = LearningReportFolderAuthorizationState(
                targetID: UUID(), generation: UUID(), bookmarkData: nil,
                resourceIdentifier: nil, accountFingerprint: currentAccount
            )
            try persist(rotated)
            return rotated
        }
        let initial = LearningReportFolderAuthorizationState(
            targetID: UUID(), generation: UUID(), bookmarkData: nil,
            resourceIdentifier: nil, accountFingerprint: accountFingerprint()
        )
        try persist(initial)
        return initial
    }

    private func accountIsAvailable(for state: LearningReportFolderAuthorizationState) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return accountIsAvailableLocked(for: state)
    }

    private func accountIsAvailableLocked(for state: LearningReportFolderAuthorizationState) -> Bool {
        let currentAccount = accountFingerprint()
        if currentAccount == nil { return state.accountFingerprint == nil }
        return state.accountFingerprint == currentAccount
    }

    private func persist(_ state: LearningReportFolderAuthorizationState) throws {
        let data = try JSONEncoder().encode(state)
        try persistence.write(data)
    }

    private static func currentCloudAccountFingerprint() -> String? {
        guard let token = FileManager.default.ubiquityIdentityToken,
              let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: false)
        else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

enum LearningReportFolderAuthorizationError: LocalizedError {
    case authorizationChanged
    case securityScopeUnavailable
    case missingResourceIdentifier

    var errorDescription: String? {
        switch self {
        case .authorizationChanged: "授权状态已变化，请重新选择报告文件夹。"
        case .securityScopeUnavailable: "系统未授予所选文件夹访问权限。"
        case .missingResourceIdentifier: "无法验证所选文件夹身份。"
        }
    }
}

struct LearningReportFolderBookmarkAPI: Sendable {
    struct Resolution: Sendable {
        let url: URL
        let isStale: Bool
    }

    let makeBookmark: @Sendable (URL) throws -> Data
    let resolveBookmark: @Sendable (Data) throws -> Resolution
    let startAccessing: @Sendable (URL) -> Bool
    let stopAccessing: @Sendable (URL) -> Void
    let isDirectory: @Sendable (URL) -> Bool
    let resourceIdentifier: @Sendable (URL) throws -> String

    static let system = LearningReportFolderBookmarkAPI(
        makeBookmark: { url in
            try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        },
        resolveBookmark: { data in
            var isStale = false
            let url = try URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &isStale)
            return Resolution(url: url, isStale: isStale)
        },
        startAccessing: { $0.startAccessingSecurityScopedResource() },
        stopAccessing: { $0.stopAccessingSecurityScopedResource() },
        isDirectory: { url in
            guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else { return false }
            return values.isDirectory == true && values.isSymbolicLink != true
        },
        resourceIdentifier: { url in
            guard let identifier = try url.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier,
                  let data = try? NSKeyedArchiver.archivedData(withRootObject: identifier, requiringSecureCoding: false)
            else { throw LearningReportFolderAuthorizationError.missingResourceIdentifier }
            return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
    )
}

final class LearningReportScopedDirectory: @unchecked Sendable {
    let url: URL
    let authorization: LearningReportFolderAuthorizationState
    private let stopAccessing: @Sendable (URL) -> Void

    init(
        url: URL,
        authorization: LearningReportFolderAuthorizationState,
        stopAccessing: @escaping @Sendable (URL) -> Void
    ) {
        self.url = url
        self.authorization = authorization
        self.stopAccessing = stopAccessing
    }

    deinit { stopAccessing(url) }
}

struct LearningReportFolderAccess: Sendable {
    let store: LearningReportFolderAuthorizationStore
    let bookmarks: LearningReportFolderBookmarkAPI

    static let shared = LearningReportFolderAccess(
        store: .shared,
        bookmarks: .system
    )

    func selectDirectory(
        _ url: URL,
        expectedState: LearningReportFolderAuthorizationState
    ) throws -> LearningReportFolderAuthorizationState {
        guard store.isCurrent(expectedState) else { throw LearningReportFolderAuthorizationError.authorizationChanged }
        guard bookmarks.startAccessing(url) else { throw LearningReportFolderAuthorizationError.securityScopeUnavailable }
        defer { bookmarks.stopAccessing(url) }
        let resourceID = try bookmarks.resourceIdentifier(url)
        let bookmark = try bookmarks.makeBookmark(url)
        var sameDirectory = false
        if let oldBookmark = expectedState.bookmarkData {
            if let old = try? bookmarks.resolveBookmark(oldBookmark),
               bookmarks.startAccessing(old.url) {
                defer { bookmarks.stopAccessing(old.url) }
                sameDirectory = (try? bookmarks.resourceIdentifier(old.url)) == resourceID
            }
        }
        return try store.commitSelection(
            bookmarkData: bookmark,
            resourceIdentifier: resourceID,
            expectedState: expectedState,
            provenSameDirectory: sameDirectory
        )
    }

    func resolveDirectory(_ authorization: LearningReportFolderAuthorizationState) -> LearningReportScopedDirectory? {
        guard store.isCurrent(authorization), let bookmark = authorization.bookmarkData,
              let resolution = try? bookmarks.resolveBookmark(bookmark),
              bookmarks.startAccessing(resolution.url) else { return nil }
        let url = resolution.url
        do {
            guard bookmarks.isDirectory(url), store.isCurrent(authorization) else {
                bookmarks.stopAccessing(url)
                return nil
            }
            if resolution.isStale {
                let refreshed = try bookmarks.makeBookmark(url)
                _ = try store.refreshBookmark(
                    bookmarkData: refreshed,
                    resourceIdentifier: try bookmarks.resourceIdentifier(url),
                    expectedState: authorization
                )
                bookmarks.stopAccessing(url)
                return nil
            }
            return LearningReportScopedDirectory(
                url: url,
                authorization: authorization,
                stopAccessing: bookmarks.stopAccessing
            )
        } catch {
            bookmarks.stopAccessing(url)
            return nil
        }
    }
}
