import SwiftUI

struct VocabularyMasteryCardRow: View {
    let row: VocabularyMasteryRowData
    let kind: VocabularyDeckKind

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 14) {
                VocabularyMasteryDirectionView(title: kind == .dictationChinese || kind == .dictationOther ? "默写" : "测验", mastery: row.spelling)
                if kind == .word {
                    Divider()
                    VocabularyMasteryDirectionView(title: "英文释义手写", mastery: row.englishDefinition)
                }
            }
            .padding(.vertical, 8)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(row.card.term).font(.headline)
                Text(row.card.definition)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Text(statusTitle(row.spelling.status))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(statusColor(row.spelling.status))
            }
            .padding(.vertical, 4)
        }
    }

    private func statusTitle(_ status: VocabularyTestMasteryStatus) -> String {
        switch status {
        case .unmeasured: "未测"
        case .reinforce: "待巩固"
        case .mastered: "已掌握"
        }
    }

    private func statusColor(_ status: VocabularyTestMasteryStatus) -> Color {
        switch status {
        case .unmeasured: .secondary
        case .reinforce: .orange
        case .mastered: .green
        }
    }
}
