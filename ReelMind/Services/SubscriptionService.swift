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
    public private(set) var latestSignedTransactionJWS: String? = nil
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
            let purchaseResult = try await product.purchase()
            switch purchaseResult {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    latestSignedTransactionJWS = verification.jwsRepresentation
                    await transaction.finish()
                    isCloudSubscribed = true
                    statusMessage = "Suscripción activa a ReelMind Cloud"
                    _ = await syncSubscriptionWithServer()
                    return true
                case .unverified(_, let error):
                    statusMessage = "Compra no verificada: \(error.localizedDescription)"
                    return false
                }
            case .userCancelled:
                statusMessage = "Compra cancelada."
                return false
            case .pending:
                statusMessage = "Compra pendiente de aprobación."
                return false
            @unknown default:
                return false
            }
        } catch {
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
            if isCloudSubscribed {
                statusMessage = "Suscripción activa restaurada correctamente"
            } else {
                statusMessage = "No hay suscripción activa a ReelMind Cloud"
            }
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
                    latestSignedTransactionJWS = result.jwsRepresentation
                    statusMessage = "Suscripción verificada"
                    return
                }
            }
        }

        isCloudSubscribed = false
        latestSignedTransactionJWS = nil
        statusMessage = "No hay suscripción activa a ReelMind Cloud"
    }

    public func syncSubscriptionWithServer() async -> Bool {
        if latestSignedTransactionJWS == nil {
            await refreshEntitlements()
        }

        guard let jws = latestSignedTransactionJWS,
              !(KeychainService.shared.get(key: "reelmind_api_token") ?? "").isEmpty else {
            return false
        }

        do {
            let success = try await APIClient.shared.verifyCloudSubscription(signedTransactionJWS: jws)
            return success
        } catch {
            return false
        }
    }
}