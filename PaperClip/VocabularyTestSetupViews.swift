import SwiftUI

extension VocabularyTestView {
    func setupView(_ snapshot: VocabularyTestViewSnapshot) -> some View {
        let total = sessionSnapshot?.questions.count ?? snapshot.totalQuestionCount
        let completed = completedQuestionIDs(in: batches).count
        let remaining = max(0, total - completed)
        let title = handwritingTestKind == .englishDefinition ? "英文释义手写" : "默写"
        let actionTitle = remaining == 0 ? "查看待确认题" : (sessionSnapshot == nil ? "开始测验" : "继续测验")

        return Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(deck.title)
                        .font(.headline)
                    HStack {
                        Text(sessionSnapshot == nil
                            ? "共 \(total) 题"
                            : "已完成 \(completed) / \(total) 题")
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                        Spacer()
                    }
                    if sessionSnapshot != nil {
                        ProgressView(value: total == 0 ? 0 : Double(completed) / Double(total))
                            .accessibilityLabel("全场进度")
                            .accessibilityValue("\(completed) / \(total)")
                    }
                    Text("每批批阅，全部做完后结算。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)

                ForEach(VocabularyTestBatchPercent.allCases) { percent in
                    let count = percent.questionCount(totalQuestionCount: total, availableQuestionCount: remaining)
                    let isSelected = selectedBatchPercent == percent
                    Button {
                        selectedBatchPercent = percent
                    } label: {
                        HStack(spacing: 12) {
                            Text("\(percent.rawValue)%")
                                .font(.body.weight(.semibold))
                            Spacer()
                            Text("\(count) 题")
                                .font(.body.monospacedDigit())
                                .foregroundStyle(.secondary)
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                        }
                        .padding(.horizontal, 12)
                        .frame(minHeight: 48)
                        .background(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .disabled(count == 0)
                }
            } header: {
                Text("\(title)安排")
            }

            Section {
                Button {
                    if remaining == 0 {
                        isPreparingNextBatch = false
                    }
                    startTest()
                } label: {
                    Label(actionTitle, systemImage: remaining == 0 ? "checkmark.circle" : "play.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(remaining == 0 || selectedBatchPercent == nil)
            }
        }
        .controlSize(.large)
    }
}
