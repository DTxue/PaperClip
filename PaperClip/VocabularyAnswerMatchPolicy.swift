import Foundation

enum VocabularyAnswerMatchPolicy: String, Codable, Equatable {
    case spelling
    case chineseDictation
    case englishDefinition

    func normalized(_ value: String) -> String {
        switch self {
        case .chineseDictation:
            let punctuationNormalized = value
                .replacingOccurrences(of: "……", with: "…")
                .replacingOccurrences(of: "...", with: "…")
            return punctuationNormalized.reduce(into: "") { normalized, character in
                guard !character.isWhitespace else { return }
                if let equivalent = Self.chinesePunctuationEquivalents[character] {
                    normalized.append(equivalent)
                } else {
                    normalized.append(character)
                }
            }
        case .spelling:
            let folded = value.folding(
                options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
            return folded.reduce(into: "") { normalized, character in
                if character.isLetter || character.isNumber {
                    normalized.append(character)
                } else if Self.apostrophes.contains(character) {
                    normalized.append("'")
                }
            }
        case .englishDefinition:
            let trimmed = value
                .trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            return trimmed.lowercased(with: Locale(identifier: "en_US_POSIX"))
        }
    }

    private static let apostrophes: Set<Character> = ["'", "’", "‘", "ʼ", "＇"]

    private static let chinesePunctuationEquivalents: [Character: Character] = [
        "，": ",", "﹐": ",",
        "。": ".", "．": ".", "﹒": ".",
        "？": "?", "﹖": "?", "！": "!", "﹗": "!",
        "：": ":", "﹕": ":", "；": ";", "﹔": ";",
        "（": "(", "）": ")",
        "【": "[", "】": "]",
        "“": "\"", "”": "\"", "「": "\"", "」": "\"",
        "《": "\"", "》": "\"", "〈": "\"", "〉": "\"",
        "‘": "'", "’": "'", "＇": "'",
        "…": "…"
    ]
}
