import StoreKit
import Combine
import Foundation

enum SubscriptionPlan: String, CaseIterable {
    case monthly          = "10"
    case monthlyUnlimited = "unlimited"
    case yearly           = "yearlyNoUnlimited"
    case yearlyUnlimited  = "yearlyUnlimited"

    var isUnlimited: Bool {
        self == .monthlyUnlimited || self == .yearly || self == .yearlyUnlimited
    }
}

enum SubscriptionStatus {
    case trial
    case active
    case expired
    case unknown
}

@MainActor
final class SubscriptionService: ObservableObject {
    static let shared = SubscriptionService()

    @Published var status: SubscriptionStatus = .unknown
    @Published var activeProductID: String?
    @Published var products: [Product] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    static let photoLimitPerLimitedPlan = 20

    private let trialDuration: TimeInterval = 3 * 24 * 60 * 60  // 3 days
    private let installDateKey = "appInstallDate"
    private var updateListenerTask: Task<Void, Never>?

    var installDate: Date {
        if let stored = UserDefaults.standard.object(forKey: installDateKey) as? Date {
            return stored
        }
        let now = Date()
        UserDefaults.standard.set(now, forKey: installDateKey)
        return now
    }

    var trialEndDate: Date {
        installDate.addingTimeInterval(trialDuration)
    }

    var isInTrial: Bool {
        Date() < trialEndDate
    }

    var daysLeftInTrial: Int {
        max(0, Int(trialEndDate.timeIntervalSinceNow / 86400))
    }

    private init() {
        updateListenerTask = listenForTransactions()
    }

    deinit {
        updateListenerTask?.cancel()
    }

    func loadProducts() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let productIds = SubscriptionPlan.allCases.map { $0.rawValue }
            let fetched = try await Product.products(for: productIds)
            products = fetched.sorted { $0.price < $1.price }
        } catch {
            errorMessage = "Failed to load subscription options."
        }
    }

    func checkSubscriptionStatus() async {
        if isInTrial {
            status = .trial
            activeProductID = nil
            return
        }

        var hasActive = false
        var foundProductID: String?
        let validIDs = Set(SubscriptionPlan.allCases.map { $0.rawValue })
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result {
                if transaction.productType == .autoRenewable &&
                    validIDs.contains(transaction.productID) &&
                    transaction.revocationDate == nil {
                    hasActive = true
                    foundProductID = transaction.productID
                }
            }
        }
        status = hasActive ? .active : .expired
        activeProductID = foundProductID
    }

    func purchase(_ product: Product) async throws {
        let result = try await product.purchase()
        switch result {
        case .success(let verification):
            switch verification {
            case .verified(let transaction):
                await transaction.finish()
                status = .active
            case .unverified:
                throw SubscriptionError.verificationFailed
            }
        case .userCancelled:
            break
        case .pending:
            break
        @unknown default:
            break
        }
    }

    func restorePurchases() async {
        isLoading = true
        defer { isLoading = false }
        do {
            try await AppStore.sync()
            await checkSubscriptionStatus()
        } catch {
            errorMessage = "Restore failed. Please try again."
        }
    }

    var isPremiumActive: Bool {
        status == .trial || status == .active
    }

    /// True when the user is on an unlimited-tier subscription (or in trial, which gets unlimited)
    var isUnlimitedPlan: Bool {
        if status == .trial { return true }
        guard let id = activeProductID else { return false }
        return SubscriptionPlan(rawValue: id)?.isUnlimited ?? false
    }

    /// nil means no limit; otherwise the max photos allowed per project
    var photoLimitPerProject: Int? {
        isUnlimitedPlan ? nil : Self.photoLimitPerLimitedPlan
    }

    private func listenForTransactions() -> Task<Void, Never> {
        Task(priority: .background) {
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                    await self.checkSubscriptionStatus()
                }
            }
        }
    }
}

enum SubscriptionError: LocalizedError {
    case verificationFailed
    var errorDescription: String? { "Purchase verification failed." }
}
