import Foundation
import Observation
import StoreKit

@MainActor
@Observable
public final class SubscriptionService {
    public static let shared = SubscriptionService()
    public static let cloudMonthlyProductID = "es.everfolkstudio.ReelMind.cloud.monthly"

    public private(set) var cloudProduct: Product?
    public private(set) var isCloudSubscribed: Bool = false
    public private(set) var isLoading: Bool = false
    public var statusMessage: String? = nil

    public init() {
        Task { @MainActor in
            await refreshEntitlements()
            await loadProducts()
        }
    }

    public func loadProducts() async {
        isLoading = true
        defer { isLoading = false }
        let productIDs: Set<String> = [Self.cloudMonthlyProductID]
        do {
            let products = try await Product.products(for: productIDs)
            if let product = products.first {
                cloudProduct = product
            }
        } catch {
            statusMessage = "Error cargando productos: \(error.localizedDescription)"
        }
    }

    public func purchaseCloudMonthly() async -> Bool {
        guard let product = cloudProduct else {
            statusMessage = "Producto de suscripción no disponible."
            return false
        }

        isLoading = true
        defer { isLoading = false }

        do {
            let _ = try await product.purchase()
            await refreshEntitlements()
            isCloudSubscribed = true
            statusMessage = "Suscripción activa a ReelMind Cloud"
            return true
        } catch {
            isLoading = false
            statusMessage = "Error inesperado en la compra: \(error.localizedDescription)"
            return false
        }
    }

    public func restorePurchases() async {
        isLoading = true
        statusMessage = "Restaurando compras..."

        defer { isLoading = false }

        do {
            try await AppStore.sync()
            await refreshEntitlements()
            statusMessage = "Compras restauradas correctamente"
        } catch {
            statusMessage = "Error al restaurar compras: \(error.localizedDescription)"
        }
    }

    public func refreshEntitlements() async {
        isLoading = true
        defer { isLoading = false }

        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result {
                if transaction.productID == Self.cloudMonthlyProductID {
                    isCloudSubscribed = true
                    statusMessage = "Suscripción verificada"
                    return
                }
            }
        }

        isCloudSubscribed = false
        statusMessage = "No hay suscripción activa a ReelMind Cloud"
    }
}