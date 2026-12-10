import StoreKit
import SwiftUI

struct PaywallView: View {
    var highlight: Feature?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var store: StoreManager
    @State private var selectedTier: Tier = .pro
    @State private var yearly = true
    @State private var appeared = false

    private var selectedProduct: Product? {
        switch selectedTier {
        case .business: return store.product(ProductID.businessMonthly)
        default: return store.product(yearly ? ProductID.proYearly : ProductID.proMonthly)
        }
    }

    private var features: [Feature] { Feature.allCases.filter { $0.requiredTier <= selectedTier } }

    private var ownsSelectedTier: Bool { store.tier >= selectedTier && store.developerOverrideTier == nil }

    /// Share saved by paying yearly instead of twelve monthly payments, once both prices have loaded.
    private var yearlySavingsPercent: Int? {
        guard let monthly = store.product(ProductID.proMonthly),
              let annual = store.product(ProductID.proYearly) else { return nil }
        let full: Decimal = monthly.price * 12
        guard full > 0 else { return nil }
        let saved: Decimal = (full - annual.price) / full * 100
        let percent = NSDecimalNumber(decimal: saved).intValue
        return percent > 0 ? percent : nil
    }

    private var yearlyPerMonth: String? {
        guard let annual = store.product(ProductID.proYearly) else { return nil }
        return annual.priceFormatStyle.format(annual.price / 12)
    }

    private var yearlyLabel: String {
        if let percent = yearlySavingsPercent { return "Yearly · save \(percent)%" }
        return "Yearly"
    }

    private var billingCaption: String {
        "\(priceLine(selectedTier)) · renews automatically · cancel anytime"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                DFBackground()
                ScrollView {
                    VStack(spacing: 20) {
                        hero
                        tierPicker
                        if selectedTier == .pro { billingToggle }
                        featureList
                        trustLine
                        addOns
                        if store.developerOverrideAvailable { developerCard }
                        footer
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 24)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { checkoutBar }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("Close")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .alert("Purchase", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(store.errorMessage ?? "") }
            .task { await store.loadProducts() }
            .onAppear {
                if let highlight { selectedTier = max(highlight.requiredTier, .pro) }
                withAnimation(.spring(response: 0.7, dampingFraction: 0.75)) { appeared = true }
            }
        }
    }

    // MARK: Hero

    private var hero: some View {
        VStack(spacing: 10) {
            ZStack {
                halo
                Image(systemName: "flame.fill")
                    .font(.system(size: 54, weight: .bold))
                    .foregroundStyle(theme.gradient)
                    .symbolEffect(.pulse, isActive: !reduceMotion)
                    .scaleEffect(appeared ? 1 : 0.6)
                    .accessibilityHidden(true)
            }
            .frame(height: 120)
            Text(store.tier == .free ? "Run your day on autopilot" : "You're on \(store.tier.title)")
                .font(.largeTitle.weight(.heavy))
                .fontDesign(.rounded)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(highlight.map { "\($0.title) is part of \($0.requiredTier.title)." } ?? "AI planning, voice capture, widgets and a client CRM that never sleeps.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 4)
    }

    /// A slowly turning wash of theme colour behind the flame.
    private var halo: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: reduceMotion)) { timeline in
            let seconds: Double = timeline.date.timeIntervalSinceReferenceDate
            let turn: Double = reduceMotion ? 0 : seconds.truncatingRemainder(dividingBy: 16) / 16
            Circle()
                .fill(AngularGradient(colors: [theme.accent, theme.accent2, theme.accent.opacity(0.15), theme.accent2, theme.accent],
                                      center: .center))
                .frame(width: 110, height: 110)
                .blur(radius: 26)
                .opacity(0.6)
                .rotationEffect(.degrees(turn * 360))
        }
        .accessibilityHidden(true)
    }

    // MARK: Plans

    @ViewBuilder
    private var tierPicker: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 12) {
                tierCard(.pro, blurb: "For solo operators")
                tierCard(.business, blurb: "CRM, invoices, teams")
            }
        } else {
            HStack(spacing: 12) {
                tierCard(.pro, blurb: "For solo operators")
                tierCard(.business, blurb: "CRM, invoices, teams")
            }
        }
    }

    private func priceLine(_ tier: Tier) -> String {
        switch tier {
        case .business: return (store.product(ProductID.businessMonthly)?.displayPrice ?? "$24.99") + "/mo"
        default:
            return yearly ? (store.product(ProductID.proYearly)?.displayPrice ?? "$79.99") + "/yr"
                          : (store.product(ProductID.proMonthly)?.displayPrice ?? "$9.99") + "/mo"
        }
    }

    private func tierCard(_ tier: Tier, blurb: String) -> some View {
        let on = selectedTier == tier
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        let showsSaving = tier == .pro && yearly && yearlySavingsPercent != nil
        var detail = blurb
        if tier == .pro && yearly, let perMonth = yearlyPerMonth { detail = "\(perMonth)/mo billed yearly" }
        return Button {
            Haptics.select()
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { selectedTier = tier }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(tier.title).font(.title3.weight(.heavy)).fontDesign(.rounded)
                    if store.tier == tier { Image(systemName: "checkmark.seal.fill").foregroundStyle(theme.accent) }
                    Spacer(minLength: 0)
                    Image(systemName: on ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(on ? theme.accent : Color.secondary)
                        .accessibilityHidden(true)
                }
                Text(priceLine(tier)).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: shape)
            .overlay(shape.strokeBorder(on ? AnyShapeStyle(theme.gradient) : AnyShapeStyle(Color.primary.opacity(0.08)), lineWidth: on ? 2.5 : 1))
            .overlay(alignment: .top) {
                if showsSaving, let percent = yearlySavingsPercent {
                    Text("SAVE \(percent)%")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(theme.onAccent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(theme.gradient, in: Capsule())
                        .offset(y: -10)
                }
            }
            .scaleEffect(on ? 1.02 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var billingToggle: some View {
        Picker("Billing", selection: $yearly) {
            Text("Monthly").tag(false)
            Text(yearlyLabel).tag(true)
        }
        .pickerStyle(.segmented)
    }

    // MARK: Features

    private var featureList: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(Array(features.enumerated()), id: \.element.id) { index, feature in
                    featureRow(feature).staggered(index)
                }
            }
        }
    }

    private func featureRow(_ feature: Feature) -> some View {
        let isHighlight = feature == highlight
        return HStack(spacing: 12) {
            Image(systemName: feature.symbol)
                .font(.footnote.weight(.bold))
                .foregroundStyle(theme.onAccent)
                .frame(width: 30, height: 30)
                .background(theme.gradient, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(feature.title).font(.subheadline.weight(isHighlight ? .heavy : .semibold))
                Text(feature.detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if isHighlight {
                Image(systemName: "star.fill").foregroundStyle(theme.accent)
                    .accessibilityLabel("The feature you tapped")
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var trustLine: some View {
        Label("On-device AI · Syncs with iCloud · Cancel anytime", systemImage: "lock.shield.fill")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
    }

    // MARK: Checkout

    private var checkoutBar: some View {
        VStack(spacing: 8) {
            buyButton
            if !ownsSelectedTier {
                Text(billingCaption)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    @ViewBuilder
    private var buyButton: some View {
        if ownsSelectedTier {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.accent)
                Text("You have \(store.tier.title)").foregroundStyle(.primary)
            }
            .font(.headline)
            .padding(.vertical, 12)
            .accessibilityElement(children: .combine)
        } else {
            Button {
                guard let product = selectedProduct else { store.errorMessage = "Products are still loading. Try again in a moment."; return }
                Haptics.thud()
                Task { await store.purchase(product); if store.tier >= selectedTier { dismiss() } }
            } label: {
                if store.isLoading { ProgressView().tint(theme.onAccent) } else { Text("Continue with \(selectedTier.title)") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(store.isLoading)
            .capsuleShimmer(active: !store.isLoading)
            .accessibilityLabel(store.isLoading ? "Loading prices" : "Continue with \(selectedTier.title)")
        }
    }

    // MARK: Add-ons

    private var addOns: some View {
        VStack(spacing: 10) {
            SectionTitle(text: "Add-ons", symbol: "sparkle")
            addOnRow(ProductID.themePack, title: "Theme pack", detail: "Aurora, Sunset, Midnight and Graphite themes", symbol: "paintpalette.fill", owned: store.ownsThemePack)
            addOnRow(ProductID.templatePack, title: "Invoice templates", detail: "Modern, Bold and Minimal PDF layouts", symbol: "doc.richtext.fill", owned: store.ownsTemplatePack)
            addOnRow(ProductID.aiBoost, title: "AI Boost · 10 plans", detail: "\(store.aiCredits) credits left. No subscription needed", symbol: "bolt.fill", owned: false)
        }
    }

    private func addOnRow(_ id: String, title: String, detail: String, symbol: String, owned: Bool) -> some View {
        Card(padding: 12) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.title3).foregroundStyle(theme.gradient).frame(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.bold))
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if owned {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        .accessibilityLabel("Owned")
                } else if let product = store.product(id) {
                    Button(product.displayPrice) { Haptics.tap(); Task { await store.purchase(product) } }
                        .buttonStyle(ChipButtonStyle())
                        .accessibilityLabel("Buy \(title) for \(product.displayPrice)")
                }
            }
        }
    }

    // MARK: Developer + footer

    private var developerCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Label("Developer: test without paying", systemImage: "hammer.fill").font(.subheadline.weight(.bold))
                Picker("Override", selection: $store.developerOverrideRaw) {
                    Text("Off").tag(-1)
                    Text("Pro").tag(Tier.pro.rawValue)
                    Text("Business").tag(Tier.business.rawValue)
                }
                .pickerStyle(.segmented)
                Text("Only visible in Debug and TestFlight builds. Never shown in the App Store release.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            Button("Restore purchases") { Haptics.tap(); Task { await store.restore() } }.font(.subheadline.weight(.semibold))
            Text("Subscriptions renew automatically unless cancelled at least 24 hours before the period ends. Manage or cancel any time in your Apple ID settings. Payment is charged to your Apple ID.")
                .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
            HStack(spacing: 16) {
                Link("Terms of Use", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                Link("Privacy Policy", destination: URL(string: "https://github.com/dmoyes827-cmyk/dayforge-ios/blob/main/docs/privacy-policy.md")!)
            }
            .font(.caption.weight(.semibold))
        }
    }
}
