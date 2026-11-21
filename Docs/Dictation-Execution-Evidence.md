# 默写改造执行证据

## 阶段 0：基线与隔离

- 原工作区基线：`5ad6dc02f3a421a0367a4250f00d7d7cb1304e68`。
- 原工作区在任务开始时有未提交的错题重做功能、相关测试、CSV 及两份本任务计划文档；本任务没有依赖这些错题重做变更。
- 实现分支：`codex/dictation-mastery-fsrs`，worktree：`/Users/xdt/Desktop/Projects/PaperClip-dictation`，基于上述 SHA。两份计划文档复制到隔离 worktree；原工作区未改动。
- 原工作区的纯 Swift 测试、Debug 与 Release Generic iOS Simulator 构建均通过。该基线包含当时未提交的错题重做变更。
- 干净 worktree 的 `bash Tests/run-pure-swift-tests.sh` 通过（所有脚本列出的测试组通过）；Debug 与 Release Generic iOS Simulator 构建通过（Xcode 27.2 SDK，输出 `/tmp/paperclip-dictation-baseline-debug` 和 `...-release`）。
- `xcodebuild -showdestinations` 仅列出 Generic iOS Simulator、连接的 iPad/iPhone 和 Mac 占位项；`simctl list devices available` 没有可用模拟器。因此尚无可用于 UI/交互验证的已安装模拟器。
- 当前模型 Schema 为 V6 (`PaperClipSchemaV6`, `Schema.Version(6,0,0)`)，版本迁移链为 V1 → V2 → V3 → V4 → V5 → V6。
- SwiftData 使用系统默认 Application Support 数据库位置；备份服务扫描 Application Support。手写数据保存在 `VocabularyHandwritingAttempt.drawingData` 的 SwiftData 外部存储中。真实设备数据库副本不在仓库或本机模拟器中；遵守数据安全要求，不尝试读取或复制用户设备沙盒。

### FSRS-6 初始检索清单

生产代码检索命中：

- 核心/调度：`VocabularySchedulingCore.swift`、`VocabularySchedulingFormula.swift`、`VocabularySchedulingIntervals.swift`、`VocabularySchedulingTransitions.swift`、`VocabularySchedulingReviewTransitions.swift`、`VocabularySchedulingMath.swift`、`VocabularySchedulingLearningIntervals.swift`、`VocabularySchedulingCore.swift`、`VocabularyMemoryScheduler.swift`、`VocabularyMemorySchedulerCalculations.swift`、`VocabularyMemoryRetrievability.swift`。
- 状态/存储：`VocabularyMemoryModels.swift`、`VocabularyReviewModels.swift`、`VocabularyScheduleModels.swift`、`VocabularyMemoryPersistence.swift`、`VocabularyMemoryReviewSupport.swift`、`VocabularyMemoryIndexes.swift`、`VocabularyModels.swift`。
- 业务接线：`VocabularyStudyProgressFlow.swift`、`VocabularyLearning.swift`、`VocabularyStudyQueuePlan.swift`、`VocabularyStudyQueueRanking.swift`、`VocabularyTestQuestionPriority.swift`、`VocabularyTestSessionCommitter.swift`、`VocabularyImportOperations.swift`、`VocabularyImportViewOperations.swift`、`VocabularyHomeOperations.swift`、`VocabularySessionViews.swift`、`VocabularyDeckViews.swift`、`VocabularyDeckCreateView.swift`、`VocabularyDeckSettingsSections.swift`、`VocabularyDeckUtilityViews.swift`、`VocabularyMasteryRows.swift`、`VocabularyMasteryCardRows.swift`、`VocabularyMasteryDetailRows.swift`、`SettingsView.swift`、`SettingsSidebarView.swift`、`FSRSExplanationView.swift`、`FSRSExplanationContent.swift`。
- 兼容边界：历史 `VocabularyMemoryState`/`VocabularyReviewLog` 模型及 V1–V6 Schema/Migration 需要保留存储身份与迁移能力；本清单尚待沿各调用链逐项标注读写、替代方案及仅兼容用途。
- 测试：`VocabularySchedulingCoreTests.swift`、`VocabularyStudyQueueBuilderTests.swift`、`VocabularyWeightedMasteryTests.swift`、`PaperClipSchemaMigrationTests.swift` 等包含已删除算法或状态的测试，需要按最终生产设计保留迁移/兼容覆盖并移除算法专测。

### 旧库验证准备

现有 `PaperClipSchemaMigrationTests` 通过临时 V1 store fixture 验证迁移到 V6，并检查活动数据保留；后续阶段应扩展 fixture，包含旧词汇会话和外部笔迹数据，再在临时副本上验证升级和继续写入。此 fixture 不能替代真实用户库/iPad 沙盒实测；真实设备验证前需先由用户完成整库备份。当前没有可安全使用的真实旧库副本。

## 阶段 1：逐题判定与累计规则

- `VocabularyStudySessionItem` 增加可选 Codable `judgement` 字段：答对、答错、未作答、识别失败。字段缺省可解码旧 JSON；旧记录仅在原字段足以确认时推导判定，批改缺失/标准答案缺失等不确定记录不会被误计为答错。
- 正式手写测验提交器根据已有本地批阅状态写入显式判定；AI 提示词文本未改动。
- 新增纯逻辑掌握度计算：按稳定词卡 ID 和测验类型隔离，按完成时间及场次 UUID 排序；未作答和识别失败不计入有效判定、不改变连续答对；答错重置连续答对；重复同场同卡冲突判定忽略，保证每场最多计一次。连续正确至少三次标为已掌握，其余有判定项标为待巩固。
- 新模型只放在 session JSON 和纯逻辑文件中，不更改 SwiftData Schema、存储身份或迁移链。
- 覆盖旧负载解码、未作答/识别失败、方向隔离、同时间稳定排序、重复记录、连续三次达标和达标后答错。`VocabularyTestMasteryTests`：6 项通过；全量纯 Swift 测试通过。阶段 Debug 构建待完成后更新。

## 阶段 2：完整场次与分批续考

- `VocabularyTestSessionSnapshot` 冻结开场题目、题号、答案、备选答案、测验方向、判分策略及中文识别设置；队列只在开场随机一次。批量档位按冻结全场题数向上取整，再按剩余题数封顶。恢复草稿时使用保存的题单与当前未提交批次。
- 场次恢复数据写入既有 `VocabularyTestDraft.batchesJSON`，通过带版本信封扩展 Codable 负载；旧版裸批次 JSON 仍可读取，不更改 SwiftData Schema 或模型存储身份。每道笔迹及画布布局按稳定题目 ID 保存，识别时逐题使用书写时尺寸。
- 增加活动时间单调计时、前后台/批阅/结果暂停、画布变更防抖自动保存和 15 秒检查点。正式场次以稳定 session ID 幂等提交，草稿清理与整场成绩、逐题记录和笔迹同一事务完成；未完成的批次反馈只保存在草稿，不增加正式成绩或掌握度。
- 准备页切为五档批量选择和整场进度；新批次题目从固定队列选择，并排除已获有效判定的题。批阅后显示本批结果并继续下一批；最终批次成功保存后才显示完成态。
- 契约测试覆盖百分比取整/剩余封顶、稳定队列与批次恢复、快照编码和识别偏好/画布尺寸、单调活动时间暂停恢复，共 5 项通过。持久化和活动时长测试通过。`bash Tests/run-pure-swift-tests.sh` 全部通过；V1→V6 迁移 fixture 输出 CoreData “unknown model version”恢复诊断，但测试验证活动数据保留、退役实体移除且 V6 可用，进程返回成功。`git diff --check` 通过。Debug Generic iOS Simulator 构建通过。
- 环境限制：本机无可用 iOS Simulator，未运行 100 题多批 UI 场次、真实 Pencil/手指分流、旋转分屏、保存失败注入或带外部笔迹的真实旧库副本。上述交互证据待有可用模拟器/备份副本时完成。

## 阶段 3：默写入口、判定与导入

- 词集工具栏对语文/其他默写集显示「开始默写」入口；默写题编辑字段按科目显示「要默写的内容」和「默写时显示的提示」，底层字段和导入列序保持不变。
- 判分接入冻结题卡中的 `alternativeAnswersText`，按题型使用同一套归一化匹配。中文标点免扣分仅适用于纯标点差异；字符被标点替换不再自动通过。无法识别替代字符 `�` 转为待确认的识别失败，结果页分别统计答对、答错、空题、识别失败，原笔迹可重新识别或由成人复核。其他默写集暂不假设英语识别：有笔迹的题保留为人工复核，复核写回同一场次并只结算一次。
- CSV 解析从逐物理行改为支持引号内换行及双引号转义，并记录源起始行；未闭合引号和超过 8 列会显示具体错误。导入预览显示源行。测试增加多行诗句、转义引号、错位列和未闭合引号覆盖。
- `VocabularyGradingPolicyTests` 全部通过，含备选答案归一化、无法辨认字符状态、中文标点与汉字互换；`VocabularyTextImporterTests` 9 项通过。全量 `bash Tests/run-pure-swift-tests.sh` 通过；Debug Generic iOS Simulator 构建通过；`git diff --check` 通过。
- 未完成的设备证据：本机无已安装 iOS 模拟器，无法验证 Pencil/手指分流、VoiceOver、大字号、横竖屏、分屏/旋转和画布遮挡；英语、语文与其他集端到端实测、识别失败重试 UI 和成人复核 UI 待设备验证。AI 提示词未改动。

## 阶段 4：掌握度替换与 FSRS-6 移除

- 新掌握度只从已完整保存、覆盖冻结全题单且逐题均有明确对错的正式手写测验生成。草稿、分批结果、闪卡与复核不完整的旧记录排除；复核更正按同一 session item 更新后重算。拼写与英文释义方向彼此隔离。
- 学习队列优先待巩固，再取未测题，按词集顺序稳定排列；已掌握卡仍可通过闪卡或正式测验主动练习。首页和词集摘要显示待测/待巩固及累计统计。已移除 FSRS 设置、保留率配置、算法解释页及生产调度/写入实现。
- 全仓 FSRS 关键词复查仅命中兼容模型中的 Schema 字段及迁移 fixture：`VocabularyDeck.desiredRetention/fsrsParametersJSON/schedulerVersion`、`VocabularyMemoryState.dueDate/retrievability/lapseCount`、`VocabularyReviewLog.retrievability`。这些字段与历史模型身份仍保留，仅用于 V1–V6 存储兼容；fixture 用来验证旧值迁移可读，不进入生产调度逻辑。生产源码和工程文件中无 `VocabularyMemoryScheduler`、`VocabularyScheduling*`、加权 mastery 或 FSRS 设置调用。
- 验证：全量 `bash Tests/run-pure-swift-tests.sh` 通过（含掌握度 7 项、study queue 2 项、home 1 项、deck 2 项和 SwiftData persistence tests）；Debug 与 Release Generic iOS Simulator build 均成功；`git diff --check` 通过。迁移测试日志出现已知 CoreData staged migration recovery diagnostics，但用 V1 fixture 验证活动数据及历史记忆字段保留、退役模型移除、V6 store 可打开。
- 环境限制：没有可用 iOS Simulator，也没有可安全使用的真实旧库及外部笔迹副本，故未进行 iPad 页面/队列实测及真实数据库笔迹打开验证；未对真机做任何安装、卸载或数据操作。

## 阶段 5：AI 报告契约与模拟联调

- 新增 `VocabularyTestAIReportContract.swift`：请求记录词集/方向、提示词版本、结果版本、完整场次统计、可比较题数量和脱敏逐题证据；响应采用当前表现、趋势、重复错误、下一次练习四段结构。响应校验结构版本、prompt 版本、必需段落及每条 claim 的证据引用；校验请求中的场次、题号及证据 ID 唯一性。缓存键由词集、方向、prompt 版本、参与场次 ID 和结果版本构成。
- `VocabularyTestAIReportClient` 使用 transport protocol 实现最多 N 次的 bounded retry；模拟 transport 对第一份非法引用响应后成功响应，验证重试和校验边界。测试还覆盖 JSON 编码往返、prompt 不匹配、未知证据 ID 与稳定缓存键。`VocabularyTestAIReportContractTests`：5 项通过；全量纯 Swift 测试通过。
- 调用点/样例交接见 [`Dictation-AI-Contract-Handoff.md`](Dictation-AI-Contract-Handoff.md)。现有识别调用点为 `AIServiceVocabularyProcessing.swift`，提示词在 `VocabularyAIPrompts.swift`；确定性判分位于 `VocabularyBatchGradingRunner.swift`，正式保存/读取分别在 `VocabularyTestSessionCommitter.swift` 和 `VocabularyStudyPersistence.swift`。
- 未修改或新写任何 AI 提示词。正式报告 transport adapter 和报告 UI 尚未接入，因为审核负责人尚未提供报告提示词、提示词版本及识别提示词最终文案。交接文档列明必需输入、请求/响应 JSON、个人信息边界和接入点；收到提示词后可由集成者实现生产 adapter 并重跑固定样例。
- 本阶段 `bash Tests/run-pure-swift-tests.sh` 全量通过，AI 契约独立测试 5 项通过，Debug 与 Release Generic iOS Simulator build 均成功，`git diff --check` 通过。

