import Foundation
import Observation

enum StudyTimerStatus: String, Codable, Sendable {
    case idle
    case running
    case paused
}

struct CompletedStudyTimerSession: Identifiable, Equatable, Sendable {
    let id: UUID
    let startedAt: Date
    let endedAt: Date
    let elapsedSeconds: Int
    let durationMinutes: Int
}

struct PersistedStudyTimerState: Codable, Equatable, Sendable {
    var status: StudyTimerStatus
    var sessionStartedAt: Date?
    var runningSince: Date?
    var accumulatedSeconds: Int

    static let idle = PersistedStudyTimerState(
        status: .idle,
        sessionStartedAt: nil,
        runningSince: nil,
        accumulatedSeconds: 0
    )
}

@MainActor
@Observable
final class StudyTimerStore {
    private let userDefaults: UserDefaults
    private let storageKey: String

    private(set) var state: PersistedStudyTimerState

    init(
        userDefaults: UserDefaults = .standard,
        storageKey: String = "paperClip.activeStudyTimer.v1"
    ) {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
        self.state = Self.loadState(from: userDefaults, key: storageKey)
    }

    var status: StudyTimerStatus {
        state.status
    }

    var isActive: Bool {
        state.status != .idle
    }

    var sessionStartedAt: Date? {
        state.sessionStartedAt
    }

    func elapsedSeconds(at now: Date = .now) -> Int {
        switch state.status {
        case .idle:
            return 0
        case .paused:
            return max(0, state.accumulatedSeconds)
        case .running:
            let runningDelta = state.runningSince.map { max(0, Int(now.timeIntervalSince($0))) } ?? 0
            return max(0, state.accumulatedSeconds + runningDelta)
        }
    }

    func start(now: Date = .now) {
        guard state.status == .idle else {
            if state.status == .paused {
                resume(now: now)
            }
            return
        }
        state = PersistedStudyTimerState(
            status: .running,
            sessionStartedAt: now,
            runningSince: now,
            accumulatedSeconds: 0
        )
        persistState()
    }

    func pause(now: Date = .now) {
        guard state.status == .running else { return }
        let total = elapsedSeconds(at: now)
        state.accumulatedSeconds = total
        state.runningSince = nil
        state.status = .paused
        persistState()
    }

    func resume(now: Date = .now) {
        guard state.status == .paused else { return }
        state.runningSince = now
        state.status = .running
        persistState()
    }

    /// Pauses the timer without discarding elapsed time so cancelling the save sheet keeps the session intact.
    func finishForRecording(now: Date = .now) -> CompletedStudyTimerSession? {
        guard state.status != .idle else { return nil }
        if state.status == .running {
            pause(now: now)
        }
        let elapsed = elapsedSeconds(at: now)
        let startedAt = state.sessionStartedAt ?? now
        return CompletedStudyTimerSession(
            id: UUID(),
            startedAt: startedAt,
            endedAt: now,
            elapsedSeconds: elapsed,
            durationMinutes: Self.roundedMinutes(fromSeconds: elapsed)
        )
    }

    func clearAfterSave() {
        discard()
    }

    func discard() {
        state = .idle
        userDefaults.removeObject(forKey: storageKey)
    }

    static func roundedMinutes(fromSeconds seconds: Int) -> Int {
        max(1, Int((Double(max(0, seconds)) / 60.0).rounded()))
    }

    private func persistState() {
        guard state.status != .idle else {
            userDefaults.removeObject(forKey: storageKey)
            return
        }
        if let data = try? JSONEncoder().encode(state) {
            userDefaults.set(data, forKey: storageKey)
        }
    }

    private static func loadState(from userDefaults: UserDefaults, key: String) -> PersistedStudyTimerState {
        guard let data = userDefaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(PersistedStudyTimerState.self, from: data) else {
            return .idle
        }
        return decoded
    }
}
