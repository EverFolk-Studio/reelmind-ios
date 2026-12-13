import SwiftUI

public struct PromptStudioView: View {
    @State public var viewModel = PromptVaultViewModel()
    @FocusState private var isPromptFocused: Bool

    public init() {}

    private let availableModels = [
        "Midjourney v6.1",
        "Flux 1.1 Pro",
        "DALL-E 3",
        "Claude / ChatGPT",
        "Stable Diffusion XL"
    ]

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("Original Prompt", systemImage: "pencil.line")
                                .font(.headline)
                            Spacer()
                            if isPromptFocused {
                                Button("Listo") {
                                    isPromptFocused = false
                                }
                                .font(.subheadline.weight(.bold))
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }

                        TextEditor(text: $viewModel.promptInput)
                            .focused($isPromptFocused)
                            .frame(minHeight: 100)
                            .padding(8)
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(.rect(cornerRadius: 12))

                        HStack {
                            Text("Target Model:")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)

                            Picker("Model", selection: $viewModel.targetModel) {
                                ForEach(availableModels, id: \.self) { model in
                                    Text(model).tag(model)
                                }
                            }
                            .pickerStyle(.menu)
                        }

                        if viewModel.promptInput.isEmpty {
                            Button {
                                viewModel.loadSamplePrompt()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "sparkles")
                                    Text("💡 Cargar prompt de ejemplo")
                                }
                                .font(.caption)
                                .foregroundStyle(Color.accentColor)
                            }
                            .padding(.top, 2)
                        }

                        Button {
                            isPromptFocused = false
                            Task {
                                await viewModel.optimize()
                            }
                        } label: {
                            HStack {
                                if viewModel.isOptimizing {
                                    ProgressView()
                                        .tint(.white)
                                    Text("Generating Variations...")
                                } else {
                                    Image(systemName: "sparkles")
                                    Text("Optimize with Gemini")
                                }
                            }
                            .font(.headline.weight(.heavy))
                            .foregroundStyle(NeoBrutalTheme.ink)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .neoBrutalCard(
                                background: viewModel.promptInput.isEmpty || viewModel.isOptimizing ? NeoBrutalTheme.canvas : NeoBrutalTheme.lime,
                                cornerRadius: 12,
                                shadowOffset: 3
                            )
                        }
                        .disabled(viewModel.promptInput.isEmpty || viewModel.isOptimizing)
                    }
                    .padding(16)
                    .neoBrutalCard(background: NeoBrutalTheme.card, cornerRadius: 16, shadowOffset: 4)
                    .padding(.horizontal, 16)

                    // Error Banner
                    if let error = viewModel.errorMessage {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                            Text(error)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(NeoBrutalTheme.ink)
                            Spacer()
                            Button {
                                viewModel.errorMessage = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(NeoBrutalTheme.muted)
                            }
                            .accessibilityLabel("Dismiss error")
                        }
                        .padding(12)
                        .neoBrutalCard(background: NeoBrutalTheme.card, cornerRadius: 12, shadowOffset: 3)
                        .padding(.horizontal, 16)
                    }

                    // Results
                    if !viewModel.variations.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            HStack {
                                Text("Generated Variations")
                                    .font(.title3.bold())
                                Spacer()
                                Text("Generado con IA · Verifica antes de usar")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 16)

                            ForEach(viewModel.variations) { variation in
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(variation.label)
                                            .font(.subheadline.bold())
                                            .foregroundStyle(Color.accentColor)
                                        Spacer()
                                        Button {
                                            Task {
                                                let item = SavedPrompt(
                                                    title: variation.label,
                                                    content: variation.prompt,
                                                    targetModel: viewModel.targetModel,
                                                    category: "IA"
                                                )
                                                _ = try? await VaultRepository.shared.createSavedPrompt(item)
                                                viewModel.copyPrompt(variation.prompt)
                                            }
                                        } label: {
                                            Label("Guardar", systemImage: "bookmark.fill")
                                                .font(.caption)
                                        }
                                        .accessibilityLabel("Guardar \(variation.label) en Mis Prompts")

                                        Button {
                                            viewModel.copyPrompt(variation.prompt)
                                        } label: {
                                            Label("Copy", systemImage: "doc.on.doc")
                                                .font(.caption)
                                        }
                                        .accessibilityLabel("Copy variation \(variation.label)")
                                    }

                                    Text(variation.prompt)
                                        .font(.system(.subheadline, design: .monospaced))
                                        .padding(10)
                                        .background(Color(.tertiarySystemGroupedBackground))
                                        .clipShape(.rect(cornerRadius: 8))

                                    if let explanation = variation.explanation {
                                        Text(explanation)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(16)
                                .background(Color(.secondarySystemGroupedBackground))
                                .clipShape(.rect(cornerRadius: 14))
                                .padding(.horizontal, 16)
                            }
                        }
                    } else if !viewModel.isOptimizing {
                        VStack(spacing: 8) {
                            Image(systemName: "wand.and.stars")
                                .font(.system(size: 36))
                                .foregroundStyle(.secondary)
                            Text("Optimizador Multimodelo de Prompts")
                                .font(.subheadline.bold())
                                .foregroundStyle(.secondary)
                            Text("Escribe un prompt básico y Gemini generará 3 variaciones de alta fidelidad adaptadas al modelo seleccionado.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)
                        }
                        .padding(.top, 24)
                    }
                }
                .padding(.vertical, 16)
            }
            .scrollDismissesKeyboard(.immediately)
            .onTapGesture {
                isPromptFocused = false
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .background(NeoBrutalTheme.canvas.ignoresSafeArea())
            .navigationTitle("Prompt Studio")
            .toolbar {
                if isPromptFocused {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Listo") {
                            isPromptFocused = false
                        }
                        .fontWeight(.bold)
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Listo") {
                        isPromptFocused = false
                    }
                    .fontWeight(.semibold)
                }
            }
            .sensoryFeedback(.success, trigger: viewModel.copyAlert)
            .alert("Prompt Copied!", isPresented: $viewModel.copyAlert) {
                Button("OK", role: .cancel) {}
            }
        }
    }
}
