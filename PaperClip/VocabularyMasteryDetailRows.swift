import SwiftUI

struct VocabularyMasteryDirectionView: View {
    let title: String
    let mastery: VocabularyTestMastery

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold))
            LabeledContent("状态", value: statusTitle)
            LabeledContent("累计答对", value: "\(mastery.correctCount)")
            LabeledContent("累计答错", value: "\(mastery.incorrectCount)")
            if mastery.status == .reinforce {
                LabeledContent("连续答对", value: "\(mastery.consecutiveCorrectCount) / 3")
            }
        }
    }

    private var statusTitle: String {
        switch mastery.status {
        case .unmeasured: "未测"
        case .reinforce: "待巩固"
        case .mastered: "已掌握"
        }
    }
}
