import SwiftUI
import PencilKit

struct VocabularyTestBatchCheckView: View {
    let batch: VocabularyTestBatch
    let onSelectQuestion: (Int) -> Void
    let onReturnToAnswering: () -> Void
    let onSubmitBatch: () -> Void

    private var writtenCount: Int {
        batch.drawings.filter(DrawingDataSupport.hasInk).count
    }

    private var blankQuestionNumbers: [Int] {
        batch.cards.indices.compactMap { index in
            guard !batch.drawings.indices.contains(index) || !DrawingDataSupport.hasInk(batch.drawings[index]) else { return nil }
            return batch.questionNumbers.indices.contains(index) ? batch.questionNumbers[index] : batch.startIndex + index + 1
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("检查本批")
                    .font(.largeTitle.bold())
                Text("已写 \(writtenCount) / \(batch.cards.count) 题")
                    .font(.title3.monospacedDigit())
                if !blankQuestionNumbers.isEmpty {
                    Text("空题：\(blankQuestionNumbers.map(String.init).joined(separator: "、"))")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
            }

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(batch.cards.indices, id: \.self) { index in
                        let hasInk = batch.drawings.indices.contains(index) && DrawingDataSupport.hasInk(batch.drawings[index])
                        let number = batch.questionNumbers.indices.contains(index) ? batch.questionNumbers[index] : batch.startIndex + index + 1
                        VocabularyPencilOnlyActionButton(
                            title: "第 \(number) 题 · \(hasInk ? "已写" : "空题，返回作答")",
                            systemImage: hasInk ? "checkmark.circle" : "arrow.uturn.backward.circle",
                            action: { onSelectQuestion(index) }
                        )
                        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                        .padding(.horizontal, 12)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }

            HStack(spacing: 12) {
                VocabularyPencilOnlyActionButton(
                    title: "返回作答",
                    systemImage: "pencil",
                    action: onReturnToAnswering
                )
                .frame(maxWidth: .infinity, minHeight: 48)
                VocabularyPencilOnlyActionButton(
                    title: blankQuestionNumbers.isEmpty ? "确认批阅本批" : "批阅已写题，空题留待补写",
                    systemImage: "checkmark.circle.fill",
                    action: onSubmitBatch
                )
                .frame(maxWidth: .infinity, minHeight: 48)
            }
        }
        .padding(24)
    }
}
