// Adapted from the local Redo project collection workflow.
import SwiftUI
import PhotosUI
import CoreTransferable
import UniformTypeIdentifiers
import UIKit

private struct RedoCollectionPickedPhotoFile: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            let extensionName = received.file.pathExtension.isEmpty ? "image" : received.file.pathExtension
            let destination = FileManager.default.temporaryDirectory.appendingPathComponent("Redo-\(UUID().uuidString).\(extensionName)")
            try FileManager.default.copyItem(at: received.file, to: destination)
            return RedoCollectionPickedPhotoFile(url: destination)
        }
    }
}

private struct RecognitionSnapshot {
    let markdown: String
    let assets: [RedoCollectionVisualAsset]
    let crop: UIImage?
    let raw: String
    let prompt: String
    let version: String
}

struct RedoCollectionView: View {
    var onCancel: () -> Void
    @ObservedObject var store: RedoMistakeLibraryStore
    @State private var saveError: AppAlert?
    @State private var selectedItem: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var recognizedCropImage: UIImage?
    @State private var questionRegionPreview: UIImage?
    @State private var sourceName: String?
    @State private var type: RedoCollectionQuestionType? = nil
    @State private var grade: RedoCollectionSchoolGrade = .middle1
    @State private var subject: RedoCollectionSchoolSubject = .mathematics
    @State private var provider: RedoCollectionAIProvider = .doubao
    @State private var selection: CGRect = .zero
    @State private var diagramSelection: CGRect = .zero
    @State private var maskSelections: [CGRect] = []
    @State private var isCameraPresented = false
    @State private var showInitialCrop = false
    @State private var isImporting = false
    @State private var isLoading = false
    @State private var recognitionStatus = "正在识别…"
    @State private var errorMessage: String?
    @State private var showEditor = false
    @State private var preRerecognition: RecognitionSnapshot?
    @State private var recognitionRelocationWarning: String?
    @State private var markdown = ""
    @State private var visualAssets: [RedoCollectionVisualAsset] = []
    @State private var rawResponse = ""
    @State private var activePrompt = ""
    @State private var promptVersion = ""
    @State private var imageLoadID = UUID()
    @State private var pendingQuestionID = UUID()

    var body: some View {
        NavigationStack {
            Form {
                if let image {
                    Section("题目照片") {
                        if let questionPreview = questionRegionPreview {
                            LabeledContent("题目区域") {
                                Image(uiImage: questionPreview).resizable().scaledToFit().frame(maxHeight: 240)
                            }
                        } else {
                            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 240)
                        }
                        if selection.isEmpty {
                            Text("请先框选一道题目")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        if !selection.isEmpty {
                            LabeledContent("题图", value: diagramSelection.isEmpty ? "无图" : "有图")
                        }
                        Button(selection.isEmpty ? "框选题干" : "调整框选", systemImage: "crop") { showInitialCrop = true }.disabled(isLoading || isImporting)
                        Button("重新选择照片", systemImage: "photo") { cleanupImages(); self.image = nil; sourceName = nil; selectedItem = nil }.disabled(isLoading || isImporting)
                    }
                    Section("识别选项") {
                        Picker("年级", selection: $grade) {
                            ForEach(RedoCollectionSchoolGrade.allCases) { Text($0.rawValue).tag($0) }
                        }
                        Picker("学科", selection: $subject) {
                            ForEach(RedoCollectionSchoolSubject.allCases) { Text($0.rawValue).tag($0) }
                        }.disabled(isLoading)
                        Picker("题型", selection: $type) {
                            Text("请选择").tag(RedoCollectionQuestionType?.none)
                            ForEach(RedoCollectionQuestionType.allCases) { Text($0.rawValue).tag(Optional($0)) }
                        }.disabled(isLoading)
                        LabeledContent("识别服务", value: "豆包")
                    }
                    Section {
                        Button(action: recognize) {
                            if isLoading { HStack { ProgressView(); Text(recognitionStatus) } }
                            else { Label("开始识别", systemImage: "sparkles") }
                        }.frame(maxWidth: .infinity).disabled(isLoading || sourceName == nil || type == nil || selection.isEmpty)
                    }
                } else {
                    Section {
                        Button { isCameraPresented = true } label: { Label("拍摄题目", systemImage: "camera") }.disabled(!UIImagePickerController.isSourceTypeAvailable(.camera) || isImporting)
                        PhotosPicker(selection: $selectedItem, matching: .images) {
                            Label("从相册选择", systemImage: "photo.on.rectangle")
                        }.disabled(isImporting)
                    } header: { Text("添加错题") } footer: { Text("拍摄或选择照片后，可在全屏照片上缩放并框选题目。") }
                }
            }.formStyle(.grouped)
            .navigationTitle("添加错题").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消", action: cancelAdding).disabled(isLoading || isImporting)
                }
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(destination: RedoCollectionSettingsView()) {
                        Label("收集设置", systemImage: "gearshape")
                    }.disabled(isLoading || isImporting)
                }
            }
            .onChange(of: selectedItem) { _, item in
                guard let item else { return }
                Task { await importPhoto(item) }
            }
            .fullScreenCover(isPresented: $isCameraPresented) {
                RedoCollectionCameraCaptureView(onImage: { captured in isCameraPresented = false; setImage(captured) })
                    .ignoresSafeArea()
            }
            .fullScreenCover(isPresented: $showInitialCrop) {
                if let image {
                    RedoCollectionManualCropEditor(image: image, initialSelection: selection, initialDiagram: diagramSelection,
                                                   initialMasks: maskSelections, offersDiagramMode: true, onConfirm: { questionRect, diagramRect, masks in
                        selection = questionRect
                        diagramSelection = diagramRect
                        maskSelections = masks
                        questionRegionPreview = RedoCollectionCropGeometry.renderCroppedImage(from: image, rect: questionRect,
                                                                                               masks: masks + (diagramRect.isEmpty ? [] : [diagramRect]))
                        showInitialCrop = false
                    }, onCancel: { showInitialCrop = false })
                }
            }
            .sheet(isPresented: $showEditor) { if let type { RedoCollectionMarkdownEditor(markdown: $markdown, visualAssets: $visualAssets, image: recognizedCropImage, questionType: type, onSave: saveQuestion, onCancelAdd: cancelAdding, onRerecognize: recognize, onCancelRerecognition: cancelRerecognition, recognitionRelocationWarning: recognitionRelocationWarning).appAlert($saveError) } }
            .alert("识别遇到问题", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
                Button("重试识别") { errorMessage = nil; recognize() }
                Button("返回调整", role: .cancel) { errorMessage = nil }
            } message: { Text(errorMessage ?? "") }
        }
        .interactiveDismissDisabled()
    }
    private func cleanupImages() {
        RedoCollectionLocalFiles.remove(sourceName)
        visualAssets.forEach { RedoCollectionLocalFiles.remove($0.sourceImagePath) }
    }
    private func cancelAdding() {
        imageLoadID = UUID()
        pendingQuestionID = UUID()
        cleanupImages()
        sourceName = nil
        image = nil
        recognizedCropImage = nil
        selectedItem = nil
        selection = .zero
        maskSelections = []; diagramSelection = .zero
        markdown = ""
        visualAssets = []
        type = nil
        onCancel()
    }
    private func discardSelectedImage() {
        showInitialCrop = false
        RedoCollectionLocalFiles.remove(sourceName)
        sourceName = nil
        image = nil
        selection = .zero
        diagramSelection = .zero
    }
    @MainActor private func importPhoto(_ item: PhotosPickerItem) async {
        isImporting = true
        do {
            guard let photoFile = try await item.loadTransferable(type: RedoCollectionPickedPhotoFile.self) else {
                throw RedoCollectionServiceError.message("无法读取这张照片，请换一张图片重试。")
            }
            defer { try? FileManager.default.removeItem(at: photoFile.url) }
            guard let selectedImage = await RedoCollectionLocalFiles.downsampledImageOffMain(from: photoFile.url) else {
                throw RedoCollectionServiceError.message("无法读取这张照片，请换一张图片重试。")
            }
            setImage(selectedImage)
        } catch {
            isImporting = false
            errorMessage = "读取相册照片失败：\(error.localizedDescription)"
        }
    }
    private func setImage(_ image: UIImage) {
        imageLoadID = UUID()
        let requestID = imageLoadID
        isImporting = true
        sourceName = nil
        self.image = nil
        recognizedCropImage = nil
        visualAssets = []
        markdown = ""
        questionRegionPreview = nil
        Task {
            let upright = await RedoCollectionLocalFiles.normalizedOffMain(image)
            guard requestID == imageLoadID else { return }
            self.image = upright
            selection = .zero
            questionRegionPreview = nil
            maskSelections = []
            diagramSelection = .zero
            let savedName = await RedoCollectionLocalFiles.saveOffMain(upright)
            guard requestID == imageLoadID else { RedoCollectionLocalFiles.remove(savedName); return }
            sourceName = savedName
            isImporting = false
            if savedName == nil { errorMessage = "图片保存失败，请重新选择照片。" }
            else { showInitialCrop = true }
        }
    }
    private func recognize() {
        guard let type else { errorMessage = "请先选择题型。"; return }
        guard let image, sourceName != nil, RedoCollectionCropGeometry.isValidQuestion(selection) else { errorMessage = "请先在图片上拖动选框，选中题干。"; return }
        if showEditor && preRerecognition == nil {
            preRerecognition = RecognitionSnapshot(markdown: markdown, assets: visualAssets, crop: recognizedCropImage,
                                                   raw: rawResponse, prompt: activePrompt, version: promptVersion)
        }
        let stemRect = RedoCollectionCropGeometry.imagePointRect(from: selection, imageSize: image.size)
        let diagram = diagramSelection
        let hasDiagram = RedoCollectionCropGeometry.isValidQuestion(diagram)
        let sourceRegion = hasDiagram ? selection.union(diagram) : selection
        let sourceRect = RedoCollectionCropGeometry.imagePointRect(from: sourceRegion, imageSize: image.size)
        let masks = (maskSelections + (hasDiagram ? [diagram] : [])).map {
            RedoCollectionCropGeometry.imagePointRect(from: $0, imageSize: image.size)
        }
        let isNewDraft = recognizedCropImage == nil
        isLoading = true
        recognitionStatus = "正在识别题目文字…"
        Task {
            do {
                guard let crop = await RedoCollectionLocalFiles.cropOffMain(image, rect: sourceRect),
                      let ocrImage = await RedoCollectionLocalFiles.cropOffMain(RedoCollectionLocalFiles.masking(image, rects: masks), rect: stemRect) else {
                    isLoading = false
                    errorMessage = "题目裁剪失败，请重新框选。"
                    return
                }
                var diagramAsset: RedoCollectionVisualAsset?
                if isNewDraft && hasDiagram {
                    let diagramRect = RedoCollectionCropGeometry.imagePointRect(from: diagram, imageSize: image.size)
                    guard let data = await RedoCollectionWhiteboardImage.cleanedJPEG(image, rect: diagramRect) else {
                        throw RedoCollectionServiceError.message("无法处理题图，请调整框选后重试。")
                    }
                    let crop = RedoCollectionRecognizedVisual.Crop(
                        x: (diagram.minX - sourceRegion.minX) / sourceRegion.width,
                        y: (diagram.minY - sourceRegion.minY) / sourceRegion.height,
                        width: diagram.width / sourceRegion.width, height: diagram.height / sourceRegion.height
                    )
                    diagramAsset = RedoCollectionVisualAsset(id: "question_diagram", type: .originalImage,
                                                            crop: crop, cleanedImageData: data)
                }
                let config = RedoCollectionConfigStore.load(provider)
                let prompt = UserDefaults.standard.string(forKey: "redoCollection.prompt.\(type.rawValue)") ?? RedoCollectionPromptLibrary.defaults[type] ?? ""
                let result = try await RedoCollectionOCRService.recognize(image: ocrImage, type: type, provider: provider, config: config, prompt: prompt,
                                                             progress: { message in
                    DispatchQueue.main.async { recognitionStatus = message }
                })
                let carriedAssets = visualAssets
                let relocation = RedoCollectionQuestionMarkup.relocatingVisualPlaceholders(from: markdown, to: result.markdown)
                markdown = diagramAsset.map { RedoCollectionQuestionMarkup.ensuringVisualPlaceholder($0.id, in: relocation.markdown) }
                    ?? relocation.markdown
                rawResponse = result.raw; activePrompt = prompt; promptVersion = "OCR_\(type.rawValue)_V3_TEXT_ONLY"
                visualAssets = carriedAssets + (diagramAsset.map { [$0] } ?? [])
                if isNewDraft { recognizedCropImage = crop }
                isLoading = false
                showEditor = true
                if !relocation.unmatchedIDs.isEmpty {
                    recognitionRelocationWarning = "题图位置未能匹配（\(relocation.unmatchedIDs.joined(separator: "、"))）。请编辑题干，为这些资产重新插入 {{visual:资产 ID}} 占位符后再保存。"
                } else {
                    recognitionRelocationWarning = nil
                }
            } catch { isLoading = false; errorMessage = error.localizedDescription }
        }
    }

    private func cancelRerecognition() {
        if let old = preRerecognition {
            markdown = old.markdown; visualAssets = old.assets; recognizedCropImage = old.crop
            rawResponse = old.raw; activePrompt = old.prompt; promptVersion = old.version
        }
        preRerecognition = nil
        recognitionRelocationWarning = nil
    }
    private func downsizedCloudImage(_ image: UIImage) -> UIImage {
        ImageRenderSupport.normalizedOpaqueImage(image, maximumDimension: 1800)
    }

    private func saveQuestion() async -> Bool {
        guard let type, let recognizedCropImage else { return false }
        do {
            guard RedoCollectionQuestionMarkup.hasOneToOneVisualAssets(markdown, assetIDs: visualAssets.map(\.id)) else {
                throw RedoCollectionServiceError.message("题图占位符与题图资产不匹配，请先在题干中重新落位。")
            }
            let content = try RedoCollectionQuestionMarkup.parse(markdown, expectedType: type)
            guard let data = downsizedCloudImage(recognizedCropImage).jpegData(compressionQuality: 0.88) else {
                throw RedoCollectionServiceError.message("无法编码题目图片，识别结果已保留，请重试。")
            }
            let portableAssets = visualAssets.map { asset -> RedoCollectionVisualAsset in
                var copy = asset
                copy.sourceImagePath = nil
                return copy
            }
            let config = RedoCollectionConfigStore.load(provider)
            let question = RedoMistakeQuestion(
                id: pendingQuestionID, questionType: type.rawValue, subject: subject.rawValue, markdown: markdown,
                createdAt: .now, updatedAt: .now, croppedImageData: data,
                structuredContentJSON: String(decoding: try JSONEncoder().encode(content), as: UTF8.self),
                visualAssetsJSON: String(decoding: try JSONEncoder().encode(portableAssets), as: UTF8.self),
                aiProvider: provider.rawValue, aiModel: config.model, promptVersion: promptVersion,
                prompt: activePrompt, rawAIResponse: rawResponse, grade: grade.rawValue
            )
            try store.saveQuestion(question)
            preRerecognition = nil
            cleanupImages()
            showEditor = false
            onCancel()
            return true
        } catch {
            saveError = AppAlert(title: "错题未保存", error: error)
            return false
        }
    }
}
private struct RedoCollectionCameraCaptureView: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(onImage: onImage, dismiss: dismiss) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        picker.modalPresentationStyle = .fullScreen
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {
        context.coordinator.onImage = onImage
        context.coordinator.dismiss = dismiss
    }

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        var onImage: (UIImage) -> Void
        var dismiss: DismissAction
        init(onImage: @escaping (UIImage) -> Void, dismiss: DismissAction) {
            self.onImage = onImage
            self.dismiss = dismiss
        }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let image = info[.originalImage] as? UIImage else { dismiss(); return }
            // UIImagePickerController returns the photo with its orientation metadata.
            // Rasterize it before handing it to the crop selector so pixels and crop
            // coordinates share the same upright coordinate space.
            let upright = RedoCollectionLocalFiles.normalized(image)
            onImage(upright)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { dismiss() }
    }
}
