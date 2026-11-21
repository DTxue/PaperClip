import Foundation

enum VocabularyHandwritingTestKind: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case spelling
    case englishDefinition

    var id: String { rawValue }

    func isEligible(englishDefinition: String?) -> Bool {
        switch self {
        case .spelling:
            true
        case .englishDefinition:
            !(englishDefinition?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        }
    }

    func prompt(term: String, definition: String) -> String {
        switch self {
        case .spelling:
            definition
        case .englishDefinition:
            term
        }
    }

    func referenceAnswer(term: String, englishDefinition: String?) -> String {
        switch self {
        case .spelling:
            term
        case .englishDefinition:
            englishDefinition ?? ""
        }
    }

    var reviewResponseKind: String {
        switch self {
        case .spelling:
            "测验-手写"
        case .englishDefinition:
            "测验-英文释义手写"
        }
    }

    var reviewDirection: VocabularyDirection {
        switch self {
        case .spelling:
            .definitionToTerm
        case .englishDefinition:
            .termToDefinition
        }
    }
}

enum VocabularyEnglishDefinitionTestMode: String, CaseIterable, Identifiable, Sendable {
    case custom = "自定义选择"
    case random = "随机检测"

    var id: String { rawValue }
}

enum VocabularyTestSessionQuestionCountPolicy {
    case standard
    case englishDefinitionRandom
    case englishDefinitionCustom

    func resolvedQuestionCount(
        requestedQuestionCount: Int,
        maximumQuestionCount: Int,
        customSelectionCount: Int = 0,
        mode: VocabularyTestMode
    ) -> Int {
        switch self {
        case .standard:
            mode.resolvedQuestionCount(
                requestedQuestionCount: requestedQuestionCount,
                maximumQuestionCount: maximumQuestionCount
            )
        case .englishDefinitionRandom:
            VocabularyEnglishDefinitionQuestionCount.clamped(
                requestedQuestionCount,
                maximumQuestionCount: maximumQuestionCount
            )
        case .englishDefinitionCustom:
            min(max(0, customSelectionCount), max(0, maximumQuestionCount))
        }
    }
}

enum VocabularyEnglishDefinitionQuestionCount {
    static let minimum = 5

    static func canStart(availableQuestionCount: Int) -> Bool {
        availableQuestionCount >= minimum
    }

    static func clamped(_ count: Int, maximumQuestionCount: Int) -> Int {
        guard maximumQuestionCount >= minimum else { return minimum }
        return min(maximumQuestionCount, max(minimum, count))
    }

    static func selectableRange(maximumQuestionCount: Int) -> ClosedRange<Int> {
        minimum...max(minimum, maximumQuestionCount)
    }

    static func allowsSlider(maximumQuestionCount: Int) -> Bool {
        maximumQuestionCount > minimum
    }
}

enum VocabularyTestMode: String, CaseIterable, Identifiable {
    case regular = "常规"
    case debug = "调试"

    static var setupModes: [VocabularyTestMode] { allCases }
    static let debugQuestionCount = 5

    var id: String { rawValue }

    var minimumRequiredCardCount: Int {
        self == .debug ? Self.debugQuestionCount : 1
    }

    var recordsHistory: Bool {
        self != .debug
    }

    func canStart(cardCount: Int) -> Bool {
        cardCount >= minimumRequiredCardCount
    }

    func resolvedQuestionCount(
        requestedQuestionCount: Int,
        maximumQuestionCount: Int
    ) -> Int {
        if self == .debug {
            return Self.debugQuestionCount
        }
        return VocabularyTestQuestionCount.clamped(
            requestedQuestionCount,
            maximumQuestionCount: maximumQuestionCount
        )
    }
}

enum VocabularyTestQuestionSelectionMode: String, CaseIterable, Identifiable {
    case ordered = "按顺序"
    case random = "随机"

    var id: String { rawValue }
}

enum VocabularyTestQuestionCount {
    static let minimumQuestionCount = 10

    static func clamped(_ count: Int) -> Int {
        max(1, count)
    }

    static func minimum(maximumQuestionCount: Int) -> Int {
        let maximumQuestionCount = clamped(maximumQuestionCount)
        return min(minimumQuestionCount, maximumQuestionCount)
    }

    static func clamped(_ count: Int, maximumQuestionCount: Int) -> Int {
        let maximumQuestionCount = clamped(maximumQuestionCount)
        return max(minimum(maximumQuestionCount: maximumQuestionCount), min(maximumQuestionCount, count))
    }

    static func selectableRange(maximumQuestionCount: Int) -> ClosedRange<Int> {
        let maximumQuestionCount = clamped(maximumQuestionCount)
        return minimum(maximumQuestionCount: maximumQuestionCount)...maximumQuestionCount
    }

    static func allowsSlider(maximumQuestionCount: Int) -> Bool {
        let range = selectableRange(maximumQuestionCount: maximumQuestionCount)
        return range.lowerBound < range.upperBound
    }
}
