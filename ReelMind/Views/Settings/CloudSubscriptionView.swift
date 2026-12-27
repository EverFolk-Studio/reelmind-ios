import SwiftUI
import StoreKit

public struct CloudSubscriptionView: View {
    @Environment(SubscriptionService.self) private var subscriptionService
    @Environment(\.dismiss) private var dismiss
    @State private var hasTrackedPaywallView = false
    @State private var useServerMode = UserDefaults.appGroup.bool(forKey: "reelmind_use_server_mode")

    public init() {}

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    heroHeader

                    benefitsSection

                    comparisonCard

                    if subscriptionService.isCloudSubscribed {
                        activeSubscriptionCard
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("ReelMind Cloud")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cerrar") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                bottomPaywallBar
            }
            .onAppear {
                guard !hasTrackedPaywallView else { return }
                hasTrackedPaywallView = true
                AnalyticsService.shared.track(.paywallViewed, metadata: ["surface": "cloud_subscription"])
            }
        }
    }

    // MARK: - Hero

    private var heroHeader: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.accentColor.opacity(0.28), Color.blue.opacity(0.16)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 76, height: 76)

                Image(systemName: "icloud.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }

            VStack(spacing: 6) {
                Text("Olvídate de configurar APIs")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)

                Text("Analiza cualquier Reel, TikTok o vídeo de YouTube en segundos con nuestro servidor IA gestionado y accede desde todos tus dispositivos.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 8)
    }

    // MARK: - Benefits

    private var benefitsSection: some View {
        VStack(spacing: 12) {
            BenefitRow(
                icon: "bolt.fill",
                tint: .orange,
                title: "IA lista desde el primer segundo",
                subtitle: "Sin crear cuentas en Google AI Studio ni gestionar claves API manualmente."
            )
            BenefitRow(
                icon: "film.stack.fill",
                tint: .purple,
                title: "Extracción multimedia completa",
                subtitle: "Procesado en servidor de audio, transcripción, pasos y prompts incluso en vídeos largos."
            )
            BenefitRow(
                icon: "person.2.fill",
                tint: .blue,
                title: "Espacios compartidos y WebApp",
                subtitle: "Sincroniza tu bóveda con Apple, Google o GitHub y colabora en colecciones compartidas."
            )
            BenefitRow(
                icon: "lock.shield.fill",
                tint: .green,
                title: "Tu bóveda siempre segura",
                subtitle: "Conexión cifrada, exportación en Markdown cuando quieras y cancelación en 1 clic."
            )
        }
    }

    // MARK: - Comparison

    private var comparisonCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Gratis vs ReelMind Cloud")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            VStack(spacing: 10) {
                HStack {
                    Text("Función")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Gratis")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 84, alignment: .trailing)
                    Text("Cloud")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 88, alignment: .trailing)
                }

                Divider()
                ComparisonLine(label: "Clave IA de Gemini", free: "Tu clave API", cloud: "Incluida")
                Divider()
                ComparisonLine(label: "Servidor", free: "Manual", cloud: "Gestionado")
                Divider()
                ComparisonLine(label: "Acceso desde Web", free: "No", cloud: "Incluido")
                Divider()
                ComparisonLine(label: "Espacios de equipo", free: "Solo iCloud", cloud: "Web + iOS")
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    // MARK: - Active State

    private var activeSubscriptionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                    .font(.title2)
                VStack(alignment: .leading, spacing: 2) {
                    Text("ReelMind Cloud activo")
                        .font(.headline)
                    Text("Tu suscripción está verificada y lista para usar.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle("Usar servidor ReelMind Cloud", isOn: $useServerMode)
                .onChange(of: useServerMode) { _, isOn in
                    UserDefaults.appGroup.set(isOn, forKey: "reelmind_use_server_mode")
                    if isOn {
                        UserDefaults.appGroup.set("https://reelmind.everfolkstudio.es", forKey: "reelmind_server_url")
                        Task {
                            await SubscriptionService.shared.syncSubscriptionWithServer()
                        }
                    }
                }
        }
        .padding(16)
        .background(Color.green.opacity(0.1))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color.green.opacity(0.3), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    // MARK: - Bottom CTA

    private var bottomPaywallBar: some View {
        VStack(spacing: 10) {
            if subscriptionService.isLoading {
                ProgressView("Conectando con App Store...")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            } else if let product = subscriptionService.cloudProduct {
                if !subscriptionService.isCloudSubscribed {
                    VStack(spacing: 4) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(product.displayPrice)
                                .font(.title2.bold())
                            Text("/ mes")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Text("Suscripción mensual · Cancela cuando quieras")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        Task {
                            _ = await subscriptionService.purchaseCloudMonthly()
                        }
                    } label: {
                        Text("Activar ReelMind Cloud")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
            } else {
                VStack(spacing: 6) {
                    Text("No se pudo cargar el precio desde App Store")
                        .font(.subheadline.weight(.medium))
                    Button("Reintentar") {
                        Task { await subscriptionService.loadProducts() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if let message = subscriptionService.statusMessage, !message.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: statusIconName(for: message))
                        .foregroundStyle(statusIconColor(for: message))
                        .font(.footnote.weight(.semibold))
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(statusIconColor(for: message).opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .accessibilityElement(children: .combine)
            }

            HStack(spacing: 16) {
                Button("Restaurar compras") {
                    Task { await subscriptionService.restorePurchases() }
                }
                .font(.footnote)
                .disabled(subscriptionService.isLoading)

                Text("·").foregroundStyle(.secondary)

                Link("Privacidad", destination: SupportContact.privacyPolicyURL)
                    .font(.footnote)

                Text("·").foregroundStyle(.secondary)

                Link("Términos", destination: SupportContact.termsOfServiceURL)
                    .font(.footnote)
            }

            Text("Pago en tu Apple ID al confirmar. Renovación automática mensual salvo cancelación 24 h antes en Ajustes de Apple ID.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    private func statusIconName(for message: String) -> String {
        if message.hasPrefix("Error") {
            return "exclamationmark.triangle.fill"
        } else if subscriptionService.isCloudSubscribed {
            return "checkmark.circle.fill"
        } else {
            return "info.circle"
        }
    }

    private func statusIconColor(for message: String) -> Color {
        if message.hasPrefix("Error") {
            return .red
        } else if subscriptionService.isCloudSubscribed {
            return .green
        } else {
            return .secondary
        }
    }
}

private struct BenefitRow: View {
    let icon: String
    let tint: Color
    let title: String
    let subtitle: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

private struct ComparisonLine: View {
    let label: String
    let free: String
    let cloud: String

    var body: some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.primary)
            Spacer()
            Text(free)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 84, alignment: .trailing)
            Text(cloud)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 88, alignment: .trailing)
        }
    }
}
