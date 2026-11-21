# 默写第二轮整改证据

## 基线与隔离

- 起始基线：`36ba340ea94ed2ef4d6dd81775fe72b1c7253f44`。
- 原工作区 `/Users/xdt/Desktop/Projects/PaperClip` 位于 `5ad6dc02f3a421a0367a4250f00d7d7cb1304e68`，有错题重做及其他未提交修改；没有将这些差异带入本轮。
- 本轮 worktree：`/Users/xdt/Desktop/Projects/PaperClip-dictation-round2`；分支 `codex/dictation-remediation`。
- 审核交接和提示词原文从原工作区复制到本 worktree。SHA-256：`Dictation-AI-Prompts.md` = `198598b90e0cd30f0505c94c431b2e0dd141a6bc7a00017858247a3e2555d6c6`；`Dictation-Remediation-Handoff.md` = `34532f9003fbe41a4cd955cfc1c7b57c631027dedcbee42199e9dd4888e343bb`。接入时按字面原文使用，不改写。
- Schema V6。没有可用 iOS Simulator；`xcodebuild -showdestinations` 显示已连接 iPad（`00008122-000961220A98401C`）及 iPhone（`00008150-000269080E04401C`）。真实设备测试前遵循 AGENTS：先提醒用户完整备份；不卸载 App。
- 基线：`bash Tests/run-pure-swift-tests.sh` 通过；Debug 和 Release Generic iOS Simulator build 均成功（Xcode 27.2）。Schema fixture 输出已知 CoreData staged migration recovery 诊断，最终验证活动 V1 数据保留且 V6 store 可用。

## 问题与修复映射

| 交接项 | 修复提交 | 回归测试 / 实测记录 | 状态 |
| --- | --- | --- | --- |
| 1. 保存进度成功后才退出；损坏草稿不可覆盖；撤销保持题目身份；原子、幂等正式提交 | `573dade` | `VocabularyPersistenceTests` in-memory SwiftData 回归验证：损坏草稿 ID/payload/笔迹字节保持不变，新场次新增独立草稿，同场保存更新同一条记录；`VocabularyTestExitSaveFlowTests` 保存失败不退出/不暂停、成功后退出；`VocabularyAnswerAdvanceUndoTests` 题目 ID 匹配、笔迹与布局成对 pop、身份冲突无变更；`VocabularyTestSessionCommitBoundaryTests` 插入/草稿清理一次保存、重复提交不再次写入、fetch 失败无变更、save 失败回滚后可重试、空提交保留草稿。 | 完成 |
| 2. Pencil 操作一致；空题检查/回填；答案公布边界；批阅重试及跨批队列 | `e943a41`，零基偏移回归补于阶段 3 | `VocabularyAnswerAdvanceUndoTests` 4 项覆盖检查状态、稳定题目 ID 下笔迹/布局成对保存与错位拒绝；`VocabularyTestGradingRetryPolicyTests` 5 项验证第 2/5 题映射到数组 offsets `[1,4]`，重试结果合并回题号 `[2,5]`，保留已确认判定、跳过空题、排除人工复核题及隐藏未判定题答案；`VocabularyTestSessionContractTests` 6 项覆盖待复核题留原批次且不进入新批。 | 完成，UI Pencil/手指实测待设备 |
| 3. 可证完整场次、活动时长/批数、可比趋势/错误证据、历史笔迹订正、提示词及报告 UI | 阶段 3 最终提交见下方 `HEAD` | `VocabularyTestAIReportBuilderTests` 覆盖最近三场、完整凭据、题目内容指纹、错转对/重复错误/同类错误/单场跨题错误、错后恢复、两场不足及不同卡片同一判语的限制；`VocabularyTestAIReportContractTests` 6 项覆盖固定段落、空证据、非法引用和 mock transport 重试；`VocabularyPersistenceTests` 覆盖原正式结果/笔迹和报告缓存保留、订正 attempt 独立持久化；`DictationAIPromptCatalogTests` 6 项逐字比较审核定稿；报告与识别调用点及输入输出样例见 `Docs/Dictation-AI-Contract-Handoff.md`。全部使用模拟响应，无 live AI 请求。 | 完成 |
| 4. 全套回归、FSRS 清单、旧库/外部笔迹与 iPad 实测 | 阶段 4 证据提交 | 全量纯 Swift suite、Debug/Release Generic iOS Simulator build、`git diff --check`；旧 V1 临时 fixture (default.store + 7 个外部存储 sidecars) V1→V6，断言 draft/attempt 笔迹 marker bytes 仍在且活动数据可读。FSRS 扫描只剩兼容模型字段及 fixture/schema 兼容断言，未发现生产 scheduler/调度依赖。没有在真实设备或用户旧库执行迁移；iPad 手工验证需用户先确认完整备份。 | 软件验证完成；设备及真实旧库验收待完成 |

## 阶段结果

本节随各阶段提交逐项追加验证命令、退出码、覆盖范围和无法实测的原因。真实设备数据验证必须说明使用的备份副本、设备型号与系统版本；不得把 fixture 结果表述为真实旧库/外部笔迹验证。

### 阶段 3 与最终验证

- `bash Tests/run-pure-swift-tests.sh`：退出码 0。覆盖 prompt catalog 6、prompt 4、retry policy 5、session contract 6、persistence、AI report builder 11、AI report contract 6、exit save flow 2、commit boundary 5、undo 4 及其余仓库纯 Swift 回归。V1 fixture 输出 CoreData staged migration recovery/历史实体裁剪诊断，断言结果为活动 V1 数据和外部笔迹保留、V6 store 可用；另有既存 `try` 无 throwing call 编译警告。
- Debug：`xcodebuild -project PaperClip.xcodeproj -scheme PaperClip -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build`，退出码 0；Release 同配置退出码 0。两者均为 generic 模拟器目标构建，未运行 UI 测试。一次并行启动导致 DerivedData build.db 锁冲突，该 Debug 尝试失败；串行重跑 Debug/Release 均成功。
- `git diff --check 36ba340...HEAD`：最终提交后退出码 0。
- 纯 Swift 旧库 fixture 建立 7 个 externalStorage sidecars，旧库里 `VocabularyTestDraft.currentDrawingData` marker `0x21` 与 `VocabularyHandwritingAttempt.drawingData` marker `0x22` 原样读回。此为测试构造的静态副本，不是用户真实旧库，也未在 iPad 沙盒执行升级。
- iOS Simulator 列表为空；当前只有已连接 iPad/iPhone。已提醒真机操作前须完整备份，并等待确认；因此本轮未安装/启动 App、未碰设备数据，也未执行 Pencil、手指误触、旋转、分屏、100 题分批闭环或真实旧库升级。审核需在安全备份/副本上补做这些门槛项。
- FSRS 检索范围：`PaperClip`、`PaperClip.xcodeproj`、`Tests`。运行时代码未命中 `FSRS`、`VocabularyMemoryScheduler`、`VocabularyWeightedMastery`、`VocabularyScheduling*` 调度实现/调用；保留 `VocabularyDeck.desiredRetention/fsrsParametersJSON/schedulerVersion`、`VocabularyMemoryState.dueDate/retrievability/lapseCount`、`VocabularyReviewLog.retrievability` 仅为 SwiftData 历史模型兼容身份；测试 fixture / schema 断言仅确认这些旧值可迁移读取。生产配置/设置/学习流程不读写它们做调度。
- AI 联调为固定样例 + mock transport，未调用 live AI。三个审核定稿 prompt 原文由 catalog 字面接入；回归测试与 `Docs/Dictation-AI-Prompts.md` 对照。输入输出字段及调用路径见 `Docs/Dictation-AI-Contract-Handoff.md`。
- 原规格复审发现重复错误证据未要求最新场次判错，且跨场错因仅按相同评论计数；已修正 `VocabularyTestAIReportBuilder` 并追加回归：错/错/对不产生反复出错，最近两场不产生三场反复出错，只有最近三场里最新仍错且至少两场同题、同内容指纹、同本地错因标签判错才生成跨场重复证据；不同词卡的相同通用判语不会合并。复验 `VocabularyTestAIReportBuilderTests` 通过，全量纯 Swift suite 退出码 0；独立 Debug 和 Release Generic iOS Simulator build 均 `BUILD SUCCEEDED`；最终 `git diff --check` 通过。修复已追加为阶段 3 后续提交，复审需读取新 HEAD。
- 最终规格复审确认两项重复错误规则修正通过；未发现本次补丁遗留的实质规格问题。规范复审未发现硬性违规，另记录报告页面仍承载数据组装、AI 请求和缓存写入的模块边界改善建议。

### 阶段 2 验证

- `bash Tests/run-pure-swift-tests.sh`：全量通过，新增批次/识别回归覆盖；Schema V1 fixture 通过，伴随已知 CoreData staged migration recovery 日志。
- Debug Generic iOS Simulator build：通过（Xcode 27.2）；`git diff --check`：通过。
- 本阶段 UI 仅完成静态构建验证；Pencil-only 命中、手指误触、跳题/末题流程尚未在设备实测。

### 阶段 1 验证

- `bash Tests/run-pure-swift-tests.sh`：通过；包括新加 2 + 5 + 3 项针对性测试。V1→V6 临时 fixture 显示已知 CoreData recovery 日志，断言数据保留通过。
- Debug 与 Release Generic iOS Simulator build：通过（Xcode 27.2）。
- `git diff --check`：通过。
- 未进行 Pencil/按钮 UI 手工操作；本机没有可用模拟器。此项仍需连接 iPad，并遵守备份要求。
