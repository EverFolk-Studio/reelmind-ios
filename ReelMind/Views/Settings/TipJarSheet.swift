import SwiftUI
import StoreKit

/// Themed ReelMind tip jar sheet backed by StoreKit 2 consumables.
struct TipJarSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var store = TipJarStore.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Apoya el desarrollo independiente", systemImage: "bolt.heart.fill")
                            .font(.headline)
                            .foregroundStyle(Color.accentColor)

                        Text("ReelMind funciona gratis en local y sin anuncios. Si te ayuda a guardar y organizar tus reels, herramientas y prompts, puedes invitar al desarrollo con una aportación voluntaria.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }

                Section("Elige un detalle") {
                    ForEach(store.orderedTiers) { tier in
                        tipRow(tier)
                    }

                    if store.products.isEmpty && !store.isLoadingProducts {
                        Button {
                            Task { await store.loadProducts() }
                        } label: {
                            Label("Reintentar cargar aportaciones", systemImage: "arrow.clockwise")
                                .font(.subheadline)
                        }
                    }
                }

                if store.purchasingProductID != nil {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text("Procesando aportación…")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if let message = store.thankYouMessage {
                    Section {
                        Label(message, systemImage: "heart.fill")
                            .font(.subheadline)
                            .foregroundStyle(.green)
                    }
                }

                if let error = store.errorMessage {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Text("Compras consumibles de pago único, sin renovación automática ni suscripción. Reembolsos en reportaproblem.apple.com.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Apoya a ReelMind")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") {
                        dismiss()
                    }
                }
            }
            .task {
                if store.products.isEmpty && !store.isLoadingProducts {
                    await store.loadProducts()
                }
            }
        }
    }

    @ViewBuilder
    private func tipRow(_ tier: TipJarStore.TipTier) -> some View {
        let product = store.product(for: tier)
        let isPurchasing = store.purchasingProductID == tier.id
        let isBusy = store.purchasingProductID != nil

        Button {
            Task { await store.purchase(tier) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: tier.icon)
                    .font(.title2)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text(tier.title)
                        .font(.headline)
                        .foregroundStyle(NeoBrutalTheme.ink)
                    Text(tier.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 8)

                if isPurchasing {
                    ProgressView()
                } else {
                    Text(store.displayPrice(for: tier))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
            .opacity(product == nil ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .disabled(product == nil || isBusy)
    }
}
