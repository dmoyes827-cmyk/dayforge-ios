import SwiftUI

// Motion helpers. Everything here is driven by time or first appearance, and
// stays still when Reduce Motion is on.

/// Fades and lifts content in the first time it appears, one beat after the item before it.
private struct StaggeredAppear: ViewModifier {
    var index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 16)
            .onAppear {
                guard !shown, !reduceMotion else { return }
                let delay = Double(min(index, 8)) * 0.06
                withAnimation(.spring(response: 0.55, dampingFraction: 0.82).delay(delay)) {
                    shown = true
                }
            }
    }
}

/// A soft highlight that sweeps across a capsule-shaped control every few seconds.
private struct CapsuleShimmer: ViewModifier {
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay {
            if active && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    GeometryReader { proxy in
                        let width = proxy.size.width
                        let seconds = timeline.date.timeIntervalSinceReferenceDate
                        let cycle = seconds.truncatingRemainder(dividingBy: 3.6) / 3.6
                        let travel = -0.6 + 3.2 * cycle
                        LinearGradient(colors: [Color.clear, Color.white.opacity(0.38), Color.clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: width * 0.45)
                            .offset(x: width * CGFloat(travel))
                    }
                }
                .clipShape(Capsule())
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

/// Gentle idle bobbing for hero icons.
private struct Floating: ViewModifier {
    var amplitude: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let seconds = timeline.date.timeIntervalSinceReferenceDate
            content.offset(y: reduceMotion ? 0 : amplitude * CGFloat(sin(seconds * 1.5)))
        }
    }
}

extension View {
    /// Animates in on first appearance. Pass the item's position so a list cascades.
    func staggered(_ index: Int) -> some View { modifier(StaggeredAppear(index: index)) }

    /// Sweeps a highlight across a capsule-shaped control.
    func capsuleShimmer(active: Bool = true) -> some View { modifier(CapsuleShimmer(active: active)) }

    func floating(amplitude: CGFloat = 6) -> some View { modifier(Floating(amplitude: amplitude)) }
}

/// Two expanding rings that invite a tap (or show that the mic is live).
struct PulseRings: View {
    var color: Color
    var active: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if active && !reduceMotion {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                let seconds = timeline.date.timeIntervalSinceReferenceDate
                ZStack {
                    ForEach(0..<2, id: \.self) { ring in
                        let raw = seconds / 2.6 + Double(ring) * 0.5
                        let progress = raw - raw.rounded(.down)
                        Circle()
                            .stroke(color.opacity(0.5 * (1 - progress)), lineWidth: 2)
                            .scaleEffect(1 + 0.6 * CGFloat(progress))
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// A short celebratory burst of confetti. Deterministic, so it needs no state beyond its start time.
struct ConfettiView: View {
    var start: Date
    var duration: TimeInterval = 3.0

    private let pieceCount = 80
    private let palette: [Color] = [
        DFBrand.ember, DFBrand.gold, DFBrand.violet,
        Color(hex: 0xFF5C7A), Color(hex: 0x19C3A0), Color(hex: 0xFFFFFF)
    ]

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let elapsed: Double = timeline.date.timeIntervalSince(start)
                guard elapsed >= 0, elapsed < duration else { return }
                let canvasWidth = Double(size.width)
                let fade: Double = min(1, max(0, (duration - elapsed) / 0.7))
                for index in 0..<pieceCount {
                    let age: Double = elapsed - random(index, 1) * 0.5
                    if age < 0 { continue }
                    let startX: Double = random(index, 2) * canvasWidth
                    let swayAmount: Double = (random(index, 3) - 0.5) * 70
                    let swayRate: Double = 2 + random(index, 5) * 3
                    let drift: Double = (random(index, 6) - 0.5) * 60
                    let speed: Double = 340 + random(index, 4) * 380
                    let x: Double = startX + swayAmount * sin(age * swayRate) + drift * age
                    let y: Double = -24 + speed * age
                    let pieceWidth: Double = 6 + random(index, 7) * 6
                    let pieceHeight: Double = pieceWidth * (0.45 + random(index, 8) * 0.5)
                    let flip: Double = abs(cos(age * (3 + random(index, 9) * 5)))
                    let spin: Double = age * 560 * (random(index, 10) - 0.5)
                    let drawnHeight: Double = pieceHeight * flip
                    var piece = context
                    piece.translateBy(x: CGFloat(x), y: CGFloat(y))
                    piece.rotate(by: .degrees(spin))
                    piece.opacity = fade
                    let rect = CGRect(x: CGFloat(-pieceWidth / 2), y: CGFloat(-drawnHeight / 2),
                                      width: CGFloat(pieceWidth), height: CGFloat(drawnHeight))
                    let color = palette[index % palette.count]
                    piece.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(color))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func random(_ index: Int, _ salt: Int) -> Double {
        let value = sin(Double(index) * 12.9898 + Double(salt) * 78.233) * 43758.5453
        return value - value.rounded(.down)
    }
}
