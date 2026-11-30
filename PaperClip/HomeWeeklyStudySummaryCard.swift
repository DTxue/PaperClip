import SwiftUI

struct HomeWeeklyStudySummaryCard: View {
    @Environment(\.paperClipAppPalette) private var palette

    let snapshot: WeeklyStudyTimeSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("本周累计学习")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryTextColor)

                Text(snapshot.rangeLabel)
                    .font(.caption2)
                    .foregroundStyle(palette.tertiaryTextColor)
                    .monospacedDigit()

                Spacer()

                Text("\(snapshot.activeDayCount) 天有记录")
                    .font(.caption2)
                    .foregroundStyle(palette.secondaryTextColor)
                    .monospacedDigit()
            }

            Text(StudyTimeDurationFormatter.fullText(minutes: snapshot.totalMinutes))
                .font(.title2.bold())
                .foregroundStyle(palette.primaryTextColor)
                .monospacedDigit()

            VStack(spacing: 6) {
                ForEach(snapshot.subjectTotals) { total in
                    weeklySubjectRow(total)
                }
            }
        }
        .padding(12)
        .background(palette.panelBackgroundColor, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(palette.borderColor.opacity(0.75))
        }
    }

    private func weeklySubjectRow(_ total: StudyTimeSubjectTotal) -> some View {
        let ratio: Double = snapshot.totalMinutes > 0
            ? Double(total.minutes) / Double(snapshot.totalMinutes)
            : 0

        return HStack(spacing: 8) {
            Text(total.subject.title)
                .font(.caption)
                .foregroundStyle(palette.secondaryTextColor)
                .frame(width: 28, alignment: .leading)

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(palette.rowBackgroundColor)
                    if total.minutes > 0 {
                        Capsule()
                            .fill(total.subject.tintColor)
                            .frame(width: max(6, proxy.size.width * ratio))
                    }
                }
            }
            .frame(height: 6)

            Text(StudyTimeDurationFormatter.compactText(minutes: total.minutes))
                .font(.caption)
                .foregroundStyle(palette.secondaryTextColor)
                .monospacedDigit()
                .frame(width: 40, alignment: .trailing)
        }
        .frame(height: 16)
    }
}
