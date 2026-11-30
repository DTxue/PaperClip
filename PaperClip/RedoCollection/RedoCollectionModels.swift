// Adapted from the local Redo project collection workflow.
import Foundation

enum RedoCollectionQuestionType: String, CaseIterable, Identifiable, Codable {
    case choice = "选择题", trueFalse = "判断题", fillBlank = "填空题", shortAnswer = "简答题"
    case calculation = "计算题", application = "应用题", essay = "解答题", other = "其他"
    var id: String { rawValue }
    var markupID: String {
        switch self {
        case .choice: "choice"
        case .trueFalse: "true_false"
        case .fillBlank: "fill_blank"
        case .shortAnswer: "short_answer"
        case .calculation: "calculation"
        case .application: "application"
        case .essay: "essay"
        case .other: "other"
        }
    }
    init?(markupID: String) {
        guard let type = Self.allCases.first(where: { $0.markupID == markupID }) else { return nil }
        self = type
    }
}

struct RedoCollectionQuestionOption: Codable, Equatable, Identifiable {
    var id: String
    var markdown: String = ""
}

struct RedoCollectionQuestionContent: Codable, Equatable {
    var type: RedoCollectionQuestionType
    var stemMarkdown: String
    var options: [RedoCollectionQuestionOption]
    var blankIDs: [String]

    var displayMarkdown: String {
        var result = stemMarkdown
        for blankID in blankIDs {
            result = result.replacingOccurrences(of: "{{blank:\(blankID)}}", with: "______")
        }
        if !options.isEmpty {
            result += "\n\n" + options.map { "\($0.id). \($0.markdown)" }.joined(separator: "\n\n")
        }
        return result
    }
}

enum RedoCollectionSchoolSubject: String, CaseIterable, Identifiable {
    case mathematics = "数学", chinese = "语文", english = "英语", physics = "物理", chemistry = "化学", biology = "生物", history = "历史", geography = "地理", civics = "政治", other = "其他"
    var id: String { rawValue }
}

enum RedoCollectionAIProvider: String, CaseIterable, Identifiable {
    case doubao = "豆包", deepseek = "DeepSeek"
    var id: String { rawValue }
}

struct RedoCollectionAIConfiguration: Codable, Equatable {
    var apiKey = ""
    var baseURL = ""
    var model = ""
}

enum RedoCollectionPromptLibrary {
    static let defaults: [RedoCollectionQuestionType: String] = [
        .choice: "忠实转录选择题题干和全部选项及原顺序，不要作答或猜测。",
        .trueFalse: "忠实识别图片中的判断题，不要判断正误或补充内容。",
        .fillBlank: "忠实识别填空题，用 ______ 保留每个空白，不要填写答案。",
        .shortAnswer: "忠实识别简答题，保留题干，不要作答。",
        .calculation: "只转录图片中实际可见的题目内容、符号和公式，公式使用 LaTeX。不要自行添加“计算：”“解：”“答：”等题型标签或说明；只有标签确实印在选框内时才保留。不要解题。",
        .application: "忠实识别应用题及所有小问，保留数字、单位、序号，公式使用 LaTeX，不要解题。",
        .essay: "忠实识别解答题及所有小问，保留原文、公式和单位，不要解题。",
        .other: "忠实转录题目文字和公式，公式使用 LaTeX。不要改写、总结或作答。"
    ]
}

enum RedoCollectionSchoolGrade: String, CaseIterable, Identifiable {
    case grade1 = "一年级", grade2 = "二年级", grade3 = "三年级", grade4 = "四年级", grade5 = "五年级", grade6 = "六年级"
    case middle1 = "初一", middle2 = "初二", middle3 = "初三"
    case high1 = "高一", high2 = "高二", high3 = "高三"
    var id: String { rawValue }
}

