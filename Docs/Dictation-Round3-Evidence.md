# 默写第三轮整改证据

## 基线与隔离

- 基线 `5dc1635353766cb417b944fc4a781b9adf078a2f`，第二轮 worktree 干净；原工作区 `/Users/xdt/Desktop/Projects/PaperClip` 在 `5ad6dc0` 有未提交错题重做等改动。本轮 worktree `/Users/xdt/Desktop/Projects/PaperClip-dictation-round3`，分支 `codex/dictation-round3`，没有引入原工作区差异。
- 已完整阅读 `AGENTS.md`、第三轮工作文档及其链接的产品计划、执行手册、第二轮交接和三份 AI 提示词。提示词文本、版本和调用点未改。

## 整改项与复核路径

| 项目 | 代码 | 复现与验证 | 现场范围 |
| --- | --- | --- | --- |
| A1 换题串笔迹 | `VocabularyAnswerCanvasSession`、`VocabularyHandwritingCanvas.Coordinator`、`VocabularyTestAnsweringViews`、`VocabularyTestDraftRuntime` | 从有笔迹题切到空题/有笔迹题立刻保存：快照要求画布加载 token 与当前题 reload token 一致；延迟回调还须通过画布实例和版本校验才可写 SwiftUI 绑定。`HandwritingRenderGeometryTests` 覆盖旧画布 token 被拒绝；Debug 构建通过。 | 立即退出恢复、连续切题、延迟 PencilKit 回调尚待 iPad 实测。 |
| A2 尺寸与逐格边界 | `VocabularyAnswerCanvas`、`VocabularyAnswerCanvasSession`、`VocabularyBatchGradingRunner`、`HandwritingRenderGeometry` | 逐题恢复已存逻辑尺寸，画布可滚动；逻辑尺寸通过 SwiftUI State 在恢复与窗口变化时触发重排。识别尺寸至少覆盖笔迹 bounds。几何回归覆盖右边缘与末行超过旧布局时不跳过。 | 横竖屏、分屏、跨格、长诗原笔迹与识别一致性尚待 iPad 实测。 |
| A3 恢复后复核笔迹 | `VocabularyTestQuestionResultRow` | 结果行用原 PKDrawing 判断空题；缺缩略图时按需重绘，失败可重试。Debug 构建通过。 | 识别失败退出重开后的 UI 预览尚待 iPad 实测。 |
| B1 跨批定位 | `VocabularyPendingReviewLocator`、`VocabularyTestSessionData`、`VocabularyTestResultsView` | 测试含 A 批第 7 题空白、B 批同题有笔迹识别失败，定位返回 B 批提交位置和提交版本；结果页及准备页可直达。批次提交版本借用兼容草稿已有 `gradingAttempts` 字段持久化。 | 跨批真实操作尚待 iPad 实测。 |
| B2 成人复核与结算 | `VocabularyTestAdultReviewSheet`、`recordManualReview` | 儿童结果行只显示“请成人复核原笔迹”；独立页面加载原笔迹后才允许对错确认，并按题型展示参考答案。回写按批次 ID、提交版本、卡 ID、全场结果版本定位；草稿保存失败恢复旧判定和版本。原有 in-memory SwiftData 回滚/幂等结算测试重跑。仓库没有成人身份认证：独立页面与提示是实际边界，**不提供身份权限保证**。 | 复核保存失败及最后一题结算的 UI 路径尚待设备实测。 |
| C 旧记录与报告 | `VocabularyTestMastery`、`VocabularyErrorPatternExtractor`、`VocabularyTestAIReportBuilder`、历史详情和报告页 | 旧正式记录逐题保留明确对错，空题跳过；最近三场筛选仍要求完整凭据。字符差异生成与位置分离的稳定错因键，通用判语不会凭文案合并；同题多个差异保留多个模式。长度差 1 时验证真实删除关系，避免无关文本误归类。历史正式场次可打开本地单场统计，缺完整凭据的旧场次不参与趋势；跨场模式证据含先前和最新场次题目，可跳到原题笔迹。纯 Swift mastery/report 回归通过。 | 复杂多字符编辑的分类正确性及历史页面真实导航尚待设备复核。 |

## 最终验证

- `bash Tests/run-pure-swift-tests.sh`：退出码 0。包括 `HandwritingRenderGeometryTests: 3 passed`、`VocabularyTestSessionContractTests: 7 passed`、`VocabularyTestMasteryTests: 7 passed`、`VocabularyTestAIReportBuilderTests: passed`、`VocabularyPersistenceTests: passed` 和 `VocabularyTestSessionCommitBoundaryTests: 5 passed`。
- Debug/Release：均为 `BUILD SUCCEEDED`，退出码 0。分别执行 `xcodebuild -project PaperClip.xcodeproj -scheme PaperClip -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/paperclip-round3-debug CODE_SIGNING_ALLOWED=NO build` 与对应 Release、`/tmp/paperclip-round3-release` 命令。两者为编译验证，没有运行模拟器 UI。
- `git diff --check 5dc1635...HEAD`：最终提交后退出码 0。
- V1→V6 静态 fixture 覆盖历史成绩与 7 个 externalStorage sidecars，并校验草稿/尝试笔迹字节；这是测试构造的旧库副本，不是用户真实旧库。迁移测试中 CoreData staged migration recovery 诊断已存在于基线，最终断言 V6 可读通过。
- `xcrun simctl list devices available` 只有标题，没有可运行模拟器。Xcode 显示已连接 iPad 与 iPhone；没有整库备份确认，因此未安装/运行真机 App，未触碰设备沙盒。真实旧库副本也未提供。现场验证保持待验收，禁止将构建或 fixture 记录当作 Pencil 实测。
- 全仓扫描 `PaperClip`、`PaperClip.xcodeproj`、`Tests` 的 FSRS、调度器、dueDate、retrievability、desiredRetention、lapseCount、schedulerVersion：生产路径无 FSRS-6 调度调用。残留 `VocabularyDeck`、`VocabularyMemoryState`、`VocabularyReviewLog` 字段是旧 Schema 身份与读取兼容；fixture 只验证旧值可迁移。
- 三份审核定稿 AI 提示词仍由 `DictationAIPromptCatalogTests` 对照原文；本轮没有接口或提示词变更，也没有 live AI 调用。
- 差异复审发现并修正：旧画布延迟回调写 SwiftUI 绑定、画布尺寸未触发视图重排、同笔画数预览可能陈旧、英文释义复核答案方向错误、长度差一的错因误归类、旧历史页面误显示其他场次 AI 趋势。`VocabularyTestAIReportBuilderTests` 新增旧场次只保留本地统计的边界断言；旧笔迹预览以完整 `PKDrawing` 数据触发刷新。跨场重复模式现在为先前与最新题各生成可点击证据；AI 语义性引用仍需审核负责人按定稿提示词及真实响应复核。
