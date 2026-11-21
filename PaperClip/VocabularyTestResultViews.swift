import SwiftUI

struct VocabularyTestResultsView: View {
    let title: String
    let handwritingTestKind: VocabularyHandwritingTestKind
    let questions: [VocabularyGradedQuestion]
    @Binding var enlargedImage: IdentifiableImage?
    var onContinue: (() -> Void)? = nil
    var onRetryRecognition: (() -> Void)? = nil
    var onShowPendingReview: (() -> Void)? = nil
    var onAIReport: (() -> Void)? = nil
    var reviewVersion = 0
    var onManualReview: ((Int, Int, UUID, Int, Bool) -> Void)? = nil
    @State private var manualReviewQuestion: VocabularyGradedQuestion?
    var continueTitle = "继续下一批"
    var showsContinueAction = true

    private var score: Int {
        questions.filter { $0.item?.isCorrect == true }.count
    }

    private var recognitionFailureCount: Int {
        questions.filter { $0.item?.comment.hasPrefix("识别失败：") == true || $0.item?.comment == "未识别到答案" }.count
    }

    private var unansweredCount: Int {
        questions.filter { $0.item?.comment == "未作答" }.count
    }

    private var incorrectCount: Int {
        questions.filter {
            guard let item = $0.item else { return false }
            return !item.isCorrect && item.comment != "未作答"
                && item.comment != "未识别到答案" && !item.comment.hasPrefix("识别失败：")
        }.count
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                Divider()
                ForEach(questions) { question in
                    VocabularyTestQuestionResultRow(
                        question: question,
                        handwritingTestKind: handwritingTestKind,
                        enlargedImage: $enlargedImage,
                        onOpenManualReview: onManualReview == nil ? nil : { manualReviewQuestion = question }
                    )
                    Divider()
                }
                if questions.contains(where: {
                    guard let comment = $0.item?.comment else { return false }
                    return comment.hasPrefix("识别失败：") && !comment.contains("此默写类型需人工确认")
                }),
                   let onRetryRecognition {
                    Button("重新识别保留的笔迹", systemImage: "arrow.clockwise", action: onRetryRecognition)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal)
                }
                if let onAIReport {
                    Button("AI 评估", systemImage: "sparkles", action: onAIReport)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal)
                }
                if let onShowPendingReview {
                    Button("查看待确认题", systemImage: "hand.draw", action: onShowPendingReview)
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal)
                }
                if let onContinue, showsContinueAction {
                    Button(continueTitle, systemImage: continueTitle == "重试保存" ? "arrow.clockwise" : "arrow.right.circle.fill", action: onContinue)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)
                        .padding()
                }
            }
        }
        .sheet(item: $enlargedImage) { wrapper in
            VocabularyAnswerImagePreview(image: wrapper.image) {
                enlargedImage = nil
            }
        }
        .sheet(item: $manualReviewQuestion) { question in
            VocabularyTestAdultReviewSheet(question: question, handwritingTestKind: handwritingTestKind) { isCorrect in
                onManualReview?(question.batchID, question.submissionVersion, question.card.id, reviewVersion, isCorrect)
                manualReviewQuestion = nil
            }
        }
    }

    private var header: some View {
        let total = questions.count
        return VStack(spacing: 8) {
            Image(systemName: score * 5 >= total * 4 ? "checkmark.seal.fill" : "checklist")
                .font(.system(size: 48))
                .foregroundStyle(score * 5 >= total * 4 ? Color.green : Color.accentColor)
            Text(title)
                .font(.title.bold())
            HStack(spacing: 14) {
                resultCount("答对", score, .green)
                resultCount("答错", incorrectCount, .red)
                resultCount("空题", unansweredCount, Color.secondary)
                resultCount("识别失败", recognitionFailureCount, .orange)
            }
            .font(.subheadline)
        }
        .padding(.vertical, 28)
    }

    private func resultCount(_ title: String, _ count: Int, _ color: Color) -> some View {
        VStack(spacing: 3) {
            Text("\(count)").font(.headline.monospacedDigit())
            Text(title).font(.caption).foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct VocabularyTestAdultReviewSheet: View {
    let question: VocabularyGradedQuestion
    let handwritingTestKind: VocabularyHandwritingTestKind
    let onDecision: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var originalInk: UIImage?
    @State private var previewFailed = false

    var body: some View {
        NavigationStack {
            Form {
                Section("原始作答 · 第 \(question.globalIndex + 1) 题") {
                    Text(question.card.definition)
                    if let originalInk {
                        Image(uiImage: originalInk)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 300)
                    } else {
                        Button(previewFailed ? "预览失败，重新加载原笔迹" : "正在加载原笔迹…") {
                            Task { await loadInk() }
                        }
                        .disabled(!previewFailed)
                    }
                }
                Section("参考答案与复核") {
                    Text(handwritingTestKind == .englishDefinition
                        ? question.card.englishDefinition : question.card.term)
                    Text("请由成人核对原笔迹后确认。当前版本没有成人身份验证。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button("确认正确") { onDecision(true) }
                        .disabled(originalInk == nil)
                    Button("确认错误") { onDecision(false) }
                        .disabled(originalInk == nil)
                }
            }
            .navigationTitle("成人复核")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("关闭") { dismiss() } } }
            .task { await loadInk() }
        }
    }

    @MainActor
    private func loadInk() async {
        originalInk = await VocabularyHandwritingImageRenderer.render([question.drawing]).first ?? nil
        previewFailed = originalInk == nil
    }
}

struct VocabularyTestErrorView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            ContentUnavailableView {
                Label("批改失败", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("重新批改", systemImage: "arrow.clockwise") {
                    retry()
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}
