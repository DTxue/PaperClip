import SwiftUI

enum StudyTimeSheetMode: Identifiable {
    case timerFinish(CompletedStudyTimerSession)
    case manual(date: Date, initialSubject: StudyTimeSubject)
    case edit(StudyTimeRecordItem)

    var id: String {
        switch self {
        case .timerFinish(let session):
            return "timer-\(session.id.uuidString)"
        case .manual(let date, let subject):
            return "manual-\(Int(date.timeIntervalSince1970))-\(subject.rawValue)"
        case .edit(let item):
            return "edit-\(item.id.uuidString)"
        }
    }

    var isTimerFinish: Bool {
        if case .timerFinish = self { return true }
        return false
    }

    var title: String {
        switch self {
        case .timerFinish: return "结束计时 · 选择学科与内容"
        case .manual: return "手动输入学习时间"
        case .edit: return "编辑学习时间"
        }
    }
}

struct StudyTimeRecordSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.paperClipAppPalette) private var palette

    let mode: StudyTimeSheetMode
    let onSaveTimerFinish: (CompletedStudyTimerSession, StudyTimeSubject, String) -> Bool
    let onDiscardTimer: () -> Void
    let onSaveManual: (Date, StudyTimeSubject, Int, String) -> Bool
    let onSaveEdit: (UUID, StudyTimeSubject, Int, String) -> Bool

    @State private var selectedSubject: StudyTimeSubject
    @State private var minutes: Int
    @State private var activity: String
    @FocusState private var isActivityFocused: Bool

    private let subjectColumns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)
    private let quickMinutes = [10, 15, 20, 30, 45, 60]

    init(
        mode: StudyTimeSheetMode,
        onSaveTimerFinish: @escaping (CompletedStudyTimerSession, StudyTimeSubject, String) -> Bool,
        onDiscardTimer: @escaping () -> Void,
        onSaveManual: @escaping (Date, StudyTimeSubject, Int, String) -> Bool,
        onSaveEdit: @escaping (UUID, StudyTimeSubject, Int, String) -> Bool
    ) {
        self.mode = mode
        self.onSaveTimerFinish = onSaveTimerFinish
        self.onDiscardTimer = onDiscardTimer
        self.onSaveManual = onSaveManual
        self.onSaveEdit = onSaveEdit

        switch mode {
        case .timerFinish(let session):
            _selectedSubject = State(initialValue: .chinese)
            _minutes = State(initialValue: session.durationMinutes)
            _activity = State(initialValue: "")
        case .manual(_, let initialSubject):
            _selectedSubject = State(initialValue: initialSubject)
            _minutes = State(initialValue: 30)
            _activity = State(initialValue: "")
        case .edit(let item):
            _selectedSubject = State(initialValue: item.subject)
            _minutes = State(initialValue: item.durationMinutes)
            _activity = State(initialValue: item.activity == "自主学习" ? "" : item.activity)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if case .timerFinish(let session) = mode {
                        timerSummaryBanner(session)
                    }

                    subjectSection

                    activitySection

                    if !mode.isTimerFinish {
                        durationSection
                    }
                }
                .padding(20)
            }
            .paperClipThemedSurface(.page)
            .navigationTitle(mode.title)
            .navigationBarTitleDisplayMode(.inline)
            .editSheetToolbar(
                cancelTitle: "取消",
                confirmTitle: "保存记录",
                isConfirmDisabled: !mode.isTimerFinish && minutes < 1,
                onCancel: { dismiss() },
                onConfirm: saveAndDismiss
            )
            .onAppear {
                isActivityFocused = true
            }
        }
    }

    private func timerSummaryBanner(_ session: CompletedStudyTimerSession) -> some View {
        let exact = StudyTimeDurationFormatter.exactMinutesSecondsText(seconds: session.elapsedSeconds)
        let range = StudyTimeDurationFormatter.timeRangeText(startedAt: session.startedAt, endedAt: session.endedAt) ?? ""

        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("已完成计时 · 自动记录 \(session.durationMinutes) 分钟")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(palette.accentColor)

                Text(range.isEmpty ? "实际计时 \(exact)" : "实际计时 \(exact)（\(range)）")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryTextColor)
                    .monospacedDigit()
            }

            Spacer()

            Button("放弃计时", role: .destructive) {
                onDiscardTimer()
                dismiss()
            }
            .buttonStyle(.borderless)
            .font(.caption.weight(.medium))
        }
        .padding(14)
        .background(palette.panelBackgroundColor, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(palette.borderColor.opacity(0.8))
        }
    }

    private var subjectSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("选择学科")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.secondaryTextColor)

            LazyVGrid(columns: subjectColumns, spacing: 8) {
                ForEach(StudyTimeSubject.allCases) { subject in
                    let isSelected = selectedSubject == subject
                    Button {
                        selectedSubject = subject
                    } label: {
                        VStack(spacing: 5) {
                            Circle()
                                .fill(subject.tintColor)
                                .frame(width: 8, height: 8)
                            Text(subject.title)
                                .font(.caption.weight(isSelected ? .semibold : .medium))
                                .foregroundStyle(palette.primaryTextColor)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            isSelected ? palette.chipBackgroundColor : palette.panelBackgroundColor,
                            in: RoundedRectangle(cornerRadius: 12)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(
                                    isSelected ? palette.accentColor : palette.borderColor.opacity(0.75),
                                    lineWidth: isSelected ? 1.5 : 1
                                )
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var activitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("学习内容")
                .font(.caption.weight(.semibold))
                .foregroundStyle(palette.secondaryTextColor)

            TextField("例如：读书、默写、复习、课外作业", text: $activity)
                .focused($isActivityFocused)
                .textFieldStyle(.roundedBorder)

            FlowTagsRow(tags: selectedSubject.suggestedActivities, selectedTag: activity.trimmingCharacters(in: .whitespacesAndNewlines)) { tag in
                activity = tag
            }
        }
    }

    private var durationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("学习时长（分钟）")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(palette.secondaryTextColor)

                Spacer()

                HStack(spacing: 8) {
                    Button("-5") {
                        minutes = max(1, minutes - 5)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    TextField("分钟", value: $minutes, format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .monospacedDigit()
                        .frame(width: 64)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: minutes) { _, newValue in
                            if newValue < 1 { minutes = 1 }
                            if newValue > 600 { minutes = 600 }
                        }

                    Button("+5") {
                        minutes = min(600, minutes + 5)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                ForEach(quickMinutes, id: \.self) { value in
                    let isSelected = minutes == value
                    Button {
                        minutes = value
                    } label: {
                        Text("\(value)分")
                            .font(.caption.weight(isSelected ? .semibold : .medium))
                            .monospacedDigit()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                isSelected ? palette.accentColor : palette.panelBackgroundColor,
                                in: RoundedRectangle(cornerRadius: 9)
                            )
                            .foregroundStyle(isSelected ? Color.white : palette.secondaryTextColor)
                            .overlay {
                                RoundedRectangle(cornerRadius: 9)
                                    .stroke(isSelected ? palette.accentColor : palette.borderColor.opacity(0.75))
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 6)
    }

    private func saveAndDismiss() {
        let didSave: Bool
        switch mode {
        case .timerFinish(let session):
            didSave = onSaveTimerFinish(session, selectedSubject, activity)
        case .manual(let date, _):
            didSave = onSaveManual(date, selectedSubject, max(1, minutes), activity)
        case .edit(let item):
            didSave = onSaveEdit(item.id, selectedSubject, max(1, minutes), activity)
        }
        if didSave {
            dismiss()
        }
    }
}

private struct FlowTagsRow: View {
    @Environment(\.paperClipAppPalette) private var palette

    let tags: [String]
    let selectedTag: String
    let onSelect: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tags, id: \.self) { tag in
                    let isSelected = selectedTag == tag
                    Button {
                        onSelect(tag)
                    } label: {
                        Text(tag)
                            .font(.caption.weight(isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? palette.primaryTextColor : palette.secondaryTextColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                isSelected ? palette.chipBackgroundColor : palette.panelBackgroundColor,
                                in: Capsule()
                            )
                            .overlay {
                                Capsule()
                                    .stroke(isSelected ? palette.accentColor : palette.borderColor.opacity(0.75))
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }
}
