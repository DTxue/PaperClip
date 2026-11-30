import SwiftUI

// MARK: - 日记日历侧边栏

struct DiaryCalendarView: View {
    let selectedDate: Date
    let dataRevision: Int
    @Binding var alert: AppAlert?
    let onSelectDate: (Date) -> Void

    @State private var displayedMonth: Date = Calendar.current.startOfMonth(for: Date())

    private let cal = Calendar.current

    private var isCurrentMonth: Bool {
        cal.isDate(displayedMonth, equalTo: Date(), toGranularity: .month)
    }

    private var monthLabel: String {
        DiaryCalendarSupport.monthLabel(for: displayedMonth)
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                Button { shiftMonth(by: -1) } label: {
                    Image(systemName: "chevron.left")
                        .font(.caption.weight(.semibold))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                Text(monthLabel)
                    .font(.subheadline.weight(.semibold))

                Spacer()

                if !isCurrentMonth || !cal.isDateInToday(selectedDate) {
                    Button("今天") {
                        let today = cal.startOfDay(for: Date())
                        displayedMonth = cal.startOfMonth(for: today)
                        onSelectDate(today)
                    }
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                    .buttonStyle(.plain)
                } else {
                    Color.clear.frame(width: 30, height: 14)
                }

                Button { shiftMonth(by: 1) } label: {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isCurrentMonth)
                .foregroundStyle(isCurrentMonth ? Color(.systemFill) : .primary)
            }

            DiaryCalendarWeekdayHeader()

            DiaryCalendarMonthGrid(
                displayedMonth: displayedMonth,
                selectedDate: selectedDate,
                dataRevision: dataRevision,
                alert: $alert,
                onSelectDate: onSelectDate
            )
            .id(displayedMonth)

            HStack(spacing: 14) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 6, height: 6)
                    Text("有学习时间")
                }
                HStack(spacing: 5) {
                    Circle()
                        .strokeBorder(Color.secondary, lineWidth: 1)
                        .frame(width: 6, height: 6)
                    Text("含日记")
                }
                Spacer()
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.top, 2)
        }
        .onChange(of: selectedDate) { _, newDate in
            let month = cal.startOfMonth(for: newDate)
            if !cal.isDate(displayedMonth, equalTo: month, toGranularity: .month) {
                displayedMonth = month
            }
        }
    }

    private func shiftMonth(by delta: Int) {
        guard let next = cal.date(byAdding: .month, value: delta, to: displayedMonth) else { return }
        if delta > 0, cal.compare(next, to: Date(), toGranularity: .month) == .orderedDescending { return }
        displayedMonth = cal.startOfMonth(for: next)
    }
}
