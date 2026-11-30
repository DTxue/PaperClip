import Foundation

enum StudyTimeDurationFormatter {
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "M/d"
        return formatter
    }()

    static func fullText(minutes: Int) -> String {
        let safe = max(0, minutes)
        if safe == 0 { return "0 分钟" }
        let hours = safe / 60
        let mins = safe % 60
        if hours == 0 { return "\(mins) 分钟" }
        if mins == 0 { return "\(hours) 小时" }
        return "\(hours) 小时 \(mins) 分钟"
    }

    static func compactText(minutes: Int) -> String {
        let safe = max(0, minutes)
        if safe == 0 { return "0m" }
        let hours = safe / 60
        let mins = safe % 60
        if hours == 0 { return "\(mins)m" }
        if mins == 0 { return "\(hours)h" }
        return "\(hours)h\(mins)m"
    }

    static func clockText(seconds: Int) -> String {
        let safe = max(0, seconds)
        let hours = safe / 3600
        let mins = (safe % 3600) / 60
        let secs = safe % 60
        return String(format: "%02d:%02d:%02d", hours, mins, secs)
    }

    static func shortClockText(seconds: Int) -> String {
        let safe = max(0, seconds)
        let mins = safe / 60
        let secs = safe % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    static func exactMinutesSecondsText(seconds: Int) -> String {
        let safe = max(0, seconds)
        let hours = safe / 3600
        let mins = (safe % 3600) / 60
        let secs = safe % 60
        if hours > 0 {
            return "\(hours) 小时 \(mins) 分 \(secs) 秒"
        }
        return "\(mins) 分 \(secs) 秒"
    }

    static func timeText(for date: Date) -> String {
        timeFormatter.string(from: date)
    }

    static func timeRangeText(startedAt: Date?, endedAt: Date?) -> String? {
        guard let startedAt, let endedAt else { return nil }
        return "\(timeFormatter.string(from: startedAt))–\(timeFormatter.string(from: endedAt))"
    }

    static func shortDateText(for date: Date) -> String {
        shortDateFormatter.string(from: date)
    }
}

enum StudyTimeCalendarWeek {
    static func mondayFirstCalendar(from base: Calendar = .current) -> Calendar {
        var calendar = base
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 1
        return calendar
    }

    static func weekInterval(containing date: Date, calendar base: Calendar = .current) -> DateInterval {
        let calendar = mondayFirstCalendar(from: base)
        let dayStart = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: dayStart)
        let daysFromMonday = (weekday - 2 + 7) % 7
        let start = calendar.date(byAdding: .day, value: -daysFromMonday, to: dayStart) ?? dayStart
        let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
        return DateInterval(start: start, end: end)
    }

    static func rangeLabel(for interval: DateInterval, calendar: Calendar = .current) -> String {
        let lastDay = calendar.date(byAdding: .second, value: -1, to: interval.end) ?? interval.end
        return "\(StudyTimeDurationFormatter.shortDateText(for: interval.start))–\(StudyTimeDurationFormatter.shortDateText(for: lastDay))"
    }
}

struct StudyTimeRecordItem: Identifiable, Equatable, Sendable {
    let id: UUID
    let date: Date
    let subject: StudyTimeSubject
    let durationMinutes: Int
    let durationSeconds: Int?
    let startedAt: Date?
    let endedAt: Date?
    let entryMethod: StudyTimeEntryMethod
    let activity: String

    init(
        id: UUID = UUID(),
        date: Date,
        subject: StudyTimeSubject,
        durationMinutes: Int,
        durationSeconds: Int? = nil,
        startedAt: Date? = nil,
        endedAt: Date? = nil,
        entryMethod: StudyTimeEntryMethod = .manual,
        activity: String
    ) {
        self.id = id
        self.date = date
        self.subject = subject
        self.durationMinutes = max(1, durationMinutes)
        self.durationSeconds = durationSeconds
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.entryMethod = entryMethod
        let trimmed = activity.trimmingCharacters(in: .whitespacesAndNewlines)
        self.activity = trimmed.isEmpty ? "自主学习" : trimmed
    }

    init(record: StudyTimeRecord) {
        self.init(
            id: record.id,
            date: record.date,
            subject: record.subject,
            durationMinutes: record.durationMinutes,
            durationSeconds: record.durationSeconds,
            startedAt: record.startedAt,
            endedAt: record.endedAt,
            entryMethod: record.entryMethod,
            activity: record.displayActivity
        )
    }

    var sourceDescription: String {
        if entryMethod == .timer {
            return StudyTimeDurationFormatter.timeRangeText(startedAt: startedAt, endedAt: endedAt) ?? "计时"
        }
        return "手动补录"
    }
}

struct StudyTimeSubjectTotal: Identifiable, Equatable, Sendable {
    let subject: StudyTimeSubject
    let minutes: Int

    var id: StudyTimeSubject { subject }
}

struct DailyStudyTimeSnapshot: Equatable, Sendable {
    let totalMinutes: Int
    let recordCount: Int
    let itemsBySubject: [StudyTimeSubject: [StudyTimeRecordItem]]
    let activeSubjects: [StudyTimeSubject]
    let emptySubjects: [StudyTimeSubject]
    let subjectTotals: [StudyTimeSubjectTotal]

    init(items: [StudyTimeRecordItem]) {
        var grouped: [StudyTimeSubject: [StudyTimeRecordItem]] = [:]
        var subtotals: [StudyTimeSubject: Int] = [:]
        var total = 0

        for item in items {
            grouped[item.subject, default: []].append(item)
            subtotals[item.subject, default: 0] += item.durationMinutes
            total += item.durationMinutes
        }

        var active: [StudyTimeSubject] = []
        var empty: [StudyTimeSubject] = []
        var totals: [StudyTimeSubjectTotal] = []

        for subject in StudyTimeSubject.allCases {
            let subjectItems = grouped[subject] ?? []
            if subjectItems.isEmpty {
                empty.append(subject)
            } else {
                active.append(subject)
                totals.append(StudyTimeSubjectTotal(subject: subject, minutes: subtotals[subject] ?? 0))
            }
        }

        self.totalMinutes = total
        self.recordCount = items.count
        self.itemsBySubject = grouped
        self.activeSubjects = active
        self.emptySubjects = empty
        self.subjectTotals = totals
    }

    init(records: [StudyTimeRecord]) {
        self.init(items: records.map(StudyTimeRecordItem.init))
    }

    func items(for subject: StudyTimeSubject) -> [StudyTimeRecordItem] {
        itemsBySubject[subject] ?? []
    }

    func subtotalMinutes(for subject: StudyTimeSubject) -> Int {
        subjectTotals.first { $0.subject == subject }?.minutes ?? 0
    }
}

struct WeeklyStudyTimeSnapshot: Equatable, Sendable {
    let weekInterval: DateInterval
    let rangeLabel: String
    let totalMinutes: Int
    let activeDayCount: Int
    let subjectTotals: [StudyTimeSubjectTotal]

    static let empty = WeeklyStudyTimeSnapshot(
        weekInterval: StudyTimeCalendarWeek.weekInterval(containing: .now),
        items: [],
        calendar: .current
    )

    init(
        weekInterval: DateInterval,
        items: [StudyTimeRecordItem],
        calendar: Calendar = .current
    ) {
        self.weekInterval = weekInterval
        self.rangeLabel = StudyTimeCalendarWeek.rangeLabel(for: weekInterval, calendar: calendar)

        var total = 0
        var daysWithRecords: Set<Date> = []
        var subtotals: [StudyTimeSubject: Int] = [:]

        for item in items {
            let day = calendar.startOfDay(for: item.date)
            daysWithRecords.insert(day)
            total += item.durationMinutes
            subtotals[item.subject, default: 0] += item.durationMinutes
        }

        self.totalMinutes = total
        self.activeDayCount = daysWithRecords.count
        self.subjectTotals = StudyTimeSubject.allCases.map { subject in
            StudyTimeSubjectTotal(subject: subject, minutes: subtotals[subject] ?? 0)
        }
    }

    init(
        weekInterval: DateInterval,
        records: [StudyTimeRecord],
        calendar: Calendar = .current
    ) {
        self.init(
            weekInterval: weekInterval,
            items: records.map(StudyTimeRecordItem.init),
            calendar: calendar
        )
    }
}
