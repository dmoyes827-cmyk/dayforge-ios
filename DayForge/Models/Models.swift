import Foundation
import SwiftData

enum TaskSource: String {
    case manual, voice, followUp, invoice
}

@Model
final class TaskItem {
    var id: UUID = UUID()
    var title: String = ""
    var notes: String = ""
    var dueDate: Date?
    var durationMinutes: Int = 30
    var priority: Int = 1
    var isDone: Bool = false
    var completedAt: Date?
    var createdAt: Date = Date()
    var clientID: UUID?
    var sourceRaw: String = TaskSource.manual.rawValue

    init(title: String, dueDate: Date? = nil, durationMinutes: Int = 30, priority: Int = 1,
         clientID: UUID? = nil, source: TaskSource = .manual) {
        self.title = title
        self.dueDate = dueDate
        self.durationMinutes = durationMinutes
        self.priority = priority
        self.clientID = clientID
        self.sourceRaw = source.rawValue
    }

    var source: TaskSource { TaskSource(rawValue: sourceRaw) ?? .manual }

    var plannerTask: PlannerTask {
        PlannerTask(id: id, title: title, durationMinutes: durationMinutes, priority: priority,
                    dueDate: dueDate, isClientRelated: clientID != nil)
    }
}

@Model
final class Client {
    var id: UUID = UUID()
    var name: String = ""
    var company: String = ""
    var email: String = ""
    var phone: String = ""
    var notes: String = ""
    var followUpEveryDays: Int = 14
    var lastContacted: Date?
    var nextFollowUp: Date?
    var createdAt: Date = Date()

    init(name: String, company: String = "", email: String = "", phone: String = "", followUpEveryDays: Int = 14) {
        self.name = name
        self.company = company
        self.email = email
        self.phone = phone
        self.followUpEveryDays = followUpEveryDays
        self.nextFollowUp = Calendar.current.date(byAdding: .day, value: followUpEveryDays, to: Date())
    }

    var displayName: String { company.isEmpty ? name : "\(name) · \(company)" }

    func isFollowUpDue(now: Date = Date()) -> Bool {
        guard let nextFollowUp else { return false }
        return nextFollowUp <= now
    }

    func logContact(now: Date = Date()) {
        lastContacted = now
        nextFollowUp = Calendar.current.date(byAdding: .day, value: max(1, followUpEveryDays), to: now)
    }
}

@Model
final class Invoice {
    var id: UUID = UUID()
    var number: String = ""
    var clientID: UUID?
    var clientName: String = ""
    var issueDate: Date = Date()
    var dueDate: Date = Date()
    var statusRaw: String = InvoiceStatus.draft.rawValue
    var itemsData: Data = Data()
    var taxRatePercent: Double = 0
    var notes: String = ""
    var currencyCode: String = "USD"

    init(number: String, clientName: String, clientID: UUID? = nil, dueInDays: Int = 14,
         lines: [InvoiceLine] = [], taxRatePercent: Double = 0, currencyCode: String = "USD") {
        self.number = number
        self.clientName = clientName
        self.clientID = clientID
        self.dueDate = Calendar.current.date(byAdding: .day, value: dueInDays, to: Date()) ?? Date()
        self.taxRatePercent = taxRatePercent
        self.currencyCode = currencyCode
        self.itemsData = (try? JSONEncoder().encode(lines)) ?? Data()
    }

    var status: InvoiceStatus {
        get { InvoiceStatus(rawValue: statusRaw) ?? .draft }
        set { statusRaw = newValue.rawValue }
    }

    var lines: [InvoiceLine] {
        get { (try? JSONDecoder().decode([InvoiceLine].self, from: itemsData)) ?? [] }
        set { itemsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    var subtotal: Double { InvoiceMath.subtotal(lines) }
    var tax: Double { InvoiceMath.tax(subtotal: subtotal, ratePercent: taxRatePercent) }
    var total: Double { subtotal + tax }
    var isOverdue: Bool { InvoiceMath.isOverdue(dueDate: dueDate, status: status, now: Date()) }
}

@Model
final class VoiceNote {
    var id: UUID = UUID()
    var createdAt: Date = Date()
    var transcript: String = ""
    var itemCount: Int = 0

    init(transcript: String, itemCount: Int) {
        self.transcript = transcript
        self.itemCount = itemCount
    }
}
