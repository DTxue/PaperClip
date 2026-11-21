import Foundation

enum VocabularyAIPrompts {
    static func splitCard(term: String, definition: String) -> String {
        """
        你是英语词汇整理助手。请将以下词条拆分成若干独立词条。

        英文词条：\(term)
        中文释义：\(definition)

        规则：
        1. 若词条用"/"或","分隔了多个表达（如 "hang / put the picture"），逐一拆分为独立词条。
        2. 若含多个独立用法或语义，按语义边界拆分。
        3. 每条拆分结果须完整、独立、可单独记忆；中文释义随之对应拆分。
        4. 若原词条无需拆分，返回仅含原词条的单元素数组。
        5. 仅输出合法 JSON，不含 Markdown 代码块：
        {"cards":[{"term":"...","definition":"..."}]}
        """
    }

    static func distractors(
        term: String,
        definition: String,
        partOfSpeech: String,
        example: String,
        config: DistractorConfig
    ) -> String {
        let posHint = partOfSpeech.isEmpty ? "不限" : partOfSpeech
        let exampleHint = example.isEmpty ? "无" : example
        return """
        你是英语词汇学习题目生成助手，负责生成「词块拼句」题型所需数据。

        英文内容：\(term)
        中文含义：\(definition)
        词性：\(posHint)
        例句：\(exampleHint)

        规则：
        1. correctTiles：将英文内容拆成 1–6 个词块。单词 = 1 块；短语 = 2–3 块；句子 = 3–6 块。
        2. distractorTiles：\(distractorInstruction(for: config))不得与任何正确词块完全相同。
        3. 仅输出合法 JSON，不含 Markdown 代码块：
        {"correctTiles":["..."],"distractorTiles":["..."]}
        """
    }

    static func englishDefinitions(cards: [VocabularyEnglishDefinitionInput]) -> String {
        let items = cards.enumerated().map { index, card in
            """
            \(index + 1). term: \(card.term)
               Chinese meaning: \(card.definition)
               partOfSpeech: \(card.partOfSpeech.isEmpty ? "N/A" : card.partOfSpeech)
               example: \(card.example.isEmpty ? "N/A" : card.example)
            """
        }.joined(separator: "\n")

        return """
        You are an English vocabulary assistant for Chinese middle school students.
        Write one short English definition for each vocabulary card.

        Requirements:
        1. Use very simple and common English words for Grade 7-9 learners.
        2. Explain the meaning shown by the Chinese meaning. Do not explain a different meaning.
        3. Use 5-14 English words when possible.
        4. Use one simple phrase or one simple sentence. Avoid rare words, idioms, and complex clauses.
        5. Do not use Chinese.
        6. For a single English word, do not use that exact word to define itself.
        7. Return every item with the same 1-based index. Return only valid JSON, no Markdown code block:
        {"items":[{"index":1,"englishDefinition":"..."},{"index":2,"englishDefinition":"..."}]}

        Vocabulary cards:
        \(items)
        """
    }

    static func handwritingRecognitionQuestionText(
        index: Int,
        hasAnswer: Bool
    ) -> String {
        var text = "第\(index + 1)题"
        if !hasAnswer { text += "\n（未作答）" }
        return text
    }

    static func handwritingRecognitionInstruction(count: Int, isChinese: Bool) -> String {
        DictationAIPromptCatalog.handwritingPrompt(
            count: count,
            language: isChinese ? "简体中文" : "英语"
        )
    }

    static func chineseCharacterRecognitionInstruction() -> String {
        DictationAIPromptCatalog.gridCharacterPrompt
    }

    private static func distractorInstruction(for config: DistractorConfig) -> String {
        let breakdown = config.countBreakdown
        guard !breakdown.isEmpty else {
            return "生成 \(config.totalCount) 个干扰单词（每项必须是单个英文单词，禁止短语或多词组合）。"
        }
        let lines = breakdown.map { "   - \($0.type)：\($0.count) 个" }.joined(separator: "\n")
        return "生成恰好 \(config.totalCount) 个干扰单词（每项必须是单个英文单词，禁止短语或多词组合），按以下类型分配：\n\(lines)"
    }
}
