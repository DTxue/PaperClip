# 默写 AI 接口交接（审核负责人提示词定稿已接入）

本交接保留接口与模拟联调样例。审核负责人提供的提示词原文和版本标识在 `Docs/Dictation-AI-Prompts.md`，代码逐字镜像到 `PaperClip/DictationAIPromptCatalog.swift`，测试逐段核对源文档。提示词如需调整，交原审核负责人定稿。

## 调用点

| 调用点 | 现状/职责 | 后续接入 |
| --- | --- | --- |
| `PaperClip/AIServiceVocabularyProcessing.swift`（批量识别和逐字识别） | 整图识别发送题号/图片配对，单格识别发送一个方格图片。 | 接入 `dictation-handwriting-v1` 和 `dictation-grid-character-v1` 原文，prompt version 随 `AIRequestConfiguration` 记录；保留既有 JSON 解码结构。报告请求不上传笔迹图片。 |
| `PaperClip/VocabularyBatchGradingRunner.swift` | 将识别文本与冻结题目送入 `VocabularyGradingPolicy`，产出确定性逐题判定。 | 本地报告构建器应在正式场次已保存且完整后取数据；不可将草稿/批次中间结果发给 AI。 |
| `PaperClip/VocabularyTestSessionCommitter.swift`、`PaperClip/VocabularyStudyModels.swift` | 新正式场次一次保存逐题快照与完成凭据：冻结卡 ID、测验类型、批数、结果版本、活动时长是否可用。历史旧场次缺凭据时不进入“最近三次完整测验”。 | 报告页从成功保存的正式场次构造请求；只有用户选择发送识别文字/标准答案后才把这些字段放入请求。 |
| `PaperClip/VocabularyTestAIReportBuilder.swift`、`PaperClip/VocabularyTestAIReportContract.swift`、`PaperClip/VocabularyTestAIReportViews.swift` | 本地完整场次/趋势/错误证据构造；Codable 契约、证据引用验证、生产 adapter、2 次有界重试与按每场结果版本和文本选择缓存。 | 报告页先呈现本地统计，可离线查看；模拟 transport 覆盖合法响应、空证据、非法引用和重试。报告响应仅补充解释，不改变成绩。 |

## 笔迹识别接口样例

整图识别调用 `AIService.recognizeVocabularyHandwriting(handwritingImages:isChinese:)`。题号文字和相应图片按顺序成对追加；以下以一个中文答案为例，图片数据以多模态图片内容发送，不经过报告请求。

```json
{
  "promptVersion": "dictation-handwriting-v1",
  "count": 1,
  "language": "简体中文",
  "content": [
    {"type":"text","text":"第1题"},
    {"type":"image","data":"<本地笔迹图片>"},
    {"type":"text","text":"DictationAIPromptCatalog.handwritingPrompt(count: 1, language: 简体中文)"}
  ]
}
```

识别响应示例（解码后由 `VocabularyGradingPolicy` 本地匹配参考答案）：

```json
{"items":[{"index":1,"isCorrect":false,"recognizedText":"苹�","comment":""}]}
```

单格识别调用 `AIService.recognizeChineseHandwrittenCharacter(image:)`，请求使用版本 `dictation-grid-character-v1`，附一张当前格图片和定稿 prompt；无可辨识字符时响应如下：

```json
{"items":[{"index":1,"isCorrect":false,"recognizedText":"�","comment":""}]}
```

## 请求样例

```json
{
  "deckID": "00000000-0000-0000-0000-000000000001",
  "testKind": "spelling",
  "promptVersion": "dictation-completed-report-v1",
  "resultVersion": 1,
  "sessions": [{
    "id": "00000000-0000-0000-0000-000000000002",
    "completedAt": "2026-11-20T10:00:00Z",
    "questionCount": 1,
    "correctCount": 0,
    "incorrectCount": 1,
    "durationSeconds": 42,
    "batchCount": 1,
    "resultVersion": 4
  }],
  "comparableQuestionCount": 1,
  "evidence": [{
    "id": "e1",
    "category": "localErrorPattern",
    "sessionID": "00000000-0000-0000-0000-000000000002",
    "questionNumber": 1,
    "cardID": "00000000-0000-0000-0000-000000000003",
    "observed": "蘋果",
    "expected": "苹果",
    "note": "单字差异"
  }]
}
```

请求只应包含脱敏后的题目表现数据、错误文本及稳定题目引用。不得附原始笔迹、学生姓名或其他个人标识。错误文本是否可以上传，应由调用 UI 在实际发送前清楚说明。

## 模拟响应样例

```json
{
  "schemaVersion": 1,
  "promptVersion": "dictation-completed-report-v1",
  "sections": [
  {"kind":"currentPerformance","summary":"本次有 1 题需要订正。","claims":[{"text":"第 1 题有一处字形差异。","evidenceIDs":["e1"]}]},
  {"kind":"trend","summary":"目前只有一场完整记录，暂不比较趋势。","claims":[]},
    {"kind":"repeatedErrors","summary":"本场有一个可核对的错误样例。","claims":[{"text":"第 1 题可作为本场错误样例。","evidenceIDs":["e1"]}]},
    {"kind":"nextPractice","summary":"建议先重练第 1 题。","claims":[{"text":"重写第 1 题并对照参考答案。","evidenceIDs":["e1"]}]}
  ]
}
```

## 校验与缓存

- 必须有四种且各唯一的 section；结构版本为 1；`promptVersion` 必须与请求一致。
- 每条 claim 必须有非空文本和至少一个 evidence ID，且所有 ID 都存在于本次请求证据表。界面应将证据 ID 映射到 session 和题号，支持点回原题。
- 本地统计、正确率、错误率、mastery 与历史仍由确定性数据生成；AI 不能改写这些数据。响应无效或请求超时时，保留本地报告并允许用户重试。
- 缓存键包含词集、方向、提示词版本、参与场次 ID 和结果版本。正式判定更正后增加 `resultVersion`，旧结果不再命中。
- `VocabularyTestAIReportClient` 校验成功/失败边界；超时重试策略由调用者决定，避免重复触发时意外并发请求。正式接入应对同一缓存键做 single-flight。

提示词版本、调用点与输入/输出样例已接入。此交接不代表审核负责人已完成本轮复审；任何提示词文案修改须由其提供定稿。产品页发送识别文字/标准答案的明确开关保留在请求前，默认关闭。
