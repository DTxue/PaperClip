import SwiftUI

// MARK: - Focus Timer Card

struct HomeStudyTimerCard: View {
    @Environment(\.paperClipAppPalette) private var palette
    @Environment(StudyTimerStore.self) private var timerStore

    let isViewingToday: Bool
    let onStartTimer: () -> Void
    let onFinishTimer: () -> Void
    let onOpenManualEntry: () -> Void

    @State private var showDiscardConfirm = false

    var body: some View {
        Group {
            if timerStore.status == .idle {
                idleContent
            } else {
                activeContent
            }
        }
        .padding(16)
        .background(palette.panelBackgroundColor, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(palette.borderColor.opacity(0.8))
        }
        .confirmationDialog(
            "放弃本次计时？",
            isPresented: $showDiscardConfirm,
            titleVisibility: .visible
        ) {
            Button("放弃", role: .destructive) {
                timerStore.discard()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("当前已计时的学习时长将不会保存。")
        }
    }

    private var idleContent: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text("专注计时")
                        .font(.headline)
                        .foregroundStyle(palette.primaryTextColor)

                    Text("默认方式")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.secondaryTextColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(palette.chipBackgroundColor, in: Capsule())
                }

                Text("无需提前填写，点“开始学习”即刻计时；点“结束”自动带入时长再选学科和内容。")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryTextColor)

                if !isViewingToday {
                    Text("当前正在查看历史日期，点击“开始学习”将自动切回今天并开始计时。")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(palette.accentColor)
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 10) {
                Button(action: onStartTimer) {
                    Label("开始学习", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button(action: onOpenManualEntry) {
                    Label("手动输入分钟", systemImage: "plus")
                        .font(.subheadline.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }

    @ViewBuilder
    private var activeContent: some View {
        if timerStore.status == .running {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                activeRow(elapsedSeconds: timerStore.elapsedSeconds(at: context.date))
            }
        } else {
            activeRow(elapsedSeconds: timerStore.elapsedSeconds())
        }
    }

    private func activeRow(elapsedSeconds: Int) -> some View {
        let isRunning = timerStore.status == .running
        let startedLabel = timerStore.sessionStartedAt.map {
            "\(StudyTimeDurationFormatter.timeText(for: $0)) 开始"
        } ?? ""

        return HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(isRunning ? palette.accentColor : palette.tertiaryTextColor)
                        .frame(width: 8, height: 8)

                    Text(isRunning ? "正在计时 · 记录到今天" : "已暂停 · 记录到今天")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isRunning ? palette.accentColor : palette.secondaryTextColor)

                    if !startedLabel.isEmpty {
                        Text(startedLabel)
                            .font(.caption)
                            .foregroundStyle(palette.secondaryTextColor)
                            .monospacedDigit()
                    }
                }

                Text(StudyTimeDurationFormatter.clockText(seconds: elapsedSeconds))
                    .font(.system(size: 34, weight: .bold, design: .monospaced))
                    .foregroundStyle(palette.primaryTextColor)
                    .monospacedDigit()
            }

            Spacer(minLength: 8)

            HStack(spacing: 10) {
                Button {
                    if isRunning {
                        timerStore.pause()
                    } else {
                        timerStore.resume()
                    }
                } label: {
                    Label(isRunning ? "暂停" : "继续", systemImage: isRunning ? "pause.fill" : "play.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Button(action: onFinishTimer) {
                    Label("结束并记录", systemImage: "stop.fill")
                        .fontWeight(.semibold)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)

                Button(role: .destructive) {
                    if elapsedSeconds >= 60 {
                        showDiscardConfirm = true
                    } else {
                        timerStore.discard()
                    }
                } label: {
                    Text("放弃")
                }
                .buttonStyle(.borderless)
                .controlSize(.regular)
            }
        }
    }
}

// MARK: - Daily Study Summary Card (3-Tier, No Percentages)

struct HomeDailyStudySummaryCard: View {
    @Environment(\.paperClipAppPalette) private var palette

    let snapshot: DailyStudyTimeSnapshot

    private let legendColumns = [
        GridItem(.adaptive(minimum: 138), spacing: 8)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("当日学习总时长")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryTextColor)

                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(StudyTimeDurationFormatter.fullText(minutes: snapshot.totalMinutes))
                            .font(.system(size: 28, weight: .bold))
                            .foregroundStyle(palette.primaryTextColor)
                            .monospacedDigit()

                        Text(
                            snapshot.totalMinutes > 0
                                ? "(共 \(snapshot.totalMinutes) 分钟)"
                                : "点击上方“开始学习”或下方学科卡片开始记录"
                        )
                        .font(.caption)
                        .foregroundStyle(palette.secondaryTextColor)
                        .monospacedDigit()
                    }
                }

                Spacer(minLength: 8)

                Text(
                    snapshot.recordCount > 0
                        ? "涉及 \(snapshot.activeSubjects.count) 门学科 · \(snapshot.recordCount) 笔记录"
                        : "当天尚未记录学习时间"
                )
                .font(.caption)
                .foregroundStyle(palette.secondaryTextColor)
                .monospacedDigit()
                .lineLimit(1)
            }

            stackedBar

            if !snapshot.subjectTotals.isEmpty {
                LazyVGrid(columns: legendColumns, spacing: 8) {
                    ForEach(snapshot.subjectTotals) { total in
                        legendTile(total)
                    }
                }
            }
        }
        .padding(16)
        .background(palette.panelBackgroundColor, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(palette.borderColor.opacity(0.8))
        }
    }

    private var stackedBar: some View {
        GeometryReader { proxy in
            let totalWidth = proxy.size.width
            let active = snapshot.subjectTotals
            let gap: CGFloat = 2
            let availableWidth = max(0, totalWidth - gap * CGFloat(max(0, active.count - 1)))

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.rowBackgroundColor)

                if snapshot.totalMinutes > 0, !active.isEmpty {
                    HStack(spacing: gap) {
                        ForEach(active) { item in
                            let rawWidth = availableWidth * CGFloat(item.minutes) / CGFloat(snapshot.totalMinutes)
                            RoundedRectangle(cornerRadius: 5)
                                .fill(item.subject.tintColor)
                                .frame(width: max(6, rawWidth))
                        }
                    }
                    .clipShape(Capsule())
                }
            }
        }
        .frame(height: 10)
    }

    private func legendTile(_ total: StudyTimeSubjectTotal) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(total.subject.tintColor)
                .frame(width: 8, height: 8)

            Text(total.subject.title)
                .font(.caption.weight(.medium))
                .foregroundStyle(palette.primaryTextColor)
                .lineLimit(1)

            Spacer(minLength: 4)

            Text("\(total.minutes) 分钟")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.primaryTextColor)
                .monospacedDigit()
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(palette.pageBackgroundColor, in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9)
                .stroke(palette.borderColor.opacity(0.65))
        }
    }
}

// MARK: - Nested Outer Subject Cards -> Compact Inner Record Cards

struct HomeSubjectCardsSection: View {
    @Environment(\.paperClipAppPalette) private var palette

    let snapshot: DailyStudyTimeSnapshot
    let onAddSubject: (StudyTimeSubject) -> Void
    let onEditRecord: (StudyTimeRecordItem) -> Void
    let onDeleteRecord: (StudyTimeRecordItem) -> Void

    private let innerRecordColumns = [
        GridItem(.adaptive(minimum: 205), spacing: 10)
    ]

    private let emptySubjectColumns = [
        GridItem(.adaptive(minimum: 155), spacing: 10)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 8) {
                    Text("分学科学习时间")
                        .font(.headline)
                        .foregroundStyle(palette.primaryTextColor)

                    Text("语文 · 数学 · 英语 · 物理 · 化学 · 生物 · 其他")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryTextColor)
                }

                Spacer()

                Text("学科大卡片 · 每笔学习独立小卡片")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryTextColor)
            }

            if !snapshot.activeSubjects.isEmpty {
                VStack(spacing: 12) {
                    ForEach(snapshot.activeSubjects) { subject in
                        activeSubjectOuterCard(subject)
                    }
                }
            }

            if !snapshot.emptySubjects.isEmpty {
                LazyVGrid(columns: emptySubjectColumns, spacing: 10) {
                    ForEach(snapshot.emptySubjects) { subject in
                        emptySubjectOuterCard(subject)
                    }
                }
            }
        }
    }

    private func activeSubjectOuterCard(_ subject: StudyTimeSubject) -> some View {
        let items = snapshot.items(for: subject)
        let subtotal = snapshot.subtotalMinutes(for: subject)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Circle()
                    .fill(subject.tintColor)
                    .frame(width: 10, height: 10)

                Text(subject.title)
                    .font(.headline)
                    .foregroundStyle(palette.primaryTextColor)

                Text("共 \(StudyTimeDurationFormatter.fullText(minutes: subtotal))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(subject.tintColor)
                    .monospacedDigit()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(palette.chipBackgroundColor, in: Capsule())

                Text("\(items.count) 笔")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryTextColor)
                    .monospacedDigit()

                Spacer()

                Button {
                    onAddSubject(subject)
                } label: {
                    Label("添加\(subject.title)", systemImage: "plus")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            LazyVGrid(columns: innerRecordColumns, spacing: 10) {
                ForEach(items) { item in
                    compactInnerRecordCard(item, subject: subject)
                }

                quickAddInnerCard(for: subject)
            }
        }
        .padding(14)
        .background(palette.panelBackgroundColor, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(palette.borderColor.opacity(0.8))
        }
    }

    private func compactInnerRecordCard(
        _ item: StudyTimeRecordItem,
        subject: StudyTimeSubject
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(item.durationMinutes)")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(subject.tintColor)
                        .monospacedDigit()
                    Text("分钟")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(subject.tintColor)
                }

                Text(item.activity)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(palette.primaryTextColor)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }

            HStack(spacing: 6) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(subject.tintColor)
                        .frame(width: 6, height: 6)
                    Text(item.sourceDescription)
                        .font(.caption)
                        .foregroundStyle(palette.secondaryTextColor)
                        .monospacedDigit()
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button("编辑") {
                    onEditRecord(item)
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(palette.secondaryTextColor)

                Button("删除", role: .destructive) {
                    onDeleteRecord(item)
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
        .background(palette.pageBackgroundColor, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(palette.borderColor.opacity(0.75))
        }
    }

    private func quickAddInnerCard(for subject: StudyTimeSubject) -> some View {
        Button {
            onAddSubject(subject)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus.circle")
                    .font(.subheadline)
                Text("再记一笔\(subject.title)")
                    .font(.caption.weight(.medium))
            }
            .foregroundStyle(palette.secondaryTextColor)
            .frame(maxWidth: .infinity, minHeight: 66)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(palette.pageBackgroundColor.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .foregroundStyle(palette.borderColor)
            }
        }
        .buttonStyle(.plain)
    }

    private func emptySubjectOuterCard(_ subject: StudyTimeSubject) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 6) {
                    Circle()
                        .fill(subject.tintColor)
                        .frame(width: 8, height: 8)
                    Text(subject.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.primaryTextColor)
                }

                Spacer()

                Text("0 分钟")
                    .font(.caption)
                    .foregroundStyle(palette.tertiaryTextColor)
                    .monospacedDigit()
            }

            Button {
                onAddSubject(subject)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.caption)
                    Text("添加\(subject.title)记录")
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(palette.secondaryTextColor)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(palette.pageBackgroundColor.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .foregroundStyle(palette.borderColor)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(palette.panelBackgroundColor, in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(palette.borderColor.opacity(0.75))
        }
    }
}
