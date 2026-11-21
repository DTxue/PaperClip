import SwiftUI
import SwiftData
import PencilKit
import UIKit

struct VocabularyStudySessionItemRow: View {
    let item: VocabularyStudySessionItem
    let showsRecognizedText: Bool
    var sessionID: UUID? = nil
    @Environment(\.modelContext) private var modelContext
    @State private var handwritingImages: [UIImage] = []
    @State private var isCorrecting = false

    private var isSuspectedPunctuation: Bool {
        item.comment.hasPrefix(VocabularyGradingPolicy.suspectedPunctuationCommentPrefix)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(
                isSuspectedPunctuation ? "疑似标点" : (item.isCorrect ? "正确" : "错误"),
                systemImage: isSuspectedPunctuation
                    ? "questionmark.circle.fill"
                    : (item.isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isSuspectedPunctuation ? Color.orange : (item.isCorrect ? Color.green : Color.red))

            Text(item.prompt)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(item.expectedAnswer)
                .font(.body.weight(.semibold))

            if showsRecognizedText, let recognizedText {
                LabeledContent(item.isCorrect ? "识别结果" : "错误内容") {
                    Text(recognizedText)
                        .multilineTextAlignment(.trailing)
                }
            }
            if !item.comment.isEmpty, item.comment != "正确" {
                Text(item.comment)
                    .font(.subheadline)
                    .foregroundStyle(isSuspectedPunctuation ? Color.orange : (item.isCorrect ? Color.secondary : Color.red))
            }
            if item.handwritingAttemptID != nil {
                if !handwritingImages.isEmpty {
                    ScrollView(.horizontal) {
                        HStack {
                            ForEach(handwritingImages.indices, id: \.self) { index in
                                VStack(spacing: 4) {
                                    Image(uiImage: handwritingImages[index])
                                        .resizable()
                                        .scaledToFit()
                                        .frame(maxWidth: 260, maxHeight: 110)
                                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
                                    Text(index == 0 ? "原笔迹" : "订正 \(index)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .accessibilityLabel("本题原始笔迹与订正笔迹")
                }
                if let sessionID {
                    Button("重写这一题", systemImage: "pencil.tip.crop.circle") { isCorrecting = true }
                        .buttonStyle(.bordered)
                        .sheet(isPresented: $isCorrecting) {
                            VocabularyHandwritingCorrectionView(sessionID: sessionID, item: item)
                        }
                }
            }
        }
        .padding(.vertical, 6)
        .task(id: "\(item.handwritingAttemptID?.uuidString ?? ""):\(item.correctionAttemptIDs?.count ?? 0)") {
            loadHandwriting()
        }
    }

    private func loadHandwriting() {
        guard let originalID = item.handwritingAttemptID else { handwritingImages = []; return }
        let correctionIDs = item.correctionAttemptIDs ?? []
        let IDs = [originalID] + correctionIDs
        var images: [UIImage] = []
        for ID in IDs {
            let descriptor = FetchDescriptor<VocabularyHandwritingAttempt>(
                predicate: #Predicate<VocabularyHandwritingAttempt> { $0.id == ID }
            )
            guard let attempt = try? modelContext.fetch(descriptor).first,
                  attempt.cardID == item.cardID,
                  let drawing = try? PKDrawing(data: attempt.drawingData),
                  !drawing.bounds.isNull, drawing.bounds.width > 0, drawing.bounds.height > 0 else { continue }
            images.append(drawing.image(from: drawing.bounds, scale: 1))
        }
        handwritingImages = images
    }

    private var recognizedText: String? {
        let recognized = item.recognizedText.trimmingCharacters(in: .whitespacesAndNewlines)
        return recognized.isEmpty ? nil : recognized
    }
}

struct VocabularyMetricTile: View {
    let value: String
    let label: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(color)
            Text(value)
                .font(.title.bold())
                .monospacedDigit()
            Text(label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).stroke(.quaternary) }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label)：\(value)")
    }
}
