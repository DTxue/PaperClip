import SwiftUI
import SwiftData

struct StatisticsView: View {
    let isActive: Bool

    @Environment(\.modelContext) private var modelContext
    @State private var snapshot = StatisticsSnapshot.empty
    @State private var alert: AppAlert?
    @State private var folderAuthorization: LearningReportFolderAuthorizationState?
    @State private var folderAuthorizationLoaded = false
    @State private var reportFolderSelection: ReportFolderSelection?

    private struct ReportFolderSelection: Identifiable {
        let id = UUID()
        let authorization: LearningReportFolderAuthorizationState
    }

    init(isActive: Bool = true) {
        self.isActive = isActive
    }

    var body: some View {
        statisticsDetail
        .onAppear {
            refreshSnapshotIfActive()
        }
        .task(id: isActive) {
            refreshSnapshotIfActive()
        }
        .appAlert($alert)
    }

    @ViewBuilder
    private var statisticsDetail: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 12) {
                learningReportFolderCard
                vocabularySummaryCard(snapshot.vocabularySummary)
            }
            .frame(maxWidth: 980, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.visible)
        .navigationTitle("今日英语统计")
        .navigationBarTitleDisplayMode(.large)
        .sheet(item: $reportFolderSelection) { selection in
            LearningReportFolderPicker(expectedState: selection.authorization) { result in
                reportFolderSelection = nil
                guard let result else { return }
                switch result {
                case .success(let authorization):
                    let previous = folderAuthorization
                    folderAuthorization = authorization
                    folderAuthorizationLoaded = true
                    LearningReportPublisher.publishPending(in: modelContext.container)
                    if let previous, previous.bookmarkData != nil,
                       previous.targetID != authorization.targetID {
                        alert = AppAlert(
                            title: "报告文件夹已更改",
                            message: "新文件夹只接收新完成的测验；原文件夹和待发送报告不会移动。"
                        )
                    }
                case .failure(let error):
                    alert = AppAlert(title: "无法保存报告文件夹授权", error: error)
                }
            }
            .ignoresSafeArea()
        }
    }

    private var learningReportFolderCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("学习报告")
                .font(.headline)
            Text(folderAuthorization?.bookmarkData == nil
                 ? "选择 iCloud Drive 文件夹后，完成的测验会自动导出 JSON，包含逐题答案、判分和笔迹。"
                 : "完成的测验会自动导出到所选文件夹，包含逐题答案、判分和笔迹。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button(folderAuthorization?.bookmarkData == nil ? "选择报告文件夹" : "更改报告文件夹") {
                do {
                    let authorization = try LearningReportFolderAuthorizationStore.shared.currentState()
                    folderAuthorization = authorization
                    folderAuthorizationLoaded = true
                    reportFolderSelection = ReportFolderSelection(authorization: authorization)
                } catch {
                    alert = AppAlert(title: "无法读取报告文件夹授权", error: error)
                }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .task {
            guard !folderAuthorizationLoaded else { return }
            folderAuthorization = try? LearningReportFolderAuthorizationStore.shared.currentState()
            folderAuthorizationLoaded = true
        }
    }

    private func refreshSnapshotIfActive() {
        guard isActive else { return }
        refreshSnapshot()
    }

    private func refreshSnapshot() {
        do {
            snapshot = try StatisticsSnapshot.load(modelContext: modelContext)
        } catch {
            alert = AppAlert(title: "无法读取学习统计", error: error)
        }
    }
}
