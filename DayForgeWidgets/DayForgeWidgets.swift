import ActivityKit
import SwiftUI
import WidgetKit

@main
struct DayForgeWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        FocusLiveActivity()
    }
}

// MARK: - Today widget

struct TodayEntry: TimelineEntry {
    var date: Date
    var snapshot: WidgetSnapshot
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { TodayEntry(date: Date(), snapshot: .placeholder) }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(TodayEntry(date: Date(), snapshot: context.isPreview ? .placeholder : (WidgetSnapshot.load() ?? .placeholder)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let snapshot = WidgetSnapshot.load() ?? .placeholder
        let now = Date()
        // One entry per upcoming item boundary so "next" advances without the app running.
        var dates = [now] + snapshot.nextItems.compactMap(\.end).filter { $0 > now }
        dates = Array(Set(dates)).sorted().prefix(8).map { $0 }
        let entries = dates.map { TodayEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(30 * 60))))
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "DayForgeToday", provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetBackground() }
        }
        .configurationDisplayName("Today")
        .description("Your next move and progress, at a glance.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

struct WidgetBackground: View {
    var body: some View {
        ZStack {
            DFBrand.ink
            Circle().fill(DFBrand.ember.opacity(0.55)).frame(width: 160).blur(radius: 50).offset(x: -60, y: -70)
            Circle().fill(DFBrand.violet.opacity(0.4)).frame(width: 140).blur(radius: 50).offset(x: 70, y: 70)
        }
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: TodayEntry

    private var upcoming: [WidgetSnapshot.Item] {
        entry.snapshot.nextItems.filter { ($0.end ?? .distantFuture) > entry.date }
    }

    var body: some View {
        if !entry.snapshot.isUnlocked {
            locked
        } else {
            switch family {
            case .accessoryCircular: circular
            case .accessoryRectangular: rectangular
            case .systemMedium: medium
            default: small
            }
        }
    }

    private var locked: some View {
        VStack(spacing: 6) {
            Image(systemName: "lock.fill").font(.title2)
            Text("DayForge Pro").font(.caption.weight(.bold))
            if family != .accessoryCircular { Text("Unlock widgets in the app").font(.caption2).multilineTextAlignment(.center) }
        }
        .foregroundStyle(.white)
    }

    private var circular: some View {
        Gauge(value: entry.snapshot.progress) {
            Image(systemName: "flame.fill")
        } currentValueLabel: {
            Text("\(entry.snapshot.tasksOpen)")
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(upcoming.first?.title ?? "All clear").font(.headline).lineLimit(1)
            if let start = upcoming.first?.start {
                Text(start, style: .time).font(.caption)
            }
            Text("\(entry.snapshot.tasksOpen) open · \(entry.snapshot.tasksDone) done").font(.caption2)
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "flame.fill").foregroundStyle(DFBrand.gradient)
                Spacer()
                ring.frame(width: 34, height: 34)
            }
            Spacer(minLength: 0)
            Text("UP NEXT").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white.opacity(0.6))
            Text(upcoming.first?.title ?? "All clear").font(.headline).foregroundStyle(.white).lineLimit(2)
            if let start = upcoming.first?.start { Text(start, style: .time).font(.caption.weight(.semibold)).foregroundStyle(DFBrand.gold) }
        }
    }

    private var medium: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack {
                    ring
                    Text("\(entry.snapshot.tasksDone)/\(entry.snapshot.tasksOpen + entry.snapshot.tasksDone)")
                        .font(.caption.weight(.heavy)).foregroundStyle(.white)
                }
                .frame(width: 64, height: 64)
                if entry.snapshot.invoicesDueCount + entry.snapshot.followUpsDueCount > 0 {
                    Text("\(entry.snapshot.followUpsDueCount) follow-ups · \(entry.snapshot.invoicesDueCount) invoices")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                }
            }
            VStack(alignment: .leading, spacing: 7) {
                ForEach(upcoming.prefix(3)) { item in
                    HStack(spacing: 8) {
                        Capsule().fill(item.kind == "event" ? Color.white.opacity(0.5) : DFBrand.ember).frame(width: 3, height: 28)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(item.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                            if let start = item.start { Text(start, style: .time).font(.caption2).foregroundStyle(.white.opacity(0.65)) }
                        }
                    }
                }
                if upcoming.isEmpty { Text("Nothing scheduled").foregroundStyle(.white.opacity(0.7)) }
            }
            Spacer(minLength: 0)
        }
    }

    private var ring: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.18), lineWidth: 6)
            Circle().trim(from: 0, to: max(0.001, entry.snapshot.progress))
                .stroke(DFBrand.gradient, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

// MARK: - Live Activity

struct FocusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            HStack(spacing: 14) {
                Image(systemName: "bolt.fill").font(.title).foregroundStyle(DFBrand.gradient)
                VStack(alignment: .leading, spacing: 2) {
                    Text("FOCUS").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white.opacity(0.6))
                    Text(context.state.title).font(.headline).foregroundStyle(.white).lineLimit(1)
                }
                Spacer()
                Text(timerInterval: context.state.startDate...context.state.endDate, countsDown: true)
                    .font(.title2.weight(.heavy).monospacedDigit()).foregroundStyle(DFBrand.gold)
                    .multilineTextAlignment(.trailing).frame(maxWidth: 90)
            }
            .padding(16)
            .activityBackgroundTint(DFBrand.ink)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Image(systemName: "bolt.fill").foregroundStyle(DFBrand.gradient).font(.title2) }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(timerInterval: context.state.startDate...context.state.endDate, countsDown: true)
                        .monospacedDigit().font(.title3.weight(.bold)).frame(maxWidth: 80)
                }
                DynamicIslandExpandedRegion(.center) { Text(context.state.title).lineLimit(1).font(.headline) }
                DynamicIslandExpandedRegion(.bottom) {
                    ProgressView(timerInterval: context.state.startDate...context.state.endDate, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                        .tint(DFBrand.ember)
                }
            } compactLeading: {
                Image(systemName: "bolt.fill").foregroundStyle(DFBrand.gold)
            } compactTrailing: {
                Text(timerInterval: context.state.startDate...context.state.endDate, countsDown: true)
                    .monospacedDigit().frame(maxWidth: 44)
            } minimal: {
                Image(systemName: "bolt.fill").foregroundStyle(DFBrand.gold)
            }
            .keylineTint(DFBrand.ember)
        }
    }
}
