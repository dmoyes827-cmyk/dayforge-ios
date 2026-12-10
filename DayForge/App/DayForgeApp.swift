import SwiftData
import SwiftUI

@main
struct DayForgeApp: App {
    @StateObject private var store = StoreManager()
    @StateObject private var settings = AppSettings()
    @StateObject private var calendar = CalendarService()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(settings)
                .environmentObject(calendar)
                .environment(\.theme, effectiveTheme)
                .tint(effectiveTheme.accent)
        }
        .modelContainer(Persistence.shared)
    }

    /// Premium themes fall back to Forge if the add-on is not owned.
    private var effectiveTheme: AppTheme {
        settings.theme.isPremium && !store.ownsThemePack ? .forge : settings.theme
    }
}
