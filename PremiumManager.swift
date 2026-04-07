import Foundation
import Combine
import StoreKit

@MainActor
final class PremiumManager: ObservableObject {
    static let productID = "com.jgarrett.clearday.premiumunlock"
    static let entitlementDefaultsKey = "premiumUnlocked"
    static let initialPaywallShownKey = "premiumInitialPaywallShown"

    @Published private(set) var isUnlocked: Bool
    @Published private(set) var product: Product?
    @Published var isLoadingProduct = false
    @Published var isPurchasing = false
    @Published var isRestoring = false
    @Published var errorMessage: String?
    @Published var statusMessage: String?

    private var updatesTask: _Concurrency.Task<Void, Never>?

    init() {
        isUnlocked = UserDefaults.standard.bool(forKey: Self.entitlementDefaultsKey)

        updatesTask = _Concurrency.Task(priority: .background) { [weak self] in
            guard let self else { return }
            for await result in Transaction.updates {
                await self.handle(transactionResult: result)
            }
        }

        _Concurrency.Task {
            await loadProductIfNeeded()
            await refreshEntitlements()
        }
    }

    deinit {
        updatesTask?.cancel()
    }

    var displayPrice: String {
        product?.displayPrice ?? "99p"
    }

    func loadProductIfNeeded() async {
        guard product == nil, !isLoadingProduct else { return }
        isLoadingProduct = true
        defer { isLoadingProduct = false }

        do {
            let products = try await Product.products(for: [Self.productID])
            product = products.first
            if product == nil {
                errorMessage = "Premium unlock is not available right now."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refreshEntitlements() async {
        var unlocked = false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.productID == Self.productID, transaction.revocationDate == nil {
                unlocked = true
            }
        }
        updateEntitlement(unlocked)
    }

    func purchase() async -> Bool {
        guard !isUnlocked else {
            statusMessage = "Premium already unlocked"
            return true
        }

        guard !isPurchasing else {
            return false
        }

        await loadProductIfNeeded()
        guard let product else {
            errorMessage = "Premium unlock is not available right now."
            return false
        }

        isPurchasing = true
        errorMessage = nil
        statusMessage = nil
        defer { isPurchasing = false }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                let unlocked = await handlePurchaseVerification(verification)
                if unlocked {
                    statusMessage = "Premium unlocked"
                }
                return unlocked
            case .userCancelled:
                return false
            case .pending:
                statusMessage = "Purchase pending approval"
                return false
            @unknown default:
                return false
            }
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func restorePurchases() async -> Bool {
        isRestoring = true
        errorMessage = nil
        statusMessage = nil
        defer { isRestoring = false }

        do {
            try await AppStore.sync()
            await refreshEntitlements()
            statusMessage = isUnlocked ? "Purchases restored" : "No previous unlock found"
            return isUnlocked
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    #if DEBUG
    func unlockForTesting() {
        errorMessage = nil
        statusMessage = "Pro unlocked for testing"
        updateEntitlement(true)
    }
    #endif

    private func handle(transactionResult: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = transactionResult else { return }
        let unlocked = transaction.productID == Self.productID && transaction.revocationDate == nil
        if transaction.productID == Self.productID {
            updateEntitlement(unlocked)
        }
        await transaction.finish()
    }

    private func handlePurchaseVerification(_ result: VerificationResult<Transaction>) async -> Bool {
        guard case .verified(let transaction) = result else {
            errorMessage = "Your purchase could not be verified."
            return false
        }

        let unlocked = transaction.productID == Self.productID && transaction.revocationDate == nil
        updateEntitlement(unlocked)
        await transaction.finish()
        return unlocked
    }

    private func updateEntitlement(_ unlocked: Bool) {
        isUnlocked = unlocked
        UserDefaults.standard.set(unlocked, forKey: Self.entitlementDefaultsKey)
    }
}
