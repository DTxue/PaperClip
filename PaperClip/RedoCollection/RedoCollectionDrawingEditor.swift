import SwiftUI
import UIKit

enum RedoCollectionDrawingKind { case geometry, quadrant }

enum RedoCollectionDrawingSchema {
    static func blank(_ kind: RedoCollectionDrawingKind) -> [String: RedoCollectionJSONValue] {
        ["version": .number(1), "type": .string("geometry"), "elements": .array([]),
         "showAxes": .bool(kind == .quadrant), "showGrid": .bool(kind == .quadrant),
         "xRange": .array([.number(-5), .number(5)]), "yRange": .array([.number(-5), .number(5)])]
    }
}

struct RedoCollectionDrawingEditor: View {
    @Environment(\.dismiss) private var dismiss
    private let initialSchema: [String: RedoCollectionJSONValue]
    var draftOnly = false
    var baseImage: UIImage? = nil
    var onApply: ([String: RedoCollectionJSONValue]) -> Void
    var onCancel: () -> Void
    @State private var schema: [String: RedoCollectionJSONValue]
    @State private var tool: String
    @State private var undo: [[String: RedoCollectionJSONValue]] = []
    @State private var redo: [[String: RedoCollectionJSONValue]] = []
    @State private var pendingSegment: RedoCollectionJSONValue?
    @State private var polyline = RedoCollectionPolylineDraft()
    @State private var showDiscard = false
    @State private var textPrompt = false
    @State private var annotation = ""
    @State private var dashedLine = false
    @State private var selectedPointID: String?
    @State private var dragStartSchema: [String: RedoCollectionJSONValue]?
    @State private var dragOrigin: CGPoint?
    @State private var dragPreviewLocation: CGPoint?
    @State private var labelEditingID: String?
    @State private var showDeleteConfirmation = false
    @State private var confirmedDeletePointID: String?
    @State private var showCoordinateEditor = false
    @State private var xCoordinate = ""
    @State private var yCoordinate = ""
    @State private var sharedImage: UIImage?
    @State private var sharing = false
    @State private var shareError: String?

    init(initial: [String: RedoCollectionJSONValue], draftOnly: Bool = false, baseImage: UIImage? = nil, onApply: @escaping ([String: RedoCollectionJSONValue]) -> Void,
         onCancel: @escaping () -> Void) {
        self.draftOnly = draftOnly
        self.baseImage = baseImage
        self.onApply = onApply
        self.onCancel = onCancel
        var starting = initial.isEmpty ? RedoCollectionDrawingSchema.blank(.geometry) : initial
        if let baseImage {
            let scale = 100 / max(baseImage.size.width, baseImage.size.height)
            let width = Double(baseImage.size.width * scale), height = Double(baseImage.size.height * scale)
            starting["imageBounds"] = .array([.number(0), .number(height), .number(width), .number(0)])
            if starting["backgroundOpacity"] == nil { starting["backgroundOpacity"] = .number(0.45) }
        }
        initialSchema = starting
        _schema = State(initialValue: starting)
        _tool = State(initialValue: (starting["elements"]?.array ?? []).isEmpty ? "point" : "select")
    }

    private var elements: [RedoCollectionJSONValue] { schema["elements"]?.array ?? [] }
    private var selectedPoint: RedoCollectionJSONValue? {
        guard let selectedPointID else { return nil }
        return elements.first { $0["id"]?.string == selectedPointID }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                HStack {
                    ForEach(["select", "point", "segment", "text"], id: \.self) { item in
                        Button(toolTitle(item)) { selectTool(item) }.buttonStyle(.bordered).tint(tool == item ? .accentColor : .gray)
                    }
                    Menu(toolTitle(toolForMenu)) {
                        ForEach(["circle", "hollow", "solid", "polyline"], id: \.self) { item in
                            Button(toolTitle(item)) { selectTool(item) }
                        }
                        Toggle("虚线", isOn: $dashedLine)
                    }
                }.padding(.horizontal, 4)
                if schema["showAxes"] == .bool(true) {
                    HStack {
                        Stepper("坐标范围 ±\(Int(axisLimit))", value: Binding(get: { Int(axisLimit) }, set: setAxisLimit), in: 2...20)
                        Toggle("网格", isOn: Binding(get: { schema["showGrid"] == .bool(true) }, set: { enabled in mutate { $0["showGrid"] = .bool(enabled) } })).labelsHidden()
                    }.font(.caption).padding(.horizontal)
                }
                if baseImage != nil {
                    HStack {
                        Text("底图透明度")
                        Slider(value: Binding(get: { schema["backgroundOpacity"]?.number ?? 0.45 }, set: { opacity in
                            mutate { $0["backgroundOpacity"] = .number(opacity) }
                        }), in: 0.1...1)
                    }.padding(.horizontal)
                }
                GeometryReader { proxy in
                    let ratio = viewport.width / viewport.height
                    let width = min(proxy.size.width, proxy.size.height * ratio)
                    let size = CGSize(width: width, height: width / ratio)
                    canvas(size: size)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal)
                Text(toolHint).font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("撤销", systemImage: "arrow.uturn.backward") { if pendingSegment != nil { pendingSegment = nil } else if !polyline.vertices.isEmpty { polyline.cancel() } else { restore(from: &undo, to: &redo) } }.disabled(undo.isEmpty && polyline.vertices.isEmpty && pendingSegment == nil)
                    Button("重做", systemImage: "arrow.uturn.forward") { restore(from: &redo, to: &undo) }.disabled(redo.isEmpty)
                    Button("改字母") { editSelectedLabel() }.disabled(selectedPoint == nil)
                    Menu("操作") {
                        Button("编辑坐标") { editSelectedCoordinates() }.disabled(selectedPoint == nil)
                        Button("删除选中点", role: .destructive) { deleteSelected() }.disabled(selectedPoint == nil)
                        Button("删除末项", role: .destructive) { mutate { $0["elements"] = .array(Array(elements.dropLast())) }; pendingSegment = nil }.disabled(elements.isEmpty)
                        Button("分享图片") { Task { await prepareShare() } }.disabled(!canUseDrawing)
                    }
                    if !polyline.vertices.isEmpty { Button("完成折线") { finishPolyline() }.disabled(polyline.vertices.count < 2) }
                }
            }
            .padding(.vertical)
            .navigationTitle(draftOnly ? "绘图草稿" : "题目制图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(draftOnly ? "关闭" : "取消") {
                        if dirty { showDiscard = true } else { dismiss() }
                    }
                }
                if !draftOnly {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("应用") {
                            onApply(schema)
                            dismiss()
                        }.disabled(!canUseDrawing)
                    }
                }
            }
            .confirmationDialog("丢弃本次绘图？", isPresented: $showDiscard, titleVisibility: .visible) {
                Button("丢弃更改", role: .destructive) { onCancel(); dismiss() }
                Button("继续编辑", role: .cancel) {}
            }
            .confirmationDialog("删除相关图元？", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
                Button("删除点及相关图元", role: .destructive) { if let id = confirmedDeletePointID { deletePointAndReferences(id) } }
                Button("取消", role: .cancel) { confirmedDeletePointID = nil }
            } message: { Text("该点被线段、圆或其他图形引用。删除时会一并移除这些图元。") }
            .alert("添加标注", isPresented: $textPrompt) {
                TextField("文字", text: $annotation)
                Button("保存") {
                    if let id = labelEditingID { updatePointLabel(id, label: annotation); labelEditingID = nil }
                    else if let xy = pendingXY { addText(annotation, x: xy.0, y: xy.1) }
                    annotation = ""
                }
                Button("取消", role: .cancel) { pendingXY = nil; labelEditingID = nil; annotation = "" }
            }
            .sheet(isPresented: $sharing) { if let sharedImage { RedoCollectionShareSheet(items: [sharedImage]) } }
            .sheet(isPresented: $showCoordinateEditor) {
                NavigationStack {
                    Form {
                        TextField("x", text: $xCoordinate).keyboardType(.numbersAndPunctuation)
                        TextField("y", text: $yCoordinate).keyboardType(.numbersAndPunctuation)
                    }
                    .navigationTitle("编辑点坐标")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("取消") { showCoordinateEditor = false } }
                        ToolbarItem(placement: .confirmationAction) { Button("保存") { saveCoordinates() } }
                    }
                }.presentationDetents([.medium])
            }
            .alert("无法导出绘图", isPresented: Binding(get: { shareError != nil }, set: { if !$0 { shareError = nil } })) {
                Button("好", role: .cancel) { shareError = nil }
            } message: { Text(shareError ?? "") }
        }
        .interactiveDismissDisabled(dirty)
    }

    private var hasPendingShape: Bool { pendingSegment != nil || !polyline.vertices.isEmpty }
    private var dirty: Bool { schema != initialSchema || hasPendingShape }
    private var canUseDrawing: Bool { !hasPendingShape && RedoCollectionVisualValidator.validGeometry(schema) }

    private func canvas(size: CGSize) -> some View {
        ZStack {
            RedoCollectionJSXGraphView(schema: renderableSchema, type: .geometry, assetID: "editor",
                                       backgroundImage: baseImage, onSVG: { _, _ in })
                .frame(width: size.width, height: size.height)
            Color.clear.contentShape(Rectangle())
                .gesture(SpatialTapGesture().onEnded { value in handleTap(value.location, in: size) })
                .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { value in drag(value, in: size) }.onEnded { value in finishDrag(at: value.location, in: size) })
            if let first = polyline.vertices.first {
                Path { path in
                    path.move(to: viewport.screenPoint(x: first[0], y: first[1], size: size))
                    for vertex in polyline.vertices.dropFirst() {
                        path.addLine(to: viewport.screenPoint(x: vertex[0], y: vertex[1], size: size))
                    }
                }
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                .allowsHitTesting(false)
                ForEach(polyline.vertices.indices, id: \.self) { index in
                    let vertex = polyline.vertices[index]
                    Circle().fill(Color.accentColor).frame(width: 6, height: 6)
                        .position(viewport.screenPoint(x: vertex[0], y: vertex[1], size: size))
                        .allowsHitTesting(false)
                }
            }
            if let pendingSegment, let x = pendingSegment["x"]?.number, let y = pendingSegment["y"]?.number {
                Circle().stroke(Color.accentColor, lineWidth: 2).frame(width: 16, height: 16)
                    .position(viewport.screenPoint(x: x, y: y, size: size)).allowsHitTesting(false)
            }
            if dragPreviewLocation == nil, let selectedPoint,
               let x = selectedPoint["x"]?.number, let y = selectedPoint["y"]?.number {
                Circle().stroke(Color.accentColor, lineWidth: 1).frame(width: 14, height: 14)
                    .position(viewport.screenPoint(x: x, y: y, size: size)).allowsHitTesting(false)
            }
            if let dragPreviewLocation {
                Circle().stroke(Color.accentColor, lineWidth: 2).frame(width: 24, height: 24).position(dragPreviewLocation)
            }
        }
        .frame(width: size.width, height: size.height)
        .overlay { Rectangle().strokeBorder(.quaternary).allowsHitTesting(false) }
        .clipped()
    }

    @State private var pendingXY: (Double, Double)?
    private var renderableSchema: [String: RedoCollectionJSONValue] {
        var value = schema
        let bounds = viewport
        value["editorBounds"] = .array([
            .number(bounds.minX), .number(bounds.maxY),
            .number(bounds.minX + bounds.width), .number(bounds.maxY - bounds.height)
        ])
        return value
    }
    private var axisLimit: Double { schema["xRange"]?.array?.first?.number.map(abs) ?? 5 }
    private func setAxisLimit(_ limit: Int) {
        mutate {
            $0["xRange"] = .array([.number(Double(-limit)), .number(Double(limit))])
            $0["yRange"] = .array([.number(Double(-limit)), .number(Double(limit))])
        }
    }
    private var toolHint: String {
        switch tool {
        case "segment": return pendingSegment == nil ? "点选线段起点，再点选终点" : "再点选一个点完成线段"
        case "polyline": return "依次点击折线顶点，按完成折线结束"
        case "text": return "点击画布后输入标注"
        case "point": return "轻点空白添加字母点，轻点已有点选中"
        case "select": return "轻点选中，拖动移点"
        default: return "轻点画布添加\(toolTitle(tool))"
        }
    }

    private var toolForMenu: String {
        ["circle", "hollow", "solid", "polyline"].contains(tool) ? tool : "more"
    }
    private func selectTool(_ next: String) {
        polyline.cancel()
        pendingSegment = nil
        tool = next
    }
    private func toolTitle(_ value: String) -> String {
        ["more":"更多", "select":"选择", "point":"字母点", "segment":"线段", "circle":"圆", "text":"标注", "hollow":"空心点", "solid":"实心点", "polyline":"折线"][value] ?? value
    }
    private func handleTap(_ location: CGPoint, in size: CGSize) {
        if tool == "select" {
            selectedPointID = closestPoint(to: location, in: size)
        } else if tool == "point", let id = closestPoint(to: location, in: size, radius: 14) {
            selectedPointID = id
        } else {
            add(at: location, in: size)
        }
    }
    private func add(at location: CGPoint, in size: CGSize) {
        if tool != "polyline", !polyline.vertices.isEmpty { polyline.cancel() }
        let (x, y) = viewport.userPoint(at: location, size: size)
        if tool == "text" { pendingXY = (x,y); textPrompt = true; return }
        let id = "p_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        switch tool {
        case "segment":
            let existing = closestPoint(to: location, in: size).flatMap { id in elements.first { $0["id"]?.string == id } }
            let end = existing ?? point(id: id, x: x, y: y, label: "", filled: true)
            guard let start = pendingSegment else { pendingSegment = end; return }
            guard let from = start["id"]?.string, let to = end["id"]?.string, from != to,
                  start["x"] != end["x"] || start["y"] != end["y"] else { return }
            var additions = [start, end].filter { point in !elements.contains { $0["id"] == point["id"] } }
            additions.append(.object(["type": .string("segment"), "from": .string(from), "to": .string(to), "dashed": .bool(dashedLine)]))
            mutate { $0["elements"] = .array(elements + additions) }
            pendingSegment = nil
        case "circle":
            mutate { $0["elements"] = .array(elements + [point(id: id, x: x, y: y, label: "", filled: true), .object(["type":.string("circle"), "center":.string(id), "radius":.number(1)])]) }
        case "polyline":
            polyline.append(x: x, y: y)
        default:
            let filled = tool != "hollow"
            let label = tool == "point" ? RedoCollectionVisualAsset.nextPointLabel(in: elements) : ""
            mutate { $0["elements"] = .array(elements + [point(id: id, x: x, y: y, label: label, filled: filled)]) }
            selectedPointID = id
        }
    }
    private func finishPolyline() {
        guard let draft = polyline.finish() else { return }
        let vals = draft.map { RedoCollectionJSONValue.array($0.map(RedoCollectionJSONValue.number)) }
        mutate { $0["elements"] = .array(elements + [.object(["type":.string("path"), "vertices":.array(vals), "closed":.bool(false), "filled":.bool(false), "stroke":.bool(true)])]) }
    }
    private func addText(_ text: String, x: Double, y: Double) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.count <= 100 else { return }
        mutate { $0["elements"] = .array(elements + [.object(["type":.string("text"), "x":.number(x), "y":.number(y), "text":.string(text)])]) }
    }
    private func closestPoint(to position: CGPoint, in size: CGSize, radius: CGFloat = 28) -> String? {
        let points = elements.filter { $0["type"]?.string == "point" }
        return points.compactMap { element -> (String, CGFloat)? in
            guard let id = element["id"]?.string, let x = element["x"]?.number, let y = element["y"]?.number else { return nil }
            let point = viewport.screenPoint(x: x, y: y, size: size)
            return (id, hypot(point.x - position.x, point.y - position.y))
        }.filter { $0.1 <= radius }.min { $0.1 < $1.1 }?.0
    }
    private func drag(_ value: DragGesture.Value, in size: CGSize) {
        guard tool == "select" || tool == "point" else { return }
        if dragStartSchema == nil {
            guard let id = closestPoint(to: value.startLocation, in: size) else { return }
            selectedPointID = id; dragStartSchema = schema; dragOrigin = value.startLocation
        }
        guard selectedPointID != nil else { return }
        dragPreviewLocation = value.location
    }
    private func finishDrag(at location: CGPoint, in size: CGSize) {
        guard let before = dragStartSchema, let id = selectedPointID, let origin = dragOrigin,
              let beforeElements = before["elements"]?.array else { return }
        let start = viewport.userPoint(at: origin, size: size)
        let end = viewport.userPoint(at: location, size: size)
        let dx = end.0 - start.0
        let dy = end.1 - start.1
        let updated = beforeElements.map { element -> RedoCollectionJSONValue in
            guard element["id"]?.string == id, element["type"]?.string == "point", var object = element.object else { return element }
            object["x"] = .number((object["x"]?.number ?? 0) + dx)
            object["y"] = .number((object["y"]?.number ?? 0) + dy)
            return .object(object)
        }
        if dx != 0 || dy != 0 {
            undo.append(before); redo.removeAll()
            schema = before
            schema["elements"] = .array(updated)
        }
        dragStartSchema = nil; dragOrigin = nil; dragPreviewLocation = nil
    }
    private func deleteSelected() {
        guard let id = selectedPointID else { return }
        let hasReferences = elements.contains { element in
            ["from", "to", "center", "a", "vertex", "c"].contains { element[$0]?.string == id }
                || (element["points"]?.array?.contains(.string(id)) ?? false)
        }
        if hasReferences { confirmedDeletePointID = id; showDeleteConfirmation = true }
        else { deletePointAndReferences(id) }
    }
    private func deletePointAndReferences(_ id: String) {
        mutate { value in
            value["elements"] = .array(elements.filter { element in
                if element["id"]?.string == id { return false }
                if ["from", "to", "center", "a", "vertex", "c"].contains(where: { element[$0]?.string == id }) { return false }
                if element["points"]?.array?.contains(.string(id)) == true { return false }
                return true
            })
        }
        selectedPointID = nil; confirmedDeletePointID = nil
    }
    private func updatePointLabel(_ id: String, label: String) {
        guard label.count <= 40 else { return }
        mutate { value in
            value["elements"] = .array(elements.map { element in
                guard element["id"]?.string == id, var object = element.object else { return element }
                object["label"] = .string(label)
                return .object(object)
            })
        }
    }
    private func editSelectedLabel() {
        guard let id = selectedPointID, let point = elements.first(where: { $0["id"]?.string == id }) else { return }
        labelEditingID = id; annotation = point["label"]?.string ?? ""; textPrompt = true
    }
    private func editSelectedCoordinates() {
        guard let id = selectedPointID, let point = elements.first(where: { $0["id"]?.string == id }) else { return }
        xCoordinate = point["x"]?.number.map { String($0) } ?? "0"
        yCoordinate = point["y"]?.number.map { String($0) } ?? "0"
        showCoordinateEditor = true
    }
    private func saveCoordinates() {
        guard let id = selectedPointID, let x = Double(xCoordinate), let y = Double(yCoordinate),
              x.isFinite, y.isFinite, abs(x) <= 1000, abs(y) <= 1000 else { return }
        mutate { value in
            value["elements"] = .array(elements.map { element in
                guard element["id"]?.string == id, var object = element.object else { return element }
                object["x"] = .number(x); object["y"] = .number(y)
                return .object(object)
            })
        }
        showCoordinateEditor = false
    }
    private func point(id: String, x: Double, y: Double, label: String, filled: Bool) -> RedoCollectionJSONValue {
        .object(["type":.string("point"), "id":.string(id), "x":.number(x), "y":.number(y), "label":.string(label), "filled":.bool(filled), "visible":.bool(true)])
    }
    private func mutate(_ operation: (inout [String: RedoCollectionJSONValue]) -> Void) {
        undo.append(schema); redo.removeAll(); operation(&schema)
    }
    private func restore(from source: inout [[String: RedoCollectionJSONValue]], to target: inout [[String: RedoCollectionJSONValue]]) {
        guard let next = source.popLast() else { return }
        target.append(schema); schema = next
    }

    @MainActor private func prepareShare() async {
        do {
            sharedImage = try await RedoCollectionDiagramSnapshot.render(schema: schema, type: .geometry, size: CGSize(width: 1200, height: 900))
            sharing = true
        } catch { shareError = error.localizedDescription }
    }
    private var drawingBounds: (minX: Double, maxY: Double, width: Double, height: Double) {
        if let values = schema["imageBounds"]?.array, values.count == 4,
           let minX = values[0].number, let maxY = values[1].number, let maxX = values[2].number, let minY = values[3].number {
            return (minX, maxY, maxX - minX, maxY - minY)
        }
        let bound = schema["showAxes"] == .bool(true) ? axisLimit : 5
        return (-bound, bound, 2 * bound, 2 * bound)
    }
    private var viewport: RedoCollectionDrawingViewport {
        let bounds = drawingBounds
        return RedoCollectionDrawingViewport(minX: bounds.minX, maxY: bounds.maxY, width: bounds.width, height: bounds.height)
    }
}

struct RedoCollectionStandaloneDrawingView: View {
    @State private var selected: RedoCollectionDrawingKind?
    var body: some View {
        List {
            Button { selected = .geometry } label: { Label("几何图", systemImage: "triangle") }
            Button { selected = .quadrant } label: { Label("四象限图", systemImage: "chart.xyaxis.line") }
        }
        .navigationTitle("绘图草稿")
        .sheet(item: Binding(get: { selected.map(DrawingKindItem.init) }, set: { selected = $0?.kind })) { item in
            RedoCollectionDrawingEditor(initial: RedoCollectionDrawingSchema.blank(item.kind), draftOnly: true, onApply: { _ in }, onCancel: {})
        }
    }
}

private struct DrawingKindItem: Identifiable {
    let kind: RedoCollectionDrawingKind
    init(_ kind: RedoCollectionDrawingKind) { self.kind = kind }
    var id: String { switch kind { case .geometry: "geometry"; case .quadrant: "quadrant" } }
}

struct RedoCollectionShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
