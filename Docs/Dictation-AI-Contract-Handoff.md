# 默写 AI 接口交接（提示词待审核负责人定稿）

此交接只定义数据契约和调用边界，不包含或改写任何 AI 提示词。审核负责人需提供最终提示词原文与版本标识后，再由集成者把版本值及契约接入正式调用。

## 调用点

| 调用点 | 现状/职责 | 后续接入 |
| --- | --- | --- |
| `PaperClip/AIServiceVocabularyProcessing.swift`（批量识别和逐字识别） | 现有手写识别请求。提示词由 `PaperClip/VocabularyAIPrompts.swift` 生成，原始图片仅在当前识别路径内使用。 | 提示词负责人定稿识别 prompt 后核对其 JSON 字段；保留原有 `recognizedText`/逐字结果解码结构。报告请求不上传笔迹图片。 |
| `PaperClip/VocabularyBatchGradingRunner.swift` | 将识别文本与冻结题目送入 `VocabularyGradingPolicy`，产出确定性逐题判定。 | 本地报告构建器应在正式场次已保存且完整后取数据；不可将草稿/批次中间结果发给 AI。 |
| `PaperClip/VocabularyTestSessionCommitter.swift`、`PaperClip/VocabularyStudyPersistence.swift` | 正式结果写入与读取边界。 | UI 在报告页触发评估时组装 `VocabularyTestAIReportRequest`，调用 `VocabularyTestAIReportClient`；待 reviewer prompt 确定后由 transport 转成现有 AIService 请求。 |
| `PaperClip/VocabularyTestAIReportContract.swift` | 本次新增的请求/响应 Codable 契约、证据引用校验、传输协议与缓存键。 | `VocabularyTestAIReportTransport` 的生产 adapter 尚待提示词定稿；模拟 adapter 已由纯 Swift 测试验证。 |

## 请求样例

```json
{
  "deckID": "00000000-0000-0000-0000-000000000001",
  "testKind": "spelling",
  "promptVersion": "reviewer-owned-v1",
  "resultVersion": 1,
  "sessions": [{
    "id": "00000000-0000-0000-0000-000000000002",
    "completedAt": "2026-11-20T10:00:00Z",
    "questionCount": 1,
    "correctCount": 0,
    "incorrectCount": 1,
    "durationSeconds": 42,
    "batchCount": 1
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
  "promptVersion": "reviewer-owned-v1",
  "sections": [
    {"kind":"currentPerformance","summary":"本次有 1 题需要订正。","claims":[{"text":"第 1 题有一处字形差异。","evidenceIDs":["e1"]}]},
    {"kind":"trend","summary":"目前只有一场完整记录，暂不比较趋势。","claims":[{"text":"趋势样本只有一场。","evidenceIDs":["e1"]}]},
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

## 尚待审核负责人提供

1. 笔迹识别（整图及逐字）提示词原文与版本，以及所需严格 JSON 响应字段。
2. 整场表现、趋势、重复错误、下一次练习四个报告段落的提示词原文与版本。
3. 是否发送 `observed`/`expected` 文本的产品文案与授权时机。

当前未连接生产 AI transport，也未接入报告 UI；这是有意保留的提示词审核边界。输入/输出固定样例、模拟 transport、解析和证据引用校验已可独立联调。
