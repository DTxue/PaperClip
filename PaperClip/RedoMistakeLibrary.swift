import Foundation

/// Redo 设置页「导出错题库」的 v1 格式；保留结构与图片供后续再次阅读。
struct RedoMistakeExport: Codable {
    var formatVersion: Int
    var questions: [RedoMistakeQuestion]
    var exportedAt: Date

    init(formatVersion: Int, questions: [RedoMistakeQuestion], exportedAt: Date = .now) {
        self.formatVersion = formatVersion
        self.questions = questions
        self.exportedAt = exportedAt
    }

    private enum CodingKeys: CodingKey { case formatVersion, questions, exportedAt }
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        formatVersion = try container.decode(Int.self, forKey: .formatVersion)
        questions = try container.decode([RedoMistakeQuestion].self, forKey: .questions)
        exportedAt = try container.decodeIfPresent(Date.self, forKey: .exportedAt) ?? .now
    }
}

struct RedoMistakeQuestion: Codable, Identifiable {
    var id: UUID
    var questionType: String
    var subject: String?
    var markdown: String
    var createdAt: Date
    var updatedAt: Date
    var croppedImageData: Data?
    var structuredContentJSON: String?
    var visualAssetsJSON: String?
    var aiProvider: String? = nil
    var aiModel: String? = nil
    var promptVersion: String? = nil
    var prompt: String? = nil
    var rawAIResponse: String? = nil
    var grade: String? = nil
    var derivativeBatchesJSON: String? = nil

    var subjectTitle: String {
        let value = subject?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? "未分类" : (value == "政治" ? "道德与法治" : value)
    }

    var contentMarkdown: String {
        struct Content: Decodable {
            struct Option: Decodable { var id: String; var markdown: String }
            var stemMarkdown: String
            var options: [Option]
        }
        var text: String
        if let data = structuredContentJSON?.data(using: .utf8),
           let content = try? JSONDecoder().decode(Content.self, from: data) {
            text = ([content.stemMarkdown] + content.options.map { "\($0.id). \($0.markdown)" }).joined(separator: "\n\n")
        } else {
            // 兼容没有 structuredContentJSON 的 Redo 结构化 Markdown。
            text = markdown.components(separatedBy: .newlines).compactMap { line in
                if line.hasPrefix(":::option id=") { return String(line.dropFirst(":::option id=".count)) + ". " }
                return line.hasPrefix(":::") ? nil : line
            }.joined(separator: "\n")
        }
        text = text.replacingOccurrences(of: #"\{\{blank:[^}]+\}\}"#, with: "______", options: .regularExpression)
        return text
    }

    var displayMarkdown: String {
        contentMarkdown.replacingOccurrences(of: #"\{\{visual:[^}]+\}\}"#, with: "（见参考图）", options: .regularExpression)
    }
}

struct RedoMistakeWork: Codable, Identifiable {
    var id = UUID()
    var questionID: UUID
    var answer = ""
    var drawing = Data()
    var elapsed: TimeInterval = 0
    var completedAt: Date?
}

struct RedoMistakeLibrary: Codable {
    var questions: [RedoMistakeQuestion] = []
    var drafts: [RedoMistakeWork] = []
    var attempts: [RedoMistakeWork] = []

    mutating func merge(_ data: Data) throws -> Int {
        let incoming = try JSONDecoder().decode(RedoMistakeExport.self, from: data)
        guard incoming.formatVersion == 1 else { throw RedoMistakeError.unsupportedVersion }
        guard incoming.questions.allSatisfy({ !$0.markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw RedoMistakeError.emptyQuestion
        }
        var ids = Set(questions.map(\.id))
        let added = incoming.questions.filter { ids.insert($0.id).inserted }
        questions.append(contentsOf: added)
        return added.count
    }

    mutating func saveQuestion(_ question: RedoMistakeQuestion) throws {
        guard !question.markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw RedoMistakeError.emptyQuestion
        }
        if let index = questions.firstIndex(where: { $0.id == question.id }) {
            questions[index] = question
        } else {
            questions.insert(question, at: 0)
        }
    }

    mutating func deleteQuestion(id: UUID) {
        questions.removeAll { $0.id == id }
        drafts.removeAll { $0.questionID == id }
        attempts.removeAll { $0.questionID == id }
    }

    mutating func saveWork(_ work: RedoMistakeWork, completed: Bool, now: Date = .now) {
        drafts.removeAll { $0.questionID == work.questionID }
        if completed {
            var result = work
            result.completedAt = now
            attempts.removeAll { $0.id == result.id }
            attempts.append(result)
        } else {
            drafts.append(work)
        }
    }
}

enum RedoMistakeError: LocalizedError {
    case unsupportedVersion, emptyQuestion
    var errorDescription: String? {
        switch self {
        case .unsupportedVersion: "不支持此 Redo 导出版本，请使用 Redo 的「导出错题库」JSON。"
        case .emptyQuestion: "导出文件包含空题目，未导入任何内容。"
        }
    }
}

/// 独立于已退役的错题目录和 SwiftData schema；整库备份会包含此文件。
struct RedoMistakeLibraryPersistence {
    let url: URL

    func load() throws -> RedoMistakeLibrary {
        guard FileManager.default.fileExists(atPath: url.path) else { return RedoMistakeLibrary() }
        return try JSONDecoder().decode(RedoMistakeLibrary.self, from: Data(contentsOf: url))
    }

    func save(_ library: RedoMistakeLibrary) throws {
        let data = try JSONEncoder().encode(library)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

struct RedoMistakeTimer {
    private(set) var accumulated: TimeInterval
    private var startedAt: Date?

    init(elapsed: TimeInterval = 0) { accumulated = elapsed }
    var isRunning: Bool { startedAt != nil }
    func elapsed(at now: Date = .now) -> TimeInterval {
        accumulated + (startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }
    mutating func start(at now: Date = .now) { if startedAt == nil { startedAt = now } }
    mutating func pause(at now: Date = .now) {
        accumulated = elapsed(at: now)
        startedAt = nil
    }
    static func label(_ elapsed: TimeInterval) -> String {
        let seconds = Int(max(0, elapsed))
        return String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }
}
