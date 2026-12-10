import SwiftUI

struct RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var paywallFeature: Feature?
    @State private var showPaywall = false
    @State private var selection = 0

    var body: some View {
        TabView(selection: $selection) {
            TodayView()
                .tabItem { Label("Today", systemImage: "sun.max.fill") }
                .tag(0)
            TasksView()
                .tabItem { Label("Tasks", systemImage: "checklist") }
                .tag(1)
            ClientsView()
                .tabItem { Label("Clients", systemImage: "person.2.fill") }
                .tag(2)
            InvoicesView()
                .tabItem { Label("Invoices", systemImage: "doc.text.fill") }
                .tag(3)
            SettingsView()
                .tabItem { Label("More", systemImage: "ellipsis.circle.fill") }
                .tag(4)
        }
        .environment(\.presentPaywall, { feature in
            paywallFeature = feature
            showPaywall = true
        })
        .sheet(isPresented: $showPaywall) {
            PaywallView(highlight: paywallFeature)
        }
        .fullScreenCover(isPresented: Binding(get: { !settings.hasOnboarded }, set: { _ in })) {
            OnboardingView()
        }
    }
}

struct OnboardingView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var calendar: CalendarService
    @Environment(\.theme) private var theme
    @State private var page = 0

    private let pages: [(String, String, String)] = [
        ("sun.max.fill", "Your whole day, one screen", "Calendar, tasks, client follow-ups and invoices, merged into a single Today."),
        ("sparkles", "Plans itself", "DayForge ranks what matters and drops it into the gaps between your meetings. On-device and private."),
        ("mic.fill", "Just say it", "Talk for ten seconds. Get tasks, reminders and invoice drafts.")
    ]

    var body: some View {
        ZStack {
            DFBackground()
            VStack(spacing: 24) {
                TabView(selection: $page) {
                    ForEach(pages.indices, id: \.self) { index in
                        VStack(spacing: 20) {
                            Image(systemName: pages[index].0)
                                .font(.system(size: 76, weight: .bold))
                                .foregroundStyle(theme.gradient)
                                .symbolEffect(.pulse)
                            Text(pages[index].1).font(.largeTitle.weight(.heavy)).multilineTextAlignment(.center)
                            Text(pages[index].2).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                        .padding(.horizontal, 32)
                        .tag(index)
                    }
                }
                .tabViewStyle(.page)
                Button(page < pages.count - 1 ? "Next" : "Start my day") {
                    Haptics.tap()
                    if page < pages.count - 1 {
                        withAnimation(.spring) { page += 1 }
                    } else {
                        settings.hasOnboarded = true
                        Task { await calendar.requestAccess() }
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 32)
                .padding(.bottom, 24)
            }
        }
    }
}
