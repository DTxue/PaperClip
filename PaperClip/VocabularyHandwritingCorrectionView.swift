import SwiftUI
import SwiftData
import PencilKit

struct VocabularyHandwritingCorrectionView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    let sessionID: UUID
    let item: VocabularyStudySessionItem

    @State private var drawing = PKDrawing()
    @State private var canvasSession = VocabularyAnswerCanvasSession()
    @State private var alert: AppAlert?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text(item.prompt).font(.title2.weight(.semibold))
                Text("参考答案：\(item.expectedAnswer)").foregroundStyle(.secondary)
                VocabularyHandwritingCanvas(
                    drawing: $drawing,
                    session: canvasSession,
                    isEnabled: true,
                    usesChineseGridRecognition: false
                )
                .frame(minHeight: 300)
                Text("订正只保存在本题历史中，不修改正式成绩或掌握度。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                VocabularyPencilOnlyActionButton(
                    title: "保存订正",
                    systemImage: "square.and.arrow.down",
                    action: save
                )
                .frame(maxWidth: .infinity, minHeight: 52)
            }
            .padding(20)
            .navigationTitle("重写这一题")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("取消") { dismiss() } } }
            .appAlert($alert)
        }
    }

    @MainActor
    private func save() {
        let finalDrawing = canvasSession.snapshot(fallback: drawing)
        guard DrawingDataSupport.hasInk(finalDrawing) else {
            alert = AppAlert(title: "还没有笔迹", message: "请先在画布上完成订正。")
            return
        }
        guard item.handwritingAttemptID != nil,
              let session = try? modelContext.fetchVocabularyStudySession(id: sessionID),
              session.items.contains(where: { $0.id == item.id && $0.handwritingAttemptID == item.handwritingAttemptID }) else {
            alert = AppAlert(title: "无法保存订正", message: "找不到本题对应的历史笔迹，原记录没有更改。")
            return
        }
        let correctionID = UUID()
        let attempt = VocabularyHandwritingAttempt(
            id: correctionID,
            cardID: item.cardID,
            deckID: session.deckID,
            drawingData: DrawingDataSupport.data(from: finalDrawing),
            isCorrect: item.isCorrect
        )
        let previousItemsJSON = session.itemsJSON
        modelContext.insert(attempt)
        guard session.appendCorrectionAttempt(correctionID, for: item.id) else {
            modelContext.delete(attempt)
            alert = AppAlert(title: "无法保存订正", message: "本题记录已变化，原正式笔迹保持不变。")
            return
        }
        do {
            try modelContext.save()
            dismiss()
        } catch {
            session.itemsJSON = previousItemsJSON
            modelContext.delete(attempt)
            alert = AppAlert(title: "无法保存订正", error: error)
        }
    }
}
