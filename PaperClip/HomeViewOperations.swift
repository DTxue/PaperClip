import Foundation

extension HomeView {
    var knowledgeSnapshot: HomeKnowledgeSnapshot {
        HomeKnowledgeSnapshot(
            items: knowledgeItems,
            selectedSubject: selectedSubject
        )
    }

    func refreshKnowledgeItems() {
        do {
            knowledgeItems = try modelContext.fetchConfirmedKnowledgeItems(
                propertiesToFetch: KnowledgeItemListRowData.propertiesToFetch
            ).map(KnowledgeItemListRowData.init)
        } catch {
            knowledgeItems = []
            alert = AppAlert(title: "无法读取知识库", error: error)
        }
    }

    func refreshWeeklySnapshot(calendar: Calendar = .current, now: Date = .now) {
        let interval = StudyTimeCalendarWeek.weekInterval(containing: now, calendar: calendar)
        do {
            let records = try modelContext.fetchStudyTimeRecords(in: interval)
            weeklySnapshot = WeeklyStudyTimeSnapshot(
                weekInterval: interval,
                records: records,
                calendar: calendar
            )
        } catch {
            weeklySnapshot = WeeklyStudyTimeSnapshot(weekInterval: interval, items: [], calendar: calendar)
            alert = AppAlert(title: "无法读取本周学习统计", error: error)
        }
    }

    func handleDateSelected(_ date: Date) {
        selectedDate = Calendar.current.startOfDay(for: date)
    }
}
