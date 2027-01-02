import Foundation
import Observation
import StoreKit

/// StoreKit 2 tip jar for ReelMind: three themed consumable donations.
@MainActor
@Observable
public final class TipJarStore {
    public struct TipTier: Identifiable, Sendable {
        public let id: String
        public let title: String
        public let subtitle: String
        public let icon: String
        public let fallbackPrice: Decimal

        public init(
            id: String,
            title: String,
            subtitle: String,
            icon: String,
            fallbackPrice: Decimal
        ) {
            self.id = id
            self.title = title
            self.subtitle = subtitle
            self.icon = icon
            self.fallbackPrice = fallbackPrice
        }

        /// Localized EUR fallback used when StoreKit has no product loaded yet.
        public var fallbackPriceText: String {
            let formatter = NumberFormatter()
            formatter.numberStyle = .currency
            formatter.currencyCode = "EUR"
            formatter.locale = Locale(identifier: "es_ES")
            return formatter.string(from: fallbackPrice as NSDecimalNumber) ?? "\(fallbackPrice) €"
        }
    }

    public static let shared = TipJarStore()
    public static let completedCountKey = "reelmind.tipJar.completedCount"

    public static let sparkProductID = "es.everfolkstudio.ReelMind.tip.spark"
    public static let reelProductID = "es.everfolkstudio.ReelMind.tip.reel"
    public static let studioProductID = "es.everfolkstudio.ReelMind.tip.studio"

    public static let tiers: [TipTier] = [
        TipTier(
            id: sparkProductID,
            title: "Chispa de IA",
            subtitle: "Un café rápido para seguir puliendo tus prompts",
            icon: "sparkles",
            fallbackPrice: 1.99
        ),
        TipTier(
            id: reelProductID,
            title: "Carrete Extra",
            subtitle: "Impulsa nuevas funciones e integraciones en tu bóveda",
            icon: "film.stack.fill",
            fallbackPrice: 4.99
        ),
        TipTier(
            id: studioProductID,
            title: "Estudio Completo",
            subtitle: "Apoyo máximo al desarrollo independiente de ReelMind",
            icon: "cpu.fill",
            fallbackPrice: 9.99
        )
    ]

    public private(set) var products: [Product] = []
    public private(set) var isLoadingProducts: Bool = false
    public private(set) var purchasingProductID: String? = nil
    public private(set) var completedCount: Int
    public var thankYouMessage: String? = nil
    public var errorMessage: String? = nil

    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    public init() {
        completedCount = UserDefaults.appGroup.integer(forKey: Self.completedCountKey)
        listenForTransactions()
        Task { @MainActor in
            await loadProducts()
        }
    }

    /// Tiers ordered by price ascending (StoreKit price when available, fallback otherwise).
    public var orderedTiers: [TipTier] {
        Self.tiers.sorted { lhs, rhs in
            let leftPrice = product(for: lhs)?.price ?? lhs.fallbackPrice
            let rightPrice = product(for: rhs)?.price ?? rhs.fallbackPrice
            return leftPrice < rightPrice
        }
    }

    public func product(for tier: TipTier) -> Product? {
        products.first { $0.id == tier.id }
    }

    public func displayPrice(for tier: TipTier) -> String {
        product(for: tier)?.displayPrice ?? tier.fallbackPriceText
    }

    public func loadProducts() async {
        isLoadingProducts = true
        defer { isLoadingProducts = false }
        let ids = Set(Self.tiers.map(\.id))
        do {
            let loaded = try await Product.products(for: ids)
            products = loaded.sorted { $0.price < $1.price }
            if !products.isEmpty {
                errorMessage = nil
            }
        } catch {
            errorMessage = "No se pudieron cargar las aportaciones: \(error.localizedDescription)"
        }
    }

    public func purchase(_ tier: TipTier) async {
        guard let product = product(for: tier) else {
            errorMessage = "Esta aportación no está disponible ahora mismo. Inténtalo de nuevo en unos instantes."
            return
        }

        errorMessage = nil
        thankYouMessage = nil
        purchasingProductID = tier.id
        defer { purchasingProductID = nil }

        do {
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    registerCompletedTip()
                case .unverified(_, _):
                    errorMessage = "No se pudo verificar la compra con la App Store. No se te ha realizado ningún cargo."
                }
            case .userCancelled:
                errorMessage = nil
            case .pending:
                errorMessage = "Tu aportación ha quedado pendiente de aprobación. Se completará automáticamente cuando se apruebe."
            @unknown default:
                errorMessage = "No se pudo completar la aportación. Inténtalo de nuevo."
            }
        } catch {
            errorMessage = "No se pudo completar la aportación: \(error.localizedDescription)"
        }
    }

    private func listenForTransactions() {
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }
                await self.handleTransactionUpdate(result)
            }
        }
    }

    private func handleTransactionUpdate(_ result: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = result else { return }
        guard Self.tiers.contains(where: { $0.id == transaction.productID }) else { return }
        await transaction.finish()
        registerCompletedTip()
    }

    private func registerCompletedTip() {
        completedCount += 1
        UserDefaults.appGroup.set(completedCount, forKey: Self.completedCountKey)
        thankYouMessage = "¡Muchas gracias por apoyar a ReelMind! Tu aporte ayuda a seguir mejorándola."
    }
}
