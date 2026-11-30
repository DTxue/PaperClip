import Foundation
import SwiftData
import SwiftUI

enum StudyTimeSubject: String, CaseIterable, Identifiable, Codable, Sendable {
    case chinese
    case math
    case english
    case physics
    case chemistry
    case biology
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chinese: return "语文"
        case .math: return "数学"
        case .english: return "英语"
        case .physics: return "物理"
        case .chemistry: return "化学"
        case .biology: return "生物"
        case .other: return "其他"
        }
    }

    var sfSymbol: String {
        switch self {
        case .chinese: return "character.book.closed"
        case .math: return "function"
        case .english: return "globe"
        case .physics: return "atom"
        case .chemistry: return "flask"
        case .biology: return "leaf"
        case .other: return "square.grid.2x2"
        }
    }

    var tintColor: Color {
        switch self {
        case .chinese: return .blue
        case .math: return .orange
        case .english: return .green
        case .physics: return .purple
        case .chemistry: return .pink
        case .biology: return .teal
        case .other: return .secondary
        }
    }

    var suggestedActivities: [String] {
        switch self {
        case .chinese:
            return ["读书", "默写", "背诵", "阅读理解", "作文", "课外作业"]
        case .math:
            return ["复习", "课外作业", "刷题", "订正错题", "预习"]
        case .english:
            return ["背单词", "默写", "听力", "阅读", "课外作业"]
        case .physics:
            return ["复习", "课外作业", "刷题", "实验整理", "订正错题"]
        case .chemistry:
            return ["背方程式", "复习", "课外作业", "实验整理", "刷题"]
        case .biology:
            return ["背诵", "复习", "课外作业", "整理图谱", "刷题"]
        case .other:
            return ["整理笔记", "预习", "课外阅读", "综合复习"]
        }
    }
}

enum StudyTimeEntryMethod: String, Codable, Sendable {
    case timer
    case manual
}

@Model
final class StudyTimeRecord {
    var id: UUID
    var date: Date
    var subjectRawValue: String
    var durationMinutes: Int
    var durationSeconds: Int?
    var startedAt: Date?
    var endedAt: Date?
    var entryMethodRawValue: String
    var activity: String
    var createdAt: Date
    var updatedAt: Date

    init(
        date: Date,
        subject: StudyTimeSubject,
        durationMinutes: Int,
        activity: String,
        entryMethod: StudyTimeEntryMethod = .manual,
        durationSeconds: Int? = nil,
        startedAt: Date? = nil,
        endedAt: Date? = nil,
        calendar: Calendar = .current
    ) {
        let now = Date()
        self.id = UUID()
        self.date = calendar.startOfDay(for: date)
        self.subjectRawValue = subject.rawValue
        self.durationMinutes = max(1, durationMinutes)
        self.durationSeconds = durationSeconds
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.entryMethodRawValue = entryMethod.rawValue
        self.activity = activity.trimmingCharacters(in: .whitespacesAndNewlines)
        self.createdAt = now
        self.updatedAt = now
    }

    var subject: StudyTimeSubject {
        StudyTimeSubject(rawValue: subjectRawValue) ?? .other
    }

    var entryMethod: StudyTimeEntryMethod {
        StudyTimeEntryMethod(rawValue: entryMethodRawValue) ?? .manual
    }

    var displayActivity: String {
        let trimmed = activity.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "自主学习" : trimmed
    }
}
