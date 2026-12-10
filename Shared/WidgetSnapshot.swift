import Foundation

/// A compact, Codable picture of "today" that the app writes and the widgets read.
/// It lives in the shared app-group defaults so widgets never need to open the database.
struct WidgetSnapshot: Codable, Equatable {
    struct Item: Codable, Hashable, Identifiable {
        var id: String
        var title: String
        var start: Date?
        var end: Date?
        var kind: String
    }

    var generatedAt: Date
    var tierRaw: Int
    var tasksOpen: Int
    var tasksDone: Int
    var invoicesDueCount: Int
    var followUpsDueCount: Int
    var headline: String
    var nextItems: [Item]

    var tier: Tier { Tier(rawValue: tierRaw) ?? .free }
    var isUnlocked: Bool { tier >= .pro }

    var progress: Double {
        let total = tasksOpen + tasksDone
        return total == 0 ? 0 : Double(tasksDone) / Double(total)
    }

    static let storageKey = "dayforge.widgetSnapshot.v1"

    static var appGroupID: String {
        (Bundle.main.object(forInfoDictionaryKey: "DFAppGroup") as? String) ?? "group.com.dmoyes.dayforge"
    }

    private static var defaults: UserDefaults? { UserDefaults(suiteName: appGroupID) }

    static func load() -> WidgetSnapshot? {
        guard let data = defaults?.data(forKey: storageKey) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        Self.defaults?.set(data, forKey: Self.storageKey)
    }

    static let placeholder = WidgetSnapshot(
        generatedAt: Date(),
        tierRaw: Tier.pro.rawValue,
        tasksOpen: 5,
        tasksDone: 3,
        invoicesDueCount: 2,
        followUpsDueCount: 1,
        headline: "Make it a great day",
        nextItems: [
            Item(id: "1", title: "Proposal for Acme", start: Date(), end: Date().addingTimeInterval(3600), kind: "task"),
            Item(id: "2", title: "Team stand-up", start: Date().addingTimeInterval(5400), end: Date().addingTimeInterval(7200), kind: "event"),
            Item(id: "3", title: "Call Rivera & Co.", start: Date().addingTimeInterval(10800), end: Date().addingTimeInterval(12600), kind: "followUp")
        ]
    )
}
