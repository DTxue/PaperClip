import SwiftUI

extension DiaryEntryDetailPane {
    var isExtracting: Bool {
        extractionTaskSlot.isRunning
    }

    var isBatchAnalyzing: Bool {
        batchAnalysisTaskSlot.isRunning
    }

    func embeddedDiaryCard(_ snapshot: DiaryKnowledgeSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text("学习日记")
                    .font(.headline)
                    .foregroundStyle(palette.primaryTextColor)

                Text(entry.hasAnyContent ? "已记录" : "空白")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(palette.secondaryTextColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(palette.chipBackgroundColor, in: Capsule())

                Spacer()

                if !snapshot.confirmedItems.isEmpty {
                    Button(role: .destructive) {
                        showClearCardsConfirm = true
                    } label: {
                        Label("清除知识点", systemImage: "xmark.circle")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .tint(.orange)
                }

                if entry.hasKnowledgeSourceContent {
                    Button(action: startDrafting) {
                        Label("AI 整理", systemImage: "brain")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                Button {
                    editContent.replace(with: entry)
                    phase = .editing
                } label: {
                    Label("编辑日记", systemImage: "pencil")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(.red)
            }

            Divider()

            if !snapshot.confirmedItems.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Label("知识点", systemImage: "brain")
                            .font(.subheadline.bold())
                            .foregroundStyle(.indigo)
                        Spacer()
                        Text("\(snapshot.confirmedItems.count) 条")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryTextColor)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(snapshot.confirmedItems) { item in
                                KnowledgeChipCard(item: item)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
                Divider()
            }

            DiaryEntryReadSections(entry: entry)
        }
        .padding(16)
        .background(palette.panelBackgroundColor, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(palette.borderColor.opacity(0.8))
        }
    }

    func readOnlyView(_ snapshot: DiaryKnowledgeSnapshot) -> some View {
        DiaryEntryReadOnlyContent(
            entry: entry,
            snapshot: snapshot,
            onDelete: { showDeleteConfirm = true },
            onClearKnowledge: { showClearCardsConfirm = true },
            onStartDrafting: startDrafting,
            onEdit: {
                editContent.replace(with: entry)
                phase = .editing
            }
        )
    }

    var editView: some View {
        Form {
            DiaryEntryEditorSections(content: $editContent)
        }
        .navigationTitle(entry.date.formatted(.dateTime.year().month().day()))
        .navigationBarTitleDisplayMode(.inline)
        .prominentSaveToolbar(
            onCancel: { phase = .readOnly },
            onSave: saveEdits
        )
    }

    func draftingView(_ snapshot: DiaryKnowledgeSnapshot) -> some View {
        DiaryDraftingContent(
            snapshot: snapshot,
            isExtracting: isExtracting,
            isBatchAnalyzing: isBatchAnalyzing,
            extractError: extractError,
            onBack: { phase = .readOnly },
            onRestartExtraction: startDrafting,
            onReExtract: { reExtract(source: $0) },
            onBatchAnalyze: batchAnalyze,
            onConfirmAllDrafts: confirmAllDrafts
        )
    }
}
