import SwiftUI
import SwiftData

struct VocabularyStudySessionsView: View {
    let deck: VocabularyDeck

    @Environment(\.modelContext) private var modelContext
    @State private var sessions: [VocabularyStudySessionRowData] = []
    @State private var inProgressTests: [InProgressTestRowData] = []
    @State private var selectedSession: VocabularyStudySessionRowData?
    @State private var alert: AppAlert?

    private let sessionLimit = 100

    var body: some View {
        let snapshot = VocabularyStudySessionsSnapshot(sessions: sessions, limit: sessionLimit)

        Group {
            if snapshot.sessions.isEmpty && inProgressTests.isEmpty {
                ContentUnavailableView(
                    "暂无成绩",
                    systemImage: "chart.line.uptrend.xyaxis",
                    description: Text("完成学习或测验后，这里会显示每次学习的时长和正确率。")
                )
            } else {
                List {
                    if !inProgressTests.isEmpty {
                        Section("进行中") {
                            ForEach(inProgressTests) { item in
                                NavigationLink {
                                    VocabularyTestView(deck: deck, handwritingTestKind: item.testKind)
                                } label: {
                                    inProgressRow(item)
                                }
                            }
                        }
                    }

                    if !snapshot.sessions.isEmpty {
                        Section("汇总") {
                            LabeledContent("统计范围", value: snapshot.scopeTitle)
                            LabeledContent("总时长", value: VocabularyStudySessionFormat.duration(snapshot.totalDuration))
                            LabeledContent("平均正确率", value: VocabularyStudySessionFormat.percent(snapshot.averageAccuracy))
                        }

                        Section("历史记录") {
                            ForEach(snapshot.sessions) { session in
                                Button {
                                    selectedSession = session
                                } label: {
                                    VocabularyStudySessionRowView(session: session)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("成绩")
        .task {
            fetchRecentSessions()
        }
        .onAppear {
            fetchRecentSessions()
        }
        .appAlert($alert)
        .sheet(item: $selectedSession) { session in
            VocabularyStudySessionDetailLoader(sessionID: session.id) {
                selectedSession = nil
            }
        }
    }

    private func inProgressRow(_ item: InProgressTestRowData) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(item.title, systemImage: "checklist")
                    .font(.headline)
                Spacer()
                Text("进度 \(VocabularyStudySessionFormat.percent(item.progress))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Color.accentColor)
            }

            ProgressView(value: item.progress)
                .accessibilityLabel("\(item.title)进度")
                .accessibilityValue("\(item.completedCount) / \(item.totalCount)")

            HStack {
                Text(item.updatedAt, format: .dateTime.month().day().hour().minute())
                Text("·")
                Text("已完成 \(item.completedCount) / \(item.totalCount) 题")
                Text("·")
                Text("未完成")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func fetchRecentSessions() {
        do {
            sessions = try modelContext.fetchVocabularyScoreSessions(
                deckID: deck.id,
                limit: sessionLimit,
                propertiesToFetch: VocabularyStudySessionRowData.propertiesToFetch
            ).map(VocabularyStudySessionRowData.init)
            inProgressTests = try fetchInProgressTests()
        } catch {
            alert = AppAlert(title: "无法读取成绩记录", error: error)
            sessions = []
            inProgressTests = []
        }
    }

    private func fetchInProgressTests() throws -> [InProgressTestRowData] {
        let deckID = deck.id
        let descriptor = FetchDescriptor<VocabularyTestDraft>(
            predicate: #Predicate<VocabularyTestDraft> { $0.deckID == deckID },
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        let drafts = try modelContext.fetch(descriptor)
        var seenKinds = Set<VocabularyHandwritingTestKind>()
        var rows: [InProgressTestRowData] = []
        for draft in drafts {
            guard let session = draft.sessionSnapshot,
                  session.deckID == deckID,
                  session.version == VocabularyTestSessionSnapshot.currentVersion,
                  !session.questions.isEmpty,
                  seenKinds.insert(session.testKind).inserted else { continue }
            let completedCount = completedQuestionCount(in: draft.batches)
            rows.append(InProgressTestRowData(
                id: draft.id,
                testKind: session.testKind,
                title: session.testKind == .englishDefinition ? "英文释义手写" : "测验",
                completedCount: min(completedCount, session.questions.count),
                totalCount: session.questions.count,
                updatedAt: draft.updatedAt
            ))
        }
        return rows
    }

    private func completedQuestionCount(in batches: [VocabularyTestDraftBatchSnapshot]) -> Int {
        var completedCardIDs = Set<UUID>()
        let unresolvedComments: Set<String> = ["未作答", "未识别到答案", "批改结果缺失", "标准答案缺失"]
        for batch in batches where batch.status == VocabularyTestBatchStatus.graded.rawValue {
            guard let items = batch.result?.items else { continue }
            for (index, item) in items.enumerated() where batch.cardIDs.indices.contains(index) {
                let isUnresolved = unresolvedComments.contains(item.comment) || item.comment.hasPrefix("识别失败：")
                if item.isCorrect || item.comment == "人工复核错误" || (!isUnresolved && !item.recognizedText.isEmpty) {
                    completedCardIDs.insert(batch.cardIDs[index])
                }
            }
        }
        return completedCardIDs.count
    }

}

private struct InProgressTestRowData: Identifiable, Hashable {
    let id: UUID
    let testKind: VocabularyHandwritingTestKind
    let title: String
    let completedCount: Int
    let totalCount: Int
    let updatedAt: Date

    var progress: Double {
        guard totalCount > 0 else { return 0 }
        return Double(completedCount) / Double(totalCount)
    }
}
