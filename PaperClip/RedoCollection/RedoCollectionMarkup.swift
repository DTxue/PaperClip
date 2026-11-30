// Adapted from the local Redo project collection workflow.
import Foundation

enum RedoCollectionQuestionMarkupError: LocalizedError {
    case missingHeader
    case unexpectedType
    case malformedBlock(String)
    case missingStem
    case missingOptions
    case invalidOption(String)
    case missingBlank
    case duplicateBlank

    var errorDescription: String? {
        switch self {
        case .missingHeader: "缺少 Redo 题目结构标记，请在 Markdown 中补齐 :::redo-question 结构。"
        case .unexpectedType: "结构标记中的题型与当前选择不一致。"
        case .malformedBlock(let name): "题目结构不完整：\(name) 区块缺少结束标记 :::。"
        case .missingStem: "题目结构中缺少题干，或题干内容为空。"
        case .missingOptions: "选择题至少需要两个带选项标记的选项。"
        case .invalidOption(let id): "选项标记“\(id)”无效或重复，请使用不重复的 A、B、C 等编号。"
        case .missingBlank: "填空题至少需要一个 {{blank:编号}} 填空标记。"
        case .duplicateBlank: "填空标记编号必须唯一，请使用 {{blank:1}}、{{blank:2}} 等不同编号。"
        }
    }
}

enum RedoCollectionQuestionMarkup {
    struct VisualRelocation {
        let markdown: String
        let unmatchedIDs: [String]
    }

    static func relocatingVisualPlaceholders(from original: String, to candidate: String) -> VisualRelocation {
        var unmatched: [String] = []
        let oldRows = original.components(separatedBy: .newlines)
        let newRows = candidate.components(separatedBy: .newlines)
        guard let oldStem = oldRows.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == ":::stem" }),
              let oldEnd = oldRows.indices.dropFirst(oldStem + 1).first(where: { oldRows[$0].trimmingCharacters(in: .whitespaces) == ":::" }),
              let newStem = newRows.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == ":::stem" }),
              let newEnd = newRows.indices.dropFirst(newStem + 1).first(where: { newRows[$0].trimmingCharacters(in: .whitespaces) == ":::" }) else {
            return VisualRelocation(markdown: candidate, unmatchedIDs: visualPlaceholders(in: original))
        }
        let originalStem = oldRows[(oldStem + 1)..<oldEnd].map { $0.trimmingCharacters(in: .whitespaces) }
        let candidateStem = newRows[(newStem + 1)..<newEnd]
        let candidateLines = Dictionary(grouping: candidateStem.indices) { candidateStem[$0].trimmingCharacters(in: .whitespaces) }
        let originalLineCounts = Dictionary(grouping: originalStem, by: { $0 }).mapValues(\.count)
        var placements: [Int: [String]] = [:]
        for id in visualPlaceholders(in: original) {
            let token = "{{visual:\(id)}}"
            guard let row = originalStem.firstIndex(of: token),
                  let anchor = originalStem[..<row].last(where: { !$0.isEmpty && !$0.contains("{{visual:") }),
                  originalLineCounts[anchor] == 1,
                  let matches = candidateLines[anchor], matches.count == 1, let match = matches.first else {
                unmatched.append(id)
                continue
            }
            placements[match, default: []].append(token)
        }
        let output = newRows.enumerated().flatMap { index, row in [row] + (placements[index] ?? []) }
        return VisualRelocation(markdown: output.joined(separator: "\n"), unmatchedIDs: unmatched)
    }

    static func hasOneToOneVisualAssets(_ markdown: String, assetIDs: [String]) -> Bool {
        let ids = visualPlaceholders(in: markdown)
        return Set(assetIDs).count == assetIDs.count && Set(ids).count == ids.count && Set(ids) == Set(assetIDs)
    }
    static func wrappingPlainRecognition(_ source: String, type: RedoCollectionQuestionType) -> String {
        var source = source
        if type == .fillBlank {
            if source.contains(":::redo-question") {
                var lines = source.components(separatedBy: .newlines)
                if let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == ":::stem" }),
                   let end = lines.indices.dropFirst(start + 1).first(where: { lines[$0].trimmingCharacters(in: .whitespaces) == ":::" }) {
                    let stem = normalizedBlankRuns(lines[(start + 1)..<end].joined(separator: "\n"))
                    lines.replaceSubrange((start + 1)..<end, with: stem.components(separatedBy: .newlines))
                    source = lines.joined(separator: "\n")
                }
            } else { source = normalizedBlankRuns(source) }
        }
        // Choice options cannot be inferred safely from an unstructured stem.
        guard !source.contains(":::redo-question"), type != .choice,
              !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return source }
        return ":::redo-question type=\(type.markupID) version=1\n:::stem\n\(source)\n:::\n:::end-redo-question"
    }

    private static func normalizedBlankRuns(_ source: String) -> String {
        // Keep existing placeholders, inline code and math verbatim.
        let regex = try! NSRegularExpression(pattern: #"\{\{[^}]*\}\}|`[^`]*`|\$[^$]*\$|(_{2,}|＿{2,})"#)
        let matches = regex.matches(in: source, range: NSRange(source.startIndex..., in: source)).filter { $0.range(at: 1).location != NSNotFound }
        var used = Set(extractBlankIDs(from: source))
        var next = 1
        let replacements = matches.map { match -> (NSRange, String) in
            while used.contains(String(next)) { next += 1 }
            let id = String(next); used.insert(id)
            return (match.range(at: 1), "{{blank:\(id)}}")
        }
        var result = source
        for (range, replacement) in replacements.reversed() {
            if let r = Range(range, in: result) { result.replaceSubrange(r, with: replacement) }
        }
        return result
    }

    static func ensuringVisualPlaceholder(_ id: String, in source: String) -> String {
        let placeholder = "{{visual:\(id)}}"
        var lines = source.components(separatedBy: .newlines)
        if let stem = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == ":::stem" }),
           let end = lines.indices.dropFirst(stem + 1).first(where: { lines[$0].trimmingCharacters(in: .whitespaces) == ":::" }) {
            if lines[stem..<end].joined(separator: "\n").contains(placeholder) { return source }
            lines.insert(contentsOf: ["", placeholder], at: end)
            return lines.joined(separator: "\n")
        }
        return source.contains(placeholder) ? source : source + "\n\n" + placeholder
    }

    static func insertingVisualPlaceholder(_ id: String, into source: String, atStemLine line: Int) -> String {
        let token = "{{visual:\(id)}}"
        guard !source.contains(token) else { return source }
        var rows = source.components(separatedBy: .newlines)
        guard let stem = rows.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == ":::stem" }),
              let end = rows.indices.dropFirst(stem + 1).first(where: { rows[$0].trimmingCharacters(in: .whitespaces) == ":::" }) else {
            return source + "\n\n" + token
        }
        let insertion = min(max(stem + 1 + line, stem + 1), end)
        rows.insert(token, at: insertion)
        return rows.joined(separator: "\n")
    }

    static func visualPlaceholders(in source: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"\{\{visual:([A-Za-z0-9_-]+)\}\}"#) else { return [] }
        return regex.matches(in: source, range: NSRange(source.startIndex..., in: source)).compactMap {
            guard let range = Range($0.range(at: 1), in: source) else { return nil }
            return String(source[range])
        }
    }

    static func formatInstruction(for type: RedoCollectionQuestionType) -> String {
        let header = ":::redo-question type=\(type.markupID) version=1"
        var instructions = ["输出必须严格遵守结构模板，不要用代码围栏，也不要在结构块前后添加说明。"]
        if type == .choice {
            instructions.append("stem 只放题干，不放选项。每个选项单独使用 option 区块，按原始顺序保留全部选项；选项编号只写在 id 中，不要重复写进选项正文。")
        }
        if type == .fillBlank {
            instructions.append("填空位置用 {{blank:1}}、{{blank:2}} 等唯一标记替代原空白，不要填写答案。")
        }
        if type == .trueFalse {
            instructions.append("判断内容全部放在 stem 区块中；不要判断正误，App 会提供“正确 / 错误”操作。")
        }
        instructions.append("只忠实转录选框中实际可见的文字和符号；不要因题型自行补写“计算：”“解：”“答：”等标签或说明。原图确实印有这些字样时才保留。不要改写、解题或猜答案。题目公式使用 LaTeX。结构模板：")
        instructions.append(header)
        instructions.append(":::stem")
        instructions.append("完整题干原文")
        instructions.append(":::")
        if type == .choice {
            instructions.append(contentsOf: [":::option id=A", "选项 A 原文", ":::", ":::option id=B", "选项 B 原文", ":::"])
        }
        instructions.append(":::end-redo-question")
        return instructions.joined(separator: "\n")
    }

    static func parse(_ source: String, expectedType: RedoCollectionQuestionType) throws -> RedoCollectionQuestionContent {
        let lines = canonicalLines(source)
        guard let first = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
            throw RedoCollectionQuestionMarkupError.missingHeader
        }
        let expectedHeader = ":::redo-question type=\(expectedType.markupID) version=1"
        guard lines[first].trimmingCharacters(in: .whitespaces) == expectedHeader else {
            let prefix = ":::redo-question type="
            if lines[first].trimmingCharacters(in: .whitespaces).hasPrefix(prefix) { throw RedoCollectionQuestionMarkupError.unexpectedType }
            throw RedoCollectionQuestionMarkupError.missingHeader
        }

        var index = first + 1
        var stem: String?
        var options: [RedoCollectionQuestionOption] = []
        var optionIDs = Set<String>()
        var closedRoot = false

        while index < lines.count {
            let marker = lines[index].trimmingCharacters(in: .whitespaces)
            if marker.isEmpty { index += 1; continue }
            if marker == ":::end-redo-question" {
                closedRoot = true
                index += 1
                break
            }
            if marker == ":::" {
                closedRoot = true
                index += 1
                break
            }

            let kind: String
            let optionID: String?
            if marker == ":::stem" {
                kind = "stem"
                optionID = nil
                if stem != nil { throw RedoCollectionQuestionMarkupError.malformedBlock("stem（重复）") }
            } else if marker.hasPrefix(":::option id=") {
                kind = "option"
                optionID = String(marker.dropFirst(":::option id=".count))
                guard let optionID, !optionID.isEmpty,
                      optionID.range(of: #"^[A-Z][A-Z0-9_-]*$"#, options: .regularExpression) != nil,
                      optionIDs.insert(optionID).inserted else {
                    throw RedoCollectionQuestionMarkupError.invalidOption(optionID ?? "")
                }
                guard expectedType == .choice else { throw RedoCollectionQuestionMarkupError.invalidOption(optionID) }
            } else {
                throw RedoCollectionQuestionMarkupError.malformedBlock(marker)
            }

            index += 1
            var content: [String] = []
            while index < lines.count && lines[index].trimmingCharacters(in: .whitespaces) != ":::" {
                content.append(lines[index])
                index += 1
            }
            guard index < lines.count else { throw RedoCollectionQuestionMarkupError.malformedBlock(kind) }
            index += 1
            let markdown = content.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if kind == "stem" { stem = markdown }
            else if let optionID { options.append(RedoCollectionQuestionOption(id: optionID, markdown: markdown)) }
        }

        // Some models close the final child block but omit a separate outer close.
        // The typed child blocks are still unambiguous at end-of-input, so accept that legacy output.
        if !closedRoot && lines[index...].allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            closedRoot = true
            index = lines.count
        }
        guard closedRoot else { throw RedoCollectionQuestionMarkupError.malformedBlock("redo-question") }
        guard lines[index...].allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
            throw RedoCollectionQuestionMarkupError.malformedBlock("redo-question（结束标记后存在多余内容）")
        }
        guard let stem, !stem.isEmpty else { throw RedoCollectionQuestionMarkupError.missingStem }
        if expectedType == .choice {
            guard options.count >= 2, options.allSatisfy({ !$0.markdown.isEmpty }) else { throw RedoCollectionQuestionMarkupError.missingOptions }
        }
        let blankIDs = extractBlankIDs(from: stem)
        if expectedType == .fillBlank && blankIDs.isEmpty { throw RedoCollectionQuestionMarkupError.missingBlank }
        if Set(blankIDs).count != blankIDs.count { throw RedoCollectionQuestionMarkupError.duplicateBlank }
        return RedoCollectionQuestionContent(type: expectedType, stemMarkdown: stem, options: options, blankIDs: blankIDs)
    }

    private static func canonicalLines(_ source: String) -> [String] {
        var input = source.trimmingCharacters(in: .whitespacesAndNewlines)
        if input.hasPrefix("```"), let newline = input.firstIndex(of: "\n") {
            input = String(input[input.index(after: newline)...])
        }
        if input.hasSuffix("```"), let fence = input.range(of: "```", options: .backwards) {
            input = String(input[..<fence.lowerBound])
        }
        let sourceLines = input.components(separatedBy: .newlines)
        guard let headerIndex = sourceLines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix(":::redo-question") }) else {
            return sourceLines
        }
        var output = [sourceLines[headerIndex].trimmingCharacters(in: .whitespaces)]
        var inChildBlock = false
        var closedRoot = false
        for line in sourceLines.dropFirst(headerIndex + 1) {
            let marker = line.trimmingCharacters(in: .whitespaces)
            if marker == ":::end-redo-question" {
                if inChildBlock { output.append(":::"); inChildBlock = false }
                output.append(marker)
                closedRoot = true
                break
            }
            if marker == ":::stem" || marker.hasPrefix(":::option id=") {
                if inChildBlock { output.append(":::") }
                output.append(marker)
                inChildBlock = true
            } else if marker == ":::" {
                if inChildBlock { output.append(marker); inChildBlock = false }
            } else if inChildBlock {
                output.append(line)
            }
        }
        if inChildBlock { output.append(":::") }
        if !closedRoot { output.append(":::end-redo-question") }
        return output
    }

    static func displayMarkdown(_ source: String, expectedType: RedoCollectionQuestionType) -> String {
        if let content = try? parse(source, expectedType: expectedType) { return content.displayMarkdown }
        var output: [String] = []
        for line in source.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix(":::redo-question") || trimmed == ":::stem" || trimmed == ":::" || trimmed == ":::end-redo-question" { continue }
            if trimmed.hasPrefix(":::option id=") {
                output.append("\(trimmed.dropFirst(":::option id=".count)).")
            } else {
                output.append(line)
            }
        }
        return output.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func extractBlankIDs(from stem: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"\{\{blank:([A-Za-z0-9_-]+)\}\}"#) else { return [] }
        let range = NSRange(stem.startIndex..., in: stem)
        return regex.matches(in: stem, range: range).compactMap { match in
            guard let range = Range(match.range(at: 1), in: stem) else { return nil }
            return String(stem[range])
        }
    }
}
