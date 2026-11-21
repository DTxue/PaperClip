import Foundation

@main
struct VocabularyTestAIReportContractTests {
    static func main() async throws {
        let request = makeRequest()
        let mockResponse = makeResponse(evidenceID: "e1")
        let roundTrip = try JSONDecoder().decode(VocabularyTestAIReportResponse.self, from: JSONEncoder().encode(mockResponse))
        expect(roundTrip == mockResponse)
        try VocabularyTestAIReportValidator.validate(roundTrip, for: request)
        let emptyEvidenceRequest = VocabularyTestAIReportRequest(
            deckID: request.deckID, testKind: request.testKind, promptVersion: request.promptVersion,
            resultVersion: request.resultVersion, sessions: request.sessions,
            comparableQuestionCount: 0, evidence: []
        )
        let emptyEvidenceResponse = VocabularyTestAIReportResponse(
            schemaVersion: 1, promptVersion: request.promptVersion,
            sections: VocabularyTestAIReportResponse.Kind.allCases.map {
                .init(kind: $0, summary: "目前没有可引用的逐题证据。", claims: [])
            }
        )
        try VocabularyTestAIReportValidator.validate(emptyEvidenceResponse, for: emptyEvidenceRequest)
        try expectError(.unknownEvidenceReference) {
            try VocabularyTestAIReportValidator.validate(makeResponse(evidenceID: "missing"), for: request)
        }
        try expectError(.promptVersionMismatch) {
            var response = makeResponse(evidenceID: "e1")
            response = VocabularyTestAIReportResponse(schemaVersion: response.schemaVersion, promptVersion: "other", sections: response.sections)
            try VocabularyTestAIReportValidator.validate(response, for: request)
        }
        let reversed = VocabularyTestAIReportRequest(
            deckID: request.deckID, testKind: request.testKind, promptVersion: request.promptVersion,
            resultVersion: request.resultVersion, sessions: Array(request.sessions.reversed()),
            comparableQuestionCount: request.comparableQuestionCount, evidence: request.evidence
        )
        expect(VocabularyTestAIReportCacheKey.make(request: request) == VocabularyTestAIReportCacheKey.make(request: reversed))
        let client = VocabularyTestAIReportClient(transport: MockTransport(response: makeResponse(evidenceID: "e1")))
        _ = try await client.evaluate(request)
        let retryTransport = SequencedTransport(responses: [makeResponse(evidenceID: "bad"), makeResponse(evidenceID: "e1")])
        _ = try await VocabularyTestAIReportClient(transport: retryTransport).evaluate(request, maxAttempts: 2)
        let retryCount = await retryTransport.callCount
        expect(retryCount == 2)
        print("VocabularyTestAIReportContractTests: 6 passed")
    }

    private static func makeRequest() -> VocabularyTestAIReportRequest {
        VocabularyTestAIReportRequest(
            deckID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            testKind: .spelling, promptVersion: DictationAIPromptCatalog.completedReportVersion, resultVersion: 1,
            sessions: [.init(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, completedAt: .now,
                             questionCount: 1, correctCount: 0, incorrectCount: 1, durationSeconds: 42, batchCount: 1,
                             resultVersion: 4)],
            comparableQuestionCount: 1,
            evidence: [.init(id: "e1", category: .localErrorPattern,
                             sessionID: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
                             questionNumber: 1, cardID: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!,
                             observed: "蘋果", expected: "苹果", note: "单字差异")]
        )
    }

    private static func makeResponse(evidenceID: String) -> VocabularyTestAIReportResponse {
        .init(schemaVersion: 1, promptVersion: DictationAIPromptCatalog.completedReportVersion, sections: VocabularyTestAIReportResponse.Kind.allCases.map {
            .init(kind: $0, summary: "本地模拟报告", claims: [.init(text: "题目需要复练", evidenceIDs: [evidenceID])])
        })
    }

    private static func expectError(_ expected: VocabularyTestAIReportValidationError, _ body: () throws -> Void) throws {
        do { try body(); fatalError("expected \(expected)") }
        catch let error as VocabularyTestAIReportValidationError { expect(error == expected) }
    }

    private static func expect(_ condition: @autoclosure () -> Bool) { if !condition() { fatalError("expectation failed") } }
}

struct MockTransport: VocabularyTestAIReportTransport {
    let response: VocabularyTestAIReportResponse
    func evaluate(_ request: VocabularyTestAIReportRequest) async throws -> VocabularyTestAIReportResponse { response }
}

actor SequencedTransport: VocabularyTestAIReportTransport {
    private var responses: [VocabularyTestAIReportResponse]
    private(set) var callCount = 0
    init(responses: [VocabularyTestAIReportResponse]) { self.responses = responses }
    func evaluate(_ request: VocabularyTestAIReportRequest) async throws -> VocabularyTestAIReportResponse {
        callCount += 1
        return responses.removeFirst()
    }
}
