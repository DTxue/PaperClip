import SwiftData
import SwiftUI

extension HomeDiaryDetailView {
    func refreshSelectedDayData(calendar: Calendar = .current) {
        do {
            dailyRecords = try modelContext.fetchStudyTimeRecords(on: selectedDate, calendar: calendar)
            dayDiaryEntry = try modelContext.fetchDiaryEntry(containing: selectedDate, calendar: calendar)
        } catch {
            dailyRecords = []
            dayDiaryEntry = nil
            alert = AppAlert(title: "无法读取当日学习记录", error: error)
        }
    }

    func startTimerOnToday() {
        let today = Calendar.current.startOfDay(for: .now)
        if !Calendar.current.isDate(selectedDate, inSameDayAs: today) {
            selectedDate = today
        }
        timerStore.start()
    }

    func finishTimerForRecording() {
        guard let completed = timerStore.finishForRecording() else { return }
        let targetDay = Calendar.current.startOfDay(for: completed.startedAt)
        if !Calendar.current.isDate(selectedDate, inSameDayAs: targetDay) {
            selectedDate = targetDay
        }
        activeSheet = .timerFinish(completed)
    }

    func saveTimerCompletion(
        session: CompletedStudyTimerSession,
        subject: StudyTimeSubject,
        activity: String
    ) -> Bool {
        let targetDate = Calendar.current.startOfDay(for: session.startedAt)
        do {
            try modelContext.addStudyTimeRecord(
                date: targetDate,
                subject: subject,
                durationMinutes: session.durationMinutes,
                activity: activity,
                entryMethod: .timer,
                durationSeconds: session.elapsedSeconds,
                startedAt: session.startedAt,
                endedAt: session.endedAt
            )
            timerStore.clearAfterSave()
            selectedDate = targetDate
            refreshSelectedDayData()
            dataRevision += 1
            return true
        } catch {
            alert = AppAlert(title: "无法保存计时记录", error: error)
            return false
        }
    }

    func saveManualStudyTime(
        date: Date,
        subject: StudyTimeSubject,
        minutes: Int,
        activity: String
    ) -> Bool {
        do {
            try modelContext.addStudyTimeRecord(
                date: date,
                subject: subject,
                durationMinutes: minutes,
                activity: activity,
                entryMethod: .manual
            )
            refreshSelectedDayData()
            dataRevision += 1
            return true
        } catch {
            alert = AppAlert(title: "无法保存学习时间", error: error)
            return false
        }
    }

    func updateStudyTime(
        recordID: UUID,
        subject: StudyTimeSubject,
        minutes: Int,
        activity: String
    ) -> Bool {
        do {
            guard let record = try modelContext.fetchStudyTimeRecord(id: recordID) else {
                refreshSelectedDayData()
                return true
            }
            try modelContext.updateStudyTimeRecord(
                record,
                subject: subject,
                durationMinutes: minutes,
                activity: activity
            )
            refreshSelectedDayData()
            dataRevision += 1
            return true
        } catch {
            alert = AppAlert(title: "无法更新学习记录", error: error)
            return false
        }
    }

    func deleteStudyTimeRecord(id: UUID) {
        do {
            guard let record = try modelContext.fetchStudyTimeRecord(id: id) else {
                refreshSelectedDayData()
                return
            }
            try modelContext.deleteStudyTimeRecord(record)
            refreshSelectedDayData()
            dataRevision += 1
        } catch {
            alert = AppAlert(title: "无法删除学习记录", error: error)
        }
    }

    func saveNewDiaryEntry() {
        guard newDiaryDraft.hasInput else { return }

        let entry = DiaryEntry(date: selectedDate)
        newDiaryDraft.apply(to: entry)
        entry.updatedAt = .now
        modelContext.insert(entry)
        do {
            try modelContext.saveOrRollbackIfNeeded()
            isShowingNewDiarySheet = false
            refreshSelectedDayData()
            dataRevision += 1
        } catch {
            alert = AppAlert(title: "无法保存日记", error: error)
        }
    }
}
