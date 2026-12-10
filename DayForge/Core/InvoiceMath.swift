import Foundation

struct InvoiceLine: Codable, Hashable, Identifiable {
    var id = UUID()
    var details: String = ""
    var quantity: Double = 1
    var unitPrice: Double = 0

    var amount: Double { quantity * unitPrice }
}

enum InvoiceStatus: String, CaseIterable, Identifiable {
    case draft, sent, paid
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum InvoiceMath {
    static func subtotal(_ lines: [InvoiceLine]) -> Double {
        lines.reduce(0) { $0 + $1.amount }
    }

    static func tax(subtotal: Double, ratePercent: Double) -> Double {
        (subtotal * max(0, ratePercent) / 100 * 100).rounded() / 100
    }

    static func total(_ lines: [InvoiceLine], taxRatePercent: Double) -> Double {
        let sub = subtotal(lines)
        return sub + tax(subtotal: sub, ratePercent: taxRatePercent)
    }

    static func isOverdue(dueDate: Date, status: InvoiceStatus, now: Date, calendar: Calendar = .current) -> Bool {
        status == .sent && calendar.startOfDay(for: dueDate) < calendar.startOfDay(for: now)
    }

    /// "INV-0001" style numbering that continues from the highest existing number.
    static func nextNumber(existing: [String]) -> String {
        let highest = existing.compactMap { number -> Int? in
            guard number.hasPrefix("INV-") else { return nil }
            return Int(number.dropFirst(4))
        }.max() ?? 0
        return String(format: "INV-%04d", highest + 1)
    }
}
