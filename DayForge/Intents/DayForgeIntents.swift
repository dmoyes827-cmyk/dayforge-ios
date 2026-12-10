import AppIntents
import Foundation
import SwiftData
import WidgetKit

struct AddTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "Add a Task"
    static var description = IntentDescription("Capture a task in DayForge. Dates like \"tomorrow at 3pm\" are understood.")

    @Parameter(title: "Task", requestValueDialog: "What do you need to do?")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let intent = VoiceParser().parse(text).first
        let context = ModelContext(Persistence.shared)
        let task = TaskItem(title: intent?.title ?? text, dueDate: intent?.dueDate,
                            durationMinutes: intent?.durationMinutes ?? 30, priority: intent?.priority ?? 1, source: .voice)
        context.insert(task)
        try context.save()
        WidgetCenter.shared.reloadAllTimelines()
        return .result(dialog: "Added \(task.title) to DayForge.")
    }
}

struct WhatsNextIntent: AppIntent {
    static var title: LocalizedStringResource = "What's Next"
    static var description = IntentDescription("Hear what is coming up next in your day.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = ModelContext(Persistence.shared)
        var descriptor = FetchDescriptor<TaskItem>(predicate: #Predicate { !$0.isDone })
        descriptor.fetchLimit = 100
        let tasks = (try? context.fetch(descriptor)) ?? []
        let planner = DayPlanner()
        let ranked = tasks.sorted {
            planner.score($0.plannerTask, now: Date()).value > planner.score($1.plannerTask, now: Date()).value
        }
        guard let top = ranked.first else {
            return .result(dialog: "You're all clear. Nothing open in DayForge.")
        }
        return .result(dialog: "Your top priority is \(top.title). You have \(tasks.count) open \(tasks.count == 1 ? "task" : "tasks").")
    }
}

struct OpenTodayIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Today"
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult { .result() }
}

struct DayForgeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddTaskIntent(),
                    phrases: ["Add a task in \(.applicationName)", "Capture a task with \(.applicationName)"],
                    shortTitle: "Add Task", systemImageName: "plus.circle.fill")
        AppShortcut(intent: WhatsNextIntent(),
                    phrases: ["What's next in \(.applicationName)", "What should I do next in \(.applicationName)"],
                    shortTitle: "What's Next", systemImageName: "bolt.fill")
        AppShortcut(intent: OpenTodayIntent(),
                    phrases: ["Open my day in \(.applicationName)"],
                    shortTitle: "Open Today", systemImageName: "sun.max.fill")
    }
}
