import SwiftUI

struct DownloadView: View {
    @Bindable var viewModel: DownloadViewModel
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Enlace de TikTok")
                            .font(.headline)

                        TextField("https://www.tiktok.com/@usuario/video/...", text: $viewModel.tiktokURL, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .lineLimit(3...6)
                    }

                    Button {
                        Task { await viewModel.download() }
                    } label: {
                        Label("Descargar vídeo", systemImage: "arrow.down.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isDownloading || viewModel.tiktokURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if viewModel.isDownloading || viewModel.phase == .completed || viewModel.phase == .failed {
                        progressSection
                    }

                    if let error = viewModel.errorMessage {
                        Text(error)
                            .foregroundStyle(.red)
                            .font(.subheadline)
                    }

                    if viewModel.phase == .completed, let video = viewModel.lastSavedVideo {
                        successCard(for: video)
                    }
                }
                .padding()
            }
            .navigationTitle("Descargar")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
        }
    }

    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(phaseTitle)
                    .font(.headline)
                Spacer()
                Text(viewModel.progressLabel)
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            ProgressView(value: viewModel.progress)
                .tint(.pink)

            Text(viewModel.statusMessage)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
    }

    private var phaseTitle: String {
        switch viewModel.phase {
        case .serverDownload:
            return "Descargando en servidor"
        case .deviceTransfer:
            return "Guardando en iPhone"
        case .completed:
            return "Completado"
        case .failed:
            return "Error"
        case .idle:
            return "Progreso"
        }
    }

    private func successCard(for video: SavedVideo) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Vídeo guardado", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.headline)

            Text(video.title)
                .font(.subheadline)

            if let uploader = video.uploader {
                Text("@\(uploader)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
    }
}

#Preview {
    DownloadView(viewModel: DownloadViewModel())
}
