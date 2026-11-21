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
        guard response.schemaVersion == 1 else { throw VocabularyTestAIReportValidationError.schemaVersion }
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
        let sessionKeys = request.sessions
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .map { "\($0.id.uuidString):\($0.resultVersion ?? request.resultVersion)" }
            .joined(separator: ",")
        let answerTextMode = request.evidence.contains { $0.observed != nil || $0.expected != nil }
        return "dictation-report:v1:\(request.deckID.uuidString):\(request.testKind.rawValue):\(request.promptVersion):\(sessionKeys):text=\(answerTextMode)"
    }
}
