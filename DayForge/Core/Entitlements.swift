import Foundation

enum ProductID {
    static let proMonthly = "com.dayforge.pro.monthly"
    static let proYearly = "com.dayforge.pro.yearly"
    static let businessMonthly = "com.dayforge.business.monthly"

    static let themePack = "com.dayforge.addon.themes"
    static let templatePack = "com.dayforge.addon.templates"
    static let aiBoost = "com.dayforge.addon.aiboost10"

    static let subscriptions = [proMonthly, proYearly, businessMonthly]
    static let nonConsumables = [themePack, templatePack]
    static let consumables = [aiBoost]
    static let all = subscriptions + nonConsumables + consumables

    /// Credits granted by one AI Boost purchase.
    static let aiBoostCredits = 10
}

enum Feature: CaseIterable, Identifiable {
    case aiPlanning, voiceCapture, widgets, liveActivities, calendarExport
    case clientCRM, invoices, pdfExport, teamSharing

    var id: Self { self }

    var requiredTier: Tier {
        switch self {
        case .aiPlanning, .voiceCapture, .widgets, .liveActivities, .calendarExport: return .pro
        case .clientCRM, .invoices, .pdfExport, .teamSharing: return .business
        }
    }

    var title: String {
        switch self {
        case .aiPlanning: return "AI day planning"
        case .voiceCapture: return "Voice capture"
        case .widgets: return "Home & Lock Screen widgets"
        case .liveActivities: return "Focus Live Activities"
        case .calendarExport: return "Add plan to calendar"
        case .clientCRM: return "Client CRM & follow-ups"
        case .invoices: return "Invoices"
        case .pdfExport: return "PDF invoice export"
        case .teamSharing: return "Team sharing"
        }
    }

    var detail: String {
        switch self {
        case .aiPlanning: return "Ranks your tasks and auto-schedules them around meetings."
        case .voiceCapture: return "Talk once. Get tasks, reminders and invoice drafts."
        case .widgets: return "Your next move, always one glance away."
        case .liveActivities: return "Current focus block on the Lock Screen and Dynamic Island."
        case .calendarExport: return "Write your planned blocks to your calendar."
        case .clientCRM: return "Never let a client go cold. Cadence-based follow-ups."
        case .invoices: return "Create, track and chase invoices."
        case .pdfExport: return "Share polished PDF invoices in one tap."
        case .teamSharing: return "Share the day's plan with your team."
        }
    }

    var symbol: String {
        switch self {
        case .aiPlanning: return "sparkles"
        case .voiceCapture: return "mic.fill"
        case .widgets: return "square.grid.2x2.fill"
        case .liveActivities: return "bolt.fill"
        case .calendarExport: return "calendar.badge.plus"
        case .clientCRM: return "person.2.fill"
        case .invoices: return "doc.text.fill"
        case .pdfExport: return "arrow.down.doc.fill"
        case .teamSharing: return "person.3.fill"
        }
    }
}

/// Pure gating rules, free of StoreKit so they can be unit tested.
enum EntitlementPolicy {
    static let freeActiveTaskLimit = 15

    /// The developer override is honored only in debug builds or sandbox/TestFlight receipts.
    static func developerOverrideAvailable(isDebugBuild: Bool, receiptName: String?) -> Bool {
        isDebugBuild || receiptName == "sandboxReceipt"
    }

    static func tier(for entitledProductIDs: Set<String>) -> Tier {
        if entitledProductIDs.contains(ProductID.businessMonthly) { return .business }
        if entitledProductIDs.contains(ProductID.proMonthly) || entitledProductIDs.contains(ProductID.proYearly) { return .pro }
        return .free
    }

    static func effectiveTier(entitledProductIDs: Set<String>, overrideTier: Tier?, overrideAvailable: Bool) -> Tier {
        let real = tier(for: entitledProductIDs)
        guard overrideAvailable, let overrideTier else { return real }
        return max(real, overrideTier)
    }

    static func isAllowed(_ feature: Feature, tier: Tier) -> Bool { tier >= feature.requiredTier }

    /// AI planning is a Pro feature; AI Boost credits let free users run it a few times.
    static func canRunAIPlan(tier: Tier, credits: Int) -> Bool {
        isAllowed(.aiPlanning, tier: tier) || credits > 0
    }

    static func canAddTask(activeTaskCount: Int, tier: Tier) -> Bool {
        tier >= .pro || activeTaskCount < freeActiveTaskLimit
    }
}
