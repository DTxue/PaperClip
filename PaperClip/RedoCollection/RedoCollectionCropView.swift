// Adapted from the local Redo project collection workflow.
import SwiftUI
import UIKit

enum RedoCollectionCropGeometry {
    static let defaultQuestionRect = CGRect(x: 0.08, y: 0.08, width: 0.84, height: 0.84)
    static let minimumNormalizedSide: CGFloat = 0.025

    static func isFiniteNormalized(_ rect: CGRect) -> Bool {
        [rect.minX, rect.minY, rect.width, rect.height].allSatisfy(\.isFinite) &&
        !rect.isNull && !rect.isEmpty &&
        rect.minX >= 0 && rect.minY >= 0 && rect.maxX <= 1 && rect.maxY <= 1
    }

    static func isValidQuestion(_ rect: CGRect) -> Bool {
        isFiniteNormalized(rect) &&
        rect.width >= minimumNormalizedSide &&
        rect.height >= minimumNormalizedSide
    }

    static func validDiagramIntersection(diagram: CGRect, question: CGRect) -> CGRect? {
        guard isFiniteNormalized(diagram), isFiniteNormalized(question) else { return nil }
        let intersection = diagram.standardized.intersection(question.standardized)
        guard !intersection.isNull, !intersection.isEmpty,
              intersection.width > 0.002, intersection.height > 0.002 else { return nil }
        return intersection
    }

    static func normalizedForOutput(question: CGRect, diagram: CGRect, masks: [CGRect]) -> (question: CGRect, diagram: CGRect, masks: [CGRect]) {
        let normalizedQuestion = question.standardized
        let normalizedDiagram = isFiniteNormalized(diagram) ? diagram.standardized : .zero
        let normalizedMasks = masks.filter(isFiniteNormalized).map(\.standardized)
        return (normalizedQuestion, normalizedDiagram, normalizedMasks)
    }

    static func imagePointRect(from normalized: CGRect, imageSize: CGSize) -> CGRect {
        CGRect(
            x: normalized.minX * imageSize.width,
            y: normalized.minY * imageSize.height,
            width: normalized.width * imageSize.width,
            height: normalized.height * imageSize.height
        )
    }

    static func renderCroppedImage(from image: UIImage, rect: CGRect, masks: [CGRect]) -> UIImage? {
        guard isFiniteNormalized(rect) else { return nil }
        let intersectingMasks = masks
            .filter { isFiniteNormalized($0) && $0.intersects(rect) }
            .map { imagePointRect(from: $0, imageSize: image.size) }
        let masked = RedoCollectionLocalFiles.masking(image, rects: intersectingMasks)
        let cropRect = imagePointRect(from: rect, imageSize: image.size)
        return RedoCollectionLocalFiles.crop(masked, rect: cropRect)
    }
}

private enum RedoCollectionCropEditingMode: String {
    case question, diagram, mask
}

private enum RedoCollectionCropDrawingTool: Equatable {
    case question, diagram, mask
}

private struct RedoCollectionCropSnapshot: Equatable {
    var question: CGRect
    var diagram: CGRect
    var masks: [CGRect]
}

private struct RedoCollectionCropSession {
    static let maxHistoryCount = 50

    var initial: RedoCollectionCropSnapshot
    var current: RedoCollectionCropSnapshot
    var undoStack: [RedoCollectionCropSnapshot] = []
    var redoStack: [RedoCollectionCropSnapshot] = []
    var mode: RedoCollectionCropEditingMode = .question
    var drawingTool: RedoCollectionCropDrawingTool?
    var selectedMask: Int?
    var hasUserEdited = false

    init(initialSelection: CGRect, initialDiagram: CGRect, initialMasks: [CGRect]) {
        let resolvedQuestion = initialSelection.isEmpty ? RedoCollectionCropGeometry.defaultQuestionRect : initialSelection
        let snapshot = RedoCollectionCropSnapshot(question: resolvedQuestion, diagram: initialDiagram, masks: initialMasks)
        self.initial = snapshot
        self.current = snapshot
    }

    mutating func commit(from before: RedoCollectionCropSnapshot) {
        guard before != current else { return }
        undoStack.append(before)
        if undoStack.count > Self.maxHistoryCount {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
        hasUserEdited = true
    }

    mutating func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        redoStack.append(current)
        apply(previous)
        return true
    }

    mutating func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        undoStack.append(current)
        if undoStack.count > Self.maxHistoryCount {
            undoStack.removeFirst()
        }
        apply(next)
        return true
    }

    mutating func reset() {
        let before = current
        if before != initial {
            undoStack.append(before)
            if undoStack.count > Self.maxHistoryCount {
                undoStack.removeFirst()
            }
            redoStack.removeAll()
            apply(initial)
        } else {
            drawingTool = nil
            mode = .question
            selectedMask = nil
        }
    }

    private mutating func apply(_ snapshot: RedoCollectionCropSnapshot) {
        current = snapshot
        if let index = selectedMask, !current.masks.indices.contains(index) {
            selectedMask = nil
        }
        drawingTool = nil
    }
}

struct RedoCollectionManualCropEditor: View {
    let image: UIImage
    let initialSelection: CGRect
    let initialDiagram: CGRect
    let initialMasks: [CGRect]
    let offersDiagramMode: Bool
    let onConfirm: (CGRect, CGRect, [CGRect]) -> Void
    let onCancel: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @State private var session: RedoCollectionCropSession
    @State private var includesDiagram: Bool
    @State private var preview = false
    @State private var previewError = false
    @State private var viewportResetToken = UUID()

    init(
        image: UIImage,
        initialSelection: CGRect,
        initialDiagram: CGRect,
        initialMasks: [CGRect],
        offersDiagramMode: Bool = false,
        onConfirm: @escaping (CGRect, CGRect, [CGRect]) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.image = image
        self.initialSelection = initialSelection
        self.initialDiagram = initialDiagram
        self.initialMasks = initialMasks
        self.offersDiagramMode = offersDiagramMode
        _includesDiagram = State(initialValue: offersDiagramMode && !initialDiagram.isEmpty)
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        _session = State(initialValue: RedoCollectionCropSession(
            initialSelection: initialSelection,
            initialDiagram: initialDiagram,
            initialMasks: initialMasks
        ))
    }

    private var questionIsValid: Bool {
        RedoCollectionCropGeometry.isValidQuestion(session.current.question)
    }

    private var selectedDiagram: CGRect? {
        let diagram = session.current.diagram
        return includesDiagram && RedoCollectionCropGeometry.isValidQuestion(diagram) ? diagram : nil
    }

    private var hasInvalidDiagram: Bool {
        includesDiagram && selectedDiagram == nil
    }

    private var canConfirm: Bool {
        questionIsValid && !hasInvalidDiagram
    }

    private var isAuxiliaryMode: Bool {
        session.drawingTool != nil || session.mode != .question
    }

    private var statusMessage: String {
        if !questionIsValid { return "请扩大题目范围" }
        if hasInvalidDiagram { return "请框选题图后再完成" }
        if let tool = session.drawingTool {
            switch tool {
            case .question: return "在图片上拖动，框选一道题目"
            case .diagram: return "拖动框选题图"
            case .mask: return "框选不需要识别的内容"
            }
        }
        switch session.mode {
        case .question:
            return session.hasUserEdited ? "正在调整题目范围" : "拖动边角调整范围，双指缩放图片"
        case .diagram:
            return "拖动框选配图"
        case .mask:
            return session.selectedMask.map { "已选中第 \($0 + 1) 个遮挡" } ?? "点选遮挡后可调整"
        }
    }

    private var statusIsWarning: Bool {
        !questionIsValid || hasInvalidDiagram
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                if offersDiagramMode {
                    Picker("题图", selection: $includesDiagram) {
                        Text("无图").tag(false)
                        Text("有图").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)
                    .onChange(of: includesDiagram) { _, enabled in
                        if enabled { enterDrawing(.diagram) }
                        else { clearDiagram(); setMode(.question) }
                    }
                }
                cropCanvas
                statusBar
            }
            .navigationTitle("框选题目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .alert("无法生成预览", isPresented: $previewError) {
                Button("返回编辑", role: .cancel) {}
            } message: {
                Text("无法生成预览，当前选区已保留")
            }
            .sheet(isPresented: $preview) {
                previewSheet
            }
            .onChange(of: scenePhase) { _, phase in
                if phase != .active {
                    cancelActiveGesture()
                }
            }
        }
        .interactiveDismissDisabled()
    }

    private var questionBinding: Binding<CGRect> {
        Binding(get: { session.current.question }, set: { session.current.question = $0 })
    }
    private var diagramBinding: Binding<CGRect> {
        Binding(get: { includesDiagram ? session.current.diagram : .zero }, set: { session.current.diagram = $0 })
    }
    private var masksBinding: Binding<[CGRect]> {
        Binding(get: { session.current.masks }, set: { session.current.masks = $0 })
    }
    private var drawingToolBinding: Binding<RedoCollectionCropDrawingTool?> {
        Binding(get: { session.drawingTool }, set: { session.drawingTool = $0 })
    }
    private var selectedMaskBinding: Binding<Int?> {
        Binding(get: { session.selectedMask }, set: { session.selectedMask = $0 })
    }

    private var cropCanvas: some View {
        cropCanvasBase
            .accessibilityAction(named: "向左移动题目框") { adjustSelection(.left) }
            .accessibilityAction(named: "向右移动题目框") { adjustSelection(.right) }
            .accessibilityAction(named: "向上移动题目框") { adjustSelection(.up) }
            .accessibilityAction(named: "向下移动题目框") { adjustSelection(.down) }
            .accessibilityAction(named: "增加题目框宽度") { adjustSelection(.increaseWidth) }
            .accessibilityAction(named: "减少题目框宽度") { adjustSelection(.decreaseWidth) }
            .accessibilityAction(named: "增加题目框高度") { adjustSelection(.increaseHeight) }
            .accessibilityAction(named: "减少题目框高度") { adjustSelection(.decreaseHeight) }
    }

    private var cropCanvasBase: some View {
        RedoCollectionNativeCropSelector(
            image: image,
            selection: questionBinding,
            secondarySelection: diagramBinding,
            masks: masksBinding,
            mode: session.mode,
            drawingTool: drawingToolBinding,
            selectedMask: selectedMaskBinding,
            viewportResetToken: viewportResetToken,
            onEditCommitted: { before in
                session.commit(from: before)
            }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("题目图片框选画布")
        .accessibilityValue(selectionAccessibilityValue)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: adjustSelection(.increaseWidth)
            case .decrement: adjustSelection(.decreaseWidth)
            @unknown default: break
            }
        }
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            Text(statusMessage)
                .font(.footnote)
                .foregroundStyle(statusIsWarning ? Color.orange : Color.secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isAuxiliaryMode {
                Button("完成调整") {
                    setMode(.question)
                }
                .font(.footnote.weight(.medium))
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("取消") {
                cancelActiveGesture()
                onCancel()
            }
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("取消")
            .accessibilityHint("放弃本次框选修改并返回")
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("完成", action: confirm)
                .disabled(!canConfirm)
                .accessibilityLabel("完成")
                .accessibilityHint(confirmAccessibilityHint)
        }
        ToolbarItemGroup(placement: .bottomBar) {
            Button(action: undo) {
                Label("撤销", systemImage: "arrow.uturn.backward")
            }
            .disabled(session.undoStack.isEmpty)
            .keyboardShortcut("z", modifiers: .command)
            .accessibilityLabel("撤销")

            Button(action: redo) {
                Label("重做", systemImage: "arrow.uturn.forward")
            }
            .disabled(session.redoStack.isEmpty)
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .accessibilityLabel("重做")

            Button(action: reset) {
                Label("重置", systemImage: "arrow.counterclockwise")
            }
            .accessibilityLabel("重置")

            Spacer(minLength: 0)

            if offersDiagramMode {
                Button("框选题干", systemImage: "crop") { enterDrawing(.question) }
                if includesDiagram {
                    Button("框选题图", systemImage: "photo") { enterDrawing(.diagram) }
                }
            }
            moreToolsMenu
        }
    }

    private var confirmAccessibilityHint: String {
        if !questionIsValid { return "请扩大题目范围" }
        if hasInvalidDiagram { return "请框选题图后再完成" }
        return "确认框选并返回识别选项"
    }

    private var moreToolsMenu: some View {
        Menu {
            questionMenuItems
            Divider()
            maskMenuItems
            Divider()
            Button("裁切预览", systemImage: "eye") { makePreview() }
                .disabled(!canConfirm)
            fineAdjustMenu
        } label: {
            Label("更多", systemImage: "ellipsis.circle")
        }
        .accessibilityLabel("更多框选工具")
    }

    @ViewBuilder
    private var questionMenuItems: some View {
        Button("重新框选题目", systemImage: "crop") { enterDrawing(.question) }
        if isAuxiliaryMode {
            Button("调整题目", systemImage: "rectangle.dashed") { setMode(.question) }
        }
    }

    @ViewBuilder
    private var maskMenuItems: some View {
        Button("添加遮挡", systemImage: "rectangle.fill") { enterDrawing(.mask) }
        Button("调整遮挡", systemImage: "square.stack.3d.up") { setMode(.mask) }
            .disabled(session.current.masks.isEmpty)
        Button("删除选中遮挡", systemImage: "trash") { removeSelectedMask() }
            .disabled(session.selectedMask == nil)
        Button("清除全部遮挡", systemImage: "trash.slash") { clearMasks() }
            .disabled(session.current.masks.isEmpty)
    }

    private var fineAdjustMenu: some View {
        Menu("微调题目范围") {
            Button("向左移动 1%", systemImage: "arrow.left") { adjustSelection(.left) }
            Button("向右移动 1%", systemImage: "arrow.right") { adjustSelection(.right) }
            Button("向上移动 1%", systemImage: "arrow.up") { adjustSelection(.up) }
            Button("向下移动 1%", systemImage: "arrow.down") { adjustSelection(.down) }
            Divider()
            Button("增加宽度 1%", systemImage: "arrow.left.and.right") { adjustSelection(.increaseWidth) }
            Button("减少宽度 1%", systemImage: "arrow.left.and.right") { adjustSelection(.decreaseWidth) }
            Button("增加高度 1%", systemImage: "arrow.up.and.down") { adjustSelection(.increaseHeight) }
            Button("减少高度 1%", systemImage: "arrow.up.and.down") { adjustSelection(.decreaseHeight) }
        }
    }

    private var previewSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    cropPreview(session.current.question, title: "题干", masks: session.current.masks + (selectedDiagram.map { [$0] } ?? []))
                    if let intersection = selectedDiagram {
                        cropPreview(intersection, title: "配图", masks: [])
                    }
                }
                .padding()
            }
            .navigationTitle("裁切预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { preview = false }
                }
            }
        }
    }

    private var selectionAccessibilityValue: String {
        let rect = session.current.question
        return "左 \(Int(rect.minX * 100))%，上 \(Int(rect.minY * 100))%，宽 \(Int(rect.width * 100))%，高 \(Int(rect.height * 100))%"
    }

    private func confirm() {
        guard canConfirm else { return }
        cancelActiveGesture()
        let output = RedoCollectionCropGeometry.normalizedForOutput(
            question: session.current.question,
            diagram: includesDiagram ? session.current.diagram : .zero,
            masks: session.current.masks
        )
        onConfirm(output.question, output.diagram, output.masks)
    }

    private func undo() {
        cancelActiveGesture()
        _ = session.undo()
    }

    private func redo() {
        cancelActiveGesture()
        _ = session.redo()
    }

    private func reset() {
        cancelActiveGesture()
        session.reset()
        viewportResetToken = UUID()
    }

    private func setMode(_ newMode: RedoCollectionCropEditingMode) {
        cancelActiveGesture()
        session.drawingTool = nil
        if newMode != session.mode {
            session.selectedMask = nil
        }
        session.mode = newMode
    }

    private func enterDrawing(_ tool: RedoCollectionCropDrawingTool) {
        cancelActiveGesture()
        switch tool {
        case .question: session.mode = .question
        case .diagram: session.mode = .diagram
        case .mask: session.mode = .mask
        }
        session.selectedMask = nil
        session.drawingTool = tool
    }

    private func cancelActiveGesture() {
        NotificationCenter.default.post(name: .redoCropCancelActiveGesture, object: nil)
    }

    private func clearDiagram() {
        guard !session.current.diagram.isEmpty else { return }
        cancelActiveGesture()
        let before = session.current
        session.current.diagram = .zero
        session.commit(from: before)
        setMode(.question)
    }

    private func removeSelectedMask() {
        guard let index = session.selectedMask, session.current.masks.indices.contains(index) else { return }
        cancelActiveGesture()
        let before = session.current
        session.current.masks.remove(at: index)
        session.selectedMask = nil
        session.commit(from: before)
    }

    private func clearMasks() {
        guard !session.current.masks.isEmpty else { return }
        cancelActiveGesture()
        let before = session.current
        session.current.masks = []
        session.selectedMask = nil
        session.commit(from: before)
    }

    private enum SelectionAdjustment {
        case left, right, up, down, increaseWidth, decreaseWidth, increaseHeight, decreaseHeight
    }

    private func adjustSelection(_ direction: SelectionAdjustment) {
        guard RedoCollectionCropGeometry.isFiniteNormalized(session.current.question) else { return }
        cancelActiveGesture()
        let before = session.current
        let amount: CGFloat = 0.01
        let minSide = RedoCollectionCropGeometry.minimumNormalizedSide
        var rect = session.current.question
        switch direction {
        case .left: rect.origin.x = max(0, rect.minX - amount)
        case .right: rect.origin.x = min(1 - rect.width, rect.minX + amount)
        case .up: rect.origin.y = max(0, rect.minY - amount)
        case .down: rect.origin.y = min(1 - rect.height, rect.minY + amount)
        case .increaseWidth: rect.size.width = min(1 - rect.minX, rect.width + amount)
        case .decreaseWidth: rect.size.width = max(minSide, rect.width - amount)
        case .increaseHeight: rect.size.height = min(1 - rect.minY, rect.height + amount)
        case .decreaseHeight: rect.size.height = max(minSide, rect.height - amount)
        }
        session.current.question = rect
        session.commit(from: before)
    }

    private func makePreview() {
        guard canConfirm else { return }
        guard RedoCollectionCropGeometry.renderCroppedImage(from: image, rect: session.current.question, masks: session.current.masks) != nil else {
            previewError = true
            return
        }
        if let intersection = selectedDiagram,
           RedoCollectionCropGeometry.renderCroppedImage(from: image, rect: intersection, masks: []) == nil {
            previewError = true
            return
        }
        preview = true
    }

    @ViewBuilder
    private func cropPreview(_ rect: CGRect, title: String, masks: [CGRect]) -> some View {
        if let cropped = RedoCollectionCropGeometry.renderCroppedImage(from: image, rect: rect, masks: masks) {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline)
                Image(uiImage: cropped).resizable().scaledToFit()
            }
        }
    }
}

// Shared with the geometry reader (RedoCollectionVisualView.swift). Keep intact.
final class RedoCollectionEditorScrollIsolationGesture: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private struct PausedPan { weak var recognizer: UIPanGestureRecognizer? }
    private var pausedPans: [PausedPan] = []
    private var activeTouches = Set<UITouch>()
    init() {
        super.init(target: nil, action: nil)
        delegate = self
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        activeTouches.formUnion(touches)
        if state == .possible {
            var ancestor = view?.superview
            while let current = ancestor {
                if let scroll = current as? UIScrollView, scroll.panGestureRecognizer.isEnabled {
                    pausedPans.append(PausedPan(recognizer: scroll.panGestureRecognizer))
                    scroll.panGestureRecognizer.isEnabled = false
                }
                ancestor = current.superview
            }
            state = .began
        }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) { state = .changed }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        activeTouches.subtract(touches)
        if activeTouches.isEmpty { restoreScrolling(); state = .ended }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { restoreScrolling(); state = .cancelled }
    override func reset() { restoreScrolling(); super.reset() }
    func restoreScrolling() {
        for pan in pausedPans { pan.recognizer?.isEnabled = true }
        pausedPans.removeAll(); activeTouches.removeAll()
    }
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool { true }
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

private extension Notification.Name {
    static let redoCropCancelActiveGesture = Notification.Name("RedoCollectionCropCancelActiveGesture")
}

private struct RedoCollectionNativeCropSelector: UIViewRepresentable {
    let image: UIImage
    @Binding var selection: CGRect
    @Binding var secondarySelection: CGRect
    @Binding var masks: [CGRect]
    let mode: RedoCollectionCropEditingMode
    @Binding var drawingTool: RedoCollectionCropDrawingTool?
    @Binding var selectedMask: Int?
    let viewportResetToken: UUID
    let onEditCommitted: (RedoCollectionCropSnapshot) -> Void

    func makeUIView(context: Context) -> RedoCollectionNativeCropCanvasView {
        let view = RedoCollectionNativeCropCanvasView()
        view.image = image
        view.lastViewportResetToken = viewportResetToken
        wireCallbacks(on: view)
        view.apply(
            question: selection,
            diagram: secondarySelection,
            masks: masks,
            mode: mode,
            drawingTool: drawingTool,
            selectedMask: selectedMask
        )
        return view
    }

    func updateUIView(_ view: RedoCollectionNativeCropCanvasView, context: Context) {
        if view.image !== image {
            view.image = image
            view.requestViewportReset()
        } else if view.lastViewportResetToken != viewportResetToken {
            view.lastViewportResetToken = viewportResetToken
            view.requestViewportReset()
        }
        wireCallbacks(on: view)
        view.apply(
            question: selection,
            diagram: secondarySelection,
            masks: masks,
            mode: mode,
            drawingTool: drawingTool,
            selectedMask: selectedMask
        )
    }

    private func wireCallbacks(on view: RedoCollectionNativeCropCanvasView) {
        view.setCallbacks(
            onQuestion: { selection = $0 },
            onDiagram: { secondarySelection = $0 },
            onMasks: { masks = $0 },
            onSelectedMask: { selectedMask = $0 },
            onDrawingTool: { drawingTool = $0 },
            onEditCommitted: onEditCommitted
        )
    }
}

private final class RedoCollectionCropScrollView: UIScrollView {
    var shouldAllowSingleFingerPan: ((UIPanGestureRecognizer) -> Bool)?

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === panGestureRecognizer {
            if panGestureRecognizer.numberOfTouches <= 1,
               let shouldAllowSingleFingerPan,
               !shouldAllowSingleFingerPan(panGestureRecognizer) {
                return false
            }
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }
}

private final class RedoCollectionNativeCropCanvasView: UIView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private let scrollView = RedoCollectionCropScrollView()
    private let imageView = UIImageView()
    private let overlay = RedoCollectionCropSelectionOverlay()
    private let loupe = UIImageView()
    private let doubleTap = UITapGestureRecognizer()

    private var loupeUpdateScheduled = false
    private var pendingLoupePoint: CGPoint?
    private var resetViewport = false
    private var didLayoutImage = false
    private var lastCanvasSize = CGSize.zero

    var lastViewportResetToken = UUID()
    var suppressNextUpdates = false
    var image: UIImage? {
        didSet {
            imageView.image = image
            setNeedsLayout()
        }
    }

    private var question = CGRect.zero
    private var diagram = CGRect.zero
    private var masks: [CGRect] = []
    private var mode: RedoCollectionCropEditingMode = .question
    private var drawingTool: RedoCollectionCropDrawingTool?
    private var selectedMask: Int?

    init() {
        super.init(frame: .zero)
        backgroundColor = .black

        scrollView.delegate = self
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 5
        scrollView.bouncesZoom = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.backgroundColor = .black
        scrollView.panGestureRecognizer.minimumNumberOfTouches = 1
        scrollView.shouldAllowSingleFingerPan = { [weak self] recognizer in
            guard let self else { return true }
            return self.overlay.interaction(at: recognizer.location(in: self.overlay)) == nil
        }

        doubleTap.addTarget(self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = self
        scrollView.addGestureRecognizer(doubleTap)

        imageView.isUserInteractionEnabled = true
        addSubview(scrollView)
        scrollView.addSubview(imageView)
        imageView.addSubview(overlay)

        overlay.canvas = self
        overlay.panRecognizer.delegate = self
        overlay.onLoupe = { [weak self] point, visible in
            self?.updateLoupe(at: point, visible: visible)
        }

        loupe.layer.borderWidth = 2
        loupe.layer.borderColor = UIColor.white.cgColor
        loupe.layer.cornerRadius = 12
        loupe.clipsToBounds = true
        loupe.isHidden = true
        loupe.isUserInteractionEnabled = false
        addSubview(loupe)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(cancelActiveGesture),
            name: .redoCropCancelActiveGesture,
            object: nil
        )
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { NotificationCenter.default.removeObserver(self) }

    var currentZoomScale: CGFloat {
        max(scrollView.zoomScale, 1)
    }

    func requestViewportReset() {
        resetViewport = true
        setNeedsLayout()
    }

    func setCallbacks(
        onQuestion: @escaping (CGRect) -> Void,
        onDiagram: @escaping (CGRect) -> Void,
        onMasks: @escaping ([CGRect]) -> Void,
        onSelectedMask: @escaping (Int?) -> Void,
        onDrawingTool: @escaping (RedoCollectionCropDrawingTool?) -> Void,
        onEditCommitted: @escaping (RedoCollectionCropSnapshot) -> Void
    ) {
        overlay.onQuestion = onQuestion
        overlay.onDiagram = onDiagram
        overlay.onMasks = onMasks
        overlay.onSelectedMask = onSelectedMask
        overlay.onDrawingTool = onDrawingTool
        overlay.onEditCommitted = onEditCommitted
    }

    func apply(
        question: CGRect,
        diagram: CGRect,
        masks: [CGRect],
        mode: RedoCollectionCropEditingMode,
        drawingTool: RedoCollectionCropDrawingTool?,
        selectedMask: Int?
    ) {
        if suppressNextUpdates,
           self.question == question,
           self.diagram == diagram,
           self.masks == masks,
           self.mode == mode,
           self.drawingTool == drawingTool,
           self.selectedMask == selectedMask {
            suppressNextUpdates = false
            return
        }
        if self.mode != mode || self.drawingTool != drawingTool {
            overlay.cancelActiveInteraction()
            overlay.hideLoupe()
        }
        self.question = question
        self.diagram = diagram
        self.masks = masks
        self.mode = mode
        self.drawingTool = drawingTool
        self.selectedMask = selectedMask
        overlay.apply(
            question: question,
            diagram: diagram,
            masks: masks,
            mode: mode,
            drawingTool: drawingTool,
            selectedMask: selectedMask
        )
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        guard let image, bounds.width > 0, bounds.height > 0,
              image.size.width > 0, image.size.height > 0 else { return }

        let fitScale = min(bounds.width / image.size.width, bounds.height / image.size.height)
        let newSize = CGSize(width: image.size.width * fitScale, height: image.size.height * fitScale)

        if imageView.bounds.size != newSize || resetViewport {
            overlay.cancelActiveInteraction()
            let oldCenter = scrollView.convert(CGPoint(x: scrollView.bounds.midX, y: scrollView.bounds.midY), to: imageView)
            let oldNormalizedCenter = (imageView.bounds.width > 0 && imageView.bounds.height > 0 && !resetViewport && didLayoutImage)
                ? CGPoint(x: oldCenter.x / imageView.bounds.width, y: oldCenter.y / imageView.bounds.height)
                : CGPoint(x: 0.5, y: 0.5)
            let oldZoom = scrollView.zoomScale

            scrollView.setZoomScale(1, animated: false)
            imageView.frame = CGRect(origin: .zero, size: newSize)
            overlay.frame = imageView.bounds
            scrollView.contentSize = newSize

            let targetZoom = (resetViewport || !didLayoutImage)
                ? 1
                : min(max(oldZoom, scrollView.minimumZoomScale), scrollView.maximumZoomScale)
            scrollView.setZoomScale(targetZoom, animated: false)
            updateInsets()

            if resetViewport || !didLayoutImage {
                centerImage()
            } else {
                let focus = CGPoint(x: oldNormalizedCenter.x * newSize.width, y: oldNormalizedCenter.y * newSize.height)
                scrollView.contentOffset = CGPoint(
                    x: focus.x * scrollView.zoomScale - scrollView.bounds.midX,
                    y: focus.y * scrollView.zoomScale - scrollView.bounds.midY
                )
                clampOffset()
            }
            didLayoutImage = true
            resetViewport = false
            lastCanvasSize = bounds.size
            overlay.setNeedsDisplay()
        } else if lastCanvasSize != bounds.size {
            lastCanvasSize = bounds.size
            updateInsets()
            clampOffset()
        }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) {
        overlay.cancelActiveInteraction()
        overlay.hideLoupe()
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        updateInsets()
        overlay.setNeedsDisplay()
    }

    private func updateInsets() {
        let horizontal = max(0, (scrollView.bounds.width - imageView.frame.width) / 2)
        let vertical = max(0, (scrollView.bounds.height - imageView.frame.height) / 2)
        scrollView.contentInset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
    }

    private func centerImage() {
        scrollView.setContentOffset(
            CGPoint(x: -scrollView.contentInset.left, y: -scrollView.contentInset.top),
            animated: false
        )
    }

    private func clampOffset() {
        let minX = -scrollView.contentInset.left
        let minY = -scrollView.contentInset.top
        let maxX = max(minX, scrollView.contentSize.width * scrollView.zoomScale - scrollView.bounds.width + scrollView.contentInset.right)
        let maxY = max(minY, scrollView.contentSize.height * scrollView.zoomScale - scrollView.bounds.height + scrollView.contentInset.bottom)
        scrollView.contentOffset = CGPoint(
            x: min(max(scrollView.contentOffset.x, minX), maxX),
            y: min(max(scrollView.contentOffset.y, minY), maxY)
        )
    }

    @objc private func cancelActiveGesture() {
        overlay.cancelActiveInteraction()
        overlay.hideLoupe()
    }

    func updateLoupe(at point: CGPoint?, visible: Bool) {
        guard visible, let point, image != nil else {
            pendingLoupePoint = nil
            loupe.isHidden = true
            return
        }
        pendingLoupePoint = point
        guard !loupeUpdateScheduled else { return }
        loupeUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.loupeUpdateScheduled = false
            guard let point = self.pendingLoupePoint, let image = self.image else {
                self.loupe.isHidden = true
                return
            }
            self.renderLoupe(at: point, image: image)
        }
    }

    private func renderLoupe(at point: CGPoint, image: UIImage) {
        let outputSize = CGSize(width: 150, height: 104)
        let safeBounds = bounds.inset(by: safeAreaInsets).insetBy(dx: 10, dy: 10)
        guard safeBounds.width >= outputSize.width, safeBounds.height >= outputSize.height else {
            loupe.isHidden = true
            return
        }

        let normalized = CGPoint(
            x: point.x / max(overlay.bounds.width, 1),
            y: point.y / max(overlay.bounds.height, 1)
        )
        let imagePoint = CGPoint(x: normalized.x * image.size.width, y: normalized.y * image.size.height)
        let sampleWidth = max(40, min(image.size.width * 0.14, 160))
        let sampleHeight = sampleWidth * (outputSize.height / outputSize.width)
        let sourceRect = CGRect(
            x: imagePoint.x - sampleWidth / 2,
            y: imagePoint.y - sampleHeight / 2,
            width: sampleWidth,
            height: sampleHeight
        )
        guard let cropped = RedoCollectionLocalFiles.crop(image, rect: sourceRect) else {
            loupe.isHidden = true
            return
        }
        loupe.image = cropped

        let location = overlay.convert(point, to: self)
        let preferredX = location.x < safeBounds.midX ? safeBounds.maxX - outputSize.width : safeBounds.minX
        let preferredY = location.y > safeBounds.midY ? safeBounds.minY : safeBounds.maxY - outputSize.height
        let frame = CGRect(
            x: min(max(preferredX, safeBounds.minX), safeBounds.maxX - outputSize.width),
            y: min(max(preferredY, safeBounds.minY), safeBounds.maxY - outputSize.height),
            width: outputSize.width,
            height: outputSize.height
        )
        guard !frame.insetBy(dx: -16, dy: -16).contains(location) else {
            loupe.isHidden = true
            return
        }
        loupe.frame = frame
        loupe.isHidden = false
    }

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        let point = recognizer.location(in: imageView)
        guard !overlay.hitControlPoint(at: point) else { return }
        if scrollView.zoomScale > 1.05 {
            scrollView.setZoomScale(1, animated: true)
            DispatchQueue.main.async { [weak self] in self?.centerImage() }
        } else {
            let scale = min(scrollView.maximumZoomScale, 2.5)
            let size = CGSize(width: scrollView.bounds.width / scale, height: scrollView.bounds.height / scale)
            let rect = CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height)
            scrollView.zoom(to: rect, animated: true)
        }
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === overlay.panRecognizer {
            guard overlay.panRecognizer.numberOfTouches <= 1 else { return false }
            return overlay.interaction(at: gestureRecognizer.location(in: overlay)) != nil
        }
        if gestureRecognizer === doubleTap {
            return !overlay.hitControlPoint(at: gestureRecognizer.location(in: overlay))
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        let isOverlayPanAndPinch =
            (gestureRecognizer === overlay.panRecognizer && otherGestureRecognizer === scrollView.pinchGestureRecognizer) ||
            (otherGestureRecognizer === overlay.panRecognizer && gestureRecognizer === scrollView.pinchGestureRecognizer)
        return isOverlayPanAndPinch
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer === overlay.panRecognizer {
            return !(touch.view is UIControl)
        }
        return true
    }
}

private enum RedoCollectionCropEdge: Int, CaseIterable {
    case topLeft = 0, top, topRight, right, bottomRight, bottom, bottomLeft, left

    var isCorner: Bool {
        switch self {
        case .topLeft, .topRight, .bottomRight, .bottomLeft: return true
        case .top, .right, .bottom, .left: return false
        }
    }

    func point(in rect: CGRect) -> CGPoint {
        switch self {
        case .topLeft: return CGPoint(x: rect.minX, y: rect.minY)
        case .top: return CGPoint(x: rect.midX, y: rect.minY)
        case .topRight: return CGPoint(x: rect.maxX, y: rect.minY)
        case .right: return CGPoint(x: rect.maxX, y: rect.midY)
        case .bottomRight: return CGPoint(x: rect.maxX, y: rect.maxY)
        case .bottom: return CGPoint(x: rect.midX, y: rect.maxY)
        case .bottomLeft: return CGPoint(x: rect.minX, y: rect.maxY)
        case .left: return CGPoint(x: rect.minX, y: rect.midY)
        }
    }
}

private final class RedoCollectionCropSelectionOverlay: UIView {
    fileprivate enum Target: Equatable { case question, diagram, mask(Int) }
    fileprivate enum Interaction {
        case draw(CGPoint, Target)
        case move(CGRect, Target)
        case resize(CGRect, RedoCollectionCropEdge, Target)
    }

    let panRecognizer = UIPanGestureRecognizer()
    private let tapRecognizer = UITapGestureRecognizer()

    var question = CGRect.zero
    var diagram = CGRect.zero
    var masks: [CGRect] = []
    var mode: RedoCollectionCropEditingMode = .question
    var drawingTool: RedoCollectionCropDrawingTool?
    var selectedMask: Int?

    weak var canvas: RedoCollectionNativeCropCanvasView?

    private var interaction: Interaction?
    private var beforeInteraction: RedoCollectionCropSnapshot?
    private var beforeDrawingMaskCount = 0
    private var originalDrawingTarget: CGRect?
    private var didChange = false
    private var activeLoupeResize = false

    private var lastPublishedQuestion: CGRect?
    private var lastPublishedDiagram: CGRect?
    private var lastPublishedMasks: [CGRect]?

    var onQuestion: ((CGRect) -> Void)?
    var onDiagram: ((CGRect) -> Void)?
    var onMasks: (([CGRect]) -> Void)?
    var onSelectedMask: ((Int?) -> Void)?
    var onDrawingTool: ((RedoCollectionCropDrawingTool?) -> Void)?
    var onEditCommitted: ((RedoCollectionCropSnapshot) -> Void)?
    var onLoupe: ((CGPoint?, Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = true
        accessibilityElementsHidden = true

        panRecognizer.addTarget(self, action: #selector(didPan(_:)))
        panRecognizer.maximumNumberOfTouches = 1
        addGestureRecognizer(panRecognizer)

        tapRecognizer.addTarget(self, action: #selector(didTap(_:)))
        tapRecognizer.numberOfTapsRequired = 1
        addGestureRecognizer(tapRecognizer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        if interaction != nil, (event?.allTouches?.count ?? touches.count) > 1 {
            cancelActiveInteraction()
        }
    }

    func apply(
        question: CGRect,
        diagram: CGRect,
        masks: [CGRect],
        mode: RedoCollectionCropEditingMode,
        drawingTool: RedoCollectionCropDrawingTool?,
        selectedMask: Int?
    ) {
        self.question = question
        self.diagram = diagram
        self.masks = masks
        self.mode = mode
        self.drawingTool = drawingTool
        switch mode {
        case .question, .diagram:
            self.selectedMask = nil
        case .mask:
            if let selectedMask, masks.indices.contains(selectedMask) {
                self.selectedMask = selectedMask
            } else {
                self.selectedMask = nil
            }
        }
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard bounds.width > 0, bounds.height > 0, let context = UIGraphicsGetCurrentContext() else { return }
        let zoom = canvas?.currentZoomScale ?? 1
        let questionRect = imageRect(question)

        context.setFillColor(UIColor.black.withAlphaComponent(0.42).cgColor)
        context.fill(bounds)
        if !question.isEmpty {
            context.setBlendMode(.clear)
            context.fill(questionRect)
            context.setBlendMode(.normal)
        }

        for (index, mask) in masks.enumerated() {
            let maskRect = imageRect(mask)
            context.setFillColor(UIColor.white.withAlphaComponent(0.94).cgColor)
            context.fill(maskRect)
            drawFrame(maskRect, color: .systemOrange, selected: mode == .mask && selectedMask == index, zoom: zoom, context: context)
        }

        if !question.isEmpty {
            drawFrame(questionRect, color: .systemYellow, selected: mode == .question || drawingTool == .question, zoom: zoom, context: context)
        }
        if !diagram.isEmpty {
            drawFrame(imageRect(diagram), color: .systemCyan, selected: mode == .diagram || drawingTool == .diagram, zoom: zoom, context: context)
        }
    }

    func interaction(at point: CGPoint) -> Interaction? {
        guard bounds.contains(point) else { return nil }
        if let drawingTool {
            switch drawingTool {
            case .question: return .draw(normalized(point), .question)
            case .diagram: return .draw(normalized(point), .diagram)
            case .mask: return .draw(normalized(point), .mask(masks.count))
            }
        }
        switch mode {
        case .question:
            return interaction(for: .question, rect: question, point: point)
        case .diagram:
            guard !diagram.isEmpty else { return nil }
            return interaction(for: .diagram, rect: diagram, point: point)
        case .mask:
            if let index = selectedMask, masks.indices.contains(index),
               let hit = interaction(for: .mask(index), rect: masks[index], point: point) {
                return hit
            }
            if let topHit = masks.indices.reversed().first(where: { imageRect(masks[$0]).contains(point) }) {
                if selectedMask == topHit {
                    return interaction(for: .mask(topHit), rect: masks[topHit], point: point)
                }
                return nil
            }
            return nil
        }
    }

    private func interaction(for target: Target, rect value: CGRect, point: CGPoint) -> Interaction? {
        let rect = imageRect(value)
        if !value.isEmpty, let edge = nearestEdge(point, rect) {
            return .resize(value, edge, target)
        }
        if !value.isEmpty, rect.contains(point) {
            return .move(value, target)
        }
        return nil
    }

    func hitControlPoint(at point: CGPoint) -> Bool {
        guard let interaction = interaction(at: point) else { return false }
        if case .resize = interaction { return true }
        return false
    }

    @objc private func didTap(_ recognizer: UITapGestureRecognizer) {
        guard mode == .mask, drawingTool == nil else { return }
        let point = recognizer.location(in: self)
        let topHit = masks.indices.reversed().first(where: { imageRect(masks[$0]).contains(point) })
        if topHit != selectedMask {
            selectedMask = topHit
            onSelectedMask?(topHit)
            setNeedsDisplay()
        }
    }

    @objc private func didPan(_ recognizer: UIPanGestureRecognizer) {
        let point = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            guard recognizer.numberOfTouches <= 1, let started = interaction(at: point) else { return }
            beforeInteraction = RedoCollectionCropSnapshot(question: question, diagram: diagram, masks: masks)
            beforeDrawingMaskCount = masks.count
            didChange = false
            interaction = started
            if case .resize = started {
                activeLoupeResize = true
                onLoupe?(point, true)
            } else {
                activeLoupeResize = false
                onLoupe?(nil, false)
            }
            if case let .draw(_, target) = started {
                originalDrawingTarget = rect(for: target)
            }
        case .changed:
            guard let interaction else { return }
            if recognizer.numberOfTouches > 1 {
                cancelActiveInteraction()
                return
            }
            let translation = recognizer.translation(in: self)
            let updated: CGRect
            let target: Target
            switch interaction {
            case let .draw(start, region):
                target = region
                updated = rectangle(from: start, to: point)
            case let .move(start, region):
                target = region
                updated = moved(start, by: translation)
            case let .resize(start, edge, region):
                target = region
                updated = resized(start, edge: edge, by: translation)
            }
            guard valid(updated) else { return }
            apply(updated, to: target)
            didChange = true
            if activeLoupeResize {
                onLoupe?(point, true)
            }
        case .ended:
            finishInteraction(commit: didChange)
        case .cancelled, .failed:
            finishInteraction(commit: false)
        default:
            break
        }
    }

    private func finishInteraction(commit: Bool) {
        guard let interaction else {
            hideLoupe()
            return
        }
        let target: Target = {
            switch interaction {
            case .draw(_, let value), .move(_, let value), .resize(_, _, let value): return value
            }
        }()

        if !commit {
            rollback(interaction: interaction, target: target)
        } else {
            let minSide = RedoCollectionCropGeometry.minimumNormalizedSide
            if case .draw = interaction {
                let drawn = rect(for: target)
                if drawn.width < minSide || drawn.height < minSide {
                    rollback(interaction: interaction, target: target)
                    didChange = false
                }
            }
            if didChange, let before = beforeInteraction {
                if case .draw = interaction {
                    if case .mask = target {
                        selectedMask = max(0, masks.count - 1)
                        onSelectedMask?(selectedMask)
                    }
                    drawingTool = nil
                    onDrawingTool?(nil)
                }
                onEditCommitted?(before)
            }
        }

        self.interaction = nil
        beforeInteraction = nil
        originalDrawingTarget = nil
        didChange = false
        activeLoupeResize = false
        hideLoupe()
    }

    private func rollback(interaction: Interaction, target: Target) {
        if case .draw = interaction {
            if case .mask = target {
                masks = Array(masks.prefix(beforeDrawingMaskCount))
                notifyAll()
            } else if let original = originalDrawingTarget {
                apply(original, to: target)
            }
        } else if let before = beforeInteraction {
            question = before.question
            diagram = before.diagram
            masks = before.masks
            notifyAll()
        }
    }

    func cancelActiveInteraction() {
        if interaction != nil {
            finishInteraction(commit: false)
        }
        if panRecognizer.state == .began || panRecognizer.state == .changed {
            panRecognizer.isEnabled = false
            panRecognizer.isEnabled = true
        }
    }

    func hideLoupe() {
        activeLoupeResize = false
        onLoupe?(nil, false)
    }

    private func apply(_ rect: CGRect, to target: Target) {
        canvas?.suppressNextUpdates = true
        switch target {
        case .question:
            question = rect
            if lastPublishedQuestion != rect { lastPublishedQuestion = rect; onQuestion?(rect) }
        case .diagram:
            diagram = rect
            if lastPublishedDiagram != rect { lastPublishedDiagram = rect; onDiagram?(rect) }
        case .mask(let index):
            if index == masks.count { masks.append(rect) }
            else if masks.indices.contains(index) { masks[index] = rect }
            if lastPublishedMasks != masks { lastPublishedMasks = masks; onMasks?(masks) }
        }
        setNeedsDisplay()
    }

    private func rect(for target: Target) -> CGRect {
        switch target {
        case .question: return question
        case .diagram: return diagram
        case .mask(let index): return masks.indices.contains(index) ? masks[index] : .zero
        }
    }

    private func notifyAll() {
        canvas?.suppressNextUpdates = true
        if lastPublishedQuestion != question { lastPublishedQuestion = question; onQuestion?(question) }
        if lastPublishedDiagram != diagram { lastPublishedDiagram = diagram; onDiagram?(diagram) }
        if lastPublishedMasks != masks { lastPublishedMasks = masks; onMasks?(masks) }
        setNeedsDisplay()
    }

    private func imageRect(_ value: CGRect) -> CGRect {
        CGRect(
            x: value.minX * bounds.width,
            y: value.minY * bounds.height,
            width: value.width * bounds.width,
            height: value.height * bounds.height
        )
    }

    private func normalized(_ point: CGPoint) -> CGPoint {
        guard bounds.width > 0, bounds.height > 0 else { return .zero }
        return CGPoint(
            x: min(max(point.x / bounds.width, 0), 1),
            y: min(max(point.y / bounds.height, 0), 1)
        )
    }

    private func valid(_ rect: CGRect) -> Bool {
        [rect.minX, rect.minY, rect.width, rect.height].allSatisfy(\.isFinite) &&
        rect.width >= 0 && rect.height >= 0
    }

    private func nearestEdge(_ point: CGPoint, _ rect: CGRect) -> RedoCollectionCropEdge? {
        let zoom = canvas?.currentZoomScale ?? 1
        let threshold: CGFloat = 22 / zoom

        var bestCorner: (distance: CGFloat, edge: RedoCollectionCropEdge)?
        for edge in RedoCollectionCropEdge.allCases where edge.isCorner {
            let d = distance(point, edge.point(in: rect))
            guard d <= threshold else { continue }
            if let current = bestCorner {
                if d < current.distance || (d == current.distance && edge.rawValue < current.edge.rawValue) {
                    bestCorner = (d, edge)
                }
            } else {
                bestCorner = (d, edge)
            }
        }
        if let bestCorner { return bestCorner.edge }

        let topLeft = CGPoint(x: rect.minX, y: rect.minY)
        let topRight = CGPoint(x: rect.maxX, y: rect.minY)
        let bottomRight = CGPoint(x: rect.maxX, y: rect.maxY)
        let bottomLeft = CGPoint(x: rect.minX, y: rect.maxY)
        let sideCandidates: [(CGFloat, RedoCollectionCropEdge)] = [
            (distanceToSegment(point, topLeft, topRight), .top),
            (distanceToSegment(point, topRight, bottomRight), .right),
            (distanceToSegment(point, bottomLeft, bottomRight), .bottom),
            (distanceToSegment(point, topLeft, bottomLeft), .left)
        ]

        var bestSide: (distance: CGFloat, edge: RedoCollectionCropEdge)?
        for (d, edge) in sideCandidates {
            guard d <= threshold else { continue }
            if let current = bestSide {
                if d < current.distance || (d == current.distance && edge.rawValue < current.edge.rawValue) {
                    bestSide = (d, edge)
                }
            } else {
                bestSide = (d, edge)
            }
        }
        return bestSide?.edge
    }

    private func drawFrame(_ rect: CGRect, color: UIColor, selected: Bool, zoom: CGFloat, context: CGContext) {
        let invZoom = 1 / max(zoom, 1)
        context.setStrokeColor(UIColor.black.cgColor)
        context.setLineWidth(4 * invZoom)
        context.stroke(rect)

        context.setStrokeColor(color.cgColor)
        context.setLineWidth((selected ? 2.5 : 1.5) * invZoom)
        context.stroke(rect)

        guard selected else { return }
        for edge in RedoCollectionCropEdge.allCases {
            let point = edge.point(in: rect)
            let size: CGFloat = (edge.isCorner ? 12 : 8) * invZoom
            let haloInset: CGFloat = -2 * invZoom
            let dot = CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size)
            context.setFillColor(UIColor.white.cgColor)
            context.fillEllipse(in: dot.insetBy(dx: haloInset, dy: haloInset))
            context.setFillColor(color.cgColor)
            context.fillEllipse(in: dot)
        }
    }

    private func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        hypot(a.x - b.x, a.y - b.y)
    }

    private func distanceToSegment(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return distance(p, a) }
        let dot = (p.x - a.x) * dx + (p.y - a.y) * dy
        let rawT = dot / lengthSquared
        let t = min(max(rawT, CGFloat(0)), CGFloat(1))
        let proj = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
        return distance(p, proj)
    }

    private func rectangle(from start: CGPoint, to point: CGPoint) -> CGRect {
        let end = normalized(point)
        return CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }

    private func moved(_ start: CGRect, by translation: CGPoint) -> CGRect {
        guard bounds.width > 0, bounds.height > 0 else { return start }
        return CGRect(
            x: min(max(start.minX + translation.x / bounds.width, 0), 1 - start.width),
            y: min(max(start.minY + translation.y / bounds.height, 0), 1 - start.height),
            width: start.width,
            height: start.height
        )
    }

    private func resized(_ start: CGRect, edge: RedoCollectionCropEdge, by translation: CGPoint) -> CGRect {
        guard bounds.width > 0, bounds.height > 0 else { return start }
        let dx = translation.x / bounds.width
        let dy = translation.y / bounds.height
        let minSize = RedoCollectionCropGeometry.minimumNormalizedSide
        var left = start.minX
        var right = start.maxX
        var top = start.minY
        var bottom = start.maxY
        switch edge {
        case .topLeft: left += dx; top += dy
        case .top: top += dy
        case .topRight: right += dx; top += dy
        case .right: right += dx
        case .bottomRight: right += dx; bottom += dy
        case .bottom: bottom += dy
        case .bottomLeft: left += dx; bottom += dy
        case .left: left += dx
        }
        left = min(max(left, 0), right - minSize)
        right = max(min(right, 1), left + minSize)
        top = min(max(top, 0), bottom - minSize)
        bottom = max(min(bottom, 1), top + minSize)
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }
}
