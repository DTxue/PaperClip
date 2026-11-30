import SwiftData
import SwiftUI

struct HomeDiaryDetailView: View {
    @Environment(\.modelContext) var modelContext
    @Environment(\.paperClipAppPalette) var palette
    @Environment(StudyTimerStore.self) var timerStore

    @Binding var selectedDate: Date
    @Binding var dataRevision: Int
    @Binding var alert: AppAlert?

    @State var dailyRecords: [StudyTimeRecord] = []
    @State var dayDiaryEntry: DiaryEntry?
    @State var activeSheet: StudyTimeSheetMode?
    @State var isShowingNewDiarySheet = false
    @State var newDiaryDraft = DiaryEntryEditableContent()

    private let cal = Calendar.current

    private var isViewingToday: Bool {
        cal.isDateInToday(selectedDate)
    }

    private var dailySnapshot: DailyStudyTimeSnapshot {
        DailyStudyTimeSnapshot(records: dailyRecords)
    }

    private var navigationTitleText: String {
        let base = selectedDate.formatted(.dateTime.year().month().day())
        return isViewingToday ? "\(base) · 今天" : base
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HomeStudyTimerCard(
                    isViewingToday: isViewingToday,
                    onStartTimer: startTimerOnToday,
                    onFinishTimer: finishTimerForRecording,
                    onOpenManualEntry: {
                        activeSheet = .manual(date: selectedDate, initialSubject: .chinese)
                    }
                )

                HomeDailyStudySummaryCard(snapshot: dailySnapshot)

                HomeSubjectCardsSection(
                    snapshot: dailySnapshot,
                    onAddSubject: { subject in
                        activeSheet = .manual(date: selectedDate, initialSubject: subject)
                    },
                    onEditRecord: { item in
                        activeSheet = .edit(item)
                    },
                    onDeleteRecord: { item in
                        deleteStudyTimeRecord(id: item.id)
                    }
                )

                diaryCardSection
            }
            .frame(maxWidth: 920, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(navigationTitleText)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    activeSheet = .manual(date: selectedDate, initialSubject: .chinese)
                } label: {
                    Label("手动补录", systemImage: "plus")
                }
                .buttonStyle(.bordered)
            }
        }
        .task(id: HomeDetailLoadKey(date: selectedDate, revision: dataRevision)) {
            refreshSelectedDayData()
        }
        .sheet(item: $activeSheet) { mode in
            StudyTimeRecordSheet(
                mode: mode,
                onSaveTimerFinish: saveTimerCompletion,
                onDiscardTimer: { timerStore.discard() },
                onSaveManual: saveManualStudyTime,
                onSaveEdit: updateStudyTime
            )
        }
        .sheet(isPresented: $isShowingNewDiarySheet) {
            NavigationStack {
                Form {
                    DiaryEntryEditorSections(content: $newDiaryDraft)
                }
                .navigationTitle(selectedDate.formatted(.dateTime.year().month().day()))
                .navigationBarTitleDisplayMode(.inline)
                .prominentSaveToolbar(
                    isSaveDisabled: !newDiaryDraft.hasInput,
                    onCancel: { isShowingNewDiarySheet = false },
                    onSave: saveNewDiaryEntry
                )
            }
        }
    }

    @ViewBuilder
    private var diaryCardSection: some View {
        if let entry = dayDiaryEntry {
            DiaryEntryDetailPane(
                entry: entry,
                isEmbedded: true,
                onChanged: {
                    dataRevision += 1
                },
                onDelete: {
                    refreshSelectedDayData()
                    dataRevision += 1
                }
            )
            .id(entry.id)
        } else {
            emptyDiaryCard
        }
    }

    private var emptyDiaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("学习日记")
                    .font(.headline)
                    .foregroundStyle(palette.primaryTextColor)

                Text(isViewingToday ? "今日未写" : "当天未写")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.secondaryTextColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(palette.chipBackgroundColor, in: Capsule())

                Spacer()

                Button {
                    newDiaryDraft.reset()
                    isShowingNewDiarySheet = true
                } label: {
                    Label("写日记", systemImage: "square.and.pencil")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Divider()

            VStack(spacing: 6) {
                Text(isViewingToday ? "今天还没有写学习日记" : "这一天没有写学习日记")
                    .font(.subheadline)
                    .foregroundStyle(palette.secondaryTextColor)
                Text("只记学习时间也没关系，想补充复盘或知识点时随时点击右上角“写日记”。")
                    .font(.caption)
                    .foregroundStyle(palette.tertiaryTextColor)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
        .padding(16)
        .background(palette.panelBackgroundColor, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(palette.borderColor.opacity(0.8))
        }
    }
}

private struct HomeDetailLoadKey: Equatable {
    let date: Date
    let revision: Int
}
