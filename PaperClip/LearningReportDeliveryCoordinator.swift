import Foundation

struct LearningReportDeliverySnapshot: Sendable, Equatable {
    let activityID: UUID
    let accountScope: String?
    let filename: String
    let targetRevision: Int
    let writtenRevision: Int
    let totalCount: Int
    let text: String

    var isPending: Bool { targetRevision != writtenRevision }

    func withWrittenRevision(_ revision: Int) -> Self {
        Self(
            activityID: activityID,
            accountScope: accountScope,
            filename: filename,
            targetRevision: targetRevision,
            writtenRevision: revision,
            totalCount: totalCount,
            text: text
        )
    }
}

enum LearningReportDeliveryConfirmation: Sendable {
    case confirmed
    case superseded
    case rejected
}

actor LearningReportDeliveryCoordinator {
    struct Dependencies: Sendable {
        let currentAuthorization: @Sendable () -> LearningReportFolderAuthorizationState?
        let locateDirectory: @Sendable (LearningReportFolderAuthorizationState) async -> LearningReportScopedDirectory?
        let pendingReports: @Sendable (String) async -> [LearningReportDeliverySnapshot]
        let currentReport: @Sendable (UUID, String) async -> LearningReportDeliverySnapshot?
        let write: @Sendable (
            LearningReportDeliverySnapshot,
            LearningReportScopedDirectory,
            @Sendable () -> LearningReportFolderAuthorizationState?
        ) async -> Bool
        let confirm: @Sendable (
            LearningReportDeliverySnapshot,
            LearningReportFolderAuthorizationState
        ) async -> LearningReportDeliveryConfirmation
    }

    private let dependencies: Dependencies
    private var isRunning = false
    private var needsAnotherScan = false

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    func trigger() async {
        guard !isRunning else {
            needsAnotherScan = true
            return
        }
        isRunning = true
        repeat {
            needsAnotherScan = false
            await scan()
        } while needsAnotherScan
        isRunning = false
    }

    private func scan() async {
        guard let authorization = dependencies.currentAuthorization(),
              authorization.bookmarkData != nil else { return }
        let pending = await dependencies.pendingReports(authorization.scope)
        for initial in pending where initial.accountScope == authorization.scope && initial.isPending {
            var report = initial
            while report.accountScope == authorization.scope && report.isPending {
                guard dependencies.currentAuthorization() == authorization else {
                    scheduleRescanIfSameTarget(became: dependencies.currentAuthorization(), as: authorization)
                    break
                }
                guard let directory = await dependencies.locateDirectory(authorization) else {
                    scheduleRescanIfSameTarget(became: dependencies.currentAuthorization(), as: authorization)
                    break
                }
                guard directory.authorization == authorization,
                      dependencies.currentAuthorization() == authorization else {
                    scheduleRescanIfSameTarget(became: dependencies.currentAuthorization(), as: authorization)
                    break
                }
                guard await dependencies.write(report, directory, dependencies.currentAuthorization) else { break }
                guard dependencies.currentAuthorization() == authorization else {
                    scheduleRescanIfSameTarget(became: dependencies.currentAuthorization(), as: authorization)
                    break
                }
                switch await dependencies.confirm(report, authorization) {
                case .confirmed, .rejected:
                    break
                case .superseded:
                    guard dependencies.currentAuthorization() == authorization,
                          let latest = await dependencies.currentReport(report.activityID, authorization.scope),
                          latest.accountScope == authorization.scope,
                          latest.isPending else { break }
                    report = latest
                    continue
                }
                break
            }
        }
    }

    private func scheduleRescanIfSameTarget(
        became current: LearningReportFolderAuthorizationState?,
        as previous: LearningReportFolderAuthorizationState
    ) {
        if current?.targetID == previous.targetID,
           current?.generation != previous.generation,
           current?.bookmarkData != nil {
            needsAnotherScan = true
        }
    }
}
