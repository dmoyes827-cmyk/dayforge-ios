import EventKit
import Foundation

struct CalendarEvent: Identifiable, Hashable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var isAllDay: Bool
    var location: String?
}

@MainActor
final class CalendarService: ObservableObject {
    @Published private(set) var events: [CalendarEvent] = []
    @Published private(set) var hasAccess = false
    @Published private(set) var isDenied = false

    private let store = EKEventStore()
    private var observer: NSObjectProtocol?
    private var loadedDay: Date = Date()

    init() {
        updateStatus()
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.reload() }
        }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    private func updateStatus() {
        let status = EKEventStore.authorizationStatus(for: .event)
        hasAccess = status == .fullAccess
        isDenied = status == .denied || status == .restricted
    }

    func requestAccess() async {
        do {
            _ = try await store.requestFullAccessToEvents()
        } catch {
            // Falls through to the status check below.
        }
        updateStatus()
        reload()
    }

    func load(day: Date) {
        loadedDay = day
        reload()
    }

    private func reload() {
        updateStatus()
        guard hasAccess else { events = []; return }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: loadedDay)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        events = store.events(matching: predicate)
            .map { CalendarEvent(id: $0.eventIdentifier ?? UUID().uuidString, title: $0.title ?? "Event",
                                 start: $0.startDate, end: $0.endDate, isAllDay: $0.isAllDay, location: $0.location) }
            .sorted { $0.start < $1.start }
    }

    /// Meetings that actually block time (all-day events don't).
    var busyIntervals: [BusyInterval] {
        events.filter { !$0.isAllDay }.map { BusyInterval(start: $0.start, end: $0.end) }
    }

    func addBlocks(_ blocks: [PlanBlock]) throws -> Int {
        var added = 0
        for block in blocks {
            let event = EKEvent(eventStore: store)
            event.title = "DayForge: \(block.title)"
            event.startDate = block.start
            event.endDate = block.end
            event.notes = block.reason
            event.calendar = store.defaultCalendarForNewEvents
            try store.save(event, span: .thisEvent)
            added += 1
        }
        reload()
        return added
    }
}
