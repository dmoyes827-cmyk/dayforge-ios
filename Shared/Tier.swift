import Foundation

/// Subscription level. Business includes everything in Pro.
enum Tier: Int, Codable, Comparable, CaseIterable {
    case free = 0
    case pro = 1
    case business = 2

    static func < (lhs: Tier, rhs: Tier) -> Bool { lhs.rawValue < rhs.rawValue }

    var title: String {
        switch self {
        case .free: return "Free"
        case .pro: return "Pro"
        case .business: return "Business"
        }
    }
}
