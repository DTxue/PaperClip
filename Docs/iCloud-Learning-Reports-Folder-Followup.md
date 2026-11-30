# 目录授权路线：复审后的两项修复

在当前工作区接着修，不重置、不提交、不创建分支。先读根 `AGENTS.md` 以及 [目录授权工单](iCloud-Learning-Reports-Folder-Implementation.md)。本轮只修授权生命周期和补发，不改学习完成边界、报告格式、AI、备份恢复，也不恢复专属 iCloud 容器。

## A. 身份暂不可用时暂停，不销毁授权（P1）

入口：`PaperClip/LearningReportFolderAuthorization.swift` 的 `currentStateLocked`、`authorizationForDelivery`、`scopeForNewActivity`、`commitSelection`、`withCurrentAuthorization`，以及身份变化触发的发布路径。

1. 区分**持久绑定**与**此刻是否允许写入**。已绑定账号 A 时，令牌暂时变成 nil：保留原目标 ID、书签和已知身份，不改绑、不清书签、不发送或确认文件。此期间新完成的学习仍正常提交，报告入原目标队列。
2. A 再次可验证时，继续用原目标自动补发，不弹目录选择器。如果确认变成不同账号 B，旧任务必须失效；原队列保留但不得发往 B。B 获得新目录授权后，新活动才绑定新目标。
3. 「从未取得账号令牌」和「已知 A 暂不可用」不能混为一谈。首次使用仍按系统文件选择器的显式授权和安全范围工作，不要为了这条功能新增专属 iCloud entitlement，也不要仅因无法确认账号就默认把已有队列交给首次出现的不同身份。无可用令牌时不能以账号已验证的口吻报成功；权限撤销或系统通知表明身份发生变化时，废弃在途任务；无法验证原绑定就不要迁移旧队列。覆盖个人开发签名可能长期拿不到令牌的路径，不把它写成永久无法保存的死路。
4. 保留实际文件写入和确认前的权限复核。不能用「不再删除书签」替代暂停投递；旧代次不得趁令牌为空或账号切换时落盘。

**必测**：A→nil→A 保持目标 ID，nil 期间无写入或确认，期间新增活动在 A 恢复后同路径补发；A→nil→B 时 A 的新旧待发项都不进 B；身份在文件协调等待期间变化时不落盘；首次没有令牌但有系统明确授权可写所选目录，撤权后不写。

## B. 不用易变的资源 ID 否决有效书签（P2）

入口：`LearningReportFolderAuthorization.swift` 的 `LearningReportFolderAccess.resolveDirectory`、`selectDirectory` 和 stale bookmark 刷新路径。

1. **恢复既有书签**：系统仍能解析原书签、目录可访问、当前授权满足写入条件时，不要因为持久化的 `fileResourceIdentifier` 与本次值不同而拒绝投递。该标识符不保证跨系统重启稳定。仍须验证目标确为目录、scope 有效、授权代次未变；对 stale 书签仅在能安全确认并刷新原授权时续用，否则暂停并提示重新选择。
2. **用户重新选目录**：仍需明确区分原目录与新目录。优先在同一次操作中同时解析旧书签、访问新旧 URL，并用当次可比的资源身份核对；不要只比较历史缓存的 ID、名字或路径。能证明是原目录才复用原目标和队列；证明不了则分配新目标，不搬运旧队列。变更后的代次仍要使旧任务失效。
3. 不用另一个未验证跨设备/跨 Provider 的资源键硬替换原比较。参考 [Apple：文件资源标识符](https://developer.apple.com/documentation/foundation/urlresourcekey/fileresourceidentifierkey)和 [Apple：iCloud 身份令牌](https://developer.apple.com/documentation/foundation/filemanager/ubiquityidentitytoken)。

**必测**：有效原书签在新进程模拟中解析成功，资源标识改变仍能写原路径；书签无法解析或 scope 被拒绝时不写；同目录重新授权可续发，换目录或不可验证时旧队列不搬迁；更新书签后旧代次不能写入或确认。

## 交付与复审

- 先加失败路径测试，再修实现。运行目录授权与发布协调定向测试、完整 `bash Tests/run-pure-swift-tests.sh`、`git diff --check` 和项目支持的 iOS Simulator Debug 构建。回报命令、结果、完整工作区 diff 和未验证项。
- 真机验证另列：同一目录选择一次后完成报告；离线完成再恢复；杀进程重开；iPad 重启后完成第二份；Mac Finder 能收到文件。测试前提醒先整库备份、只覆盖安装，不在真实数据设备上切账号或做恢复故障实验。

## 可复制给实现 agent

> 在 PaperClip 当前工作区读取 AGENTS.md、Docs/iCloud-Learning-Reports-Folder-Implementation.md 和 Docs/iCloud-Learning-Reports-Folder-Followup.md，只修后续工单 A、B。先写 A→nil→A 补发、A→nil→B 不串发、有效书签但资源 ID 改变仍可写的回归，再修实现。保留首次系统授权、后续自动保存、换目录不重绑旧队列，以及写前授权复核。不要增加专属 iCloud 容器、重置工作区或自行提交。跑工单验证，将完整 diff、测试结果与未验证项交给原审核 agent。
