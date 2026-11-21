# PaperClip 默写改造执行手册

以 [默写系统改造与 FSRS-6 移除计划书](Vocabulary-Test-Mastery-Plan.md) 为产品规格，以仓库 AGENTS.md 为开发约束。范围包括整个默写模块，以及全 App 的 FSRS-6 移除。每个阶段独立提交，提交前通过对应验收。最终交付实现分支和证据，由原对话审核负责人审核。所有 AI 提示词由审核负责人编写和定稿。

## 0. 建立基线

1. 用 git status、git diff 和 git rev-parse HEAD 记录当前状态。存在错题重做等未提交变更时，从记录的提交开独立 worktree，分支采用 codex/ 前缀。保管原工作区内容。确认实现需要继承的变更及其来源。
2. 运行下方纯 Swift 测试及模拟器构建，记录原有失败。记录当前可用模拟器、数据 Schema 版本和存储路径。准备用于升级验证的旧库副本及其外部笔迹文件。
3. 建立 FSRS-6 调用清单。用 rg 检索 FSRS、VocabularyMemoryScheduler、VocabularyWeightedMastery、dueDate、retrievability、desiredRetention、lapseCount，再沿调用链检查学习、闪卡、默写、首页、全局统计、设置、创建和导入。标记每处需要替换的依赖，以及仅用于旧数据解码的声明。

## 1. 建立数据契约

从 VocabularyStudyModels、VocabularyStudySessionItem、VocabularyTestSessionCommitter、VocabularyTestSessionCommitTransaction、VocabularyTestDraftSnapshotBuilder 及 Persistence/Compatibility 下的历史模型入手。

| 记录 | 必需信息和约束 |
| --- | --- |
| 场次草稿 | 稳定场次 ID、词集 ID、测验类型、开始时间、冻结且随机排列的题目快照、累计活动时长、当前批次及进度。同一词集和测验类型恢复同一未完成场次 |
| 题目快照 | 词卡 ID、本场题号、题面、标准答案、备选答案、判分所需设置或版本 |
| 批次 | 批次 ID、实际题目列表、当前题号、提交状态。提交前可回改，提交后冻结已提交笔迹 |
| 逐题记录 | 场次 ID 与词卡 ID 对应，保存当前笔迹及布局、提交版本、识别状态、识别文本与最终判定；复核更正保留原笔迹及更正依据 |
| 完整测验 | 原场次 ID、冻结题单、逐题最终判定、完成时间、活动用时、批数。每题均有有效判定且原子提交成功才算完成 |
| AI 评估 | 参与评估的完整场次 ID、结果版本、提示词版本和结构化评估。正式判定更正后原评估失效 |

先核对现有模型能否兼容表达这些字段。Codable 扩展使用可选字段或兼容解码，为旧负载建立样本。确需改 Schema 时按项目的版本化迁移方式实现，用旧库副本验证，保留存储身份及原有外部笔迹关联。近期趋势只纳入能证明完整覆盖的场次。累计掌握度的旧数据采用计划书中的可确认对错规则。

**阶段验收**。旧负载可解码，旧库可打开，原有成绩和笔迹可读。空题、识别失败、明确对错在持久化与读取后仍可区分。

## 2. 跑通完整场次和分批续考

主要落点为 VocabularySessionViews、VocabularyTestSetupViews、VocabularyTestSessionData、VocabularyTestPlanning、VocabularyTestAnswerViews、VocabularyTestGradingFlow 及草稿读写链路。

1. 新场次读取合格题库，固定题面、答案和判分依据，打乱一次并立即保存。题库随后编辑时，场次继续使用冻结快照。取消模式、出题方式和调试选项。准备页用卡片呈现全场进度及下一步。
2. 五档题量按整场总题数计算，采用向上取整，封顶为可出题数。新批次从固定随机队列取题。已判定题排除在后续批次外，跳过题放回待补，待复核题留在原提交里。未提交批次恢复原题单和题号。没有可出题但仍有待复核项时进入处理页。
3. 以题目 ID 保存 PencilKit 笔迹和布局。上一题、下一题、检查及提交使用一致的 Apple Pencil 操作。换题前读取活跃画布。后台、退出和发起批阅前保存当前快照。保存失败保留作答且允许重试。处理前后台切换导致的重复回调。
4. 提交本批前显示已写与空题。提交后立即批阅，公布已判定题的结果与答案。识别失败可对原笔迹重试，之后仍在同一场次继续。用场次、批次和提交版本校验异步回调，按题目身份匹配结果。
5. 最后一题获得有效判定后，以稳定场次 ID 原子提交完整历史和最终笔迹。重复点击或失败重试须幂等。草稿清理与正式提交必须保证恢复后不会生成第二场。以持久化成功为结算边界。
6. 用单调时钟记录前台答题和检查区间。暂停、后台、批阅、看结果和订正时停止计时。保存累计时长与活动区间的提交边界，重试不会多加时长。重新进入从上次成功落盘的累计值开始。

**阶段验收**。使用 100 题词集完成多批测试，改批量、跳过、回写、重启和重试后仍是同一场。每题恰好结算一次，完成前正式成绩与掌握度保持原值。按计划验证 1 题、取整和末批封顶。

## 3. 完善整个默写模块

1. 在 VocabularyViews、VocabularyDeckPresentation、VocabularyDeckViews 和 VocabularyCardEditorFormSections 接通清晰的默写入口与题集管理。开始资格由真实题库决定。按英语、语文及其他类型调整字段、搜索和提示文案。
2. 在 VocabularyImportSharedViews、VocabularyDelimitedTextParser、VocabularyPairedLineTextParser 和导入写入链路验证预览与列映射。覆盖引号、逗号、多行原文、空值和错位数据，显示源行与跳过原因，保留已支持的旧格式和重复导入策略。
3. 在 VocabularyTestAnsweringContentView、VocabularyHandwritingSupport 和 VocabularyBatchGradingRunner 修正长题画布及逐题布局匹配。旋转或分屏后逐字识别仍使用书写时的对应坐标。保留 PencilKit 和系统工具栏，手指误触画布或关键操作不影响作答。
4. 在 VocabularyGradingPolicy 及识别桥接中区分空题、识别失败、答错和答对。修复汉字与标点互换误免扣分，接入适用题型的备选答案。按真实识别设置显示本地或云端提示。其他题型用适用的识别策略，不支持的内容保留笔迹供确认。
5. 在 VocabularyTestResultViews、VocabularyTestQuestionResultViews 和 VocabularyStudySessionDetailViews 接通批阅、历史、原题笔迹和重练。订正另存，成人复核在原题更正。检查 iPad 大字号、VoiceOver、横竖屏、分屏和工具栏遮挡。独立听写按计划列为后续增量。
6. 从正式测验入口移除「调试」。保留诊断时仅接入独立 Debug 入口和临时数据，Release 验证无入口。

**阶段验收**。英语、语文和其他默写集分别演示创建或导入、开始、续考、批阅、查看历史和订正。覆盖长诗、多行原文、识别失败和 Apple Pencil 误触分流。

## 4. 切换掌握度并在全 App 移除 FSRS-6

1. 从正式逐题历史按词集、词卡和测验类型聚合累计对错与连续答对。用完成时间及场次 ID 稳定排序。未测、待巩固、已掌握按计划规则计算，支持复核后重新计算。旧明确判定按兼容口径纳入，无法核实的跳过累计。
2. 将词卡详情、词集摘要、首页和全局统计切换到新口径。「学习」按待巩固、未测取题，同组沿用词集顺序。保留主动重练与闪卡，检查它们现有历史记录与新掌握度的边界。
3. 按阶段 0 的清单逐处切断 FSRS-6 生产读写、设置和调用，清理已无用途的生产实现、配置及专测被删除算法的测试。把旧持久化字段限制在兼容用途。使用 Debug 和 Release 构建确认生产目标及工程诊断均无算法依赖。

**阶段验收**。从测验到学习再到全局统计逐个走通。正确累计与连续状态符合用例，调试、订正和草稿均无正式计数。提交最终调用清单并注明每处保留声明的兼容用途。

## 5. 接通报告和 AI 评估

1. 从已保存正式结果计算总题数、对错数、正确率、错误率、批数和实际做题时间。离线可看。用稳定词卡 ID 及可比性条件对齐同词集、同类型最近三次完整测验。按计划生成错转对、对转错、稳定答对、同题反复错和同类错误复现的本地证据。
2. 建立 AI 输入输出契约。输入含有来源场次、可比题数量、各场统计、错误类型及对应题号等证据。输出含本场表现、趋势、重复错误和下一次建议，每项带可验证的证据引用。原笔迹留在设备，按计划处理可能上传的文本。
3. 执行模型用固定样本及模拟响应完成接口、解析、证据引用校验、缓存、重试和错误展示。向审核负责人交付每个调用点的路径、输入输出结构和典型样例，含笔迹识别等受影响的调用。提示词定稿后按原文接入，并重跑样例。评估超时或结果非法时，本地报告和累计仍可用。

**阶段验收**。覆盖只有一场、两场、三场，未完成场次排除，题目修改后可比范围变化，单场跨题重复错误与跨场复现。核对 AI 报告引用的数据、题号及提示词版本。

## 6. 验证与交付

在执行 worktree 中运行。模拟器实测时将 generic destination 替换为实际设备 ID。

~~~sh
bash Tests/run-pure-swift-tests.sh
xcodebuild -showdestinations -project PaperClip.xcodeproj -scheme PaperClip
xcodebuild -project PaperClip.xcodeproj -scheme PaperClip -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/paperclip-dictation-debug build
xcodebuild -project PaperClip.xcodeproj -scheme PaperClip -configuration Release -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/paperclip-dictation-release build
git diff --check
~~~

持久化测试使用 in-memory SwiftData 覆盖失败回滚和重复提交。旧库升级在副本上验证，记录旧历史、笔迹可读及升级后的新场次可写。真机验证遵守 AGENTS.md 的备份和卸载限制。Apple Pencil 与误触须在支持的设备上验证，记录设备和系统版本。

最终交付基线 SHA、实现 SHA 或 PR、阶段提交、测试及构建结果、旧库验证、iPad 实测记录、FSRS-6 全仓调用清单、AI 接口样例和剩余待验证项。附至少一份分批完整测验记录，能核对批次、笔迹、整场成绩、累计次数与报告用时。审核阻挡项为笔迹丢失、漏题或重复结算、历史读写破坏、生产路径仍依赖 FSRS-6，以及 AI 结论无法回查证据。
