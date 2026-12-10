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

    var body: some View {
        ZStack {
            (scheme == .dark ? Color(hex: 0x0E0C16) : Color(hex: 0xFBF7F2))
            Circle().fill(theme.accent.opacity(scheme == .dark ? 0.28 : 0.22))
                .frame(width: 340).blur(radius: 100).offset(x: -150, y: -300)
            Circle().fill(theme.accent2.opacity(scheme == .dark ? 0.18 : 0.16))
                .frame(width: 300).blur(radius: 100).offset(x: 160, y: 260)
        }
        .ignoresSafeArea()
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.12)))
            .shadow(color: .black.opacity(0.08), radius: 12, y: 6)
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
            Text(text).font(.headline.weight(.bold))
            Spacer()
        }
        .padding(.top, 8)
        .accessibilityAddTraits(.isHeader)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.vertical, 14)
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity)
            .background(theme.gradient, in: Capsule())
            .shadow(color: theme.accent.opacity(0.4), radius: configuration.isPressed ? 4 : 12, y: 6)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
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
            Text(feature.title).font(.title2.weight(.bold))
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
