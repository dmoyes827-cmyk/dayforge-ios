import StoreKit
import SwiftUI

struct PaywallView: View {
    var highlight: Feature?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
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
                        buyButton
                        addOns
                        if store.developerOverrideAvailable { developerCard }
                        footer
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 32)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }.accessibilityLabel("Close") }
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

    private var hero: some View {
        VStack(spacing: 10) {
            Image(systemName: "flame.fill")
                .font(.system(size: 54, weight: .bold))
                .foregroundStyle(theme.gradient)
                .symbolEffect(.pulse)
                .scaleEffect(appeared ? 1 : 0.6)
            Text(store.tier == .free ? "Run your day on autopilot" : "You're on \(store.tier.title)")
                .font(.largeTitle.weight(.heavy)).multilineTextAlignment(.center)
            Text(highlight.map { "\($0.title) is part of \($0.requiredTier.title)." } ?? "AI planning, voice capture, widgets and a client CRM that never sleeps.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }

    private var tierPicker: some View {
        HStack(spacing: 12) {
            tierCard(.pro, price: priceLine(.pro), blurb: "For solo operators")
            tierCard(.business, price: priceLine(.business), blurb: "CRM, invoices, teams")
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

    private func tierCard(_ tier: Tier, price: String, blurb: String) -> some View {
        let on = selectedTier == tier
        return Button {
            Haptics.tap()
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { selectedTier = tier }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(tier.title).font(.title3.weight(.heavy))
                    Spacer()
                    if store.tier == tier { Image(systemName: "checkmark.seal.fill").foregroundStyle(theme.accent) }
                }
                Text(price).font(.headline).foregroundStyle(on ? theme.accent : .primary)
                Text(blurb).font(.caption).foregroundStyle(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(on ? AnyShapeStyle(theme.gradient) : AnyShapeStyle(Color.clear), lineWidth: 2.5))
            .scaleEffect(on ? 1.02 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var billingToggle: some View {
        Picker("Billing", selection: $yearly) {
            Text("Monthly").tag(false)
            Text("Yearly · save 33%").tag(true)
        }
        .pickerStyle(.segmented)
    }

    private var featureList: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(features) { feature in
                    HStack(spacing: 12) {
                        Image(systemName: feature.symbol).foregroundStyle(theme.gradient).frame(width: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(feature.title).font(.subheadline.weight(feature == highlight ? .heavy : .semibold))
                            Text(feature.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if feature == highlight { Image(systemName: "star.fill").foregroundStyle(theme.accent) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var buyButton: some View {
        if store.tier >= selectedTier && store.developerOverrideTier == nil {
            Label("You have \(store.tier.title)", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(theme.accent)
        } else {
            Button {
                guard let product = selectedProduct else { store.errorMessage = "Products are still loading. Try again in a moment."; return }
                Haptics.thud()
                Task { await store.purchase(product); if store.tier >= selectedTier { dismiss() } }
            } label: {
                if store.isLoading { ProgressView().tint(.white) } else { Text("Continue with \(selectedTier.title)") }
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(store.isLoading)
        }
    }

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
                } else if let product = store.product(id) {
                    Button(product.displayPrice) { Haptics.tap(); Task { await store.purchase(product) } }
                        .buttonStyle(.borderedProminent).tint(theme.accent)
                }
            }
        }
    }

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
