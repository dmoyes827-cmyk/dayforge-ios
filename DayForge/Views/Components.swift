import SwiftUI
import UIKit

enum Haptics {
    private static var enabled: Bool {
        UserDefaults.standard.object(forKey: "hapticsEnabled") as? Bool ?? true
    }

    static func tap() {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func select() {
        guard enabled else { return }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func thud() {
        guard enabled else { return }
        UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
    }

    static func success() {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        guard enabled else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}

private struct PaywallKey: EnvironmentKey {
    static let defaultValue: (Feature?) -> Void = { _ in }
}

extension EnvironmentValues {
    /// Call to present the paywall, optionally highlighting the feature that triggered it.
    var presentPaywall: (Feature?) -> Void {
        get { self[PaywallKey.self] }
        set { self[PaywallKey.self] = newValue }
    }
}

struct DFBackground: View {
    @Environment(\.theme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        (scheme == .dark ? Color(hex: 0x0E0C16) : Color(hex: 0xFBF7F2))
            .overlay {
                TimelineView(.animation(minimumInterval: 1.0 / 12.0, paused: reduceMotion)) { timeline in
                    GeometryReader { proxy in
                        glows(in: proxy.size, at: reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate)
                    }
                }
            }
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    /// Two slowly drifting pools of theme colour behind everything.
    private func glows(in size: CGSize, at seconds: Double) -> some View {
        let phase = seconds / 20 * 2 * Double.pi
        let width = Double(size.width)
        let height = Double(size.height)
        let diameter = max(width, height) * 0.9
        let strength = scheme == .dark ? 0.34 : 0.26
        return ZStack {
            Circle()
                .fill(RadialGradient(colors: [theme.accent.opacity(strength), theme.accent.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: CGFloat(diameter / 2)))
                .frame(width: CGFloat(diameter), height: CGFloat(diameter))
                .position(x: CGFloat(width * (0.1 + 0.12 * cos(phase))),
                          y: CGFloat(height * (0.1 + 0.07 * sin(phase))))
            Circle()
                .fill(RadialGradient(colors: [theme.accent2.opacity(strength * 0.75), theme.accent2.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: CGFloat(diameter / 2)))
                .frame(width: CGFloat(diameter), height: CGFloat(diameter))
                .position(x: CGFloat(width * (0.92 + 0.1 * sin(phase + 1.3))),
                          y: CGFloat(height * (0.9 + 0.06 * cos(phase + 0.7))))
        }
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let isDark = scheme == .dark
        let rim = LinearGradient(
            colors: isDark ? [Color.white.opacity(0.22), Color.white.opacity(0.04)]
                           : [Color.white.opacity(0.9), Color.black.opacity(0.05)],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: shape)
            .overlay(shape.strokeBorder(rim, lineWidth: 1))
            .shadow(color: .black.opacity(isDark ? 0.35 : 0.08), radius: isDark ? 14 : 12, y: isDark ? 8 : 6)
    }
}

struct ProgressRing: View {
    var progress: Double
    var lineWidth: CGFloat = 8
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            Circle().stroke(.secondary.opacity(0.2), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, progress))
                .stroke(theme.gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .shadow(color: theme.accent.opacity(0.35), radius: 5)
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.8, dampingFraction: 0.75), value: progress)
        }
    }
}

struct SectionTitle: View {
    var text: String
    var symbol: String?

    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).foregroundStyle(.secondary) }
            Text(text).font(.headline.weight(.bold)).fontDesign(.rounded)
            Spacer()
        }
        .padding(.top, 8)
        .accessibilityAddTraits(.isHeader)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.bold))
            .fontDesign(.rounded)
            .foregroundStyle(theme.onAccent)
            .padding(.vertical, 14)
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity)
            .background(theme.gradient, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 1))
            .shadow(color: theme.accent.opacity(isEnabled ? 0.4 : 0), radius: configuration.isPressed ? 4 : 12, y: 6)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(isEnabled ? 1 : 0.45)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// A compact gradient capsule for secondary calls to action, such as a price or "Connect".
struct ChipButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.bold))
            .fontDesign(.rounded)
            .foregroundStyle(theme.onAccent)
            .padding(.vertical, 7)
            .padding(.horizontal, 14)
            .background(theme.gradient, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.28), lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Shown in place of a locked feature with a one-tap path to the paywall.
struct LockedView: View {
    var feature: Feature
    @Environment(\.presentPaywall) private var presentPaywall
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: feature.symbol)
                .font(.system(size: 44, weight: .bold))
                .foregroundStyle(theme.gradient)
                .padding(26)
                .background(Circle().fill(theme.accent.opacity(0.12)))
            Text(feature.title).font(.title2.weight(.bold)).fontDesign(.rounded)
            Text(feature.detail).multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Unlock with \(feature.requiredTier.title)") {
                Haptics.tap()
                presentPaywall(feature)
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(.horizontal, 40)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    func cardRowBackground() -> some View {
        listRowBackground(Color.clear).listRowSeparator(.hidden)
    }
}
