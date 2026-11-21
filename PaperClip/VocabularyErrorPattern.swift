import Foundation

struct VocabularyErrorPattern: Equatable, Hashable {
    let key: String
    let position: Int
    let description: String
}

enum VocabularyErrorPatternExtractor {
    static func extract(observed: String, expected: String) -> [VocabularyErrorPattern] {
        guard !observed.isEmpty, !expected.isEmpty,
              !observed.contains("�"), !expected.contains("�"),
              observed != expected else { return [] }
        let actual = Array(observed)
        let reference = Array(expected)
        if actual.count == reference.count {
            return actual.indices.compactMap { index in
                guard actual[index] != reference[index] else { return nil }
                return VocabularyErrorPattern(
                    key: "replace:\(actual[index])>\(reference[index])",
                    position: index + 1,
                    description: "把“\(reference[index])”写成“\(actual[index])”"
                )
            }
        }
        if reference.count == actual.count + 1 {
            let index = firstDifference(actual, reference)
            var candidate = reference
            candidate.remove(at: index)
            guard candidate == actual else { return [] }
            return [VocabularyErrorPattern(
                key: "missing:\(reference[index])", position: index + 1,
                description: "漏写“\(reference[index])”"
            )]
        }
        if actual.count == reference.count + 1 {
            let index = firstDifference(actual, reference)
            var candidate = actual
            candidate.remove(at: index)
            guard candidate == reference else { return [] }
            return [VocabularyErrorPattern(
                key: "extra:\(actual[index])", position: index + 1,
                description: "多写“\(actual[index])”"
            )]
        }
        return []
    }

    private static func firstDifference(_ lhs: [Character], _ rhs: [Character]) -> Int {
        (0..<min(lhs.count, rhs.count)).first(where: { lhs[$0] != rhs[$0] }) ?? min(lhs.count, rhs.count)
    }
}
