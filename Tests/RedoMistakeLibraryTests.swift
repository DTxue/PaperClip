import Foundation

@main
struct RedoMistakeLibraryTests {
    static func main() throws {
        let id = UUID()
        let structured = #"{"stemMarkdown":"求 $x^2$，{{blank:1}} {{visual:v1}}","options":[{"id":"A","markdown":"$2$"},{"id":"B","markdown":"$4$"}],"blankIDs":["1"],"type":"选择题"}"#
        let question = RedoMistakeQuestion(id: id, questionType: "选择题", subject: "数学", markdown: "原题",
                                          createdAt: .now, updatedAt: .now, croppedImageData: Data([1, 2, 3]),
                                          structuredContentJSON: structured,
                                          visualAssetsJSON: #"[{"id":"v1","type":"originalImage","crop":{"x":0.1,"y":0.2,"width":0.3,"height":0.4}},{"id":"d1","type":"geometry","schema":{"version":1,"type":"geometry","elements":[{"type":"point","id":"A","x":1,"y":2}]}}]"#)
        let data = try JSONEncoder().encode(RedoMistakeExport(formatVersion: 1, questions: [question, question]))
        var library = RedoMistakeLibrary()
        let added = try library.merge(data)
        assert(added == 1)
        let duplicate = try library.merge(data)
        assert(duplicate == 0)
        assert(library.questions[0].subjectTitle == "数学")
        assert(library.questions[0].displayMarkdown.contains("______"))
        assert(library.questions[0].displayMarkdown.contains("B. $4$"))
        assert(library.questions[0].displayMarkdown.contains("（见参考图）"))
        var plain = question
        plain.structuredContentJSON = nil
        plain.subject = "  "
        plain.markdown = ":::redo-question type=choice version=1\n:::stem\n题干\n:::\n:::option id=A\n甲\n:::\n:::end-redo-question"
        assert(plain.subjectTitle == "未分类")
        assert(plain.displayMarkdown.contains("A. \n甲"))
        assert(!plain.displayMarkdown.contains(":::"))
        var timer = RedoMistakeTimer()
        let start = Date(timeIntervalSince1970: 100)
        timer.start(at: start)
        timer.start(at: start.addingTimeInterval(2))
        assert(timer.elapsed(at: start.addingTimeInterval(12)) == 12)
        timer.pause(at: start.addingTimeInterval(12))
        assert(timer.elapsed(at: start.addingTimeInterval(100)) == 12)
        timer.start(at: start.addingTimeInterval(100))
        timer.pause(at: start.addingTimeInterval(107))
        assert(timer.accumulated == 19)
        assert(RedoMistakeTimer.label(3661) == "01:01:01")
        var work = RedoMistakeWork(questionID: id)
        work.drawing = Data([4, 5, 6])
        work.answer = "答案"
        work.elapsed = timer.accumulated
        library.saveWork(work, completed: false)
        library.saveWork(work, completed: false)
        assert(library.drafts.count == 1)
        library.saveWork(work, completed: true, now: start)
        library.saveWork(work, completed: true, now: start)
        assert(library.drafts.isEmpty && library.attempts.count == 1)
        let next = RedoMistakeWork(questionID: id)
        library.saveWork(next, completed: false)
        assert(library.attempts[0].drawing == work.drawing)
        assert(library.drafts[0].id != library.attempts[0].id)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let persistence = RedoMistakeLibraryPersistence(url: root.appendingPathComponent("library.json"))
        let empty = try persistence.load()
        assert(empty.questions.isEmpty)
        try persistence.save(library)
        let loaded = try persistence.load()
        assert(loaded.attempts[0].answer == work.answer)
        assert(loaded.attempts[0].elapsed == 19)
        assert(loaded.questions[0].croppedImageData == question.croppedImageData)
        assert(loaded.questions[0].structuredContentJSON == structured)
        assert(loaded.questions[0].visualAssetsJSON == question.visualAssetsJSON, "source crop and hand-drawn schema must survive library save/reopen")
        let unsupported = try JSONEncoder().encode(RedoMistakeExport(formatVersion: 2, questions: [plain]))
        do { _ = try library.merge(unsupported); fatalError("unsupported version accepted") }
        catch RedoMistakeError.unsupportedVersion { }
        plain.markdown = " "
        let invalid = try JSONEncoder().encode(RedoMistakeExport(formatVersion: 1, questions: [plain]))
        do { _ = try library.merge(invalid); fatalError("empty question accepted") }
        catch RedoMistakeError.emptyQuestion { }
        assert(library.questions.count == 1)
        try Data("corrupt".utf8).write(to: persistence.url)
        do { _ = try persistence.load(); fatalError("corrupt library silently reset") }
        catch is DecodingError { }
        let blocked = RedoMistakeLibraryPersistence(url: persistence.url.appendingPathComponent("child.json"))
        do { try blocked.save(library); fatalError("write to file as directory succeeded") }
        catch { }
        let retained = try Data(contentsOf: persistence.url)
        assert(retained == Data("corrupt".utf8))
        var edited = question
        edited.subject = "物理"
        edited.aiProvider = "豆包"
        try library.saveQuestion(edited)
        assert(library.questions.count == 1 && library.questions[0].subjectTitle == "物理")
        assert(library.attempts[0].drawing == work.drawing && library.drafts[0].id == next.id)
        var other = question
        other.id = UUID()
        try library.saveQuestion(other)
        let otherWork = RedoMistakeWork(questionID: other.id)
        library.saveWork(otherWork, completed: true)
        library.saveWork(otherWork, completed: false)
        library.deleteQuestion(id: id)
        assert(library.questions.count == 1 && library.questions[0].id == other.id)
        assert(library.attempts.count == 1 && library.attempts[0].questionID == other.id)
        assert(library.drafts.count == 1 && library.drafts[0].questionID == other.id)
        let portable = try JSONEncoder().encode(RedoMistakeExport(formatVersion: 1, questions: library.questions))
        let envelope = try JSONSerialization.jsonObject(with: portable) as! [String: Any]
        assert(envelope["exportedAt"] is Double)
        // The prior format without collection metadata remains readable.
        var oldEnvelope = envelope
        oldEnvelope.removeValue(forKey: "exportedAt")
        let oldData = try JSONSerialization.data(withJSONObject: oldEnvelope)
        let oldExport = try JSONDecoder().decode(RedoMistakeExport.self, from: oldData)
        assert(oldExport.questions[0].rawAIResponse == nil)
        assert(oldExport.questions[0].grade == nil)
        assert(oldExport.questions[0].derivativeBatchesJSON == nil)
        // New Redo metadata remains byte-for-byte intact through import, edit and export.
        var modern = question
        modern.grade = "初二"
        modern.derivativeBatchesJSON = #"[{"id":"future-schema","items":[]}]"#
        var modernLibrary = RedoMistakeLibrary()
        _ = try modernLibrary.merge(JSONEncoder().encode(RedoMistakeExport(formatVersion: 1, questions: [modern])))
        var changed = modernLibrary.questions[0]
        changed.subject = "数学"
        try modernLibrary.saveQuestion(changed)
        let roundtrip = try JSONDecoder().decode(RedoMistakeExport.self, from: JSONEncoder().encode(RedoMistakeExport(formatVersion: 1, questions: modernLibrary.questions)))
        assert(roundtrip.questions[0].grade == "初二")
        assert(roundtrip.questions[0].derivativeBatchesJSON == modern.derivativeBatchesJSON)
        // A later question's save must not change the prior question's ink.
        let firstInk = library.attempts[0].drawing
        let firstID = library.attempts[0].id
        var batchWork = RedoMistakeWork(questionID: UUID())
        batchWork.drawing = Data([9, 8, 7])
        library.saveWork(batchWork, completed: true)
        assert(library.attempts.first { $0.id == firstID }?.drawing == firstInk)
        assert(library.attempts.count == 2)
        print("RedoMistakeLibraryTests passed")
    }
}
