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
| 1. 保存进度成功后才退出；损坏草稿不可覆盖；撤销保持题目身份；原子、幂等正式提交 | `待提交` | `VocabularyPersistenceTests` in-memory SwiftData 回归验证：损坏草稿 ID/payload/笔迹字节保持不变，新场次新增独立草稿，同场保存更新同一条记录；`VocabularyTestExitSaveFlowTests` 保存失败不退出/不暂停路径、保存成功退出路径；`VocabularyAnswerAdvanceUndoTests` 题目 ID 匹配、笔迹与布局成对 pop、身份冲突无变更；`VocabularyTestSessionCommitBoundaryTests` 插入/草稿清理一次保存、重复提交跳过再次写入、fetch 失败不变更、save 失败回滚后重试、空提交保留草稿。Debug Generic iOS Simulator build 通过。 | 完成 |
| 2. Pencil 操作一致；空题检查/回填；答案公布边界；批阅重试及跨批队列 | `待提交` | `VocabularyAnswerAdvanceUndoTests` 4 项覆盖检查批次按钮状态、按稳定题目 ID 保存/改写题目笔迹及画布布局、错位拒绝不变更；`VocabularyTestGradingRetryPolicyTests` 5 项覆盖只重试仍待识别题、保留已确认判定、人工复核题不再 AI 重试、重试合并和参考答案隐藏边界；`VocabularyTestSessionContractTests` 6 项覆盖待复核题留在原批次并从可选新批中排除。Debug Generic iOS Simulator build 通过。 | 完成，UI Pencil/手指实测待设备 |
| 3. 可证完整场次、活动时长/批数、可比趋势/错误证据、历史笔迹订正、提示词及报告 UI | 待实现 | 待补 | 未开始 |
| 4. 全套回归、FSRS 清单、旧库/外部笔迹与 iPad 实测 | 待实现 | 待补 | 未开始 |

## 阶段结果

本节随各阶段提交逐项追加验证命令、退出码、覆盖范围和无法实测的原因。真实设备数据验证必须说明使用的备份副本、设备型号与系统版本；不得把 fixture 结果表述为真实旧库/外部笔迹验证。

### 阶段 2 验证

- `bash Tests/run-pure-swift-tests.sh`：全量通过，新增批次/识别回归覆盖；Schema V1 fixture 通过，伴随已知 CoreData staged migration recovery 日志。
- Debug Generic iOS Simulator build：通过（Xcode 27.2）；`git diff --check`：通过。
- 本阶段 UI 仅完成静态构建验证；Pencil-only 命中、手指误触、跳题/末题流程尚未在设备实测。

### 阶段 1 验证

- `bash Tests/run-pure-swift-tests.sh`：通过；包括新加 2 + 5 + 3 项针对性测试。V1→V6 临时 fixture 显示已知 CoreData recovery 日志，断言数据保留通过。
- Debug 与 Release Generic iOS Simulator build：通过（Xcode 27.2）。
- `git diff --check`：通过。
- 未进行 Pencil/按钮 UI 手工操作；本机没有可用模拟器。此项仍需连接 iPad，并遵守备份要求。
