import SwiftUI
import StoreKit

public struct CloudSubscriptionView: View {
    @Environment(SubscriptionService.self) private var subscriptionService
    @Environment(\.dismiss) private var dismiss
    @State private var showRestoreSuccess = false
    @State private var hasTrackedPaywallView = false
    @State private var useServerMode = false
    @State private var serverURL = "https://reelmind.everfolkstudio.es"
    
    public init() {}
    
    public var body: some View {
        NavigationStack {
            Form {
                // Cloud subscription card section
                Section {
                    if subscriptionService.isLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity, minHeight: 150)
                    } else if let product = subscriptionService.cloudProduct {
                        // Price card
                        VStack(alignment: .center, spacing: 12) {
                            Text("ReelMind Cloud")
                                .font(.title2.bold())
                            Text("Sincronización y análisis IA gestionado en la nube")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 4)
                            
                            // Price display
                            HStack(alignment: .center, spacing: 8) {
                                Text(product.displayPrice)
                                    .font(.system(size: 34, weight: .bold, design: .default))
                                Text("/ mes")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            
                            Text("Suscripción mensual auto-renovable")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding()
                        .frame(minWidth: 0, minHeight: 150)
                        .background(.ultraThinMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16)
                                .strokeBorder(.tertiary, lineWidth: 1)
                        )
                        
                        // CTA Button
                        if !subscriptionService.isCloudSubscribed {
                            Button(action: {
                                Task {
                                        let success = await subscriptionService.purchaseCloudMonthly()
                                        if success {
                                            // Subscription purchased successfully
                                        }
                                    }
                            }) {
                                HStack {
                                    Text("Suscribirse")
                                        .font(.headline)
                                    Image(systemName: "checkmark")
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .disabled(subscriptionService.isLoading)
                        } else {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.seal.fill")
                                    .foregroundStyle(.green)
                                    .font(.title2)
                                Text("Suscripción activa")
                                    .font(.headline)
                                    .foregroundStyle(.green)
                            }
                            .padding()
                            .background(.green.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                    } else {
                        VStack(alignment: .center) {
                            Image(systemName: "questionmark.circle.fill")
                                .foregroundStyle(.secondary)
                                .font(.largeTitle)
                            Text("Producto no disponible")
                                .font(.headline)
                            Text("No se pudieron cargar los productos de suscripción. Por favor, inténtelo de nuevo más tarde.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                    }
                }
                
                // Restore Purchases section
                Section {
                    Button("Restaurar compras") {
                        Task {
                            await subscriptionService.restorePurchases()
                        }
                    }
                    .foregroundStyle(.blue)
                } header: {
                    Text("Restaurar compras anteriores")
                }
                
                // Server sync section
                Section {
                    Toggle("Usar servidor ReelMind Cloud", isOn: $useServerMode)
                        .onChange(of: useServerMode) { _, isOn in
                            if isOn {
                                serverURL = "https://reelmind.everfolkstudio.es"
                                Task {
                                    await SubscriptionService.shared.syncSubscriptionWithServer()
                                }
                            }
                        }
                } header: {
                    Text("Modo Servidor")
                }
                
                // Legal section
                Section {
                    HStack {
                        Link("Política de Privacidad", destination: SupportContact.privacyPolicyURL)
                            .font(.footnote)
                            .foregroundStyle(.blue)
                        Spacer()
                        Link("Términos de Uso", destination: SupportContact.termsOfServiceURL)
                            .font(.footnote)
                            .foregroundStyle(.blue)
                    }
                    .padding(.vertical, 4)
                    
                    // Auto-renewal notice
                    Text("La suscripción se renueva automáticamente cada mes. Puedo cancelar en cualquier momento desde la configuración de mi Apple ID.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 4)
                }
            }
            .navigationTitle("ReelMind Cloud")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .onChange(of: subscriptionService.isCloudSubscribed) { _, isSubscribed in
                if isSubscribed {
                    // User is now subscribed, dismiss or handle accordingly
                }
            }
            .onAppear {
                guard !hasTrackedPaywallView else { return }
                hasTrackedPaywallView = true
                AnalyticsService.shared.track(.paywallViewed, metadata: ["surface": "cloud_subscription"])
            }
        }
    }
}