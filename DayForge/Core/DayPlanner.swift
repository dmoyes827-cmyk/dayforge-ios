import Foundation

struct PlannerTask: Identifiable, Hashable {
    var id: UUID
    var title: String
    var durationMinutes: Int
    var priority: Int
    var dueDate: Date?
    var isClientRelated: Bool = false
}

struct BusyInterval: Hashable {
    var start: Date
    var end: Date
}

struct PlanBlock: Identifiable, Hashable, Codable {
    var id: UUID
    var title: String
    var start: Date
    var end: Date
    var score: Double
    var reason: String
}

struct DayPlan: Equatable {
    var blocks: [PlanBlock]
    var unscheduledIDs: [UUID]
}

/// Heuristic, fully on-device planner: ranks tasks, then drops them into the free gaps between meetings.
struct DayPlanner {
    var calendar: Calendar = .current
    var workStartMinute = 9 * 60
    var workEndMinute = 17 * 60
    var bufferMinutes = 5
    var granularityMinutes = 5

    func score(_ task: PlannerTask, now: Date) -> (value: Double, reason: String) {
        var value = Double(max(0, min(3, task.priority))) * 10
        var reason = task.priority >= 2 ? "High priority" : (task.durationMinutes <= 15 ? "Quick win" : "Good fit")

        if let due = task.dueDate {
            let today = calendar.startOfDay(for: now)
            let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: due)).day ?? 0
            if days < 0 {
                value += 25 + Double(min(-days, 5)) * 2
                reason = "Overdue"
            } else if days == 0 {
                value += 18
                reason = "Due today"
            } else if days == 1 {
                value += 8
                reason = "Due tomorrow"
            } else if days <= 3 {
                value += 4
            }
        }
        if task.isClientRelated {
            value += 3
            if reason == "Good fit" { reason = "Client follow-up" }
        }
        if task.durationMinutes <= 15 { value += 2 }
        return (value, reason)
    }

    func freeGaps(busy: [BusyInterval], day: Date, now: Date) -> [DateInterval] {
        let dayStart = calendar.startOfDay(for: day)
        var windowStart = dayStart.addingTimeInterval(TimeInterval(workStartMinute * 60))
        let windowEnd = dayStart.addingTimeInterval(TimeInterval(workEndMinute * 60))

        if calendar.isDate(day, inSameDayAs: now) {
            let minutes = Int(now.timeIntervalSince(dayStart) / 60)
            let rounded = ((minutes + granularityMinutes - 1) / granularityMinutes) * granularityMinutes
            windowStart = max(windowStart, dayStart.addingTimeInterval(TimeInterval(rounded * 60)))
        }
        guard windowStart < windowEnd else { return [] }

        var gaps: [DateInterval] = []
        var cursor = windowStart
        for interval in busy.sorted(by: { $0.start < $1.start }) {
            if interval.end <= cursor { continue }
            if interval.start >= windowEnd { break }
            if interval.start > cursor { gaps.append(DateInterval(start: cursor, end: interval.start)) }
            cursor = max(cursor, interval.end)
        }
        if cursor < windowEnd { gaps.append(DateInterval(start: cursor, end: windowEnd)) }
        return gaps
    }

    func plan(tasks: [PlannerTask], busy: [BusyInterval], day: Date, now: Date) -> DayPlan {
        var gaps = freeGaps(busy: busy, day: day, now: now)
        let ranked = tasks
            .map { (task: $0, scored: score($0, now: now)) }
            .sorted {
                if $0.scored.value != $1.scored.value { return $0.scored.value > $1.scored.value }
                return $0.task.title < $1.task.title
            }

        var blocks: [PlanBlock] = []
        var unscheduled: [UUID] = []
        for entry in ranked {
            let length = TimeInterval(max(5, entry.task.durationMinutes) * 60)
            guard let index = gaps.firstIndex(where: { $0.duration >= length }) else {
                unscheduled.append(entry.task.id)
                continue
            }
            let start = gaps[index].start
            let end = start.addingTimeInterval(length)
            blocks.append(PlanBlock(id: entry.task.id, title: entry.task.title, start: start, end: end,
                                    score: entry.scored.value, reason: entry.scored.reason))
            let nextStart = end.addingTimeInterval(TimeInterval(bufferMinutes * 60))
            if nextStart < gaps[index].end {
                gaps[index] = DateInterval(start: nextStart, end: gaps[index].end)
            } else {
                gaps.remove(at: index)
            }
        }
        return DayPlan(blocks: blocks.sorted { $0.start < $1.start }, unscheduledIDs: unscheduled)
    }
}
