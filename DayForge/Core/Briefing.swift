import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

struct DaySummary {
    var now: Date
    var openTasks: Int
    var overdueTasks: Int
    var meetings: Int
    var nextTitle: String?
    var nextStart: Date?
    var followUpsDue: Int
    var invoicesDueCount: Int
    var invoicesDueTotal: Double
    var currencyCode: String
}

enum Briefing {
    static func greeting(for date: Date, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: date) {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Burning the midnight oil"
        }
    }

    /// Deterministic fallback used whenever on-device intelligence isn't available.
    static func heuristic(_ s: DaySummary) -> String {
        var sentences: [String] = []
        if s.openTasks == 0 && s.meetings == 0 {
            sentences.append("Your day is wide open. Capture something worth building.")
        } else {
            var line = "\(s.openTasks) \(s.openTasks == 1 ? "task" : "tasks") and \(s.meetings) \(s.meetings == 1 ? "meeting" : "meetings") today."
            if s.overdueTasks > 0 { line += " \(s.overdueTasks) overdue." }
            sentences.append(line)
        }
        if let title = s.nextTitle, let start = s.nextStart {
            sentences.append("Up next: \(title) at \(start.formatted(date: .omitted, time: .shortened)).")
        }
        if s.followUpsDue > 0 {
            sentences.append("\(s.followUpsDue) client \(s.followUpsDue == 1 ? "follow-up needs" : "follow-ups need") you.")
        }
        if s.invoicesDueCount > 0 {
            let amount = s.invoicesDueTotal.formatted(.currency(code: s.currencyCode))
            sentences.append("\(s.invoicesDueCount) \(s.invoicesDueCount == 1 ? "invoice" : "invoices") (\(amount)) to chase.")
        }
        return sentences.joined(separator: " ")
    }

    static func prompt(for s: DaySummary) -> String {
        """
        Facts about the user's day:
        - Open tasks: \(s.openTasks) (overdue: \(s.overdueTasks))
        - Meetings: \(s.meetings)
        - Next item: \(s.nextTitle ?? "none")
        - Client follow-ups due: \(s.followUpsDue)
        - Invoices to chase: \(s.invoicesDueCount)
        Write a motivating two-sentence briefing for a small business owner. Use only these facts.
        """
    }
}

/// Wraps Apple's on-device Foundation Models (iOS 26+). Every call falls back gracefully.
enum OnDeviceAI {
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    static func briefing(for summary: DaySummary) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability else { return nil }
            let session = LanguageModelSession(instructions: "You are DayForge, a concise, upbeat assistant for busy small business owners. Never invent facts.")
            do {
                let response = try await session.respond(to: Briefing.prompt(for: summary))
                let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? nil : text
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}
