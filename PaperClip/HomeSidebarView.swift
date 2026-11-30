import SwiftUI

enum HomeSidebarTab: String {
    case diary, knowledge
}

struct HomeSidebarView: View {
    @Binding var sidebarTab: HomeSidebarTab
    @Binding var selectedDate: Date
    @Binding var selectedSubject: String
    @Binding var alert: AppAlert?

    let dataRevision: Int
    let weeklySnapshot: WeeklyStudyTimeSnapshot
    let knowledgeSnapshot: HomeKnowledgeSnapshot
    let onDateSelected: (Date) -> Void

    var body: some View {
        List {
            Section {
                Picker("内容", selection: $sidebarTab) {
                    Text("时间与日记").tag(HomeSidebarTab.diary)
                    Text("知识库").tag(HomeSidebarTab.knowledge)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }

            if sidebarTab == .diary {
                Section {
                    DiaryCalendarView(
                        selectedDate: selectedDate,
                        dataRevision: dataRevision,
                        alert: $alert,
                        onSelectDate: onDateSelected
                    )
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 6, bottom: 4, trailing: 6))
                    .listRowSeparator(.hidden)
                }

                Section {
                    HomeWeeklyStudySummaryCard(snapshot: weeklySnapshot)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 6, bottom: 8, trailing: 6))
                        .listRowSeparator(.hidden)
                }
            } else {
                HomeKnowledgeSidebarRows(
                    snapshot: knowledgeSnapshot,
                    selectedSubject: $selectedSubject
                )
            }
        }
        .listStyle(.sidebar)
        .paperClipSidebarColumn(sidebarTitle)
        .navigationSplitViewColumnWidth(min: 240, ideal: 270)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 6) {
                    if sidebarTab == .diary {
                        Image(systemName: "house.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    Text(sidebarTitle)
                        .font(.headline)
                }
            }
        }
    }

    private var sidebarTitle: String {
        sidebarTab == .diary ? "主页" : "知识库"
    }
}
