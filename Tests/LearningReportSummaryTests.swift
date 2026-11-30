import Foundation

@main
struct LearningReportSummaryTests {
    static func main() throws {
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000012")!
        let completedAt = Date(timeIntervalSince1970: 1_735_689_600)
        var summary = LearningReportSummary(
            activityID: id,
            activity: .vocabularyTest,
            completedAt: completedAt,
            deckName: "英语词集",
            totalCount: 4,
            correctCount: 3,
            incorrectCount: 1,
            durationSeconds: 45
        )
        let initialJSON = try summary.exportJSON()
        let fields = try JSONSerialization.jsonObject(with: Data(initialJSON.utf8)) as? [String: Any]
        expect(fields?["completedAt"] as? String == "2025-01-01T00:00:00Z")
        expect(fields?["activity"] as? String == "vocabularyTest")
        expect(fields?["version"] as? Int == 1)
        expect(fields?["aiErrorTypes"] == nil)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(LearningReportSummary.self, from: Data(initialJSON.utf8))
        expect(decoded == summary)

        let filename = summary.exportFilename
        expect(filename == "vocabularyTest-\(id.uuidString).json")
        let later = LearningReportSummary(
            activityID: id,
            activity: .vocabularyTest,
            completedAt: completedAt.addingTimeInterval(3600),
            deckName: summary.deckName,
            totalCount: 8,
            correctCount: 5,
            incorrectCount: 3
        )
        expect(later.exportFilename == filename)
        summary.aiErrorTypes = [.missingCharacter, .orderError]
        let updatedJSON = try summary.exportJSON()
        let updated = try JSONSerialization.jsonObject(with: Data(updatedJSON.utf8)) as? [String: Any]
        expect(updated?["aiErrorTypes"] as? [String] == ["missingCharacter", "orderError"])
        expect(updated?["correctCount"] as? Int == 3)
        expect(summary.exportFilename == filename)

        try testCompleteRecord(id: id, completedAt: completedAt)

        print("LearningReportSummaryTests: passed")
    }

    private static func testCompleteRecord(id: UUID, completedAt: Date) throws {
        let drawingData = Data([0, 128, 255])
        let question = VocabularyTestReportRecord.Question(
            id: UUID(), cardID: UUID(), prompt: "题目", expectedAnswer: "apple",
            recognizedText: "aple", isCorrect: false, judgement: "incorrect",
            comment: "漏写字符", drawingData: drawingData
        )
        let testRecord = VocabularyTestReportRecord(
            deckID: UUID(), kind: "spelling", startedAt: completedAt.addingTimeInterval(-45),
            duration: 45, selectionDescription: nil, questions: [question]
        )
        var summary = LearningReportSummary(
            activityID: id, activity: .vocabularyTest, completedAt: completedAt,
            deckName: "英语词集", totalCount: 1, correctCount: 0, incorrectCount: 1,
            testRecord: testRecord
        )

        // The persisted queue uses the default date codec before writing the portable JSON.
        let stored = try JSONEncoder().encode(summary)
        summary = try JSONDecoder().decode(LearningReportSummary.self, from: stored)
        summary.aiErrorTypes = [.missingCharacter]
        let exported = Data(try summary.exportJSON().utf8)
        let fields = try JSONSerialization.jsonObject(with: exported) as? [String: Any]
        let record = fields?["testRecord"] as? [String: Any]
        let questions = record?["questions"] as? [[String: Any]]

        expect(fields?["version"] as? Int == 2)
        expect(fields?["aiErrorTypes"] as? [String] == ["missingCharacter"])
        expect(record?["startedAt"] as? String == "2024-12-31T23:59:15Z")
        expect(questions?.first?["drawingData"] as? String == drawingData.base64EncodedString())

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(LearningReportSummary.self, from: exported)
        expect(decoded.testRecord == testRecord)
    }

    private static func expect(_ condition: @autoclosure () -> Bool) {
        if !condition() { fatalError("expectation failed") }
    }
}
