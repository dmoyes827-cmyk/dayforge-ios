import ActivityKit
import Foundation
import SwiftData
import WidgetKit

@MainActor
enum FocusActivityController {
    private static var current: Activity<FocusActivityAttributes>?

    static var isRunning: Bool { current != nil || !Activity<FocusActivityAttributes>.activities.isEmpty }

    @discardableResult
    static func start(title: String, minutes: Int) -> Bool {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return false }
        Task { await stop() }
        let start = Date()
        let end = start.addingTimeInterval(TimeInterval(max(1, minutes) * 60))
        let state = FocusActivityAttributes.ContentState(title: title, startDate: start, endDate: end)
        do {
            current = try Activity.request(attributes: FocusActivityAttributes(planName: "Focus"),
                                           content: ActivityContent(state: state, staleDate: end),
                                           pushType: nil)
            return true
        } catch {
            return false
        }
    }

    static func stop() async {
        for activity in Activity<FocusActivityAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        current = nil
    }
}

/// Builds the widget snapshot from the database and calendar, then asks WidgetKit to refresh.
@MainActor
enum SnapshotWriter {
    static func refresh(tasks: [TaskItem], clients: [Client], invoices: [Invoice], events: [CalendarEvent],
                        plan: [PlanBlock], tier: Tier, headline: String, now: Date = Date()) {
        let calendar = Calendar.current
        let doneToday = tasks.filter { $0.isDone && ($0.completedAt.map { calendar.isDateInToday($0) } ?? false) }.count
        let open = tasks.filter { !$0.isDone }

        var items: [WidgetSnapshot.Item] = events.filter { !$0.isAllDay && $0.end > now }.map {
            WidgetSnapshot.Item(id: $0.id, title: $0.title, start: $0.start, end: $0.end, kind: "event")
        }
        items += plan.filter { $0.end > now }.map {
            WidgetSnapshot.Item(id: $0.id.uuidString, title: $0.title, start: $0.start, end: $0.end, kind: "task")
        }
        items.sort { ($0.start ?? .distantFuture) < ($1.start ?? .distantFuture) }

        let snapshot = WidgetSnapshot(
            generatedAt: now,
            tierRaw: tier.rawValue,
            tasksOpen: open.count,
            tasksDone: doneToday,
            invoicesDueCount: invoices.filter { $0.status == .sent && $0.dueDate <= now }.count,
            followUpsDueCount: clients.filter { $0.isFollowUpDue(now: now) }.count,
            headline: headline,
            nextItems: Array(items.prefix(4)))
        var previous = WidgetSnapshot.load()
        previous?.generatedAt = now
        guard snapshot != previous else { return }
        snapshot.save()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
