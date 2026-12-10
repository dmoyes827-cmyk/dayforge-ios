import SwiftData
import SwiftUI

struct TodayView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.presentPaywall) private var presentPaywall
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var store: StoreManager
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var calendar: CalendarService

    @Query(sort: \TaskItem.createdAt) private var tasks: [TaskItem]
    @Query private var clients: [Client]
    @Query private var invoices: [Invoice]

    @State private var plan: [PlanBlock] = []
    @State private var briefing = ""
    @State private var isThinking = false
    @State private var showVoice = false
    @State private var showAdd = false
    @State private var toast: String?
    @State private var focusTitle: String?
    @State private var confettiStart: Date?
    @State private var now = Date()

    private var openTasks: [TaskItem] { tasks.filter { !$0.isDone } }
    private var doneToday: Int {
        tasks.filter { $0.isDone && ($0.completedAt.map { Calendar.current.isDateInToday($0) } ?? false) }.count
    }
    private var totalToday: Int { openTasks.count + doneToday }
    private var allDone: Bool { doneToday > 0 && openTasks.isEmpty }
    private var progress: Double {
        totalToday == 0 ? 0 : Double(doneToday) / Double(totalToday)
    }
    private var overdueCount: Int {
        openTasks.filter { ($0.dueDate ?? .distantFuture) < Calendar.current.startOfDay(for: Date()) }.count
    }
    private var dueFollowUps: [Client] { clients.filter { $0.isFollowUpDue() } }
    private var invoicesToChase: [Invoice] { invoices.filter { $0.status == .sent && $0.dueDate <= Date() } }
    private var plannedIDs: Set<UUID> { Set(plan.map(\.id)) }

    private var summary: DaySummary {
        let nextBlock = plan.first { $0.end > Date() }
        let nextEvent = calendar.events.first { !$0.isAllDay && $0.end > Date() }
        let next = [nextBlock.map { ($0.title, $0.start) }, nextEvent.map { ($0.title, $0.start) }]
            .compactMap { $0 }.min { $0.1 < $1.1 }
        return DaySummary(now: Date(), openTasks: openTasks.count, overdueTasks: overdueCount,
                          meetings: calendar.events.filter { !$0.isAllDay }.count,
                          nextTitle: next?.0, nextStart: next?.1,
                          followUpsDue: dueFollowUps.count, invoicesDueCount: invoicesToChase.count,
                          invoicesDueTotal: invoicesToChase.reduce(0) { $0 + $1.total }, currencyCode: settings.currencyCode)
    }

    private var unplannedTasks: [TaskItem] {
        openTasks.filter { !plannedIDs.contains($0.id) }.sorted {
            ($0.dueDate ?? .distantFuture, -$0.priority) < ($1.dueDate ?? .distantFuture, -$1.priority)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                DFBackground()
                ScrollView {
                    VStack(spacing: 14) {
                        header.staggered(0)
                        heroCard
                        briefingCard.staggered(2)
                        if !calendar.hasAccess && !calendar.isDenied { calendarCard.staggered(3) }
                        planButton.staggered(3)
                        scheduleSection.staggered(4)
                        todoSection.staggered(5)
                        businessSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 120)
                }
                .refreshable { await refresh() }
                micButton
            }
            .navigationTitle("Today")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { menu }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Haptics.tap(); showAdd = true } label: { Image(systemName: "plus.circle.fill") }
                        .accessibilityLabel("Add task")
                }
            }
            .overlay(alignment: .top) { toastView }
        }
        .overlay {
            if let confettiStart {
                ConfettiView(start: confettiStart).ignoresSafeArea()
            }
        }
        .sheet(isPresented: $showVoice) { VoiceCaptureView() }
        .sheet(isPresented: $showAdd) { AddTaskView() }
        .task { calendar.load(day: Date()) }
        .task { await tickClock() }
        .task(id: briefingKey) { await refreshBriefing() }
        .task(id: confettiStart) {
            guard confettiStart != nil else { return }
            do { try await Task.sleep(for: .seconds(3.4)) } catch { return }
            confettiStart = nil
        }
        .onChange(of: snapshotKey) { _, _ in writeSnapshot() }
        .onChange(of: doneToday) { old, new in
            if new > old && openTasks.isEmpty && !reduceMotion { confettiStart = Date() }
        }
        .onAppear { writeSnapshot() }
    }

    // MARK: - Sections

    private var header: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(Briefing.greeting(for: Date())).font(.title2.weight(.heavy)).fontDesign(.rounded)
                Text(Date().formatted(.dateTime.weekday(.wide).month().day())).foregroundStyle(.secondary)
            }
            Spacer()
            ZStack {
                ProgressRing(progress: progress)
                Text("\(doneToday)/\(totalToday)")
                    .font(.caption.weight(.bold)).monospacedDigit()
                    .opacity(allDone ? 0 : 1)
                Image(systemName: "checkmark")
                    .font(.title2.weight(.heavy))
                    .foregroundStyle(theme.gradient)
                    .symbolEffect(.bounce, value: allDone)
                    .opacity(allDone ? 1 : 0)
                    .scaleEffect(allDone ? 1 : 0.4)
            }
            .frame(width: 64, height: 64)
            .animation(.spring(response: 0.5, dampingFraction: 0.6), value: allDone)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(allDone ? "All tasks done" : "\(doneToday) of \(totalToday) tasks done")
        }
        .padding(.top, 8)
    }

    /// What you are doing now, or what is coming up next, front and centre.
    @ViewBuilder
    private var heroCard: some View {
        if let slot = heroSlot(at: now) {
            hero(slot).staggered(1)
        }
    }

    private func hero(_ slot: ScheduleEntry) -> some View {
        let isNow = slot.start <= now && slot.end > now
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        let length = max(1, slot.end.timeIntervalSince(slot.start))
        let fraction = min(1, max(0, now.timeIntervalSince(slot.start) / length))
        let range = slot.start.formatted(date: .omitted, time: .shortened) + " – " + slot.end.formatted(date: .omitted, time: .shortened)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle().fill(theme.accent2).frame(width: 7, height: 7)
                    Text(isNow ? "NOW" : "UP NEXT").font(.caption2.weight(.heavy)).tracking(1.2)
                }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Color.white.opacity(0.14), in: Capsule())
                Spacer()
                HStack(spacing: 4) {
                    Text(isNow ? "Ends in" : "Starts in")
                    Text(isNow ? slot.end : slot.start, style: .relative)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.white.opacity(0.75))
            }
            Text(slot.title).font(.title2.weight(.heavy)).fontDesign(.rounded).lineLimit(2)
            if isNow {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.16))
                        Capsule().fill(theme.gradient).frame(width: proxy.size.width * CGFloat(fraction))
                    }
                }
                .frame(height: 8)
                .accessibilityHidden(true)
            }
            HStack {
                Label(range, systemImage: slot.isEvent ? "calendar" : "sparkles")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.white.opacity(0.8))
                Spacer()
                if !slot.isEvent {
                    Button { startFocus(slot) } label: {
                        Label("Start focus", systemImage: "bolt.fill")
                            .font(.subheadline.weight(.bold)).fontDesign(.rounded)
                            .foregroundStyle(DFBrand.ink)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Color.white, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .foregroundStyle(Color.white)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                shape.fill(LinearGradient(colors: [Color(hex: 0x1F1A3A), Color(hex: 0x120F22)],
                                          startPoint: .topLeading, endPoint: .bottomTrailing))
                shape.fill(RadialGradient(colors: [theme.accent.opacity(0.5), theme.accent.opacity(0)],
                                          center: .topTrailing, startRadius: 0, endRadius: 240))
            }
        }
        .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
        .shadow(color: theme.accent.opacity(0.35), radius: 18, y: 10)
    }

    private func heroSlot(at date: Date) -> ScheduleEntry? {
        let entries = scheduleEntries
        if let current = entries.first(where: { $0.start <= date && $0.end > date }) { return current }
        return entries.first { $0.start > date }
    }

    private var briefingCard: some View {
        Card {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "sparkles").font(.title3).foregroundStyle(theme.gradient)
                    .symbolEffect(.variableColor.iterative, isActive: isThinking)
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.isAllowed(.aiPlanning) && OnDeviceAI.isAvailable ? "AI briefing" : "Daily briefing")
                        .font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    Text(briefing.isEmpty ? "Getting your day ready..." : briefing)
                        .font(.body)
                        .redacted(reason: briefing.isEmpty ? .placeholder : [])
                }
            }
        }
    }

    private var calendarCard: some View {
        Card {
            HStack {
                Image(systemName: "calendar").font(.title2).foregroundStyle(theme.accent)
                VStack(alignment: .leading) {
                    Text("Connect your calendar").font(.headline)
                    Text("See meetings here and plan around them.").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Connect") { Haptics.tap(); Task { await calendar.requestAccess() } }
                    .buttonStyle(ChipButtonStyle())
            }
        }
    }

    private var planButton: some View {
        Button {
            Haptics.thud()
            runPlan()
        } label: {
            Label(plan.isEmpty ? "Plan my day" : "Re-plan my day", systemImage: "wand.and.stars")
        }
        .buttonStyle(PrimaryButtonStyle())
        .overlay(alignment: .trailing) {
            if !store.isAllowed(.aiPlanning) {
                Text(store.aiCredits > 0 ? "\(store.aiCredits) left" : "PRO")
                    .font(.caption2.weight(.heavy)).padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.white.opacity(0.3), in: Capsule()).foregroundStyle(theme.onAccent).padding(.trailing, 14)
            }
        }
    }

    private var scheduleSection: some View {
        let entries = scheduleEntries
        return VStack(spacing: 8) {
            SectionTitle(text: "Schedule", symbol: "clock")
            if entries.isEmpty {
                Card { Text("Nothing scheduled. Tap Plan my day to fill the gaps.").foregroundStyle(.secondary) }
            }
            ForEach(entries) { entry in
                scheduleRow(entry)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: plan)
    }

    private func scheduleRow(_ entry: ScheduleEntry) -> some View {
        let isNow = entry.start <= now && entry.end > now
        let isPast = entry.end <= now
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        return Card(padding: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .trailing) {
                    Text(entry.start.formatted(date: .omitted, time: .shortened)).font(.subheadline.weight(.bold))
                    Text(entry.end.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                }
                .frame(width: 70, alignment: .trailing)
                Capsule().fill(entry.isEvent ? Color.secondary.opacity(0.5) : theme.accent).frame(width: 4)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(entry.title).font(.body.weight(.semibold))
                        if isNow {
                            Text("NOW").font(.caption2.weight(.heavy))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(theme.gradient, in: Capsule())
                                .foregroundStyle(theme.onAccent)
                        }
                    }
                    Label(entry.subtitle, systemImage: entry.isEvent ? "calendar" : "sparkles")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if !entry.isEvent {
                    Button { startFocus(entry) } label: { Image(systemName: "bolt.circle.fill").font(.title2) }
                        .accessibilityLabel("Start focus on \(entry.title)")
                }
            }
        }
        .overlay {
            if isNow {
                shape.strokeBorder(theme.gradient, lineWidth: 2).allowsHitTesting(false)
            }
        }
        .opacity(isPast ? 0.55 : 1)
        .accessibilityElement(children: entry.isEvent ? .combine : .contain)
    }

    private var todoSection: some View {
        VStack(spacing: 8) {
            SectionTitle(text: "To do", symbol: "checklist")
            if unplannedTasks.isEmpty && plan.isEmpty {
                Card { Text("All clear. Tap the mic or + to capture something.").foregroundStyle(.secondary) }
            }
            ForEach(unplannedTasks.prefix(8)) { task in
                TaskRow(task: task)
            }
        }
    }

    @ViewBuilder
    private var businessSection: some View {
        if !dueFollowUps.isEmpty || !invoicesToChase.isEmpty {
            VStack(spacing: 8) {
                SectionTitle(text: "Business", symbol: "briefcase.fill")
                ForEach(dueFollowUps.prefix(3)) { client in
                    Card(padding: 12) {
                        HStack {
                            Image(systemName: "person.crop.circle.badge.clock").foregroundStyle(theme.accent)
                            Text("Follow up with \(client.name)").font(.body.weight(.semibold))
                            Spacer()
                            Button("Done") { Haptics.success(); client.logContact() }.buttonStyle(.bordered)
                        }
                    }
                }
                ForEach(invoicesToChase.prefix(3)) { invoice in
                    Card(padding: 12) {
                        HStack {
                            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
                            Text("\(invoice.number) · \(invoice.clientName)").font(.body.weight(.semibold))
                            Spacer()
                            Text(invoice.total.formatted(.currency(code: invoice.currencyCode))).font(.subheadline.weight(.bold))
                        }
                    }
                }
            }
            .staggered(6)
        }
    }

    private var micButton: some View {
        Button {
            Haptics.thud()
            if store.isAllowed(.voiceCapture) { showVoice = true } else { presentPaywall(.voiceCapture) }
        } label: {
            Image(systemName: "mic.fill")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(theme.onAccent)
                .frame(width: 68, height: 68)
                .background(theme.gradient, in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
                .shadow(color: theme.accent.opacity(0.5), radius: 14, y: 8)
                .background { PulseRings(color: theme.accent).frame(width: 68, height: 68) }
        }
        .padding(20)
        .accessibilityLabel("Voice capture")
    }

    private var menu: some View {
        Menu {
            Button {
                guard store.isAllowed(.calendarExport) else { presentPaywall(.calendarExport); return }
                do {
                    let count = try calendar.addBlocks(plan)
                    show("Added \(count) blocks to your calendar")
                } catch { show("Couldn't write to your calendar") }
            } label: { Label("Add plan to calendar", systemImage: "calendar.badge.plus") }
            .disabled(plan.isEmpty)

            if store.isAllowed(.teamSharing) {
                ShareLink(item: planText) { Label("Share plan with team", systemImage: "person.3.fill") }
            } else {
                Button { presentPaywall(.teamSharing) } label: { Label("Share plan with team", systemImage: "lock.fill") }
            }
        } label: { Image(systemName: "ellipsis.circle") }
    }

    @ViewBuilder
    private var toastView: some View {
        if let toast {
            Text(toast).font(.subheadline.weight(.semibold)).padding(.horizontal, 16).padding(.vertical, 10)
                .background(.thinMaterial, in: Capsule()).padding(.top, 6)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    // MARK: - Logic

    private struct ScheduleEntry: Identifiable {
        var id: String
        var title: String
        var subtitle: String
        var start: Date
        var end: Date
        var isEvent: Bool
    }

    private var scheduleEntries: [ScheduleEntry] {
        var result = calendar.events.filter { !$0.isAllDay }.map {
            ScheduleEntry(id: "e-" + $0.id, title: $0.title, subtitle: $0.location ?? "Meeting", start: $0.start, end: $0.end, isEvent: true)
        }
        result += plan.map {
            ScheduleEntry(id: "p-" + $0.id.uuidString, title: $0.title, subtitle: $0.reason, start: $0.start, end: $0.end, isEvent: false)
        }
        return result.sorted { $0.start < $1.start }
    }

    private var planText: String {
        let lines = scheduleEntries.map { "\($0.start.formatted(date: .omitted, time: .shortened)) – \($0.title)" }
        return "My plan for \(Date().formatted(date: .abbreviated, time: .omitted)) (DayForge)\n" + lines.joined(separator: "\n")
    }

    private var briefingKey: String { "\(openTasks.count)-\(calendar.events.count)-\(plan.count)-\(store.tier.rawValue)" }
    private var snapshotKey: String { "\(openTasks.count)-\(doneToday)-\(plan.count)-\(calendar.events.count)-\(store.tier.rawValue)-\(dueFollowUps.count)-\(invoicesToChase.count)" }

    private func tickClock() async {
        now = Date()
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(20))
            now = Date()
        }
    }

    @MainActor
    private func refresh() async {
        calendar.load(day: Date())
        now = Date()
        try? await Task.sleep(for: .milliseconds(400))
    }

    private func refreshBriefing() async {
        let current = summary
        let fallback = Briefing.heuristic(current)
        if briefing.isEmpty { briefing = fallback }
        guard store.isAllowed(.aiPlanning), OnDeviceAI.isAvailable else { briefing = fallback; return }
        isThinking = true
        defer { isThinking = false }
        briefing = await OnDeviceAI.briefing(for: current) ?? fallback
    }

    private func runPlan() {
        guard store.canRunAIPlan else { presentPaywall(.aiPlanning); return }
        store.consumeAIPlanIfNeeded()
        calendar.load(day: Date())
        let result = settings.makePlanner().plan(tasks: openTasks.map(\.plannerTask), busy: calendar.busyIntervals,
                                                 day: Date(), now: Date())
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { plan = result.blocks }
        Haptics.success()
        show(result.unscheduledIDs.isEmpty ? "Your day is planned" : "Planned. \(result.unscheduledIDs.count) won't fit today")
    }

    private func startFocus(_ entry: ScheduleEntry) {
        guard store.isAllowed(.liveActivities) else { presentPaywall(.liveActivities); return }
        let minutes = max(1, Int(entry.end.timeIntervalSince(entry.start) / 60))
        Haptics.success()
        show(FocusActivityController.start(title: entry.title, minutes: minutes) ? "Focus started" : "Live Activities are off in Settings")
    }

    private func writeSnapshot() {
        SnapshotWriter.refresh(tasks: tasks, clients: clients, invoices: invoices, events: calendar.events,
                               plan: plan, tier: store.tier, headline: briefing)
    }

    private func show(_ message: String) {
        withAnimation(.spring) { toast = message }
        Task {
            try? await Task.sleep(for: .seconds(2.2))
            withAnimation { toast = nil }
        }
    }
}

struct TaskRow: View {
    @Bindable var task: TaskItem
    @Environment(\.theme) private var theme

    var body: some View {
        Card(padding: 12) {
            HStack(spacing: 12) {
                Button {
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) {
                        task.isDone.toggle()
                        task.completedAt = task.isDone ? Date() : nil
                    }
                    task.isDone ? Haptics.success() : Haptics.tap()
                } label: {
                    Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(task.isDone ? theme.accent : .secondary)
                        .symbolEffect(.bounce, value: task.isDone)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(task.isDone ? "Mark not done" : "Mark done")
                VStack(alignment: .leading, spacing: 2) {
                    Text(task.title).font(.body.weight(.semibold)).strikethrough(task.isDone)
                    HStack(spacing: 8) {
                        if let due = task.dueDate {
                            Label(due.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
                        }
                        Label("\(task.durationMinutes)m", systemImage: "timer")
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if task.priority >= 2 {
                    Image(systemName: task.priority == 3 ? "flame.fill" : "exclamationmark")
                        .foregroundStyle(task.priority == 3 ? .red : theme.accent)
                }
            }
        }
    }
}
