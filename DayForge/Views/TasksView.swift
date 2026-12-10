import SwiftData
import SwiftUI

struct TasksView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.theme) private var theme
    @Query(sort: \TaskItem.createdAt, order: .reverse) private var tasks: [TaskItem]
    @State private var showAdd = false
    @State private var showDone = false

    private var open: [TaskItem] {
        tasks.filter { !$0.isDone }.sorted { ($0.dueDate ?? .distantFuture, -$0.priority) < ($1.dueDate ?? .distantFuture, -$1.priority) }
    }
    private var done: [TaskItem] { tasks.filter(\.isDone) }

    var body: some View {
        NavigationStack {
            ZStack {
                DFBackground()
                if tasks.isEmpty {
                    EmptyState(symbol: "checklist", title: "Nothing on your plate",
                               message: "Add a task, or just type \"call Sam tomorrow 3pm\" and DayForge works out the rest.",
                               actionTitle: "Add a task") { showAdd = true }
                } else {
                    List {
                        ForEach(open) { task in
                            TaskRow(task: task).cardRowBackground()
                                .swipeActions {
                                    Button(role: .destructive) { context.delete(task) } label: { Label("Delete", systemImage: "trash") }
                                }
                        }
                        if !done.isEmpty {
                            DisclosureGroup(isExpanded: $showDone) {
                                ForEach(done) { task in
                                    TaskRow(task: task).cardRowBackground()
                                        .swipeActions {
                                            Button(role: .destructive) { context.delete(task) } label: { Label("Delete", systemImage: "trash") }
                                        }
                                }
                            } label: {
                                Text("Completed (\(done.count))").font(.headline)
                            }
                            .listRowBackground(Color.clear)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Tasks")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Haptics.tap(); showAdd = true } label: { Image(systemName: "plus.circle.fill") }
                        .accessibilityLabel("Add task")
                }
            }
            .sheet(isPresented: $showAdd) { AddTaskView() }
        }
    }
}

struct EmptyState: View {
    var symbol: String
    var title: String
    var message: String
    var actionTitle: String?
    var action: (() -> Void)?
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: symbol)
                .font(.largeTitle.weight(.bold))
                .imageScale(.large)
                .foregroundStyle(theme.gradient)
                .padding(28)
                .background(Circle().fill(theme.accent.opacity(0.12)))
                .symbolEffect(.pulse)
                .floating(amplitude: 5)
            Text(title).font(.title2.weight(.bold)).fontDesign(.rounded)
            Text(message).multilineTextAlignment(.center).foregroundStyle(.secondary)
            if let actionTitle, let action {
                Button(actionTitle) { Haptics.tap(); action() }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.horizontal, 48)
            }
        }
        .padding(32)
    }
}

struct AddTaskView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.presentPaywall) private var presentPaywall
    @EnvironmentObject private var store: StoreManager
    @Query private var tasks: [TaskItem]

    @State private var text = ""
    @State private var priority = 1
    @State private var minutes = 30
    @FocusState private var focused: Bool

    private var parsed: VoiceIntent? { VoiceParser().parse(text).first }
    private var activeCount: Int { tasks.filter { !$0.isDone }.count }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Call Sam about the quote tomorrow 3pm", text: $text, axis: .vertical)
                        .focused($focused)
                        .lineLimit(1...4)
                } footer: {
                    if let parsed, !text.isEmpty {
                        Label {
                            Text(parsed.dueDate.map { "Due \($0.formatted(date: .abbreviated, time: .shortened))" } ?? "No due date")
                        } icon: { Image(systemName: "wand.and.stars") }
                    } else {
                        Text("Type naturally. Dates, times and priority are picked up automatically.")
                    }
                }
                Section {
                    Picker("Priority", selection: $priority) {
                        Text("Low").tag(0); Text("Normal").tag(1); Text("High").tag(2); Text("Urgent").tag(3)
                    }
                    Stepper("Duration: \(minutes) min", value: $minutes, in: 5...480, step: 5)
                }
                if !EntitlementPolicy.canAddTask(activeTaskCount: activeCount, tier: store.tier) {
                    Section {
                        Button { presentPaywall(nil) } label: {
                            Label("Free plan limit reached (\(EntitlementPolicy.freeActiveTaskLimit) tasks). Upgrade", systemImage: "lock.fill")
                        }
                    }
                }
            }
            .navigationTitle("New task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add() }.disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }

    private func add() {
        guard EntitlementPolicy.canAddTask(activeTaskCount: activeCount, tier: store.tier) else {
            Haptics.warning(); presentPaywall(nil); return
        }
        let intent = parsed
        let task = TaskItem(title: intent?.title.isEmpty == false ? intent!.title : text,
                            dueDate: intent?.dueDate, durationMinutes: minutes,
                            priority: max(priority, intent?.priority ?? 0))
        context.insert(task)
        Haptics.success()
        dismiss()
    }
}
