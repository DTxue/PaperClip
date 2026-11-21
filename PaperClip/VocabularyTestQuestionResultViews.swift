import SwiftUI

struct VocabularyTestQuestionResultRow: View {
    let question: VocabularyGradedQuestion
    let handwritingTestKind: VocabularyHandwritingTestKind
    @Binding var enlargedImage: IdentifiableImage?
    var onManualReview: ((UUID, Bool) -> Void)? = nil
    @State private var restoredPreview: UIImage?
    @State private var previewFailed = false

    private var item: VocabularyGradingItem? {
        question.item
    }

    private var isCorrect: Bool {
        item?.isCorrect == true
    }

    private var isRecognitionFailure: Bool {
        item?.comment == "未识别到答案" || item?.comment.hasPrefix("识别失败：") == true
    }

    private var isUnanswered: Bool {
        item?.comment == "未作答" || (item == nil && !DrawingDataSupport.hasInk(question.drawing))
    }

    private var isSuspectedPunctuation: Bool {
        item?.comment.hasPrefix(VocabularyGradingPolicy.suspectedPunctuationCommentPrefix) == true
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            resultText
            answerImage
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .task(id: "\(question.id):\(question.drawing.strokes.count)") {
            if question.image == nil && DrawingDataSupport.hasInk(question.drawing) {
                await renderRestoredPreview()
            }
        }
    }

    private var resultText: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Label(
                    resultLabel,
                    systemImage: isSuspectedPunctuation
                        ? "questionmark.circle.fill"
                        : (isCorrect ? "checkmark.circle.fill" : (isRecognitionFailure ? "arrow.clockwise.circle.fill" : (isUnanswered ? "minus.circle.fill" : "xmark.circle.fill")))
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isSuspectedPunctuation || isRecognitionFailure ? Color.orange : (isCorrect ? Color.green : (isUnanswered ? Color.secondary : Color.red)))

                Spacer()

                Text("第 \(question.globalIndex + 1) 题")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            switch handwritingTestKind {
            case .spelling:
                Text(question.card.definition)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if VocabularyTestGradingRetryPolicy.mayRevealReferenceAnswer(for: item) {
                    Text(question.card.term)
                        .font(.body.weight(.semibold))
                }
            case .englishDefinition:
                Text(question.card.term)
                    .font(.body.weight(.semibold))
                if VocabularyTestGradingRetryPolicy.mayRevealReferenceAnswer(for: item) {
                    Text("参考释义：\(question.card.englishDefinition)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if let comment = item?.comment, !comment.isEmpty, comment != "正确" {
                Text(comment)
                    .font(.body)
                    .foregroundStyle(isSuspectedPunctuation || isRecognitionFailure ? Color.orange : Color.red)
            }

            if let recognized = item?.recognizedText,
               !recognized.isEmpty {
                Text("识别结果：\(recognized)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if isRecognitionFailure, let onManualReview {
                HStack {
                    Button("复核正确") { onManualReview(question.card.id, true) }
                        .buttonStyle(.bordered)
                    Button("复核错误") { onManualReview(question.card.id, false) }
                        .buttonStyle(.bordered)
                }
                .font(.caption)
            }
        }
    }

    @ViewBuilder
    private var answerImage: some View {
        if let image = question.image ?? restoredPreview {
            VocabularyAnswerThumbnail(image: image) {
                enlargedImage = IdentifiableImage(image)
            }
        } else if DrawingDataSupport.hasInk(question.drawing) {
            Button(previewFailed ? "原笔迹预览失败，重试" : "正在生成原笔迹预览…") {
                Task { await renderRestoredPreview() }
            }
            .disabled(!previewFailed)
            .frame(width: 180, height: 60)
        } else {
            Text(isRecognitionFailure ? "识别失败，笔迹已保留" : "未作答")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .frame(width: 180, height: 60)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    @MainActor
    private func renderRestoredPreview() async {
        let image = await VocabularyHandwritingImageRenderer.render([question.drawing]).first ?? nil
        restoredPreview = image
        previewFailed = image == nil
    }

    private var resultLabel: String {
        if isSuspectedPunctuation { return "疑似标点" }
        if isRecognitionFailure { return "识别失败" }
        if isUnanswered { return "未作答" }
        return isCorrect ? "正确" : "错误"
    }
}
