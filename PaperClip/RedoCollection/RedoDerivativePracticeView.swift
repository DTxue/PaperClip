import SwiftUI

extension RedoMistakeQuestion {
    var derivativeBatches: [DerivativeBatch] {
        guard let json = derivativeBatchesJSON else { return [] }
        return (try? JSONDecoder().decode([DerivativeBatch].self, from: Data(json.utf8))) ?? []
    }
}

struct RedoDerivativePracticeView: View {
    @ObservedObject var store: RedoMistakeLibraryStore
    let questionID: UUID
    private var question: RedoMistakeQuestion? { store.library.questions.first { $0.id == questionID } }
    @State private var count = 3
    @State private var provider: RedoCollectionAIProvider = .doubao
    @State private var task: Task<Void, Never>?
    @State private var progress = ""
    @State private var message: String?
    @State private var expanded = Set<UUID>()
    private var batches: [DerivativeBatch] { question?.derivativeBatches ?? [] }
    private var source: String { question?.contentMarkdown ?? "" }
    private var blocked: Bool { question == nil || (question?.visualAssetsJSON.map { $0 != "[]" && !$0.isEmpty } ?? false) || DerivativePolicy.needsVisual(source) }

    var body: some View {
        List {
            Section {
                Picker("AI 服务", selection: $provider) { ForEach(RedoCollectionAIProvider.allCases) { Text($0.rawValue).tag($0) } }.disabled(task != nil)
                Stepper("生成 \(count) 道", value: $count, in: 1...10).disabled(task != nil)
                Button("生成衍生题", systemImage: "sparkles") { generate() }.disabled(blocked || task != nil)
                if blocked { Text("暂不支持依赖图形、图片或图表的题目。").foregroundStyle(.secondary) }
                if task != nil {
                    ProgressView(progress)
                    Button("取消生成", role: .cancel) { task?.cancel() }
                }
            }
            Section {
                Text("围绕原题考点生成纯文字练习。支持数学模板的题目使用精确分数交叉验算，其余题目经过 AI 独立解题与复核，仍可能存在错误；主观题提供参考答案与评分要点。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(batches.filter { $0.items.contains { !$0.deleted } }.reversed()) { batch in
                Section {
                    ForEach(batch.items.filter { !$0.deleted }) { item in
                        VStack(alignment: .leading, spacing: 12) {
                            RedoMistakeMathPreview(markdown: "本题练习：" + item.skill, fontSize: 12, minimumHeight: 1, initialHeight: 24)
                            if item.verificationMethod == "exact-telescoping-v1" {
                                Label("已通过精确分数交叉验算", systemImage: "checkmark.seal").font(.caption).foregroundStyle(.secondary)
                            }
                            if isRepeated(item) {
                                Label("与原题或已有练习重复，请重新生成", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                            }
                            RedoMistakeMathPreview(markdown: item.stem, fontSize: 17)
                            DisclosureGroup("答案与解析", isExpanded: Binding(get: { expanded.contains(item.id) }, set: { if $0 { expanded.insert(item.id) } else { expanded.remove(item.id) } })) {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("参考答案").font(.subheadline.weight(.semibold))
                                    RedoMistakeMathPreview(markdown: AnswerMathFormatting.prepare(item.answer), fontSize: 17, minimumHeight: 26, initialHeight: 28)
                                    Text("解析").font(.subheadline.weight(.semibold))
                                    RedoMistakeMathPreview(markdown: AnswerMathFormatting.prepare(item.explanation), fontSize: 16, minimumHeight: 26, initialHeight: 28)
                                }.frame(maxWidth: .infinity, alignment: .leading)

                            }
                            HStack {
                                Button("重新生成") { generate(batchID: batch.id, itemID: item.id) }.disabled(blocked)
                                Spacer()
                                Button("删除", role: .destructive) { remove(batchID: batch.id, itemID: item.id) }
                            }.buttonStyle(.borderless).disabled(task != nil)
                        }.padding(.vertical, 6)
                    }
                    HStack {
                        Button("重新生成整批") { generate(batchID: batch.id) }.disabled(blocked)
                        Spacer()
                        Button("删除整批", role: .destructive) { remove(batchID: batch.id) }
                    }.buttonStyle(.borderless).disabled(task != nil)
                } header: { Text(batch.createdAt.formatted(date: .abbreviated, time: .shortened)) }
            }
        }
        .navigationTitle("衍生练习").navigationBarTitleDisplayMode(.inline)
        .onDisappear { task?.cancel() }
        .alert("衍生练习", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("好", role: .cancel) { message = nil } } message: { Text(message ?? "") }
    }

    private func isRepeated(_ item: DerivativeItem) -> Bool {
        var seen = [source]
        for previous in batches.flatMap(\.items) where !previous.deleted {
            if previous.id == item.id { return !DerivativePolicy.isNew(item.stem, excluding: seen) }
            seen.append(previous.stem)
        }
        return false
    }

    private func save(_ value: [DerivativeBatch]) throws {
        guard var updated = question else { throw RedoCollectionServiceError.message("原题已删除，未保存练习。") }
        if let json = updated.derivativeBatchesJSON {
            _ = try JSONDecoder().decode([DerivativeBatch].self, from: Data(json.utf8))
        }
        updated.derivativeBatchesJSON = String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
        updated.updatedAt = .now
        try store.saveQuestion(updated)
    }

    private func remove(batchID: UUID, itemID: UUID? = nil) {
        var value = batches
        guard let index = value.firstIndex(where: { $0.id == batchID }) else { return }
        for i in value[index].items.indices where itemID == nil || value[index].items[i].id == itemID { value[index].items[i].deleted = true }
        do { try save(value) } catch { message = "删除未保存：" + error.localizedDescription }
    }

    private func generate(batchID: UUID? = nil, itemID: UUID? = nil) {
        guard task == nil, !blocked, let question else { return }
        let original = source
        let originalSubject = question.subject
        let originalGrade = question.grade
        let originalType = question.questionType
        let amount = itemID != nil ? 1 : batchID.flatMap { id in batches.first { $0.id == id }?.items.filter { !$0.deleted }.count } ?? count
        let selectedProvider = provider
        let config = RedoCollectionConfigStore.load(selectedProvider)
        progress = "准备生成…"
        task = Task { @MainActor in
            defer { task = nil; progress = "" }
            do {
                let items = try await DerivativeService.generate(source: original, subject: originalSubject ?? "未设置", grade: originalGrade ?? "未设置", type: originalType, count: amount, excluding: batches.flatMap { $0.items.map(\.stem) }, provider: selectedProvider, config: config) { progress = $0 }
                try Task.checkCancellation()
                guard let current = self.question, source == original, current.subject == originalSubject, current.grade == originalGrade, current.questionType == originalType, !blocked else { throw RedoCollectionServiceError.message("原题已变更，本次结果未保存，请重新生成。") }
                // Replacement is atomic: keep the previous set if fewer replacements passed review.
                if batchID != nil && items.count != amount { throw RedoCollectionServiceError.message("本次仅 \(items.count)/\(amount) 道通过复核，已保留原练习，请重试。") }
                var value = batches
                if let batchID, let index = value.firstIndex(where: { $0.id == batchID }) {
                    for i in value[index].items.indices where itemID == nil || value[index].items[i].id == itemID { value[index].items[i].deleted = true }
                }
                let localTemplate = items.allSatisfy { $0.verificationMethod == "exact-telescoping-v1" }
                value.append(DerivativeBatch(provider: localTemplate ? "本地数学模板" : selectedProvider.rawValue, model: localTemplate ? "exact-telescoping-v1" : config.model, source: original, items: items))
                try save(value)
                if items.count < amount { message = "本次 \(items.count)/\(amount) 道通过复核并已保存，未通过的题目未展示。" }
            } catch is CancellationError { }
            catch { if !Task.isCancelled { message = error.localizedDescription } }
        }
    }
}
