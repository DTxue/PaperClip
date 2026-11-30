import SwiftUI
import SwiftData

struct VocabularyTestAIReportLoader: View {
    @Environment(\.modelContext) private var modelContext
    let deckID: UUID
    let testKind: VocabularyFormalTestKind
    var throughSessionID: UUID? = nil
    let onDismiss: () -> Void

    @State private var sources: [VocabularyTestAIReportSource] = []
    @State private var storedSessions: [VocabularyStudySession] = []
    @State private var historicalSession: VocabularyStudySession?
    @State private var request: VocabularyTestAIReportRequest?
    @State private var localEvidenceRequest: VocabularyTestAIReportRequest?
    @State private var response: VocabularyTestAIReportResponse?
    @State private var isLoading = false
    @State private var includesAnswerText = false
    @State private var errorMessage: String?
    @State private var selectedSessionID: UUID?
    @State private var focusedCardID: UUID?

    private var kindTitle: String {
        testKind == .spelling ? "默写" : "英文释义手写"
    }

    var body: some View {
        NavigationStack {
            List {
                if let historicalSession {
                    Section("历史单场统计") {
                        Text("答对 \(historicalSession.correctCount) / \(historicalSession.totalCount) · 错误率 \(VocabularyStudySessionFormat.percent(historicalSession.errorRate))")
                        Text("用时：\(historicalSession.completionEvidence?.durationMeasured == true ? VocabularyStudySessionFormat.duration(historicalSession.duration) : "未记录")")
                        if historicalSession.completionEvidence == nil {
                            Text("这场旧记录缺少完整覆盖凭据，仅显示已保存的单场成绩；不参与最近三场趋势。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Section("本地核验统计") {
                    if sources.isEmpty {
                        ContentUnavailableView("暂无可核验的完整场次", systemImage: "checklist")
                    } else {
                        ForEach(sources.sorted { $0.completedAt > $1.completedAt }, id: \.id) { source in
                            VStack(alignment: .leading, spacing: 5) {
                                Text(source.completedAt, format: .dateTime.year().month().day().hour().minute())
                                    .font(.headline)
                                Text("答对 \(source.correctCount) / \(source.totalCount) · 错误率 \(VocabularyStudySessionFormat.percent(Double(source.totalCount - source.correctCount) / Double(source.totalCount)))")
                                Text("用时：\(source.duration.map(VocabularyStudySessionFormat.duration) ?? "未记录") · 批数：\(source.completionEvidence?.batchCount ?? 0)")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                if !sources.isEmpty {
                    Section("AI 评估") {
                        Text("默认只发送本地统计和不含题目/作答文本的证据。你可以选择同时发送逐题识别文字、标准答案和本地错因描述；原始笔迹和个人身份信息不会发送。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Toggle("发送识别文字与标准答案", isOn: $includesAnswerText)
                        Button(isLoading ? "正在生成…" : response == nil ? "生成 AI 评估" : "重新生成 AI 评估") {
                            let forceRefresh = response != nil
                            Task { await evaluate(forceRefresh: forceRefresh) }
                        }
                        .disabled(isLoading)
                        if let errorMessage {
                            Text("AI 评估暂不可用：\(errorMessage)。上方本地统计仍可使用。")
                                .font(.footnote)
                                .foregroundStyle(.orange)
                        }
                    }
                }

                if let localEvidenceRequest {
                    Section("本地趋势和错因线索") {
                        Text("最近可比题：\(localEvidenceRequest.comparableQuestionCount) 题。以下由本地逐题正式判定计算。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if localEvidenceRequest.evidence.isEmpty {
                            Text("目前没有足够的逐题证据比较。")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(localEvidenceRequest.evidence, id: \.id) { evidence in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("\(evidenceTitle(evidence.category)) · 第 \(evidence.questionNumber) 题")
                                        .font(.subheadline.weight(.medium))
                                    if let note = evidence.note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                                    if let observed = evidence.observed, let expected = evidence.expected {
                                        Text("识别：\(observed)　答案：\(expected)")
                                            .font(.footnote)
                                            .foregroundStyle(.secondary)
                                    }
                                    Button("查看这场记录的第 \(evidence.questionNumber) 题") {
                                        focusedCardID = evidence.cardID
                                        selectedSessionID = evidence.sessionID
                                    }
                                        .font(.caption)
                                }
                            }
                        }
                    }
                }

                if let response, let request {
                    ForEach(response.sections, id: \.kind) { section in
                        Section(sectionTitle(section.kind)) {
                            Text(section.summary)
                            ForEach(Array(section.claims.enumerated()), id: \.offset) { _, claim in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(claim.text)
                                    ForEach(claim.evidenceIDs, id: \.self) { evidenceID in
                                        if let evidence = request.evidence.first(where: { $0.id == evidenceID }) {
                                            Button("查看第 \(evidence.questionNumber) 题") {
                                                selectedSessionID = evidence.sessionID
                                                focusedCardID = evidence.cardID
                                            }
                                            .font(.caption)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("\(kindTitle)报告")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("完成", action: onDismiss) } }
            .task(id: deckID) { loadSources() }
            .sheet(isPresented: Binding(
                get: { selectedSessionID != nil },
                set: { if !$0 { selectedSessionID = nil } }
            )) {
                if let selectedSessionID {
                    VocabularyStudySessionDetailLoader(
                        sessionID: selectedSessionID, focusCardID: focusedCardID,
                        onDismiss: { self.selectedSessionID = nil }
                    )
                }
            }
        }
    }

    private func loadSources() {
        let sessionKind = testKind == .spelling ? "测验" : "英文释义手写"
        do {
            let descriptor = FetchDescriptor<VocabularyStudySession>(
                predicate: #Predicate<VocabularyStudySession> { $0.deckID == deckID && $0.kind == sessionKind },
                sortBy: [SortDescriptor(\.endedAt, order: .reverse)]
            )
            storedSessions = try modelContext.fetch(descriptor)
            if let throughSessionID {
                if let selected = storedSessions.first(where: { $0.id == throughSessionID }) {
                    historicalSession = selected
                    storedSessions = storedSessions.filter {
                        $0.endedAt < selected.endedAt
                            || ($0.endedAt == selected.endedAt && $0.id.uuidString <= selected.id.uuidString)
                    }
                } else {
                    historicalSession = nil
                    storedSessions = []
                }
            }
            sources = storedSessions.map { session in
                VocabularyTestAIReportSource(
                    id: session.id,
                    deckID: session.deckID,
                    kind: testKind,
                    completedAt: session.endedAt,
                    totalCount: session.totalCount,
                    correctCount: session.correctCount,
                    duration: session.completionEvidence?.durationMeasured == true ? session.duration : nil,
                    items: session.items,
                    completionEvidence: session.completionEvidence
                )
            }.filter { VocabularyTestAIReportBuilder.isProvablyComplete($0, deckID: deckID, kind: testKind) }
            if let throughSessionID {
                sources = VocabularyTestAIReportBuilder.eligibleHistoricalSources(
                    sources, through: throughSessionID, deckID: deckID, kind: testKind
                )
            }
            request = nil
            localEvidenceRequest = VocabularyTestAIReportBuilder.request(
                deckID: deckID, kind: testKind, sources: sources, includeAnswerText: true
            )
            response = nil
            errorMessage = nil
        } catch {
            sources = []
            errorMessage = error.localizedDescription
        }
    }

    private func evaluate(forceRefresh: Bool = false) async {
        guard let nextRequest = VocabularyTestAIReportBuilder.request(
            deckID: deckID, kind: testKind, sources: sources, includeAnswerText: includesAnswerText
        ) else { return }
        request = nextRequest
        let cacheKey = VocabularyTestAIReportCacheKey.make(request: nextRequest)
        let legacyCacheKey = VocabularyTestAIReportCacheKey.makeLegacy(request: nextRequest)
        let latestSession = nextRequest.sessions.last.flatMap { target in storedSessions.first { $0.id == target.id } }
        if !forceRefresh,
           let cachedEntry = latestSession.flatMap({ VocabularyTestAIReportCacheSelection.select(
               $0.aiReportCache, currentKey: cacheKey, legacyKey: legacyCacheKey
           ) }) {
            if let cached = VocabularyTestAIReportCacheSelection.validatedCurrentResponse(
                from: cachedEntry, currentKey: cacheKey, request: nextRequest
            ) {
                response = cached
                errorMessage = nil
                VocabularyTestAIReportResponseCache.values[cacheKey] = cached
                persistValidatedExport(cached, request: nextRequest, cacheKey: cacheKey, session: latestSession)
                return
            }
            if cachedEntry.key == legacyCacheKey,
               let cached = try? JSONDecoder().decode(
                   VocabularyTestAIReportResponse.self,
                   from: Data(cachedEntry.responseJSON.utf8)
               ) {
                response = cached
                errorMessage = nil
                return
            }
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let result = try await VocabularyTestAIReportResponseCache.evaluate(
                key: cacheKey,
                forceRefresh: forceRefresh,
                operation: {
                    try await VocabularyTestAIReportClient(transport: VocabularyAIReportTransport())
                        .evaluate(nextRequest, maxAttempts: 2)
                }
            )
            response = result
            if let latestSessionID = nextRequest.sessions.last?.id,
               let session = storedSessions.first(where: { $0.id == latestSessionID }) {
                persistValidatedExport(result, request: nextRequest, cacheKey: cacheKey, session: session)
            }
        } catch {
            response = nil
            errorMessage = error.localizedDescription
        }
    }

    private func persistValidatedExport(
        _ result: VocabularyTestAIReportResponse,
        request: VocabularyTestAIReportRequest,
        cacheKey: String,
        session suppliedSession: VocabularyStudySession? = nil
    ) {
        let targetID = throughSessionID
        guard let latestSessionID = request.sessions.last?.id,
              targetID == latestSessionID,
              let session = suppliedSession ?? storedSessions.first(where: { $0.id == latestSessionID }) else { return }

        do {
            let data = try JSONEncoder().encode(result)
            let responseJSON = String(decoding: data, as: UTF8.self)
            let errorTypes = validatedErrorTypes(in: result, request: request, session: session) ?? []
            let didChange = try VocabularyTestAIReportPersistence.persist(
                responseJSON: responseJSON,
                cacheKey: cacheKey,
                aiErrorTypes: errorTypes,
                sessionID: latestSessionID,
                in: modelContext,
                save: { try modelContext.save() }
            )
            if didChange { LearningReportPublisher.publishPending(in: modelContext.container) }
        } catch {
            errorMessage = "报告已生成，但本机缓存未保存"
        }
    }

    private func validatedErrorTypes(
        in response: VocabularyTestAIReportResponse,
        request: VocabularyTestAIReportRequest,
        session: VocabularyStudySession
    ) -> [LearningReportErrorType]? {
        let wrongQuestions = Dictionary(uniqueKeysWithValues: session.items.enumerated().compactMap { offset, item in
            item.resolvedTestJudgement == .incorrect
                ? (item.cardID, offset + 1)
                : nil
        })
        return LearningReportAIErrorMapper.errorTypes(
            in: response,
            request: request,
            reportSessionID: session.id,
            incorrectQuestionNumberByCardID: wrongQuestions
        )
    }

    private func sectionTitle(_ kind: VocabularyTestAIReportResponse.Kind) -> String {
        switch kind {
        case .currentPerformance: "这次表现"
        case .trend: "与前几次相比"
        case .repeatedErrors: "反复出错的题"
        case .nextPractice: "下一次先练什么"
        }
    }

    private func evidenceTitle(_ category: VocabularyTestAIReportRequest.Evidence.Category) -> String {
        switch category {
        case .improved: "本次有进步"
        case .regressed: "近期需回练"
        case .repeatedError: "同题反复出错"
        case .repeatedPattern: "同类错因跨场反复"
        case .stable: "三场共同答对"
        case .localErrorPattern: "本场重复错因"
        case .singleSessionError: "本场答错"
        }
    }
}
