import Foundation
import PencilKit

extension VocabularyTestView {
    func startNewTestSession() {
        sessionSnapshot = nil
        selectedBatchPercent = nil
        isPreparingNextBatch = false
        batches = []
        currentBatchIndex = 0
        currentIndex = 0
        didRecordSession = false
        startedAt = .now
        activeDurationTracker.reset()
        draftDrawingDataCache.removeAll()
        replaceCurrentDrawing(with: PKDrawing())
    }

    func startTest() {
        dismissAnswerAdvanceUndo()
        isConfirmingEmptyAnswer = false
        if sessionSnapshot == nil {
            fetchSessionData()
        }
        let eligibleQuestionCount = sessionSnapshot?.questions.count ?? allCards.count
        guard eligibleQuestionCount > 0 else {
            alert = AppAlert(
                title: "无法开始测验",
                message: handwritingTestKind == .englishDefinition
                    ? "当前词集中没有已保存英文释义的词卡。"
                    : "\(deck.kind.collectionName)中没有可用\(deck.kind.itemName)。"
            )
            return
        }
        guard let selectedBatchPercent else {
            alert = AppAlert(title: "请选择本批题量", message: "请选择 10%、30%、50%、70% 或 100%。")
            return
        }

        if sessionSnapshot == nil {
            restartGradingSession()
            let orderedCards = allCards.shuffled()
            let questions = orderedCards.enumerated().map { index, card in
                VocabularyTestQuestionSnapshot(
                    cardID: card.id,
                    questionNumber: index + 1,
                    term: card.term,
                    definition: card.definition,
                    englishDefinition: card.englishDefinition,
                    alternativeAnswersText: card.alternativeAnswersText
                )
            }
            sessionSnapshot = VocabularyTestSessionSnapshot(
                deckID: deck.id,
                deckKind: deck.kind.rawValue,
                testKind: handwritingTestKind,
                matchPolicy: handwritingTestKind == .englishDefinition
                    ? .englishDefinition
                    : deck.kind == .dictationChinese ? .chineseDictation : .spelling,
                usesChineseCharacterByCharacterRecognition: usesChineseCharacterByCharacterRecognition,
                usesLocalChineseRecognition: usesLocalChineseRecognition,
                questions: questions,
                selectedBatchPercent: selectedBatchPercent
            )
            activeDurationTracker.reset()
            startedAt = sessionSnapshot?.startedAt ?? .now
            batches = []
            didRecordSession = false
            draftDrawingDataCache.removeAll()
        }

        guard var session = sessionSnapshot,
              session.deckID == deck.id,
              session.testKind == handwritingTestKind else {
            alert = AppAlert(title: "无法恢复测验", message: "保存的测验与当前词集或题型不匹配。")
            return
        }

        let completedCardIDs = completedQuestionIDs(in: batches)
        let pendingCardIDs = pendingReviewCardIDs(in: batches)
        let completedIDs = Set(session.questions.compactMap {
            completedCardIDs.contains($0.cardID) ? $0.id : nil
        })
        let pendingReviewIDs = Set(session.questions.compactMap {
            pendingCardIDs.contains($0.cardID) ? $0.id : nil
        })
        let selection = VocabularyTestBatchSelection.make(
            frozenQuestionIDs: session.questions.map(\.id),
            completedQuestionIDs: completedIDs,
            pendingReviewQuestionIDs: pendingReviewIDs,
            percent: selectedBatchPercent
        )
        guard !selection.questionIDs.isEmpty else {
            alert = AppAlert(title: "本场已经完成", message: "所有题目都已获得有效判定。")
            return
        }

        let questionByID = Dictionary(uniqueKeysWithValues: session.questions.map { ($0.id, $0) })
        let selectedQuestions = selection.questionIDs.compactMap { questionByID[$0] }
        let cards = selectedQuestions.map { question in
            VocabularyCard(
                id: question.cardID,
                deckID: session.deckID,
                term: question.term,
                definition: question.definition,
                englishDefinition: question.englishDefinition,
                alternativeAnswersText: question.alternativeAnswersText
            )
        }
        let batchID = (batches.map(\.id).max() ?? -1) + 1
        batches.append(
            VocabularyTestBatch(
                id: batchID,
                startIndex: (selectedQuestions.first?.questionNumber ?? 1) - 1,
                cards: cards,
                questionNumbers: selectedQuestions.map(\.questionNumber)
            )
        )
        currentBatchIndex = batches.count - 1
        currentIndex = 0
        session.selectedBatchPercent = selectedBatchPercent
        session.currentBatchID = batchID
        session.currentQuestionID = selectedQuestions.first?.id
        session.lastActivityCheckpointAt = .now
        sessionSnapshot = session
        isPreparingNextBatch = false
        activeDurationTracker.resume()
        replaceCurrentDrawing(with: PKDrawing())
        saveTestDraft()
    }

    func completedQuestionIDs(in batches: [VocabularyTestBatch]) -> Set<UUID> {
        var ids = Set<UUID>()
        for batch in batches {
            for (index, card) in batch.cards.enumerated() {
                guard let item = batch.result?.items.first(where: { $0.index == index + 1 }) else { continue }
                if item.isCorrect || item.comment == "人工复核错误" || (!item.recognizedText.isEmpty
                    && !item.comment.hasPrefix("未作答")
                    && item.comment != "未识别到答案"
                    && !item.comment.hasPrefix("识别失败：")
                    && item.comment != "批改结果缺失"
                    && item.comment != "标准答案缺失") {
                    ids.insert(card.id)
                }
            }
        }
        return ids
    }

    func pendingReviewCardIDs(in batches: [VocabularyTestBatch]) -> Set<UUID> {
        var ids = Set<UUID>()
        for batch in batches {
            for (index, card) in batch.cards.enumerated() {
                guard batch.drawings.indices.contains(index),
                      DrawingDataSupport.hasInk(batch.drawings[index]),
                      let item = batch.result?.items.first(where: { $0.index == index + 1 }),
                      item.comment.hasPrefix("识别失败：") else { continue }
                ids.insert(card.id)
            }
        }
        return ids
    }

    func pendingReviewBatchLocation(in batches: [VocabularyTestBatch]) -> (batchIndex: Int, questionIndex: Int)? {
        let submissions = batches.enumerated().flatMap { batchIndex, batch in
            batch.cards.indices.map { questionIndex in
                VocabularyPendingReviewSubmission(
                    batchIndex: batchIndex,
                    questionIndex: questionIndex,
                    submissionVersion: batch.submissionVersion,
                    hasInk: batch.drawings.indices.contains(questionIndex)
                        && DrawingDataSupport.hasInk(batch.drawings[questionIndex]),
                    comment: batch.result?.items.first(where: { $0.index == questionIndex + 1 })?.comment
                )
            }
        }
        guard let target = VocabularyPendingReviewLocator.first(in: submissions) else { return nil }
        return (target.batchIndex, target.questionIndex)
    }

    func showPendingReviewQuestion() {
        guard let location = pendingReviewBatchLocation(in: batches),
              batches.indices.contains(location.batchIndex) else { return }
        activeDurationTracker.pause()
        currentBatchIndex = location.batchIndex
        currentIndex = location.questionIndex
        isPreparingNextBatch = false
        if batches[location.batchIndex].drawings.indices.contains(location.questionIndex) {
            replaceCurrentDrawing(with: batches[location.batchIndex].drawings[location.questionIndex])
        }
    }

    func fetchSessionData() {
        let deckID = deck.id
        do {
            allCards = try modelContext.fetchVocabularySessionCards(deckID: deckID).filter {
                handwritingTestKind.isEligible(englishDefinition: $0.englishDefinition)
            }
        } catch {
            allCards = []
            alert = AppAlert(title: "无法读取测验题库", error: error)
        }
    }

    func replaceCurrentDrawing(with drawing: PKDrawing, layout: VocabularyTestCanvasLayout? = nil) {
        currentDrawingReloadToken &+= 1
        let size = layout.map { CGSize(width: $0.width, height: $0.height) } ?? .zero
        answerCanvasSession.prepare(drawing, reloadToken: currentDrawingReloadToken, canvasSize: size)
        currentDrawing = drawing
    }

}
