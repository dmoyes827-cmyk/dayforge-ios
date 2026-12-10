import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case forge, aurora, sunset, midnight, graphite

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var isPremium: Bool { self != .forge }

    var accent: Color {
        switch self {
        case .forge: return DFBrand.ember
        case .aurora: return Color(hex: 0x19C3A0)
        case .sunset: return Color(hex: 0xF0467A)
        case .midnight: return Color(hex: 0x6C8CFF)
        case .graphite: return Color(hex: 0x8E9AAF)
        }
    }

    var accent2: Color {
        switch self {
        case .forge: return DFBrand.gold
        case .aurora: return Color(hex: 0x8B7BFF)
        case .sunset: return Color(hex: 0xFFA24A)
        case .midnight: return Color(hex: 0xB07CFF)
        case .graphite: return Color(hex: 0xD6DCE8)
        }
    }

    var gradient: LinearGradient {
        LinearGradient(colors: [accent2, accent], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// Text and icons placed on `gradient`. Dark ink keeps at least 5:1 contrast on every theme.
    var onAccent: Color { Color(hex: 0x14121F) }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue: AppTheme = .forge
}

extension EnvironmentValues {
    var theme: AppTheme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

/// User preferences persisted in UserDefaults.
final class AppSettings: ObservableObject {
    @Published var themeRaw: String { didSet { UserDefaults.standard.set(themeRaw, forKey: "theme") } }
    @Published var workStartHour: Int { didSet { UserDefaults.standard.set(workStartHour, forKey: "workStartHour") } }
    @Published var workEndHour: Int { didSet { UserDefaults.standard.set(workEndHour, forKey: "workEndHour") } }
    @Published var hapticsEnabled: Bool { didSet { UserDefaults.standard.set(hapticsEnabled, forKey: "hapticsEnabled") } }
    @Published var currencyCode: String { didSet { UserDefaults.standard.set(currencyCode, forKey: "currencyCode") } }
    @Published var businessName: String { didSet { UserDefaults.standard.set(businessName, forKey: "businessName") } }
    @Published var businessDetails: String { didSet { UserDefaults.standard.set(businessDetails, forKey: "businessDetails") } }
    @Published var defaultTaxRate: Double { didSet { UserDefaults.standard.set(defaultTaxRate, forKey: "defaultTaxRate") } }
    @Published var invoiceTemplateRaw: String { didSet { UserDefaults.standard.set(invoiceTemplateRaw, forKey: "invoiceTemplate") } }
    @Published var hasOnboarded: Bool { didSet { UserDefaults.standard.set(hasOnboarded, forKey: "hasOnboarded") } }

    init() {
        let d = UserDefaults.standard
        themeRaw = d.string(forKey: "theme") ?? AppTheme.forge.rawValue
        workStartHour = d.object(forKey: "workStartHour") as? Int ?? 9
        workEndHour = d.object(forKey: "workEndHour") as? Int ?? 17
        hapticsEnabled = d.object(forKey: "hapticsEnabled") as? Bool ?? true
        currencyCode = d.string(forKey: "currencyCode") ?? Locale.current.currency?.identifier ?? "USD"
        businessName = d.string(forKey: "businessName") ?? ""
        businessDetails = d.string(forKey: "businessDetails") ?? ""
        defaultTaxRate = d.object(forKey: "defaultTaxRate") as? Double ?? 0
        invoiceTemplateRaw = d.string(forKey: "invoiceTemplate") ?? InvoiceTemplate.classic.rawValue
        hasOnboarded = d.object(forKey: "hasOnboarded") as? Bool ?? false
    }

    var theme: AppTheme { AppTheme(rawValue: themeRaw) ?? .forge }
    var invoiceTemplate: InvoiceTemplate { InvoiceTemplate(rawValue: invoiceTemplateRaw) ?? .classic }

    func makePlanner() -> DayPlanner {
        var planner = DayPlanner()
        planner.workStartMinute = workStartHour * 60
        planner.workEndMinute = max(workEndHour, workStartHour + 1) * 60
        return planner
    }
}

enum InvoiceTemplate: String, CaseIterable, Identifiable {
    case classic, modern, bold, minimal

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var isPremium: Bool { self != .classic }
}
