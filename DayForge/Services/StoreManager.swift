import Foundation
import StoreKit

@MainActor
final class StoreManager: ObservableObject {
    @Published private(set) var products: [Product] = []
    @Published private(set) var entitledProductIDs: Set<String> = []
    @Published private(set) var isLoading = false
    @Published private(set) var aiCredits: Int
    @Published var errorMessage: String?

    private static let overrideKey = "developerTierOverride"
    private static let creditsKey = "aiBoostCredits"
    private static let grantedKey = "grantedConsumableTransactions"

    #if DEBUG
    private static let isDebugBuild = true
    #else
    private static let isDebugBuild = false
    #endif

    /// True in Debug builds and in TestFlight/sandbox builds. Hidden and ignored in production App Store builds.
    let developerOverrideAvailable = EntitlementPolicy.developerOverrideAvailable(
        isDebugBuild: StoreManager.isDebugBuild,
        receiptName: Bundle.main.appStoreReceiptURL?.lastPathComponent)

    /// Raw tier chosen in Settings → Developer. -1 means "off".
    @Published var developerOverrideRaw: Int = UserDefaults.standard.object(forKey: StoreManager.overrideKey) as? Int ?? -1 {
        didSet { UserDefaults.standard.set(developerOverrideRaw, forKey: Self.overrideKey) }
    }

    var developerOverrideTier: Tier? { Tier(rawValue: developerOverrideRaw) }

    var tier: Tier {
        EntitlementPolicy.effectiveTier(entitledProductIDs: entitledProductIDs,
                                        overrideTier: developerOverrideTier,
                                        overrideAvailable: developerOverrideAvailable)
    }

    var ownsThemePack: Bool { entitledProductIDs.contains(ProductID.themePack) || overrideUnlocksAddOns }
    var ownsTemplatePack: Bool { entitledProductIDs.contains(ProductID.templatePack) || overrideUnlocksAddOns }
    private var overrideUnlocksAddOns: Bool { developerOverrideAvailable && developerOverrideTier != nil }

    func isAllowed(_ feature: Feature) -> Bool { EntitlementPolicy.isAllowed(feature, tier: tier) }

    var canRunAIPlan: Bool { EntitlementPolicy.canRunAIPlan(tier: tier, credits: aiCredits) }

    /// Spends a credit only when the user isn't entitled to AI planning through their tier.
    func consumeAIPlanIfNeeded() {
        guard !isAllowed(.aiPlanning), aiCredits > 0 else { return }
        setCredits(aiCredits - 1)
    }

    private var updatesTask: Task<Void, Never>?

    init() {
        aiCredits = UserDefaults.standard.integer(forKey: Self.creditsKey)
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    await self?.grantIfConsumable(transaction)
                    await transaction.finish()
                }
                await self?.refreshEntitlements()
            }
        }
        Task {
            await loadProducts()
            await refreshEntitlements()
        }
    }

    deinit { updatesTask?.cancel() }

    func product(_ id: String) -> Product? { products.first { $0.id == id } }

    func loadProducts() async {
        isLoading = true
        defer { isLoading = false }
        do {
            products = try await Product.products(for: ProductID.all)
        } catch {
            errorMessage = "Couldn't load prices. Check your connection and try again."
        }
    }

    func purchase(_ product: Product) async {
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await grantIfConsumable(transaction)
                    await transaction.finish()
                    await refreshEntitlements()
                } else {
                    errorMessage = "Purchase couldn't be verified."
                }
            case .pending, .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            errorMessage = "Purchase failed: \(error.localizedDescription)"
        }
    }

    func restore() async {
        do {
            try await AppStore.sync()
            await refreshEntitlements()
            if entitledProductIDs.isEmpty { errorMessage = "No previous purchases were found for this Apple ID." }
        } catch {
            errorMessage = "Restore failed: \(error.localizedDescription)"
        }
    }

    func refreshEntitlements() async {
        var ids = Set<String>()
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.revocationDate == nil {
                ids.insert(transaction.productID)
            }
        }
        entitledProductIDs = ids
    }

    private func grantIfConsumable(_ transaction: Transaction) async {
        guard transaction.productID == ProductID.aiBoost, transaction.revocationDate == nil else { return }
        var granted = UserDefaults.standard.stringArray(forKey: Self.grantedKey) ?? []
        let key = String(transaction.id)
        guard !granted.contains(key) else { return }
        granted.append(key)
        UserDefaults.standard.set(Array(granted.suffix(200)), forKey: Self.grantedKey)
        setCredits(aiCredits + ProductID.aiBoostCredits)
    }

    private func setCredits(_ value: Int) {
        aiCredits = max(0, value)
        UserDefaults.standard.set(aiCredits, forKey: Self.creditsKey)
    }
}
