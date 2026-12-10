import ActivityKit
import Foundation

/// Live Activity model for the current focus block.
struct FocusActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var startDate: Date
        var endDate: Date
    }

    var planName: String
}
