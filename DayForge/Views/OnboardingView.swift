import SwiftUI

/// First-run walkthrough: three pages, each with a small looping illustration.
struct OnboardingView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var calendar: CalendarService
    @Environment(\.theme) private var theme
    @State private var page = 0

    private struct PageContent {
        var title: String
        var message: String
    }

    private let pages: [PageContent] = [
        PageContent(title: "Your whole day, one screen",
                    message: "Calendar, tasks, client follow-ups and invoices, merged into a single Today."),
        PageContent(title: "Plans itself",
                    message: "DayForge ranks what matters and drops it into the gaps between your meetings. On-device and private."),
        PageContent(title: "Just say it",
                    message: "Talk for ten seconds. Get tasks, reminders and invoice drafts.")
    ]

    private var isLastPage: Bool { page == pages.count - 1 }

    var body: some View {
        ZStack {
            DFBackground()
            VStack(spacing: 18) {
                topBar
                TabView(selection: $page) {
                    ForEach(pages.indices, id: \.self) { index in
                        pageView(index).tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                pageDots
                Button(isLastPage ? "Start my day" : "Next") { advance() }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.horizontal, 32)
                    .padding(.bottom, 24)
            }
        }
        .onChange(of: page) { _, _ in Haptics.select() }
    }

    private var topBar: some View {
        HStack {
            Spacer()
            Button("Skip") {
                Haptics.tap()
                settings.hasOnboarded = true
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .opacity(isLastPage ? 0 : 1)
            .disabled(isLastPage)
            .accessibilityHidden(isLastPage)
        }
        .frame(height: 32)
        .padding(.horizontal, 24)
        .padding(.top, 8)
    }

    private var pageDots: some View {
        HStack(spacing: 8) {
            ForEach(pages.indices, id: \.self) { index in
                Capsule()
                    .fill(index == page ? AnyShapeStyle(theme.gradient) : AnyShapeStyle(Color.secondary.opacity(0.35)))
                    .frame(width: index == page ? 26 : 8, height: 8)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: page)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \(page + 1) of \(pages.count)")
    }

    private func pageView(_ index: Int) -> some View {
        ScrollView {
            VStack(spacing: 22) {
                artwork(index)
                    .frame(maxWidth: .infinity)
                    .frame(height: 290)
                    .dynamicTypeSize(...DynamicTypeSize.large)
                    .accessibilityHidden(true)
                Text(pages[index].title)
                    .font(.largeTitle.weight(.heavy))
                    .fontDesign(.rounded)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Text(pages[index].message)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
            .padding(.top, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    @ViewBuilder
    private func artwork(_ index: Int) -> some View {
        switch index {
        case 0: DayCardsArt()
        case 1: PlannerArt()
        default: VoiceArt()
        }
    }

    @MainActor
    private func advance() {
        Haptics.tap()
        if isLastPage {
            settings.hasOnboarded = true
            Task { await calendar.requestAccess() }
        } else {
            withAnimation(.spring) { page += 1 }
        }
    }
}

private func smoothstep(_ value: Double) -> Double {
    let clamped = min(1, max(0, value))
    return clamped * clamped * (3 - 2 * clamped)
}

// MARK: - Page 1: everything in one place

private struct DayCardsArt: View {
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            miniCard(symbol: "doc.text.fill", title: "Invoice due", detail: "Acme · $450", tint: .red)
                .rotationEffect(.degrees(-6))
                .offset(x: -22, y: 84)
            miniCard(symbol: "checklist", title: "Call Sam", detail: "Today · 3:00 PM", tint: theme.accent)
                .rotationEffect(.degrees(4))
                .offset(x: 22, y: 14)
            miniCard(symbol: "calendar", title: "Team sync", detail: "10:00 – 10:30", tint: .blue)
                .rotationEffect(.degrees(-2))
                .offset(x: -8, y: -58)
        }
        .floating(amplitude: 6)
    }

    private func miniCard(symbol: String, title: String, detail: String, tint: Color) -> some View {
        Card(padding: 14) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(tint)
                    .frame(width: 40, height: 40)
                    .background(tint.opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.bold))
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(width: 250)
    }
}

// MARK: - Page 2: the planner fills the gaps

private struct PlannerArt: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Slot {
        var top: CGFloat
        var height: CGFloat
        var label: String
        var isMeeting: Bool
        var delay: Double
    }

    private let slots: [Slot] = [
        Slot(top: 0, height: 50, label: "Team sync", isMeeting: true, delay: 0),
        Slot(top: 58, height: 44, label: "Reply to Priya", isMeeting: false, delay: 0.2),
        Slot(top: 110, height: 50, label: "Client call", isMeeting: true, delay: 0),
        Slot(top: 168, height: 44, label: "Send the invoice", isMeeting: false, delay: 0.8),
        Slot(top: 220, height: 44, label: "Quote for Acme", isMeeting: false, delay: 1.4)
    ]

    private let rowWidth: CGFloat = 280
    private let cycleLength: Double = 6.5

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let seconds = timeline.date.timeIntervalSinceReferenceDate
            let t: Double = reduceMotion ? 4.5 : seconds.truncatingRemainder(dividingBy: cycleLength)
            ZStack(alignment: .topLeading) {
                ForEach(slots.indices, id: \.self) { index in
                    block(slots[index], t: t)
                }
            }
            .frame(width: rowWidth, height: 264, alignment: .topLeading)
        }
    }

    private func block(_ slot: Slot, t: Double) -> some View {
        let reveal: Double = slot.isMeeting ? 1 : smoothstep((t - 0.6 - slot.delay * 1.5) / 0.8)
        let fade: Double = slot.isMeeting ? 1 : 1 - smoothstep((t - 5.8) / 0.5)
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return ZStack(alignment: .leading) {
            shape.fill(slot.isMeeting ? AnyShapeStyle(Color.primary.opacity(0.12)) : AnyShapeStyle(theme.gradient))
            Label(slot.label, systemImage: slot.isMeeting ? "calendar" : "sparkles")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(slot.isMeeting ? Color.primary : theme.onAccent)
                .padding(.leading, 14)
        }
        .frame(width: rowWidth, height: slot.height, alignment: .leading)
        .mask(alignment: .leading) {
            Rectangle().frame(width: rowWidth * CGFloat(reveal))
        }
        .opacity(fade)
        .offset(y: slot.top)
    }
}

// MARK: - Page 3: speech becomes items

private struct VoiceArt: View {
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Chip {
        var symbol: String
        var title: String
        var appearAt: Double
    }

    private let chips: [Chip] = [
        Chip(symbol: "checklist", title: "Task", appearAt: 3.3),
        Chip(symbol: "person.crop.circle.badge.clock", title: "Follow-up", appearAt: 3.6),
        Chip(symbol: "doc.text.fill", title: "Invoice", appearAt: 3.9)
    ]

    private let barCount = 21
    private let cycleLength: Double = 5.2

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let seconds = timeline.date.timeIntervalSinceReferenceDate
            let t: Double = reduceMotion ? 4.4 : seconds.truncatingRemainder(dividingBy: cycleLength)
            VStack(spacing: 30) {
                waveform(seconds: seconds, t: t)
                HStack(spacing: 6) {
                    ForEach(chips.indices, id: \.self) { index in
                        chipView(chips[index], t: t)
                    }
                }
            }
            .frame(width: 300)
        }
    }

    private func waveform(seconds: Double, t: Double) -> some View {
        let listening: Double = reduceMotion ? 0.6 : smoothstep(t / 0.4) * (1 - smoothstep((t - 3.0) / 0.5))
        let amplitude: Double = 0.12 + 0.88 * listening
        return HStack(spacing: 5) {
            ForEach(0..<barCount, id: \.self) { index in
                let position: Double = (Double(index) + 0.5) / Double(barCount)
                let envelope: Double = sin(Double.pi * position)
                let wobble: Double = 0.5 + 0.5 * sin(seconds * 5.5 + Double(index) * 0.8)
                let slow: Double = 0.6 + 0.4 * sin(seconds * 2.3 + Double(index) * 1.9)
                let height: Double = 10 + 80 * envelope * wobble * slow * amplitude
                Capsule()
                    .fill(theme.gradient)
                    .frame(width: 6, height: CGFloat(height))
            }
        }
        .frame(height: 100)
    }

    private func chipView(_ item: Chip, t: Double) -> some View {
        let pop: Double = smoothstep((t - item.appearAt) / 0.35)
        let out: Double = 1 - smoothstep((t - 4.8) / 0.3)
        return Label(item.title, systemImage: item.symbol)
            .font(.footnote.weight(.bold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(theme.accent.opacity(0.6), lineWidth: 1.5))
            .scaleEffect(0.6 + 0.4 * CGFloat(pop))
            .opacity(pop * out)
    }
}
