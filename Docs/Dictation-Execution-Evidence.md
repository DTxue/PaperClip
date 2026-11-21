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

