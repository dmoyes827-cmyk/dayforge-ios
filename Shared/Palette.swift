import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// Brand colors shared by the app and its widgets.
enum DFBrand {
    static let ember = Color(hex: 0xFF6A1A)
    static let gold = Color(hex: 0xFFB020)
    static let ink = Color(hex: 0x14121F)
    static let violet = Color(hex: 0x6C4DFF)

    static var gradient: LinearGradient {
        LinearGradient(colors: [gold, ember], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
