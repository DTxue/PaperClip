import SwiftUI

extension VocabularyTestView {
    var activeBatch: VocabularyTestBatch? {
        guard batches.indices.contains(currentBatchIndex) else { return nil }
        return batches[currentBatchIndex]
    }

    @ViewBuilder
    var body: some View {
        let snapshot = VocabularyTestViewSnapshot(
            deckCards: allCards,
            batches: batches
        )

        Group {
            if batches.isEmpty || isPreparingNextBatch {
                setupView(snapshot)
            } else {
                regularSessionView(snapshot)
            }
        }
        .navigationTitle(handwritingTestKind.navigationTitle)
        .navigationBarBackButtonHidden(isTestNavigationLocked)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if isCheckingBatch {
                    VocabularyPencilOnlyActionButton(
                        title: "返回作答",
                        systemImage: "pencil",
                        action: returnToLastQuestion
                    )
                } else if activeBatch?.status == .answering {
                    HStack {
                        if currentIndex > 0 {
                            VocabularyPencilOnlyActionButton(
                                title: "上一题",
                                systemImage: "arrow.left",
                                action: moveToPreviousQuestion
                            )
                        }
                        VocabularyPencilOnlyActionButton(
                            title: "暂停",
                            systemImage: "pause",
                            action: { isConfirmingTestExit = true }
                        )
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if showsAnswerAdvanceAction {
                    VocabularyPencilOnlyActionButton(
                        title: answerAdvanceActionTitle,
                        systemImage: isLastQuestionInActiveBatch ? "checkmark.circle.fill" : "arrow.right",
                        action: requestAdvanceQuestion
                    )
                }
            }
        }
        .overlay(alignment: .bottom) {
            if answerAdvanceUndoTarget != nil {
                VocabularyAnswerAdvanceUndoBanner(
                    canUndo: canUndoLastAnswerAdvance,
                    undo: undoLastAnswerAdvance
                )
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay {
            if isConfirmingTestExit {
                VocabularyTestPencilConfirmationOverlay(
                    title: "暂停本场默写？",
                    message: "保存后可以从同一场次继续。批阅本批后，空题仍可在本场补写。",
                    actions: [
                        VocabularyTestPencilAction(title: "保存进度并退出", systemImage: "square.and.arrow.down", action: saveProgressAndExit),
                        VocabularyTestPencilAction(title: "批阅本批", systemImage: "checkmark.circle", action: finishTestEarly),
                        VocabularyTestPencilAction(title: "继续作答", systemImage: "pencil", action: { isConfirmingTestExit = false })
                    ]
                )
            } else if isConfirmingEmptyAnswer {
                VocabularyTestPencilConfirmationOverlay(
                    title: "当前题尚未作答",
                    message: "没有检测到手写内容。确认后将以空白答案继续。",
                    actions: [
                        VocabularyTestPencilAction(title: emptyAnswerConfirmationActionTitle, systemImage: "arrow.right", action: {
                            isConfirmingEmptyAnswer = false
                            advanceQuestion()
                        }),
                        VocabularyTestPencilAction(title: "继续作答", systemImage: "pencil", action: { isConfirmingEmptyAnswer = false })
                    ]
                )
            }
        }
        .animation(.easeInOut(duration: 0.2), value: answerAdvanceUndoTarget)
        .appAlert($alert)
        .sheet(isPresented: $isShowingAIReport) {
            VocabularyTestAIReportLoader(
                deckID: deck.id,
                testKind: handwritingTestKind == .spelling ? .spelling : .englishDefinition,
                onDismiss: { isShowingAIReport = false }
            )
        }
        .task(id: deck.id) {
            fetchSessionData()
            restoreTestDraft()
        }
        .task(id: sessionSnapshot?.sessionID) {
            guard sessionSnapshot != nil else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { return }
                if scenePhase == .active, activeBatch?.status == .answering {
                    saveTestDraft()
                }
            }
        }
        .onDisappear {
            dismissAnswerAdvanceUndo()
            if !didRecordSession {
                activeDurationTracker.pause()
                if batches.indices.contains(currentBatchIndex), batches[currentBatchIndex].status == .grading {
                    batches[currentBatchIndex].status = .failed
                    batches[currentBatchIndex].errorMessage = "批阅已中断，请重试。"
                }
                saveTestDraft()
            }
            drawingAutoSaveAction.cancel()
            cancelGradingTasks()
        }
        .onChange(of: scenePhase) { _, phase in handleScenePhaseChange(phase) }
        .onChange(of: currentDrawing.dataRepresentation()) { _, _ in
            guard !didRecordSession, activeBatch?.status == .answering else { return }
            drawingAutoSaveAction.schedule(after: .seconds(1)) {
                saveTestDraft()
            }
        }
    }

    func handleScenePhaseChange(_ phase: ScenePhase) {
        guard !didRecordSession else { return }
        if phase == .active {
            if activeBatch?.status == .answering { activeDurationTracker.resume() }
        } else {
            activeDurationTracker.pause()
            let drawing = answerCanvasSession.snapshot(fallback: currentDrawing, reloadToken: currentDrawingReloadToken)
            currentDrawing = drawing
            saveTestDraft()
        }
    }

    var showsAnswerAdvanceAction: Bool {
        currentCard != nil
            && activeBatch?.status == .answering
    }

    var isTestNavigationLocked: Bool {
        activeBatch?.status == .answering || activeBatch?.status == .grading
    }

    var isLastQuestionInActiveBatch: Bool {
        currentIndex + 1 == (activeBatch?.cards.count ?? 0)
    }

    var answerAdvanceActionTitle: String {
        VocabularyAnsweringActionTitle.title(isLastInBatch: isLastQuestionInActiveBatch)
    }

    var emptyAnswerConfirmationActionTitle: String {
        isLastQuestionInActiveBatch ? answerAdvanceActionTitle : "跳过并进入下一题"
    }

    var canUndoLastAnswerAdvance: Bool {
        guard let target = answerAdvanceUndoTarget,
              batches.indices.contains(target.batchIndex) else { return false }
        return target.canRestore(
            currentBatchIndex: currentBatchIndex,
            currentQuestionIndex: currentIndex,
            currentQuestionID: sessionQuestionID(for: currentCard?.id),
            currentAnswerHasInk: DrawingDataSupport.hasInk(currentDrawing),
            storedDrawingCount: batches[target.batchIndex].drawings.count,
            storedLayoutCount: batches[target.batchIndex].drawingLayouts.count,
            storedQuestionIDCount: batches[target.batchIndex].answeredQuestionIDs.count
        )
    }

}
