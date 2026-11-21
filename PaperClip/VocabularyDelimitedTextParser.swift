import Foundation

enum VocabularyDelimitedTextParser {
    static func parse(
        _ text: String,
        delimiter: Character
    ) -> [VocabularyImportRow] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)

        return lines.enumerated().map { index, line in
            VocabularyTextRowBuilder.makeRow(
                index: index,
                fields: VocabularyTextRowBuilder.split(
                    line,
                    delimiter: delimiter
                )
            )
        }
    }

    static func parseCSV(_ text: String) -> [VocabularyImportRow] {
        let characters = Array(text)
        var rows: [VocabularyImportRow] = []
        var fields: [String] = []
        var field = ""
        var isQuoted = false
        var rowStartLine = 1
        var physicalLine = 1

        func appendField() {
            fields.append(field.trimmingCharacters(in: .whitespacesAndNewlines))
            field = ""
        }
        func finishRow(error: String? = nil) {
            appendField()
            if fields.contains(where: { !$0.isEmpty }) || error != nil {
                let rowError = error ?? (fields.count > 8 ? "字段多于 8 列，请检查逗号或引号" : nil)
                rows.append(VocabularyTextRowBuilder.makeRow(
                    index: rows.count,
                    fields: fields,
                    sourceLine: rowStartLine,
                    error: rowError
                ))
            }
            fields = []
            rowStartLine = physicalLine + 1
        }

        var index = 0
        while index < characters.count {
            let character = characters[index]
            if isQuoted {
                if character == "\"", index + 1 < characters.count, characters[index + 1] == "\"" {
                    field.append("\"")
                    index += 1
                } else if character == "\"" {
                    isQuoted = false
                } else {
                    field.append(character)
                    if character == "\n" { physicalLine += 1 }
                }
            } else if character == "\"", field.trimmingCharacters(in: .whitespaces).isEmpty {
                isQuoted = true
            } else if character == "," {
                appendField()
            } else if character == "\n" {
                finishRow()
                physicalLine += 1
            } else {
                field.append(character)
            }
            index += 1
        }

        if isQuoted {
            finishRow(error: "CSV 引号未闭合，请补齐双引号")
        } else if !field.isEmpty || !fields.isEmpty {
            finishRow()
        }
        return rows
    }

}
