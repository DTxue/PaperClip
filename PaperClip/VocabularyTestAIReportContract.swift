import Foundation

/// Prompt-independent payload contract for reviewer-authored dictation reports.
/// Raw handwriting and personal identifiers are intentionally absent.
struct VocabularyTestAIReportRequest: Codable, Equatable {
    let deckID: UUID
    let testKind: VocabularyFormalTestKind
    let promptVersion: String
    let resultVersion: Int
    let sessions: [Session]
    let comparableQuestionCount: Int
    let evidence: [Evidence]

    struct Session: Codable, Equatable {
        let id: UUID
        let completedAt: Date
        let questionCount: Int
        let correctCount: Int
        let incorrectCount: Int
        let durationSeconds: Int?
        let batchCount: Int
        let resultVersion: Int?
    }

    struct Evidence: Codable, Equatable, Identifiable {
        let id: String
        let category: Category
        let sessionID: UUID
        let questionNumber: Int
        let cardID: UUID
        let observed: String?
        let expected: String?
        let note: String?

        enum Category: String, Codable { case improved, regressed, repeatedError, repeatedPattern, stable, localErrorPattern, singleSessionError }
    }
}

struct VocabularyTestAIReportResponse: Codable, Equatable {
    let schemaVersion: Int
    let promptVersion: String
    let sections: [Section]

    struct Section: Codable, Equatable {
        let kind: Kind
        let summary: String
        let claims: [Claim]
    }

    struct Claim: Codable, Equatable {
        let text: String
        let evidenceIDs: [String]
        let classifications: [ClassifiedError]?

        init(text: String, evidenceIDs: [String], classifications: [ClassifiedError]? = nil) {
            self.text = text
            self.evidenceIDs = evidenceIDs
            self.classifications = classifications
        }
    }

    struct ClassifiedError: Codable, Equatable {
        let type: String
        let evidenceID: String
    }

    enum Kind: String, Codable, CaseIterable { case currentPerformance, trend, repeatedErrors, nextPractice }
}

enum VocabularyTestAIReportValidationError: Error, Equatable {
    case invalidRequest
    case schemaVersion
    case promptVersionMismatch
    case duplicateOrMissingSection
    case emptyClaim
    case missingEvidenceReference
    case unknownEvidenceReference
}

enum VocabularyTestAIReportValidator {
    static func validate(
        _ response: VocabularyTestAIReportResponse,
        for request: VocabularyTestAIReportRequest
    ) throws {
        guard !request.promptVersion.isEmpty, request.resultVersion > 0,
              !request.sessions.isEmpty, request.sessions.count <= 3,
              request.comparableQuestionCount >= 0,
              Set(request.sessions.map(\.id)).count == request.sessions.count,
              request.sessions.allSatisfy({
                  $0.questionCount > 0 && $0.correctCount >= 0 && $0.incorrectCount >= 0
                      && $0.correctCount + $0.incorrectCount == $0.questionCount
                      && $0.batchCount > 0 && ($0.resultVersion ?? 1) > 0
              }) else { throw VocabularyTestAIReportValidationError.invalidRequest }
        let sessionsByID = Dictionary(uniqueKeysWithValues: request.sessions.map { ($0.id, $0) })
        guard Set(request.evidence.map(\.id)).count == request.evidence.count,
              request.evidence.allSatisfy({ evidence in
                  guard let session = sessionsByID[evidence.sessionID] else { return false }
                  return evidence.questionNumber > 0 && evidence.questionNumber <= session.questionCount
              }) else { throw VocabularyTestAIReportValidationError.invalidRequest }
        guard response.schemaVersion == 2 else { throw VocabularyTestAIReportValidationError.schemaVersion }
        guard response.promptVersion == request.promptVersion else {
            throw VocabularyTestAIReportValidationError.promptVersionMismatch
        }
        let kinds = response.sections.map(\.kind)
        guard kinds == VocabularyTestAIReportResponse.Kind.allCases else {
            throw VocabularyTestAIReportValidationError.duplicateOrMissingSection
        }
        let evidenceIDs = Set(request.evidence.map(\.id))
        for section in response.sections where section.claims.count > 3 {
            throw VocabularyTestAIReportValidationError.invalidRequest
        }
        for claim in response.sections.flatMap(\.claims) {
            guard !claim.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw VocabularyTestAIReportValidationError.emptyClaim
            }
            guard !claim.evidenceIDs.isEmpty else { throw VocabularyTestAIReportValidationError.missingEvidenceReference }
            guard claim.evidenceIDs.allSatisfy(evidenceIDs.contains) else {
                throw VocabularyTestAIReportValidationError.unknownEvidenceReference
            }
        }
    }
}

protocol VocabularyTestAIReportTransport {
    func evaluate(_ request: VocabularyTestAIReportRequest) async throws -> VocabularyTestAIReportResponse
}

/// Validates responses at the boundary and retries bounded transport/validation failures.
struct VocabularyTestAIReportClient {
    let transport: any VocabularyTestAIReportTransport

    func evaluate(
        _ request: VocabularyTestAIReportRequest,
        maxAttempts: Int = 2
    ) async throws -> VocabularyTestAIReportResponse {
        var lastError: Error?
        for _ in 0..<max(1, maxAttempts) {
            do {
                let response = try await transport.evaluate(request)
                try VocabularyTestAIReportValidator.validate(response, for: request)
                return response
            } catch {
                lastError = error
            }
        }
        throw lastError ?? VocabularyTestAIReportValidationError.invalidRequest
    }
}

enum VocabularyTestAIReportCacheKey {
    static func make(request: VocabularyTestAIReportRequest) -> String {
        make(request: request, prefix: "dictation-report:v2", promptVersion: request.promptVersion)
    }

    static func makeLegacy(request: VocabularyTestAIReportRequest) -> String {
        make(request: request, prefix: "dictation-report:v1", promptVersion: "dictation-completed-report-v1")
    }

    private static func make(
        request: VocabularyTestAIReportRequest,
        prefix: String,
        promptVersion: String
    ) -> String {
        let sessionKeys = request.sessions
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .map { "\($0.id.uuidString):\($0.resultVersion ?? request.resultVersion)" }
            .joined(separator: ",")
        let answerTextMode = request.evidence.contains { $0.observed != nil || $0.expected != nil }
        return "\(prefix):\(request.deckID.uuidString):\(request.testKind.rawValue):\(promptVersion):\(sessionKeys):text=\(answerTextMode)"
    }
}

enum VocabularyTestAIReportCacheSelection {
    static func select(
        _ entries: [VocabularyStudySessionAICacheEntry],
        currentKey: String,
        legacyKey: String
    ) -> VocabularyStudySessionAICacheEntry? {
        entries.first { $0.key == currentKey } ?? entries.first { $0.key == legacyKey }
    }

    static func validatedCurrentResponse(
        from entry: VocabularyStudySessionAICacheEntry,
        currentKey: String,
        request: VocabularyTestAIReportRequest
    ) -> VocabularyTestAIReportResponse? {
        guard entry.key == currentKey,
              let response = try? JSONDecoder().decode(
                  VocabularyTestAIReportResponse.self,
                  from: Data(entry.responseJSON.utf8)
              ),
              (try? VocabularyTestAIReportValidator.validate(response, for: request)) != nil else { return nil }
        return response
    }
}

@MainActor
enum VocabularyTestAIReportResponseCache {
    static var values: [String: VocabularyTestAIReportResponse] = [:]
    private static var tasks: [String: (UUID, Task<VocabularyTestAIReportResponse, Error>)] = [:]

    static func evaluate(
        key: String,
        forceRefresh: Bool,
        operation: @escaping @MainActor () async throws -> VocabularyTestAIReportResponse
    ) async throws -> VocabularyTestAIReportResponse {
        if !forceRefresh, let cached = values[key] { return cached }
        if !forceRefresh, let task = tasks[key]?.1 { return try await task.value }
        let token = UUID()
        let task = Task { try await operation() }
        tasks[key] = (token, task)
        defer { if tasks[key]?.0 == token { tasks[key] = nil } }
        let result = try await task.value
        if tasks[key]?.0 == token { values[key] = result }
        return result
    }
}

enum LearningReportAIErrorMapper {
    static func errorTypes(
        in response: VocabularyTestAIReportResponse,
        request: VocabularyTestAIReportRequest,
        reportSessionID: UUID,
        incorrectQuestionNumberByCardID: [UUID: Int]
    ) -> [LearningReportErrorType]? {
        guard response.schemaVersion == 2,
              request.sessions.last?.id == reportSessionID else { return nil }
        let evidenceByID = Dictionary(uniqueKeysWithValues: request.evidence.map { ($0.id, $0) })
        var result: Set<LearningReportErrorType> = []
        for classification in response.sections.flatMap(\.claims).flatMap({ $0.classifications ?? [] }) {
            guard let evidence = evidenceByID[classification.evidenceID],
                  evidence.sessionID == reportSessionID,
                  evidence.category == .singleSessionError,
                  incorrectQuestionNumberByCardID[evidence.cardID] == evidence.questionNumber else { continue }
            guard let type = LearningReportErrorType(rawValue: classification.type) else { continue }
            result.insert(type)
        }
        return result.sorted { $0.rawValue < $1.rawValue }
    }
}
