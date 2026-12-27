import Foundation

/// Domain adapter for StoreKit subscription JWS verification.
public struct SubscriptionAdapter: Sendable {
    public static let shared = SubscriptionAdapter()

    private let transport: HTTPTransport

    public init(transport: HTTPTransport = .shared) {
        self.transport = transport
    }

    private struct VerifyRequest: Encodable {
        let signed_transaction_jws: String
    }

    private struct VerifyResponse: Decodable {
        let success: Bool
    }

    public func verifyCloudSubscription(signedTransactionJWS: String) async throws -> Bool {
        let response: VerifyResponse = try await transport.send(
            .post,
            path: "/api/auth/subscription/verify",
            body: VerifyRequest(signed_transaction_jws: signedTransactionJWS)
        )
        return response.success
    }
}
