import SwiftUI

public struct IngestionSheetView: View {
    @Environment(\.dismiss) private var dismiss
    @State public var viewModel = IngestionViewModel()
    public let orgId: String?
    public let onCompleted: () -> Void

    public init(orgId: String? = nil, onCompleted: @escaping () -> Void) {
        self.orgId = orgId
        self.onCompleted = onCompleted
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 8) {
                        Image(systemName: "sparkles.rectangle.stack")
                            .font(.system(size: 40))
                            .foregroundStyle(Color.accentColor)
                        Text("Add Video / Reel to Vault")
                            .font(.title3.bold())
                        Text("Paste a link from Instagram, TikTok, YouTube Shorts or X to extract prompts, tools and steps with Gemini.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                    }
                    .padding(.top, 16)

                    // URL Input field
                    VStack(alignment: .leading, spacing: 8) {
                        Text("URL of video or infographic")
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)

                        HStack {
                            Image(systemName: "link")
                                .foregroundStyle(.secondary)
                            TextField("https://www.instagram.com/reel/...", text: $viewModel.urlInput)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .keyboardType(.URL)

                            if !viewModel.urlInput.isEmpty {
                                Button {
                                    viewModel.urlInput = ""
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .accessibilityLabel("Clear URL input")
                            }
                        }
                        .padding(12)
                        .background(Color(.secondarySystemGroupedBackground))
                        .clipShape(.rect(cornerRadius: 12))
                    }
                    .padding(.horizontal, 16)

                    // Paste from clipboard button
                    Button {
                        if let clipboard = UIPasteboard.general.string {
                            viewModel.urlInput = clipboard
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.on.clipboard")
                            Text("Paste from Clipboard")
                        }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                    }

                    if let error = viewModel.errorMessage {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .padding(.horizontal, 16)
                    }

                    // Action Button
                    Button {
                        AnalyticsService.shared.track(.ingestStarted, metadata: ["surface": "ingestion_sheet"])
                        Task {
                            let success = await viewModel.analyze()
                            if success {
                                onCompleted()
                                dismiss()
                            } else {
                                AnalyticsService.shared.track(.ingestFailed, metadata: ["surface": "ingestion_sheet"])
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            if viewModel.isAnalyzing {
                                ProgressView()
                                    .tint(.white)
                                Text("Analyzing with Gemini...")
                            } else {
                                Image(systemName: "wand.and.stars")
                                Text("Analyze & Extract Knowledge")
                            }
                        }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(viewModel.urlInput.isEmpty || viewModel.isAnalyzing ? Color.gray : Color.accentColor)
                        .clipShape(.rect(cornerRadius: 14))
                    }
                    .disabled(viewModel.urlInput.isEmpty || viewModel.isAnalyzing)
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                }
                .padding(.vertical, 16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Ingest Reel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
            .onAppear {
                viewModel.orgId = orgId
            }
        }
    }
}
