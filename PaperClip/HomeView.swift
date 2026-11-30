import SwiftData
import SwiftUI

enum DiaryListItem: Hashable {
    case today
    case entry(DiaryEntry)
}

struct HomeView: View {
    @Environment(\.modelContext) var modelContext

    @State var selectedDate: Date = Calendar.current.startOfDay(for: .now)
    @State var dataRevision = 0
    @State var weeklySnapshot: WeeklyStudyTimeSnapshot = .empty
    @State var knowledgeItems: [KnowledgeItemListRowData] = []
    @State var sidebarTab: HomeSidebarTab = .diary
    @State var selectedSubject = ""
    @State var selectedKnowledgeItem: KnowledgeItemListRowData? = nil
    @State var alert: AppAlert?

    var body: some View {
        PaperClipNavigationSplitView {
            HomeSidebarView(
                sidebarTab: $sidebarTab,
                selectedDate: $selectedDate,
                selectedSubject: $selectedSubject,
                alert: $alert,
                dataRevision: dataRevision,
                weeklySnapshot: weeklySnapshot,
                knowledgeSnapshot: knowledgeSnapshot,
                onDateSelected: handleDateSelected
            )
        } detail: {
            switch sidebarTab {
            case .diary:
                HomeDiaryDetailView(
                    selectedDate: $selectedDate,
                    dataRevision: $dataRevision,
                    alert: $alert
                )
            case .knowledge:
                HomeKnowledgeDetailView(
                    snapshot: knowledgeSnapshot,
                    selectedSubject: selectedSubject,
                    selectedKnowledgeItem: $selectedKnowledgeItem
                )
            }
        }
        .sheet(item: $selectedKnowledgeItem) { item in
            KnowledgeItemSheetLoader(itemID: item.id)
        }
        .appAlert($alert)
        .task(id: dataRevision) {
            refreshWeeklySnapshot()
        }
        .task(id: sidebarTab) {
            if sidebarTab == .knowledge {
                refreshKnowledgeItems()
            }
        }
    }
}
