import SwiftUI
import SwiftData

// MARK: - Entry Detail Pane

struct DiaryEntryDetailPane: View {
    let entry: DiaryEntry
    let isEmbedded: Bool
    let onChanged: () -> Void
    let onDelete: () -> Void

    @Environment(\.modelContext) var modelContext
    @Environment(\.paperClipAppPalette) var palette
    @State var phase: DiaryDetailPhase = .readOnly
    @State var editContent = DiaryEntryEditableContent()
    @State var showDeleteConfirm = false
    @State var showClearCardsConfirm = false
    @State var extractError: String? = nil
    @State var extractionTaskSlot = DiaryTaskSlot()
    @State var batchAnalysisTaskSlot = DiaryTaskSlot()
    @State var alert: AppAlert?

    init(
        entry: DiaryEntry,
        isEmbedded: Bool = false,
        onChanged: @escaping () -> Void = {},
        onDelete: @escaping () -> Void
    ) {
        self.entry = entry
        self.isEmbedded = isEmbedded
        self.onChanged = onChanged
        self.onDelete = onDelete
    }

    var body: some View {
        let knowledgeSnapshot = DiaryKnowledgeSnapshot(items: entry.items)

        Group {
            if isEmbedded {
                embeddedDiaryCard(knowledgeSnapshot)
                    .sheet(isPresented: embeddedSheetBinding) {
                        NavigationStack {
                            switch phase {
                            case .readOnly:
                                EmptyView()
                            case .editing:
                                editView
                            case .drafting:
                                draftingView(knowledgeSnapshot)
                            }
                        }
                    }
            } else {
                switch phase {
                case .readOnly: readOnlyView(knowledgeSnapshot)
                case .editing: editView
                case .drafting: draftingView(knowledgeSnapshot)
                }
            }
        }
        .confirmationDialog(
            "删除这篇日记？",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) { deleteEntry() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将同时删除所有关联的知识点，无法撤销。")
        }
        .confirmationDialog(
            "清除所有知识点？",
            isPresented: $showClearCardsConfirm,
            titleVisibility: .visible
        ) {
            Button("清除", role: .destructive) {
                if deleteKnowledgeItems(where: { _ in true }) {
                    if saveDiaryChanges(alertTitle: "无法清除知识点") {
                        onChanged()
                    }
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将清除这篇日记的全部知识点，日记原文不受影响。")
        }
        .onDisappear {
            extractionTaskSlot.cancel()
            batchAnalysisTaskSlot.cancel()
        }
        .appAlert($alert)
    }

    private var embeddedSheetBinding: Binding<Bool> {
        Binding(
            get: { phase != .readOnly },
            set: { isPresented in
                if !isPresented {
                    extractionTaskSlot.cancel()
                    batchAnalysisTaskSlot.cancel()
                    phase = .readOnly
                }
            }
        )
    }
}
