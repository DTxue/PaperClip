// Adapted from the local Redo project collection workflow.
import SwiftUI

struct RedoCollectionMarkdownEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var markdown: String
    @Binding var visualAssets: [RedoCollectionVisualAsset]
    var image: UIImage?
    var questionType: RedoCollectionQuestionType
    var onSave: () async -> Bool
    var onCancelAdd: () -> Void
    var onRerecognize: () -> Void
    var onCancelRerecognition: () -> Void = {}
    var recognitionRelocationWarning: String? = nil
    @State private var editing = false
    @State private var isSaving = false
    @State private var croppingOriginal = false
    @State private var insertionLine = 0
    @State private var drawing = false
    @State private var drawingSchema: [String: RedoCollectionJSONValue] = [:]
    @State private var editingAssetID: String?
    @State private var drawingBaseImage: UIImage?
    private var structureError: String? {
        do { _ = try RedoCollectionQuestionMarkup.parse(markdown, expectedType: questionType); return nil }
        catch { return error.localizedDescription }
    }
    var body: some View {
        NavigationStack {
            Form {
                if let recognitionRelocationWarning {
                    Section { Label(recognitionRelocationWarning, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                }
                if let image {
                    Section("原始题目截图") {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 260)
                        Button("从截图插入局部原图", systemImage: "crop") { croppingOriginal = true }
                    }
                }
                Section("题内题图") {
                    Picker("插入位置（题干行）", selection: $insertionLine) {
                        ForEach(0...max(1, stemLineCount), id: \.self) { line in
                            Text(line >= stemLineCount ? "题干末尾" : "第 \(line + 1) 行之前").tag(line)
                        }
                    }
                    HStack {
                        Menu {
                            Button("几何图") { beginDrawing(.geometry) }
                            Button("四象限图") { beginDrawing(.quadrant) }
                        } label: { Label("插入绘图", systemImage: "scribble.variable") }
                        Button("删除末尾题图", systemImage: "trash") { removeLastVisual() }.disabled(visualAssets.isEmpty)
                    }
                    ForEach(visualAssets) { asset in
                        HStack {
                            Text(asset.type == .originalImage ? "原图局部" : "手绘图")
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
                            } else if asset.type == .originalImage, let image {
                                Button("描图") { beginTracing(asset, from: image) }
                            }
                            Button("删除", role: .destructive) {
                                visualAssets.removeAll { $0.id == asset.id }
                                markdown = markdown.replacingOccurrences(of: "{{visual:\(asset.id)}}", with: "")
                            }
                        }
                    }
                }
                Section {
                    if editing {
                        TextEditor(text: $markdown).font(.system(.body, design: .monospaced)).frame(minHeight: 260)
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            if !visualAssets.isEmpty {
                                RedoCollectionVisualMarkdownPreview(markdown: RedoCollectionQuestionMarkup.displayMarkdown(markdown, expectedType: questionType), assets: visualAssets, fallbackImage: image, onRenderedSVG: { id, svg in
                                    for index in visualAssets.indices {
                                        if visualAssets[index].updateRenderedSVG(id: id, svg: svg) { break }
                                    }
                                })
                            } else {
                                RedoMistakeMathPreview(markdown: RedoCollectionQuestionMarkup.displayMarkdown(markdown, expectedType: questionType))
                            }
                        }
                            .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                    }
                } header: {
                    HStack {
                        Text("识别结果")
                        Spacer()
                        Button(editing ? "预览" : "编辑 Markdown") { editing.toggle() }
                    }
                } footer: {
                    if let structureError { Text("题目结构尚未通过校验：\(structureError)").foregroundStyle(.red) }
                    else { Text("题目结构已校验。公式以 LaTeX 保存并渲染。") }
                }
            }.formStyle(.grouped)
            .navigationTitle("检查识别结果").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Menu {
                        Button("放弃候选并返回") { onCancelRerecognition(); dismiss() }
                        Button("重新识别") { onRerecognize() }
                        Button("取消添加", role: .destructive) { onCancelAdd(); dismiss() }
                    } label: { Label("返回", systemImage: "chevron.left") }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isSaving ? "正在保存…" : "保存错题") {
                        guard !isSaving else { return }
                        isSaving = true
                        Task {
                            let saved = await onSave()
                            isSaving = false
                            if saved { dismiss() }
                        }
                    }.fontWeight(.semibold).disabled(structureError != nil || isSaving)
                }
            }
        }
        .fullScreenCover(isPresented: $croppingOriginal) {
            if let image {
                RedoCollectionManualCropEditor(image: image, initialSelection: .zero, initialDiagram: .zero, initialMasks: [], onConfirm: { rect, _, _ in
                    insertOriginal(crop: .init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height))
                    croppingOriginal = false
                }, onCancel: { croppingOriginal = false })
            }
        }
        .sheet(isPresented: $drawing) {
            RedoCollectionDrawingEditor(initial: drawingSchema, baseImage: drawingBaseImage, onApply: { schema in
                if let existingID = editingAssetID, let index = visualAssets.firstIndex(where: { $0.id == existingID }) {
                    visualAssets[index].schema = schema
                    visualAssets[index].renderedSVG = nil
                    visualAssets[index].type = .geometry
                    // The cropped source is an editor-only tracing layer. Formal rendering is toggled by displayMode.
                    visualAssets[index].showsOriginalBackground = false
                    visualAssets[index].backgroundOpacity = schema["backgroundOpacity"]?.number
                    visualAssets[index].displayMode = "drawing"
                    editingAssetID = nil
                } else {
                    let id = "drawing_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
                    visualAssets.append(RedoCollectionVisualAsset(id: id, type: .geometry, schema: schema))
                    markdown = RedoCollectionQuestionMarkup.insertingVisualPlaceholder(id, into: markdown, atStemLine: insertionLine)
                }
                drawingBaseImage = nil
                drawing = false
            }, onCancel: { drawingBaseImage = nil; editingAssetID = nil; drawing = false })
        }
        .interactiveDismissDisabled()
    }

    private var stemLineCount: Int {
        guard let start = markdown.range(of: ":::stem"), let end = markdown[start.upperBound...].range(of: "\n:::") else { return 1 }
        return max(1, markdown[start.upperBound..<end.lowerBound].components(separatedBy: .newlines).count)
    }

    private func insertOriginal(crop: RedoCollectionRecognizedVisual.Crop) {
        guard crop.isValid else { return }
        let id = "original_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        visualAssets.append(RedoCollectionVisualAsset(id: id, type: .originalImage, crop: crop))
        markdown = RedoCollectionQuestionMarkup.insertingVisualPlaceholder(id, into: markdown, atStemLine: insertionLine)
    }

    private func removeLastVisual() {
        guard let removed = visualAssets.popLast() else { return }
        markdown = markdown.replacingOccurrences(of: "{{visual:\(removed.id)}}", with: "")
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
        drawingBaseImage = asset.crop != nil ? image.map { RedoCollectionVisualAssetImages.crop($0, asset: asset) } : nil
        drawing = true
    }
    private func beginTracing(_ asset: RedoCollectionVisualAsset, from image: UIImage) {
        editingAssetID = asset.id
        drawingSchema = RedoCollectionDrawingSchema.blank(.geometry)
        drawingBaseImage = RedoCollectionVisualAssetImages.crop(image, asset: asset)
        drawing = true
    }
}

