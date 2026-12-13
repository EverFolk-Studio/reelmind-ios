import SwiftUI

/// Prompt creation/editing sheet with ES & EN editors, category picker, tags and AI auto-fill.
struct PromptEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let viewModel: SavedPromptsViewModel
    let existing: SavedPrompt?
    let availableCategories: [String]
    let onSave: (String, String, String, String, String, String) -> Void

    @State private var title: String
    @State private var content: String
    @State private var englishContent: String
    @State private var targetModel: String
    @State private var category: String
    @State private var customCategory: String = ""
    @State private var tagsText: String
    @State private var isTranslating = false
    @State private var translationError: String? = nil

    private let customTag = "__custom__"
    private let models = [
        "Claude / ChatGPT",
        "Gemini",
        "Midjourney v6.1",
        "Flux 1.1 Pro",
        "DALL-E 3",
        "Cursor / Coding",
        "Otro"
    ]

    init(
        viewModel: SavedPromptsViewModel,
        existing: SavedPrompt?,
        availableCategories: [String],
        onSave: @escaping (String, String, String, String, String, String) -> Void
    ) {
        self.viewModel = viewModel
        self.existing = existing
        self.availableCategories = availableCategories
        self.onSave = onSave
        _title = State(initialValue: existing?.title ?? "")
        _content = State(initialValue: existing?.content ?? "")
        _englishContent = State(initialValue: existing?.englishContent ?? "")
        _targetModel = State(initialValue: existing?.targetModel ?? "Claude / ChatGPT")
        let initialCat = existing?.category ?? "Diseño"
        if availableCategories.contains(initialCat) {
            _category = State(initialValue: initialCat)
        } else {
            _category = State(initialValue: "__custom__")
            _customCategory = State(initialValue: initialCat)
        }
        _tagsText = State(initialValue: existing?.tags.joined(separator: ", ") ?? "")
    }

    private var resolvedCategory: String {
        if category == customTag {
            let trimmed = customCategory.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "General" : trimmed
        }
        return category
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Tema / Carpeta") {
                    Picker("Carpeta", selection: $category) {
                        ForEach(availableCategories, id: \.self) { cat in
                            Text(cat).tag(cat)
                        }
                        Text("+ Nueva carpeta...").tag(customTag)
                    }

                    if category == customTag {
                        TextField("Nombre del tema (ej: Arquitectura, SwiftUI...)", text: $customCategory)
                    }
                }

                Section("Detalles del Prompt") {
                    TextField("Título (opcional: se genera automático)", text: $title)

                    Picker("IA de destino", selection: $targetModel) {
                        ForEach(models, id: \.self) { model in
                            Text(model).tag(model)
                        }
                    }

                    TextField("Etiquetas separadas por coma (ej: ios, ui)", text: $tagsText)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                }

                Section("Prompt en Español") {
                    TextEditor(text: $content)
                        .frame(minHeight: 150)
                        .font(.system(.subheadline, design: .monospaced))
                }

                Section {
                    Button {
                        Task {
                            isTranslating = true
                            translationError = nil
                            let hasSpanish = !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            let sourceText = hasSpanish ? content : englishContent
                            do {
                                let meta = try await viewModel.analyzeAndTranslate(
                                    text: sourceText,
                                    categories: availableCategories
                                )
                                if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !meta.title.isEmpty {
                                    title = meta.title
                                }
                                if !meta.category.isEmpty {
                                    if availableCategories.contains(where: { $0.caseInsensitiveCompare(meta.category) == .orderedSame }) {
                                        category = availableCategories.first(where: { $0.caseInsensitiveCompare(meta.category) == .orderedSame }) ?? meta.category
                                    } else {
                                        category = customTag
                                        customCategory = meta.category
                                    }
                                }
                                if let es = meta.spanish_content?.trimmingCharacters(in: .whitespacesAndNewlines),
                                   !es.isEmpty,
                                   content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    content = es
                                }
                                if !meta.english_content.isEmpty && englishContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    englishContent = meta.english_content
                                }
                            } catch {
                                translationError = error.localizedDescription
                            }
                            isTranslating = false
                        }
                    } label: {
                        HStack {
                            if isTranslating {
                                ProgressView()
                                    .padding(.trailing, 4)
                                Text("Generando título, carpeta y traducción...")
                            } else {
                                Label("Auto-titular, Categorizar y Traducir (ES ↔ EN)", systemImage: "sparkles")
                            }
                        }
                    }
                    .disabled(
                        (content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                         englishContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) ||
                        isTranslating
                    )

                    if let translationError {
                        Text(translationError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    TextEditor(text: $englishContent)
                        .frame(minHeight: 140)
                        .font(.system(.subheadline, design: .monospaced))
                } header: {
                    Text("Prompt en Inglés (Ahorro de tokens)")
                } footer: {
                    Text("Puedes escribir en español o en inglés; la IA completará el otro idioma, el título corto y la carpeta.")
                }
            }
            .navigationTitle(existing == nil ? "Nuevo Prompt" : "Editar Prompt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        onSave(title, content, englishContent, targetModel, resolvedCategory, tagsText)
                        dismiss()
                    }
                    .disabled(
                        content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                        englishContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    )
                }
            }
        }
    }
}
