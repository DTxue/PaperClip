import Foundation
import SwiftData
import os

@Model
final class LearningReportPublication {
    @Attribute(.unique) var activityID: UUID
    var summaryJSON: String
    var targetRevision: Int
    var writtenRevision: Int
    var accountScope: String?
    var filename: String

    init(summary: LearningReportSummary, accountScope: String?) throws {
        activityID = summary.activityID
        summaryJSON = String(decoding: try JSONEncoder().encode(summary), as: UTF8.self)
        targetRevision = 1
        writtenRevision = 0
        self.accountScope = accountScope
        filename = summary.exportFilename
    }

    var summary: LearningReportSummary? {
        try? JSONDecoder().decode(LearningReportSummary.self, from: Data(summaryJSON.utf8))
    }

    func update(summary: LearningReportSummary) throws {
        guard summary.activityID == activityID else { return }
        summaryJSON = String(decoding: try JSONEncoder().encode(summary), as: UTF8.self)
        targetRevision += 1
    }
}

enum LearningReportQueue {
    @MainActor
    @discardableResult
    static func enqueue(
        _ summary: LearningReportSummary,
        in context: ModelContext,
        revisingPublished: Bool = false
    ) throws -> Bool {
        guard let change = try prepareChange(summary, in: context, revisingPublished: revisingPublished) else { return false }
        change.apply(in: context)
        return change.inserted
    }

    @MainActor
    static func commit(
        summary: LearningReportSummary?,
        session: VocabularyStudySession? = nil,
        in context: ModelContext,
        prepare: () throws -> Void = {},
        save: () throws -> Void
    ) throws {
        try prepare()
        let change = try summary.flatMap { try prepareChange($0, in: context) }
        if let session { context.insert(session) }
        change?.apply(in: context)
        do {
            try save()
        } catch {
            change?.undo(in: context)
            if let session { context.delete(session) }
            throw error
        }
    }

    @MainActor
    private static func prepareChange(
        _ summary: LearningReportSummary,
        in context: ModelContext,
        revisingPublished: Bool = false
    ) throws -> Change? {
        let descriptor = FetchDescriptor<LearningReportPublication>(
            predicate: #Predicate { $0.activityID == summary.activityID }
        )
        if let existing = try context.fetch(descriptor).first {
            if revisingPublished || existing.targetRevision != existing.writtenRevision,
               let current = existing.summary,
               current != summary {
                let json = try encoded(summary)
                return Change(
                    record: existing,
                    inserted: false,
                    summaryJSON: json,
                    targetRevision: existing.targetRevision + 1,
                    previousSummaryJSON: existing.summaryJSON,
                    previousTargetRevision: existing.targetRevision
                )
            }
            return nil
        }
        return Change(
            record: try LearningReportPublication(
                summary: summary,
                accountScope: LearningReportFolderAuthorizationStore.shared.scopeForNewActivity()
            ),
            inserted: true,
            summaryJSON: try encoded(summary),
            targetRevision: 1,
            previousSummaryJSON: nil,
            previousTargetRevision: nil
        )
    }

    private static func encoded(_ summary: LearningReportSummary) throws -> String {
        String(decoding: try JSONEncoder().encode(summary), as: UTF8.self)
    }

    @MainActor
    private struct Change {
        let record: LearningReportPublication
        let inserted: Bool
        let summaryJSON: String
        let targetRevision: Int
        let previousSummaryJSON: String?
        let previousTargetRevision: Int?

        func apply(in context: ModelContext) {
            if inserted {
                context.insert(record)
            } else {
                record.summaryJSON = summaryJSON
                record.targetRevision = targetRevision
            }
        }

        func undo(in context: ModelContext) {
            if inserted {
                context.delete(record)
            } else {
                record.summaryJSON = previousSummaryJSON ?? record.summaryJSON
                record.targetRevision = previousTargetRevision ?? record.targetRevision
            }
        }
    }
}

@MainActor
enum LearningReportPublisher {
    nonisolated private static let logger = Logger(subsystem: "com.paperclip.ipad", category: "LearningReports")
    private static var coordinators: [ObjectIdentifier: LearningReportDeliveryCoordinator] = [:]

    static func publishPending(in context: ModelContext) {
        publishPending(in: context.container)
    }

    static func publishPending(in container: ModelContainer) {
        guard !container.configurations.contains(where: \.isStoredInMemoryOnly) else { return }
        let key = ObjectIdentifier(container)
        let coordinator: LearningReportDeliveryCoordinator
        if let existing = coordinators[key] {
            coordinator = existing
        } else {
            coordinator = makeCoordinator(container: container)
            coordinators[key] = coordinator
        }
        Task { await coordinator.trigger() }
    }

    private static func makeCoordinator(container: ModelContainer) -> LearningReportDeliveryCoordinator {
        LearningReportDeliveryCoordinator(dependencies: .init(
            currentAuthorization: { LearningReportFolderAuthorizationStore.shared.authorizationForDelivery() },
            locateDirectory: { authorization in
                await Task.detached(priority: .utility) {
                    LearningReportFolderAccess.shared.resolveDirectory(authorization)
                }.value
            },
            pendingReports: { scope in await loadSnapshots(in: container, scope: scope) },
            currentReport: { id, scope in await loadSnapshot(id: id, in: container, scope: scope) },
            write: { snapshot, directory, currentAuthorization in
                write(snapshot, directory: directory, currentAuthorization: currentAuthorization)
            },
            confirm: { snapshot, authorization in
                await confirm(snapshot, in: container, authorization: authorization)
            }
        ))
    }

    @MainActor
    private static func loadSnapshots(in container: ModelContainer, scope: String) -> [LearningReportDeliverySnapshot] {
        do {
            let context = ModelContext(container)
            return try context.fetch(FetchDescriptor<LearningReportPublication>())
                .filter { $0.accountScope == scope && $0.targetRevision != $0.writtenRevision }
                .compactMap(snapshot(from:))
        } catch let error as NSError {
            logger.error("Report queue read failed, domain=\(error.domain, privacy: .public), code=\(error.code)")
            return []
        }
    }

    @MainActor
    private static func loadSnapshot(id: UUID, in container: ModelContainer, scope: String) -> LearningReportDeliverySnapshot? {
        do {
            let context = ModelContext(container)
            let descriptor = FetchDescriptor<LearningReportPublication>(predicate: #Predicate { $0.activityID == id })
            guard let record = try context.fetch(descriptor).first, record.accountScope == scope else { return nil }
            return snapshot(from: record)
        } catch let error as NSError {
            logger.error("Report refresh failed, domain=\(error.domain, privacy: .public), code=\(error.code)")
            return nil
        }
    }

    @MainActor
    private static func snapshot(from record: LearningReportPublication) -> LearningReportDeliverySnapshot? {
        guard let summary = record.summary,
              summary.activity == .vocabularyTest, summary.testRecord != nil,
              let json = try? summary.exportJSON() else { return nil }
        return LearningReportDeliverySnapshot(
            activityID: record.activityID,
            accountScope: record.accountScope,
            // Older queue rows may still store a .txt filename.
            filename: record.filename.hasSuffix(".json") ? record.filename : summary.exportFilename,
            targetRevision: record.targetRevision,
            writtenRevision: record.writtenRevision,
            totalCount: summary.totalCount,
            text: json
        )
    }

    @MainActor
    static func confirm(
        _ snapshot: LearningReportDeliverySnapshot,
        in container: ModelContainer,
        authorization: LearningReportFolderAuthorizationState,
        currentAuthorization: () -> LearningReportFolderAuthorizationState? = {
            LearningReportFolderAuthorizationStore.shared.authorizationForDelivery()
        }
    ) -> LearningReportDeliveryConfirmation {
        guard currentAuthorization() == authorization,
              snapshot.accountScope == authorization.scope else { return .rejected }
        do {
            let context = ModelContext(container)
            let activityID = snapshot.activityID
            let descriptor = FetchDescriptor<LearningReportPublication>(predicate: #Predicate { $0.activityID == activityID })
            guard let record = try context.fetch(descriptor).first,
                  record.accountScope == authorization.scope,
                  currentAuthorization() == authorization else { return .rejected }
            guard record.targetRevision == snapshot.targetRevision else { return .superseded }
            let previous = record.writtenRevision
            record.writtenRevision = snapshot.targetRevision
            do { try context.save() }
            catch { record.writtenRevision = previous; throw error }
            return .confirmed
        } catch let error as NSError {
            logger.error("Report confirmation failed, domain=\(error.domain, privacy: .public), code=\(error.code)")
            return .rejected
        }
    }

    nonisolated private static func write(
        _ snapshot: LearningReportDeliverySnapshot,
        directory: LearningReportScopedDirectory,
        currentAuthorization: @Sendable () -> LearningReportFolderAuthorizationState?
    ) -> Bool {
        let root = directory.url.standardizedFileURL
        guard directory.authorization == currentAuthorization(),
              snapshot.accountScope == directory.authorization.scope,
              !snapshot.filename.isEmpty,
              snapshot.filename != ".",
              snapshot.filename != "..",
              !snapshot.filename.contains("/"),
              !snapshot.filename.contains("\\") else { return false }
        let destination = root.appendingPathComponent(snapshot.filename, isDirectory: false).standardizedFileURL
        guard destination.deletingLastPathComponent() == root else { return false }
        do {
            let directoryValues = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard directoryValues.isDirectory == true,
                  directoryValues.isSymbolicLink != true,
                  directory.authorization == currentAuthorization() else { return false }
            let data = Data(snapshot.text.utf8)
            var didWrite = false
            var coordinationError: NSError?
            var writeError: Error?
            NSFileCoordinator(filePresenter: nil).coordinate(
                writingItemAt: destination,
                options: .forReplacing,
                error: &coordinationError
            ) { url in
                guard url.standardizedFileURL == destination,
                      directory.authorization == currentAuthorization() else { return }
                let didPerformWrite: ()? = try? LearningReportFolderAuthorizationStore.shared.withCurrentAuthorization(
                    directory.authorization
                ) {
                    do { try data.write(to: url, options: .atomic); didWrite = true }
                    catch { writeError = error }
                }
                guard didPerformWrite != nil else { return }
            }
            if let error = coordinationError ?? (writeError as NSError?) {
                logger.error("Report file write failed, domain=\(error.domain, privacy: .public), code=\(error.code)")
            }
            return didWrite
        } catch let error as NSError {
            logger.error("Report directory operation failed, domain=\(error.domain, privacy: .public), code=\(error.code)")
            return false
        }
    }
}

@MainActor
enum VocabularyTestAIReportPersistence {
    @discardableResult
    static func persist(
        responseJSON: String,
        cacheKey: String,
        aiErrorTypes: [LearningReportErrorType],
        sessionID: UUID,
        in context: ModelContext,
        save: () throws -> Void
    ) throws -> Bool {
        let sessionDescriptor = FetchDescriptor<VocabularyStudySession>(
            predicate: #Predicate { $0.id == sessionID }
        )
        guard let session = try context.fetch(sessionDescriptor).first else { return false }
        let reportDescriptor = FetchDescriptor<LearningReportPublication>(
            predicate: #Predicate { $0.activityID == sessionID }
        )
        let publication = try context.fetch(reportDescriptor).first
        let oldItemsJSON = session.itemsJSON
        let oldSummaryJSON = publication?.summaryJSON
        let oldTargetRevision = publication?.targetRevision
        let cacheChanged = !session.aiReportCache.contains {
            $0.key == cacheKey && $0.responseJSON == responseJSON
        }
        let normalizedTypes = Array(Set(aiErrorTypes)).sorted { $0.rawValue < $1.rawValue }
        let summaryChanged: Bool
        if let publication, var summary = publication.summary,
           publication.activityID == sessionID,
           summary.activity == .vocabularyTest,
           summary.aiErrorTypes != normalizedTypes {
            summary.aiErrorTypes = normalizedTypes
            try publication.update(summary: summary)
            summaryChanged = true
        } else {
            summaryChanged = false
        }
        guard cacheChanged || summaryChanged else { return false }
        if cacheChanged { session.storeAIReportJSON(responseJSON, for: cacheKey) }
        do {
            try save()
            return true
        } catch {
            session.itemsJSON = oldItemsJSON
            if let publication, let oldSummaryJSON, let oldTargetRevision {
                publication.summaryJSON = oldSummaryJSON
                publication.targetRevision = oldTargetRevision
            }
            throw error
        }
    }
}
