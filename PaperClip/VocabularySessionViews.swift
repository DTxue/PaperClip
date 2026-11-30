import SwiftUI
import SwiftData
import PencilKit

struct VocabularyTestView: View {
    let deck: VocabularyDeck
    let handwritingTestKind: VocabularyHandwritingTestKind

    @Environment(\.modelContext) var modelContext
    @Environment(\.dismiss) var dismiss
    @Environment(\.scenePhase) var scenePhase
    @AppStorage var usesChineseCharacterByCharacterRecognition: Bool
    @AppStorage var usesLocalChineseRecognition: Bool

    @State var allCards: [VocabularyCard] = []
    @State var sessionSnapshot: VocabularyTestSessionSnapshot?
    @State var selectedBatchPercent: VocabularyTestBatchPercent?
    @State var isPreparingNextBatch = false
    @State var activeDurationTracker = VocabularyTestActiveDurationTracker()
    @State var batches: [VocabularyTestBatch] = []
    @State var currentBatchIndex = 0
    @State var currentIndex = 0
    @State var currentDrawing = PKDrawing()
    @State var currentDrawingReloadToken = 0
    @State var isCheckingBatch = false
    @State var isShowingAIReport = false
    @State var answerCanvasSession = VocabularyAnswerCanvasSession()
    @State var enlargedImage: IdentifiableImage? = nil
    @State var startedAt = Date.now
    @State var didRecordSession = false
    @State var draftDrawingDataCache = VocabularyDraftDrawingDataCache()
    @State var gradingTaskStore = VocabularyTestGradingTaskStore()
    @State var answerAdvanceUndoTarget: VocabularyAnswerAdvanceUndoTarget?
    @State var answerAdvanceUndoDismissAction = DebouncedAction()
    @State var drawingAutoSaveAction = DebouncedAction()
    @State var isConfirmingEmptyAnswer = false
    @State var isConfirmingTestExit = false
    @State var isConfirmingDiscardTest = false
    @State var corruptedDraftID: UUID?
    @State var alert: AppAlert?

    init(
        deck: VocabularyDeck,
        handwritingTestKind: VocabularyHandwritingTestKind = .spelling
    ) {
        self.deck = deck
        self.handwritingTestKind = handwritingTestKind
        _usesChineseCharacterByCharacterRecognition = AppStorage(
            wrappedValue: false,
            VocabularyChineseRecognitionPreference.storageKey(deckID: deck.id)
        )
        _usesLocalChineseRecognition = AppStorage(
            wrappedValue: true,
            VocabularyChineseRecognitionPreference.localRecognitionStorageKey(deckID: deck.id)
        )
    }
}

extension VocabularyHandwritingTestKind {
    var navigationTitle: String {
        switch self {
        case .spelling: "测验"
        case .englishDefinition: "英文释义手写"
        }
    }

    var completionTitle: String {
        switch self {
        case .spelling: "测验完成"
        case .englishDefinition: "英文释义手写完成"
        }
    }

    var gradingMessage: String {
        switch self {
        case .spelling: "AI 正在批改中…"
        case .englishDefinition: "AI 正在识别，系统正在参考批阅…"
        }
    }

    var sessionKind: String {
        switch self {
        case .spelling: "测验"
        case .englishDefinition: "英文释义手写"
        }
    }
}
