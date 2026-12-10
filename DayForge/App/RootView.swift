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
        .onChange(of: selection) { _, _ in Haptics.select() }
    }
}
