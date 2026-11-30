import SwiftUI
import Combine
import PencilKit
import UniformTypeIdentifiers

@MainActor
final class RedoMistakeLibraryStore: ObservableObject {
    @Published private(set) var library = RedoMistakeLibrary()
    @Published private(set) var isLoaded = false
    @Published var alert: AppAlert?
    private let persistence = RedoMistakeLibraryPersistence(
        url: AppStorageDirectory.root.appendingPathComponent("RedoMistakeLibrary/library.json")
    )

    func load() {
        guard !isLoaded else { return }
        do {
            library = try persistence.load()
            isLoaded = true
        } catch { alert = AppAlert(title: "无法读取错题库", error: error) }
    }

    func importFile(_ url: URL) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            var candidate = library
            let count = try candidate.merge(Data(contentsOf: url))
            try commit(candidate)
            alert = AppAlert(title: "导入完成", message: "新增 \(count) 道题，已有 ID 的题目已跳过。")
        } catch { alert = AppAlert(title: "导入失败", error: error) }
    }

    func save(_ work: RedoMistakeWork, completed: Bool = false) throws {
        var candidate = library
        candidate.saveWork(work, completed: completed)
        try commit(candidate)
    }

    func saveQuestion(_ question: RedoMistakeQuestion) throws {
        var candidate = library
        try candidate.saveQuestion(question)
        try commit(candidate)
    }

    func deleteQuestion(id: UUID) throws {
        var candidate = library
        candidate.deleteQuestion(id: id)
        try commit(candidate)
    }

    private func commit(_ candidate: RedoMistakeLibrary) throws {
        guard isLoaded else { throw CocoaError(.fileReadUnknown) }
        // ponytail: 原子保存整份 JSON；题库规模显著增大时再拆分不可变题目与作答文件。
        try persistence.save(candidate)
        library = candidate
    }
}

struct RedoMistakeLibraryView: View {
    @StateObject private var store = RedoMistakeLibraryStore()
    @State private var importing = false
    @State private var collecting = false
    @State private var exporting = false
    @State private var exportDocument: RedoMistakeExportDocument?
    @State private var search = ""
    @State private var grade = ""
    @State private var practicing: RedoMistakeQuestion?

    private var subjects: [String] {
        Set(gradeQuestions.map(\.subjectTitle)).sorted()
    }

    private var gradeQuestions: [RedoMistakeQuestion] {
        store.library.questions.filter { grade.isEmpty || $0.grade == grade }
    }

    private var matchingQuestions: [RedoMistakeQuestion] {
        gradeQuestions.filter {
            $0.displayMarkdown.localizedCaseInsensitiveContains(search)
                || $0.questionType.localizedCaseInsensitiveContains(search)
                || $0.subjectTitle.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Picker("年级", selection: $grade) {
                    Text("全部年级").tag("")
                    ForEach(RedoCollectionSchoolGrade.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                if !search.isEmpty {
                    ForEach(matchingQuestions) { question in
                        NavigationLink {
                            RedoMistakeDetailView(store: store, questionID: question.id, onPractice: { practicing = $0 })
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                RedoMistakeListRowPreview(markdown: question.displayMarkdown)
                                Text("\(question.subjectTitle) · \(question.questionType)").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    ForEach(subjects, id: \.self) { subject in
                        NavigationLink {
                            RedoMistakeSubjectView(store: store, subject: subject, grade: grade)
                        } label: {
                            HStack {
                                Label(subject, systemImage: Subject(rawValue: subject)?.sfSymbol ?? "folder")
                                Spacer()
                                Text("\(gradeQuestions.filter { $0.subjectTitle == subject }.count) 题")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .searchable(text: $search, prompt: "搜索题目、题型或学科")
            .overlay {
                if !search.isEmpty && matchingQuestions.isEmpty {
                    ContentUnavailableView.search(text: search)
                } else if subjects.isEmpty && grade.isEmpty {
                    ContentUnavailableView("错题库", systemImage: "text.book.closed", description: Text("拍照或从相册选择图片，框选、识别并整理错题；也可导入 Redo 错题 JSON。题目将按学科分类。"))
                }
            }
            .navigationTitle("错题库")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink(destination: RedoCollectionStandaloneDrawingView()) {
                        Label("绘图", systemImage: "scribble.variable")
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("收集错题", systemImage: "plus.viewfinder") { collecting = true }
                        .disabled(!store.isLoaded)
                }
                ToolbarItem(placement: .secondaryAction) {
                    Menu {
                        Button("导入 Redo JSON", systemImage: "square.and.arrow.down") { importing = true }
                        Button("导出错题 JSON", systemImage: "square.and.arrow.up") { prepareExport() }
                        NavigationLink("批量练习", destination: RedoMistakeBatchSelectionView(store: store))
                        NavigationLink("错题收集设置", destination: RedoCollectionSettingsView())
                    } label: { Label("更多", systemImage: "ellipsis") }
                    .disabled(!store.isLoaded)
                }
                if !store.isLoaded {
                    ToolbarItem(placement: .secondaryAction) { Button("重新读取") { store.load() } }
                }
            }
            .task { store.load() }
            .fullScreenCover(item: $practicing) { question in
                RedoMistakePracticeView(store: store, question: question)
            }
            .fullScreenCover(isPresented: $collecting) {
                RedoCollectionView(onCancel: { collecting = false }, store: store)
            }
            .fileExporter(isPresented: $exporting, document: exportDocument, contentType: .json, defaultFilename: "PaperClip-错题库") { result in
                if case .failure(let error) = result { store.alert = AppAlert(title: "导出失败", error: error) }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url): store.importFile(url)
                case .failure(let error): store.alert = AppAlert(title: "无法导入", error: error)
                }
            }
        }
        .appAlert($store.alert)
    }

    private func prepareExport() {
        do {
            exportDocument = RedoMistakeExportDocument(data: try JSONEncoder().encode(
                RedoMistakeExport(formatVersion: 1, questions: store.library.questions)
            ))
            exporting = true
        } catch { store.alert = AppAlert(title: "导出失败", error: error) }
    }
}

private struct RedoMistakeListRowPreview: View {
    let markdown: String

    var body: some View {
        RedoMistakeMathPreview(markdown: markdown, fontSize: 15, minimumHeight: 28, initialHeight: 44)
            .frame(maxHeight: 96, alignment: .top)
            .clipped()
            .allowsHitTesting(false)
    }
}

private struct RedoMistakeSubjectView: View {
    @ObservedObject var store: RedoMistakeLibraryStore
    let subject: String
    let grade: String
    @State private var practicing: RedoMistakeQuestion?

    var body: some View {
        List(store.library.questions.filter { $0.subjectTitle == subject && (grade.isEmpty || $0.grade == grade) }) { question in
            NavigationLink {
                RedoMistakeDetailView(store: store, questionID: question.id, onPractice: { practicing = $0 })
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    RedoMistakeListRowPreview(markdown: question.displayMarkdown)
                    HStack {
                        Text(question.questionType)
                        if store.library.drafts.contains(where: { $0.questionID == question.id }) { Text("作答中") }
                        let count = store.library.attempts.filter { $0.questionID == question.id }.count
                        if count > 0 { Text("已做 \(count) 次") }
                    }.font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle(subject)
        .fullScreenCover(item: $practicing) { question in
            RedoMistakePracticeView(store: store, question: question)
        }
    }
}

struct RedoMistakeQuestionContent: View {
    let question: RedoMistakeQuestion
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            RedoCollectionVisualMarkdownPreview(markdown: question.contentMarkdown,
                                               assets: question.collectionVisualAssets,
                                               fallbackImage: question.croppedImageData.flatMap(UIImage.init(data:)), fontSize: 19)
            if let data = question.croppedImageData, let image = UIImage(data: data) {
                DisclosureGroup("题目参考图") {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            } else if let visuals = question.visualAssetsJSON, visuals != "[]", !visuals.isEmpty {
                Label("此题包含图形，但导出文件没有参考图片。", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct RedoMistakePracticeView: View {
    @ObservedObject var store: RedoMistakeLibraryStore
    let question: RedoMistakeQuestion
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var work: RedoMistakeWork
    @State private var drawing: PKDrawing
    @State private var clock: RedoMistakeTimer
    @State private var alert: AppAlert?
    @State private var isFinished = false
    private let drawingIsUnreadable: Bool
    private let onCompleted: (() -> Void)?
    private let batchProgress: String?

    init(store: RedoMistakeLibraryStore, question: RedoMistakeQuestion, batchProgress: String? = nil, onCompleted: (() -> Void)? = nil) {
        self.batchProgress = batchProgress
        self.onCompleted = onCompleted
        self.store = store
        self.question = question
        let work = store.library.drafts.first { $0.questionID == question.id } ?? RedoMistakeWork(questionID: question.id)
        _work = State(initialValue: work)
        if work.drawing.isEmpty {
            _drawing = State(initialValue: PKDrawing())
            drawingIsUnreadable = false
        } else if let restored = try? PKDrawing(data: work.drawing) {
            _drawing = State(initialValue: restored)
            drawingIsUnreadable = false
        } else {
            _drawing = State(initialValue: PKDrawing())
            drawingIsUnreadable = true
        }
        _clock = State(initialValue: RedoMistakeTimer(elapsed: work.elapsed))
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                if geometry.size.width >= 800 {
                    HStack(spacing: 0) {
                        ScrollView { RedoMistakeQuestionContent(question: question).padding() }
                            .frame(width: geometry.size.width * 0.45)
                        Divider()
                        answerArea
                    }
                } else {
                    VStack(spacing: 0) {
                        ScrollView { RedoMistakeQuestionContent(question: question).padding() }
                            .frame(maxHeight: geometry.size.height * 0.4)
                        Divider()
                        answerArea
                    }
                }
            }
            .navigationTitle(batchProgress ?? "\(question.subjectTitle) · \(question.questionType)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(drawingIsUnreadable ? "关闭" : "保存退出") {
                        if drawingIsUnreadable { dismiss(); return }
                        clock.pause()
                        if save() { dismiss() }
                    }
                }
                ToolbarItem(placement: .principal) {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(RedoMistakeTimer.label(clock.elapsed(at: context.date)))
                            .monospacedDigit().accessibilityLabel("本题用时")
                    }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button(clock.isRunning ? "暂停" : "继续") {
                        if clock.isRunning { clock.pause() } else { clock.start() }
                        if !save() { clock.pause() }
                    }.disabled(scenePhase != .active || drawingIsUnreadable)
                    Button("完成本题") {
                        clock.pause()
                        if save(completed: true) {
                            if let onCompleted { onCompleted() } else { dismiss() }
                        }
                    }.disabled(drawingIsUnreadable)
                }
            }
        }
        .interactiveDismissDisabled()
        .appAlert($alert)
        .task {
            guard !drawingIsUnreadable else {
                alert = AppAlert(title: "无法读取草稿笔迹", message: "原草稿已保留，未被覆盖。请关闭后重试或从整库备份恢复。")
                return
            }
            if scenePhase == .active { clock.start() }
            if !save() { clock.pause() }
            // 定期保存用时；答案与笔迹在每次变化时保存。
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                if clock.isRunning, !save() { clock.pause() }
            }
        }
        .onChange(of: work.answer) { _, _ in if !save() { clock.pause() } }
        .onChange(of: drawing) { _, _ in if !save() { clock.pause() } }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { clock.pause(); _ = save() }
        }
    }

    private var answerArea: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("文字答案（可选）", text: $work.answer, axis: .vertical)
                .lineLimit(2...5).textFieldStyle(.roundedBorder)
                .disabled(!clock.isRunning || drawingIsUnreadable)
            Text(clock.isRunning ? "Apple Pencil 手写作答" : "计时已暂停，点击“继续”恢复")
                .font(.caption).foregroundStyle(.secondary)
            PencilDrawingCanvas(drawing: $drawing, isEnabled: clock.isRunning && !drawingIsUnreadable,
                                backgroundColor: .systemBackground,
                                accessibilityLabel: "错题作答纸", toolAutosaveName: "RedoMistakePractice")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }.padding()
    }

    private func save(completed: Bool = false) -> Bool {
        guard !isFinished else { return true }
        guard !drawingIsUnreadable else { return false }
        var snapshot = work
        snapshot.drawing = drawing.dataRepresentation()
        snapshot.elapsed = clock.elapsed()
        do {
            try store.save(snapshot, completed: completed)
            if completed { isFinished = true }
            return true
        } catch {
            if alert == nil { alert = AppAlert(title: "作答未保存，请重试", error: error) }
            return false
        }
    }
}
