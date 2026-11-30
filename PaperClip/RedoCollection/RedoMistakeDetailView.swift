import SwiftUI
import PencilKit
import UniformTypeIdentifiers

struct RedoMistakeExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct RedoMistakeDetailView: View {
    @ObservedObject var store: RedoMistakeLibraryStore
    let questionID: UUID
    let onPractice: (RedoMistakeQuestion) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var deleting = false
    @State private var alert: AppAlert?

    var body: some View {
        Group {
            if let question = store.library.questions.first(where: { $0.id == questionID }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Text("\(question.subjectTitle) · \(question.questionType)").foregroundStyle(.secondary)
                        RedoMistakeQuestionContent(question: question)
                        Button(store.library.drafts.contains { $0.questionID == questionID } ? "继续作答" : "开始作答", systemImage: "pencil.and.outline") {
                            onPractice(question)
                        }.buttonStyle(.borderedProminent)
                        NavigationLink("衍生练习") { RedoDerivativePracticeView(store: store, questionID: question.id) }
                        let attempts = store.library.attempts.filter { $0.questionID == questionID }.reversed()
                        if !attempts.isEmpty {
                            Text("作答记录").font(.headline)
                            ForEach(Array(attempts)) { attempt in
                                DisclosureGroup {
                                    Text(attempt.answer.isEmpty ? "无文字答案" : attempt.answer)
                                    if let drawing = try? PKDrawing(data: attempt.drawing), !drawing.strokes.isEmpty {
                                        Image(uiImage: drawing.image(from: drawing.bounds.insetBy(dx: -16, dy: -16), scale: 2))
                                            .resizable().scaledToFit().frame(maxHeight: 400)
                                    }
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text(attempt.completedAt ?? .now, style: .date)
                                        Text("用时 \(RedoMistakeTimer.label(attempt.elapsed))").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }.padding()
                }
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button("编辑题目", systemImage: "pencil") { editing = true }
                            Button("删除题目", systemImage: "trash", role: .destructive) { deleting = true }
                        } label: { Label("更多", systemImage: "ellipsis") }
                    }
                }
                .sheet(isPresented: $editing) { RedoMistakeQuestionEditor(store: store, original: question) }
                .confirmationDialog("删除这道错题？", isPresented: $deleting, titleVisibility: .visible) {
                    Button("删除题目及作答记录", role: .destructive) {
                        do { try store.deleteQuestion(id: questionID); dismiss() }
                        catch { alert = AppAlert(title: "删除失败，原数据已保留", error: error) }
                    }
                } message: { Text("本题的草稿、笔迹和历次作答也会删除，其他题目不受影响。") }
            } else {
                ContentUnavailableView("题目不存在", systemImage: "text.book.closed")
            }
        }
        .navigationTitle("错题详情")
        .navigationBarTitleDisplayMode(.inline)
        .appAlert($alert)
    }
}

private struct RedoMistakeQuestionEditor: View {
    @ObservedObject var store: RedoMistakeLibraryStore
    let original: RedoMistakeQuestion
    @Environment(\.dismiss) private var dismiss
    @State private var markdown: String
    @State private var subject: String
    @State private var grade: String
    @State private var type: RedoCollectionQuestionType
    @State private var alert: AppAlert?
    @State private var visualAssets: [RedoCollectionVisualAsset]
    @State private var croppingOriginal = false
    @State private var drawing = false
    @State private var insertionLine = 0
    @State private var drawingSchema: [String: RedoCollectionJSONValue] = [:]
    @State private var editingAssetID: String?
    @State private var drawingBaseImage: UIImage?

    init(store: RedoMistakeLibraryStore, original: RedoMistakeQuestion) {
        self.store = store
        self.original = original
        _markdown = State(initialValue: original.markdown)
        _subject = State(initialValue: original.subjectTitle)
        _grade = State(initialValue: original.grade ?? "")
        _type = State(initialValue: RedoCollectionQuestionType(rawValue: original.questionType) ?? .other)
        _visualAssets = State(initialValue: original.collectionVisualAssets)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("学科", text: $subject)
                Picker("年级", selection: $grade) {
                    Text("未设置").tag("")
                    ForEach(RedoCollectionSchoolGrade.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                Picker("题型", selection: $type) {
                    ForEach(RedoCollectionQuestionType.allCases) { Text($0.rawValue).tag($0) }
                }
                Section("题内题图") {
                    Picker("插入位置（题干行）", selection: $insertionLine) {
                        ForEach(0...max(1, stemLineCount), id: \.self) { line in
                            Text(line >= stemLineCount ? "题干末尾" : "第 \(line + 1) 行之前").tag(line)
                        }
                    }
                    HStack {
                        Button("从原题截图插入", systemImage: "crop") { croppingOriginal = true }
                        Menu {
                            Button("几何图") { beginDrawing(.geometry) }
                            Button("四象限图") { beginDrawing(.quadrant) }
                        } label: { Label("插入绘图", systemImage: "scribble.variable") }
                    }
                    if !visualAssets.isEmpty {
                        ForEach(visualAssets) { asset in
                            HStack {
                                Text(asset.type == .originalImage ? "原图局部 · \(asset.id.prefix(8))" : "手绘图 · \(asset.id.prefix(8))")
                                Spacer()
                                if asset.type == .geometry, let schema = asset.schema {
                                    Button("编辑") { beginEditing(asset, schema: schema) }
                                    if asset.crop != nil {
                                        Button(asset.displayMode == "original" ? "显示绘图" : "显示原图") {
                                            if let index = visualAssets.firstIndex(where: { $0.id == asset.id }) {
                                                visualAssets[index].displayMode = asset.displayMode == "original" ? "drawing" : "original"
                                            }
                                        }
                                    }
                                } else if asset.type == .originalImage, let data = original.croppedImageData, let image = UIImage(data: data) {
                                    Button("描图") { beginTracing(asset, from: image) }
                                }
                                Button("删除", role: .destructive) { remove(asset) }
                            }
                        }
                    }
                }
                Section("题目 Markdown") {
                    TextEditor(text: $markdown).font(.system(.body, design: .monospaced)).frame(minHeight: 300)
                }
                Section("预览") {
                    RedoCollectionVisualMarkdownPreview(markdown: RedoCollectionQuestionMarkup.displayMarkdown(markdown, expectedType: type),
                                                       assets: visualAssets,
                                                       fallbackImage: original.croppedImageData.flatMap(UIImage.init(data:)))
                }
            }
            .navigationTitle("编辑错题")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存", action: save) }
            }
        }
        .fullScreenCover(isPresented: $croppingOriginal) {
            if let data = original.croppedImageData, let image = UIImage(data: data) {
                RedoCollectionManualCropEditor(image: image, initialSelection: .zero, initialDiagram: .zero, initialMasks: [], onConfirm: { rect, _, _ in
                    let id = "original_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
                    let crop = RedoCollectionRecognizedVisual.Crop(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
                    if crop.isValid {
                        visualAssets.append(RedoCollectionVisualAsset(id: id, type: .originalImage, crop: crop))
                        insertVisualPlaceholder(id)
                    }
                    croppingOriginal = false
                }, onCancel: { croppingOriginal = false })
            } else { ContentUnavailableView("没有可用的原题截图", systemImage: "photo") }
        }
        .sheet(isPresented: $drawing) {
            RedoCollectionDrawingEditor(initial: drawingSchema, baseImage: drawingBaseImage, onApply: { schema in
                if let existingID = editingAssetID, let index = visualAssets.firstIndex(where: { $0.id == existingID }) {
                    visualAssets[index].schema = schema
                    visualAssets[index].renderedSVG = nil
                    visualAssets[index].type = .geometry
                    visualAssets[index].showsOriginalBackground = false
                    visualAssets[index].backgroundOpacity = schema["backgroundOpacity"]?.number
                    visualAssets[index].displayMode = "drawing"
                    editingAssetID = nil
                } else {
                    let id = "drawing_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
                    visualAssets.append(RedoCollectionVisualAsset(id: id, type: .geometry, schema: schema))
                    insertVisualPlaceholder(id)
                }
                drawingBaseImage = nil
                drawing = false
            }, onCancel: { drawingBaseImage = nil; editingAssetID = nil; drawing = false })
        }
        .interactiveDismissDisabled()
        .appAlert($alert)
    }

    private func save() {
        do {
            var updated = original
            if markdown != original.markdown || type.rawValue != original.questionType {
                let content = try RedoCollectionQuestionMarkup.parse(markdown, expectedType: type)
                updated.structuredContentJSON = String(decoding: try JSONEncoder().encode(content), as: UTF8.self)
            }
            updated.markdown = markdown
            updated.subject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
            updated.grade = grade.isEmpty ? nil : grade
            updated.questionType = type.rawValue
            updated.updatedAt = .now
            updated.visualAssetsJSON = String(decoding: try JSONEncoder().encode(visualAssets.map { asset -> RedoCollectionVisualAsset in
                var portable = asset
                portable.sourceImagePath = nil
                return portable
            }), as: UTF8.self)
            try store.saveQuestion(updated)
            dismiss()
        } catch { alert = AppAlert(title: "题目未保存", error: error) }
    }

    private func insertVisualPlaceholder(_ id: String) {
        let stem = RedoCollectionQuestionMarkup.wrappingPlainRecognition(markdown, type: type)
        markdown = RedoCollectionQuestionMarkup.insertingVisualPlaceholder(id, into: stem, atStemLine: insertionLine)
    }

    private var stemLineCount: Int {
        guard let start = markdown.range(of: ":::stem"), let end = markdown[start.upperBound...].range(of: "\n:::") else { return 1 }
        return max(1, markdown[start.upperBound..<end.lowerBound].components(separatedBy: .newlines).count)
    }
    private func remove(_ asset: RedoCollectionVisualAsset) {
        visualAssets.removeAll { $0.id == asset.id }
        markdown = markdown.replacingOccurrences(of: "{{visual:\(asset.id)}}", with: "")
    }
    private func beginDrawing(_ kind: RedoCollectionDrawingKind) {
        editingAssetID = nil
        drawingBaseImage = nil
        drawingSchema = RedoCollectionDrawingSchema.blank(kind)
        drawing = true
    }
    private func beginEditing(_ asset: RedoCollectionVisualAsset, schema: [String: RedoCollectionJSONValue]) {
        editingAssetID = asset.id
        drawingSchema = schema
        drawingBaseImage = asset.crop != nil ? original.croppedImageData.flatMap(UIImage.init(data:)).map { RedoCollectionVisualAssetImages.crop($0, asset: asset) } : nil
        drawing = true
    }
    private func beginTracing(_ asset: RedoCollectionVisualAsset, from image: UIImage) {
        editingAssetID = asset.id
        drawingSchema = RedoCollectionDrawingSchema.blank(.geometry)
        drawingBaseImage = RedoCollectionVisualAssetImages.crop(image, asset: asset)
        drawing = true
    }
}

extension RedoMistakeQuestion {
    var collectionVisualAssets: [RedoCollectionVisualAsset] {
        guard let data = visualAssetsJSON?.data(using: .utf8),
              let assets = try? JSONDecoder().decode([RedoCollectionVisualAsset].self, from: data) else { return [] }
        return assets.prefix(32).map { $0.validatedForDisplay() }
    }
}
