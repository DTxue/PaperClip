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

