import SwiftUI

struct RedoMistakeBatchSelectionView: View {
    @ObservedObject var store: RedoMistakeLibraryStore
    @State private var selected = Set<UUID>()
    @State private var grade = ""
    @State private var subject = ""
    @State private var queue: [RedoMistakeQuestion] = []
    @State private var presenting = false
    private var filtered: [RedoMistakeQuestion] {
        store.library.questions.filter {
            (grade.isEmpty || $0.grade == grade) && (subject.isEmpty || $0.subjectTitle == subject)
        }
    }
    var body: some View {
        List {
            Section {
                Picker("学科", selection: $subject) {
                    Text("全部学科").tag("")
                    ForEach(Array(Set(store.library.questions.map(\.subjectTitle))).sorted(), id: \.self) { Text($0).tag($0) }
                }
                Picker("年级", selection: $grade) {
                    Text("全部年级").tag("")
                    ForEach(RedoCollectionSchoolGrade.allCases) { Text($0.rawValue).tag($0.rawValue) }
                }
                Button("选择当前全部题目") { selected.formUnion(filtered.map(\.id)) }
                Button("取消选择") { selected.removeAll() }
            }
            ForEach(filtered) { question in
                Button {
                    if selected.contains(question.id) { selected.remove(question.id) }
                    else { selected.insert(question.id) }
                } label: {
                    HStack {
                        Image(systemName: selected.contains(question.id) ? "checkmark.circle.fill" : "circle")
                        VStack(alignment: .leading) {
                            Text(question.displayMarkdown).lineLimit(3)
                            Text([question.subjectTitle, question.grade ?? "未设置年级", question.questionType].joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }.buttonStyle(.plain)
            }
        }
        .navigationTitle("批量练习")
        .toolbar {
            Button("开始练习（\(selected.count)）") {
                queue = store.library.questions.filter { selected.contains($0.id) }
                presenting = !queue.isEmpty
            }.disabled(selected.isEmpty)
        }
        .fullScreenCover(isPresented: $presenting) {
            RedoMistakeBatchPracticeView(store: store, questions: queue)
        }
    }
}

private struct RedoMistakeBatchPracticeView: View {
    @ObservedObject var store: RedoMistakeLibraryStore
    let questions: [RedoMistakeQuestion]
    @State private var index = 0
    @State private var elapsed: TimeInterval = 0
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Group {
            if questions.indices.contains(index) {
                RedoMistakePracticeView(store: store, question: questions[index], batchProgress: "\(index + 1) / \(questions.count)") {
                    elapsed += store.library.attempts.last { $0.questionID == questions[index].id }?.elapsed ?? 0
                    index += 1
                }
                .id(questions[index].id)
            } else {
                NavigationStack {
                    VStack(spacing: 20) {
                        Image(systemName: "checkmark.circle.fill").font(.largeTitle).foregroundStyle(.green)
                        Text("全部完成").font(.title)
                        Text("已完成 \(questions.count) 题，总用时 \(RedoMistakeTimer.label(elapsed))")
                        Button("完成") { dismiss() }.buttonStyle(.borderedProminent)
                    }.navigationTitle("批量练习")
                }
            }
        }.interactiveDismissDisabled()
    }
}
