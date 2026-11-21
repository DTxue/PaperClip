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
        case .spelling: definition
        case .englishDefinition: term
        }
    }

    func referenceAnswer(term: String, englishDefinition: String?) -> String {
        switch self {
        case .spelling: term
        case .englishDefinition: englishDefinition ?? ""
        }
    }
}
