import Foundation

@main
struct VocabularyTestAIReportContractTests {
    static func main() async throws {
        let request = makeRequest()
        let mockResponse = makeResponse(evidenceID: "e1")
        let roundTrip = try JSONDecoder().decode(VocabularyTestAIReportResponse.self, from: JSONEncoder().encode(mockResponse))
        expect(roundTrip == mockResponse)
        try VocabularyTestAIReportValidator.validate(roundTrip, for: request)
        let classified = VocabularyTestAIReportResponse(
            schemaVersion: 2,
            promptVersion: request.promptVersion,
            sections: VocabularyTestAIReportResponse.Kind.allCases.map { kind in
                .init(kind: kind, summary: "本地模拟报告", claims: [
                    .init(text: "题目需要复练", evidenceIDs: ["e1"], classifications: [
                        .init(type: LearningReportErrorType.missingCharacter.rawValue, evidenceID: "e1")
                    ])
                ])
            }
        )
        try VocabularyTestAIReportValidator.validate(classified, for: request)
        var mixed = classified
        mixed = VocabularyTestAIReportResponse(
            schemaVersion: mixed.schemaVersion,
            promptVersion: mixed.promptVersion,
            sections: mixed.sections.map { section in
                .init(kind: section.kind, summary: section.summary, claims: [
                    .init(text: section.claims[0].text, evidenceIDs: ["e1"], classifications: [
                        .init(type: "unknownFutureType", evidenceID: "e1"),
                        .init(type: "missingCharacter", evidenceID: "wrong-session"),
                        .init(type: "extraCharacter", evidenceID: "e1")
                    ])
                ])
            }
        )
        try VocabularyTestAIReportValidator.validate(mixed, for: request)
        let filtered = LearningReportAIErrorMapper.errorTypes(
            in: mixed,
            request: request,
            reportSessionID: request.sessions[0].id,
            incorrectQuestionNumberByCardID: [UUID(uuidString: "00000000-0000-0000-0000-000000000003")!: 1]
        )
        expect(filtered == [.extraCharacter])
        let mapped = LearningReportAIErrorMapper.errorTypes(
            in: classified,
            request: request,
            reportSessionID: request.sessions[0].id,
            incorrectQuestionNumberByCardID: [UUID(uuidString: "00000000-0000-0000-0000-000000000003")!: 1]
        )
        expect(mapped == [.missingCharacter])
        let wrongQuestion = LearningReportAIErrorMapper.errorTypes(
            in: classified,
            request: request,
            reportSessionID: request.sessions[0].id,
            incorrectQuestionNumberByCardID: [UUID(uuidString: "00000000-0000-0000-0000-000000000003")!: 2]
        )
        expect(wrongQuestion == [])
        let wrongOwner = LearningReportAIErrorMapper.errorTypes(
            in: classified,
            request: request,
            reportSessionID: UUID(),
            incorrectQuestionNumberByCardID: [UUID(uuidString: "00000000-0000-0000-0000-000000000003")!: 1]
        )
        expect(wrongOwner == nil)
        let legacyJSON = #"{"schemaVersion":1,"promptVersion":"legacy","sections":[]}"#.data(using: .utf8)!
        let legacy = try JSONDecoder().decode(VocabularyTestAIReportResponse.self, from: legacyJSON)
        expect(legacy.sections.isEmpty && legacy.schemaVersion == 1)
        let emptyEvidenceRequest = VocabularyTestAIReportRequest(
            deckID: request.deckID, testKind: request.testKind, promptVersion: request.promptVersion,
            resultVersion: request.resultVersion, sessions: request.sessions,
            comparableQuestionCount: 0, evidence: []
        )
        let emptyEvidenceResponse = VocabularyTestAIReportResponse(
            schemaVersion: 2, promptVersion: request.promptVersion,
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
        let currentKey = VocabularyTestAIReportCacheKey.make(request: request)
        let legacyKey = VocabularyTestAIReportCacheKey.makeLegacy(request: request)
        let currentEntry = VocabularyStudySessionAICacheEntry(key: currentKey, responseJSON: "current")
        let legacyEntry = VocabularyStudySessionAICacheEntry(key: legacyKey, responseJSON: "legacy")
        expect(VocabularyTestAIReportCacheSelection.select([legacyEntry, currentEntry], currentKey: currentKey, legacyKey: legacyKey)?.responseJSON == "current")
        expect(VocabularyTestAIReportCacheSelection.select([legacyEntry], currentKey: currentKey, legacyKey: legacyKey)?.responseJSON == "legacy")
        let validCurrent = VocabularyStudySessionAICacheEntry(
            key: currentKey, responseJSON: String(decoding: try JSONEncoder().encode(mockResponse), as: UTF8.self)
        )
        expect(VocabularyTestAIReportCacheSelection.validatedCurrentResponse(
            from: validCurrent, currentKey: currentKey, request: request
        ) == mockResponse)
        let invalidCurrentResponse = VocabularyTestAIReportResponse(
            schemaVersion: 2, promptVersion: "outdated", sections: mockResponse.sections
        )
        let invalidCurrent = VocabularyStudySessionAICacheEntry(
            key: currentKey, responseJSON: String(decoding: try JSONEncoder().encode(invalidCurrentResponse), as: UTF8.self)
        )
        expect(VocabularyTestAIReportCacheSelection.validatedCurrentResponse(
            from: invalidCurrent, currentKey: currentKey, request: request
        ) == nil)
        let client = VocabularyTestAIReportClient(transport: MockTransport(response: makeResponse(evidenceID: "e1")))
        _ = try await client.evaluate(request)
        let retryTransport = SequencedTransport(responses: [makeResponse(evidenceID: "bad"), makeResponse(evidenceID: "e1")])
        _ = try await VocabularyTestAIReportClient(transport: retryTransport).evaluate(request, maxAttempts: 2)
        let retryCount = await retryTransport.callCount
        expect(retryCount == 2)
        try await testForcedRegenerationBypassesMemoryCache()
        print("VocabularyTestAIReportContractTests: 10 passed")
    }

    @MainActor
    private static func testForcedRegenerationBypassesMemoryCache() async throws {
        let request = makeRequest()
        let key = VocabularyTestAIReportCacheKey.make(request: request)
        VocabularyTestAIReportResponseCache.values[key] = nil
        let counter = CacheInvocationCounter()
        let first = try await VocabularyTestAIReportResponseCache.evaluate(key: key, forceRefresh: false) {
            await counter.increment()
            return makeResponse(evidenceID: "e1")
        }
        let forced = try await VocabularyTestAIReportResponseCache.evaluate(key: key, forceRefresh: true) {
            await counter.increment()
            return VocabularyTestAIReportResponse(
                schemaVersion: 2,
                promptVersion: request.promptVersion,
                sections: VocabularyTestAIReportResponse.Kind.allCases.map {
                    .init(kind: $0, summary: "新版", claims: [])
                }
            )
        }
        let calls = await counter.value
        expect(first.sections[0].summary == "本地模拟报告")
        expect(forced.sections[0].summary == "新版" && calls == 2)
        let cached = try await VocabularyTestAIReportResponseCache.evaluate(key: key, forceRefresh: false) {
            await counter.increment()
            return makeResponse(evidenceID: "e1")
        }
        let finalCalls = await counter.value
        expect(cached.sections[0].summary == "新版" && finalCalls == 2)
        VocabularyTestAIReportResponseCache.values[key] = nil
    }

    private static func makeRequest() -> VocabularyTestAIReportRequest {
        VocabularyTestAIReportRequest(
            deckID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            testKind: .spelling, promptVersion: DictationAIPromptCatalog.completedReportVersion, resultVersion: 1,
            sessions: [.init(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, completedAt: .now,
                             questionCount: 1, correctCount: 0, incorrectCount: 1, durationSeconds: 42, batchCount: 1,
                             resultVersion: 4)],
            comparableQuestionCount: 1,
            evidence: [.init(id: "e1", category: .singleSessionError,
                             sessionID: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
                             questionNumber: 1, cardID: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!,
                             observed: "蘋果", expected: "苹果", note: "单字差异")]
        )
    }

    private static func makeResponse(evidenceID: String) -> VocabularyTestAIReportResponse {
        .init(schemaVersion: 2, promptVersion: DictationAIPromptCatalog.completedReportVersion, sections: VocabularyTestAIReportResponse.Kind.allCases.map {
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

actor CacheInvocationCounter {
    private(set) var value = 0
    func increment() { value += 1 }
}
