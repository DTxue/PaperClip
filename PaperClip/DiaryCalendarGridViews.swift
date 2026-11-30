import SwiftData
import SwiftUI

private let diaryCalendarColumns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

struct DiaryCalendarWeekdayHeader: View {
    var body: some View {
        LazyVGrid(columns: diaryCalendarColumns, spacing: 0) {
            ForEach(DiaryCalendarSupport.weekdayLabels, id: \.self) { label in
                Text(label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 2)
            }
        }
    }
}

struct DiaryCalendarMonthGrid: View {
    let displayedMonth: Date
    let selectedDate: Date
    let dataRevision: Int
    @Binding var alert: AppAlert?
    let onSelectDate: (Date) -> Void

    @Environment(\.modelContext) private var modelContext
    @State private var diaryDates: Set<Date> = []
    @State private var studyTimeDates: Set<Date> = []

    private let cal = Calendar.current

    init(
        displayedMonth: Date,
        selectedDate: Date,
        dataRevision: Int,
        alert: Binding<AppAlert?>,
        onSelectDate: @escaping (Date) -> Void
    ) {
        self.displayedMonth = displayedMonth
        self.selectedDate = selectedDate
        self.dataRevision = dataRevision
        _alert = alert
        self.onSelectDate = onSelectDate
    }

    private var calendarDays: [Date?] {
        DiaryCalendarSupport.calendarDays(for: displayedMonth, calendar: cal)
    }

    var body: some View {
        let days = calendarDays
        let now = Date()

        LazyVGrid(columns: diaryCalendarColumns, spacing: 2) {
            ForEach(days.indices, id: \.self) { index in
                let date = days[index]
                if let date {
                    let start = cal.startOfDay(for: date)
                    DiaryDateCell(
                        date: date,
                        isToday: cal.isDateInToday(date),
                        isSelected: cal.isDate(selectedDate, inSameDayAs: date),
                        hasStudyTime: studyTimeDates.contains(start),
                        hasDiary: diaryDates.contains(start),
                        isFuture: date > now
                    ) { onSelectDate(start) }
                } else {
                    Color.clear.frame(height: 35)
                }
            }
        }
        .task(id: CalendarRefreshKey(month: displayedMonth, revision: dataRevision)) {
            refreshMonthMarkers()
        }
    }

    private func refreshMonthMarkers() {
        do {
            let entries = try modelContext.fetchDiaryEntries(
                inMonthContaining: displayedMonth,
                calendar: cal,
                propertiesToFetch: DiaryCalendarEntryRowData.propertiesToFetch
            ).map(DiaryCalendarEntryRowData.init)
            diaryDates = Set(entries.map { cal.startOfDay(for: $0.date) })
            studyTimeDates = try modelContext.fetchStudyTimeRecordDays(
                inMonthContaining: displayedMonth,
                calendar: cal
            )
        } catch {
            diaryDates = []
            studyTimeDates = []
            alert = AppAlert(title: "无法读取日历记录", error: error)
        }
    }
}

private struct CalendarRefreshKey: Equatable {
    let month: Date
    let revision: Int
}
