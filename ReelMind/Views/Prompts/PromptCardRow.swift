import SwiftUI

/// Individual refined prompt card: ES/EN boxes, aligned copy buttons and transfer actions.
struct PromptCardRow: View {
    let prompt: SavedPrompt
    let isInOrganization: Bool
    let organizations: [Organization]
    let isAlreadyInPersonal: Bool
    let isAlreadyInAllOrgs: Bool
    let isInOrg: (String) -> Bool
    let onCopy: () -> Void
    let onCopyEnglish: () -> Void
    let onToggleFavorite: () -> Void
    let onEdit: () -> Void
    let onTransfer: (Organization?) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "folder.fill")
                    Text(prompt.category.uppercased())
                }
                .font(.caption2.weight(.heavy))
                .foregroundStyle(NeoBrutalTheme.ink)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(NeoBrutalTheme.yellow, in: Capsule())
                .overlay(Capsule().stroke(NeoBrutalTheme.ink, lineWidth: 1.5))

                Text(prompt.targetModel)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(NeoBrutalTheme.muted)

                Spacer()

                Button(action: onToggleFavorite) {
                    Image(systemName: prompt.isFavorite ? "heart.fill" : "heart")
                        .foregroundStyle(prompt.isFavorite ? .red : NeoBrutalTheme.ink)
                        .font(.subheadline.weight(.bold))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(prompt.isFavorite ? "Quitar de favoritos" : "Marcar como favorito")
            }

            Text(prompt.title)
                .font(.headline.weight(.heavy))
                .foregroundStyle(NeoBrutalTheme.ink)

            Text(prompt.content)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(NeoBrutalTheme.ink.opacity(0.85))
                .lineLimit(5)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(prompt.englishContent.isEmpty ? NeoBrutalTheme.canvas : NeoBrutalTheme.lime.opacity(0.16))
                .clipShape(.rect(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(prompt.englishContent.isEmpty ? NeoBrutalTheme.ink.opacity(0.25) : NeoBrutalTheme.lime.opacity(0.75), lineWidth: 1)
                )

            if !prompt.englishContent.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("ENGLISH · MENOS TOKENS")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(NeoBrutalTheme.muted)
                    Text(prompt.englishContent)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(NeoBrutalTheme.ink.opacity(0.9))
                        .lineLimit(4)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(NeoBrutalTheme.yellow.opacity(0.22))
                        .clipShape(.rect(cornerRadius: 8))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(NeoBrutalTheme.ink.opacity(0.35), lineWidth: 1)
                        )
                }
            }

            if !prompt.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(prompt.tags, id: \.self) { tag in
                            Text("#\(tag)")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(NeoBrutalTheme.lime, in: Capsule())
                                .overlay(Capsule().stroke(NeoBrutalTheme.ink, lineWidth: 1))
                                .foregroundStyle(NeoBrutalTheme.ink)
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Button(action: onEdit) {
                    Label("Editar", systemImage: "pencil")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(NeoBrutalTheme.muted)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
                .buttonStyle(.plain)

                if isInOrganization {
                    Button {
                        onTransfer(nil)
                    } label: {
                        Label(
                            isAlreadyInPersonal ? "En Personal" : "A Personal",
                            systemImage: isAlreadyInPersonal ? "checkmark.circle.fill" : "person.crop.circle"
                        )
                        .font(.caption.weight(.bold))
                        .foregroundStyle(isAlreadyInPersonal ? NeoBrutalTheme.muted : NeoBrutalTheme.ink)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                    .disabled(isAlreadyInPersonal)
                } else if !organizations.isEmpty {
                    Menu {
                        ForEach(organizations) { org in
                            let alreadyThere = isInOrg(org.id)
                            Button {
                                onTransfer(org)
                            } label: {
                                Label(
                                    alreadyThere ? "\(org.name) (Ya copiado)" : org.name,
                                    systemImage: alreadyThere ? "checkmark.circle.fill" : "building.2"
                                )
                            }
                            .disabled(alreadyThere)
                        }
                    } label: {
                        Label(
                            isAlreadyInAllOrgs ? "En Org" : "A Org",
                            systemImage: isAlreadyInAllOrgs ? "checkmark.circle.fill" : "building.2"
                        )
                        .font(.caption.weight(.bold))
                        .foregroundStyle(isAlreadyInAllOrgs ? NeoBrutalTheme.muted : NeoBrutalTheme.ink)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .disabled(isAlreadyInAllOrgs)
                }

                Spacer(minLength: 4)

                if !prompt.englishContent.isEmpty {
                    Button(action: onCopyEnglish) {
                        HStack(spacing: 4) {
                            Image(systemName: "doc.on.doc.fill")
                            Text("EN")
                        }
                        .font(.caption.weight(.heavy))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(Color(red: 10 / 255, green: 10 / 255, blue: 10 / 255))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .neoBrutalPill(background: NeoBrutalTheme.yellow, shadowOffset: 2)
                    }
                    .buttonStyle(.plain)
                }

                Button(action: onCopy) {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc.fill")
                        Text(prompt.englishContent.isEmpty ? "Copiar" : "ES")
                    }
                    .font(.caption.weight(.heavy))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(Color(red: 10 / 255, green: 10 / 255, blue: 10 / 255))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .neoBrutalPill(background: NeoBrutalTheme.lime, shadowOffset: 2)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 2)
        }
        .padding(16)
        .neoBrutalCard(background: NeoBrutalTheme.card, cornerRadius: 14, shadowOffset: 4)
        .contentShape(Rectangle())
        .onTapGesture(perform: onEdit)
    }
}
