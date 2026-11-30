import Foundation
import SwiftData

extension ModelContext {
    func fetchStudyTimeRecord(id: UUID) throws -> StudyTimeRecord? {
        let descriptor = FetchDescriptor<StudyTimeRecord>(
            predicate: #Predicate<StudyTimeRecord> { record in
                record.id == id
            }
        )
        return try fetchFirst(descriptor)
    }

    func fetchStudyTimeRecords(
        on date: Date,
        calendar: Calendar = .current
    ) throws -> [StudyTimeRecord] {
        let startOfDay = calendar.startOfDay(for: date)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? date
        let descriptor = FetchDescriptor<StudyTimeRecord>(
            predicate: #Predicate<StudyTimeRecord> { record in
                record.date >= startOfDay && record.date < nextDay
            },
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        return try fetch(descriptor)
    }

    func fetchStudyTimeRecords(in interval: DateInterval) throws -> [StudyTimeRecord] {
        let start = interval.start
        let end = interval.end
        let descriptor = FetchDescriptor<StudyTimeRecord>(
            predicate: #Predicate<StudyTimeRecord> { record in
                record.date >= start && record.date < end
            },
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        return try fetch(descriptor)
    }

    func fetchStudyTimeRecordDays(
        inMonthContaining date: Date,
        calendar: Calendar = .current
    ) throws -> Set<Date> {
        let monthInterval = calendar.dateInterval(of: .month, for: date)
        let monthStart = monthInterval?.start ?? calendar.startOfDay(for: date)
        let nextMonthStart = monthInterval?.end
            ?? calendar.date(byAdding: .month, value: 1, to: monthStart)
            ?? date
        var descriptor = FetchDescriptor<StudyTimeRecord>(
            predicate: #Predicate<StudyTimeRecord> { record in
                record.date >= monthStart && record.date < nextMonthStart
            }
        )
        descriptor.propertiesToFetch = [\.date]
        let records = try fetch(descriptor)
        return Set(records.map { calendar.startOfDay(for: $0.date) })
    }

    @discardableResult
    func addStudyTimeRecord(
        date: Date,
        subject: StudyTimeSubject,
        durationMinutes: Int,
        activity: String,
        entryMethod: StudyTimeEntryMethod = .manual,
        durationSeconds: Int? = nil,
        startedAt: Date? = nil,
        endedAt: Date? = nil,
        calendar: Calendar = .current
    ) throws -> StudyTimeRecord {
        let record = StudyTimeRecord(
            date: date,
            subject: subject,
            durationMinutes: durationMinutes,
            activity: activity,
            entryMethod: entryMethod,
            durationSeconds: durationSeconds,
            startedAt: startedAt,
            endedAt: endedAt,
            calendar: calendar
        )
        insert(record)
        try saveOrRollbackIfNeeded()
        return record
    }

    func updateStudyTimeRecord(
        _ record: StudyTimeRecord,
        subject: StudyTimeSubject,
        durationMinutes: Int,
        activity: String
    ) throws {
        record.subjectRawValue = subject.rawValue
        record.durationMinutes = max(1, durationMinutes)
        record.activity = activity.trimmingCharacters(in: .whitespacesAndNewlines)
        record.updatedAt = .now
        try saveOrRollbackIfNeeded()
    }

    func deleteStudyTimeRecord(_ record: StudyTimeRecord) throws {
        delete(record)
        try saveOrRollbackIfNeeded()
    }
}
