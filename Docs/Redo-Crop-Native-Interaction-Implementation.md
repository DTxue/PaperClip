# 截图框选原生交互优化实现记录

日期：2026-11-22  
范围：`Docs/Redo-Crop-Native-Interaction-Development.md` 第一阶段（第 5～11 节）；第 14 节后续功能未实施。

## 1. 工作区基线与保护边界

实施前检查了 `AGENTS.md`、`Docs/Redo-Crop-Native-Interaction-Development.md` 及 `git status --short`。工作区已存在其他未提交工作（学习报告、词汇及此前恢复的 Redo 文件与工程登记）。本次未重置、清理或覆盖任何无关改动，也未新增源文件，因此未修改 `PaperClip.xcodeproj/project.pbxproj`。

本次触及文件仅限：

- `PaperClip/RedoCollection/RedoCollectionCropView.swift`
- `PaperClip/RedoCollection/RedoCollectionView.swift`
- `Docs/Redo-Crop-Native-Interaction-Implementation.md`

未修改边界：源 PDF、相册原图、SwiftData Schema 与迁移链、题目保存格式、AI 提示词及 `RedoCollectionVisualView.swift` 的共享滚动隔离依赖。

## 2. 已实现内容（代码层面）

1. **系统导航与工具栏（第 5 节）**
   - `RedoCollectionManualCropEditor` 使用 `NavigationStack`、系统导航栏（左「取消」、标题「框选题目」、右「完成」）与底部系统工具栏（撤销、重做、重置、更多）。
   - 移除强制深色页面 `.preferredColorScheme(.dark)`、常驻三段式模式选择器与底部大号确认按钮；画布保持深色背景，导航与菜单随系统外观。
   - 「更多」菜单收纳：重新框选题目、调整题目（辅助模式下显示）、指定配图区域/调整配图、清除配图、添加遮挡、调整遮挡、删除选中遮挡、清除全部遮挡、裁切预览，以及按 1% 微调题目范围的辅助子菜单。
   - 辅助模式在底部状态栏显示紧凑提示并提供「完成调整」返回题目编辑。

2. **单指/双指手势分流与冲突裁决（第 6 节）**
   - 沿用 UIKit `UIScrollView` 缩放与滚动，移除 `minimumNumberOfTouches = 2` 限制。
   - 在 `gestureRecognizerShouldBegin` 中按当前对象命中结果分流：单指命中当前对象控制点/边缘或内部时由 `overlay.panRecognizer` 处理；未命中或双指时交由 `UIScrollView` 平移/缩放，避免框与图片同时移动。
   - 允许 `overlay.panRecognizer` 与 `scrollView.pinchGestureRecognizer` 同时识别，并在 `scrollViewWillBeginZooming`、overlay `touchesBegan`（多指）及 `didPan` 多触点检测时立即取消并回滚当前未提交编辑。
   - 双击画布（未命中控制点）切换适合屏幕与 2.5 倍局部放大；遮挡模式支持点选最上层遮挡且不产生内容历史。
   - 一次性绘制（重新框选题目、指定配图、添加遮挡）仅通过菜单进入，保留旧对象直至有效新框提交；无效小框、手势取消或场景失活均回滚，不清空旧框。

3. **稳定坐标、控制点与布局变化（第 7 节）**
   - 提取 `RedoCollectionCropGeometry` 统一归一化坐标校验（finite、0…1、最小边长 `0.025`）、配图与题目有效交集、点坐标换算及统一裁切/遮挡输出 `renderCroppedImage`。
   - 绘制带外轮廓的四角与四边中点控制点，线宽与控制点尺寸按 `1 / zoomScale` 缩放以保持屏幕视觉尺度一致；命中检测按屏幕点半径 22pt（44pt 命中区）计算，角点优先于四边线段。
   - 窗口尺寸或方向变化时保持归一化选区不变，按原视口中心与缩放倍数恢复并 clamp 偏移，不重置草稿。

4. **边角放大镜与预览（第 8 节）**
   - 放大镜仅在拖动边/角（`.resize`）时显示，直接裁切原始工作图像（不渲染 overlay），按安全区避让手指位置，空间不足或覆盖手指时隐藏，并合并到异步主队列更新。
   - 预览 sheet 使用系统 `NavigationStack`，标题「裁切预览」，关闭按钮「完成」仅关闭预览；与确认输出共享 `RedoCollectionCropGeometry.renderCroppedImage`。

5. **撤销、重做与键盘快捷键（第 9 节）**
   - 引入值类型 `RedoCollectionCropSession` 管理初始快照、当前快照、最多 50 步的撤销/重做栈与工具状态。
   - 仅在手势有效结束且内容真正变化时提交手势前快照；手势取消、点击未移动、视图缩放/平移不产生历史；重置恢复初始快照并复位视口（内容变化时记录一条历史）。
   - 工具栏撤销/重做/取消按钮绑定 `Command-Z`、`Shift-Command-Z` 与 `.cancelAction`（Escape）。

6. **首次取消保留图片与父页接线（第 10 节）**
   - `RedoCollectionView.setImage(_:)` 将 `selection` 初始化为 `.zero`（待框选），首次打开框选页默认显示 84% 题目框；点击「取消」直接关闭框选页并保留工作图像与临时文件，不调用 `discardSelectedImage()`。
   - 未确认选区时父页显示「请先框选一道题目」与「框选题目」入口，并禁用「开始识别」。
   - 确认回调与 OCR 入口统一使用 `RedoCollectionCropGeometry.isValidQuestion`、`validDiagramIntersection` 和 `renderCroppedImage`。

7. **可访问性（第 11 节）**
   - 画布提供中文 `accessibilityLabel`、百分比 `accessibilityValue`、`accessibilityAdjustableAction`（增减宽度）以及 8 个 `.accessibilityAction`（左/右/上/下移动与增减宽高 1%），均走同一校验与历史路径。
   - 工具栏按钮与菜单提供明确中文标签与提示。

## 3. 静态审阅记录

- 核对 `RedoCollectionEditorScrollIsolationGesture` 保留完整，`RedoCollectionVisualView.swift` 的引用不受影响。
- 核对 `RedoCollectionManualCropEditor` 的初始化参数、`onConfirm` / `onCancel` 回调签名与 `RedoCollectionView.swift` 一致。
- 核对 `RedoCollectionNativeCropCanvasView` 同时遵循 `UIScrollViewDelegate` 与 `UIGestureRecognizerDelegate`，回调与属性访问级别一致，无未定义成员或非 View 修饰符误用。
- 核对 `RedoCollectionCropGeometry` 作为预览、父页缩略图与 OCR 配图交集的统一出口。

## 4. 未解决事项与验证状态

- **验证状态**：遵照用户要求，本次未构建、未运行测试及交互验证；未启动模拟器、未操作真机，也未调用真实 AI。代码实现完成不代表编译或运行验证通过。
- **待人工验收重点**：
  - 首次选图取消后保留图片且「开始识别」禁用，再次进入框选并确认；
  - 单指框内移框/框外移图、边角拖动、单指编辑中加入第二指回滚、双指缩放平移与双击缩放；
  - 无效小框回滚、场景失活手势清理、撤销/重做/重置历史及硬件键盘快捷键；
  - 旋转与 iPad Split View/Stage Manager 视口保持；
  - 边角放大镜避让与清晰度、预览与 OCR 配图交集一致性；
  - VoiceOver 可访问操作、大动态字体与深浅色外观；
  - 几何图阅读页 `RedoCollectionEditorScrollIsolationGesture` 回归。
