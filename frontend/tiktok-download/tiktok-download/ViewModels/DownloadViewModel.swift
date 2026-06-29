import Foundation

enum DownloadPhase: Equatable {
    case idle
    case serverDownload
    case deviceTransfer
    case completed
    case failed
}

@MainActor
@Observable
final class DownloadViewModel {
    var tiktokURL = ""
    var phase: DownloadPhase = .idle
    var progress: Double = 0
    var statusMessage = ""
    var errorMessage: String?
    var lastSavedVideo: SavedVideo?

    private let apiService: TikTokAPIService

    init(apiService: TikTokAPIService = .shared) {
        self.apiService = apiService
    }

    var isDownloading: Bool {
        phase == .serverDownload || phase == .deviceTransfer
    }

    var progressLabel: String {
        "\(Int(progress * 100))%"
    }

    func download() async {
        let trimmedURL = tiktokURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedURL.isEmpty else {
            errorMessage = "Introduce un enlace de TikTok."
            return
        }

        resetState()
        phase = .serverDownload
        statusMessage = "Conectando con el servidor..."

        do {
            var downloadedVideo: VideoInfo?

            for try await event in apiService.downloadWithProgress(tiktokURL: trimmedURL) {
                progress = min(max(event.progress / 100.0, 0), 1)
                statusMessage = event.message

                if event.status == "complete", let video = event.video {
                    downloadedVideo = video
                }
            }

            guard let video = downloadedVideo else {
                throw APIError.serverError("No se recibió información del vídeo descargado.")
            }

            phase = .deviceTransfer
            progress = 0
            statusMessage = "Guardando en el iPhone..."

            let temporaryURL = try await apiService.downloadFile(filename: video.filename) { [weak self] transferProgress in
                Task { @MainActor in
                    self?.progress = transferProgress
                }
            }

            let saved = try LocalVideoStore.addVideo(from: temporaryURL, video: video)
            lastSavedVideo = saved
            progress = 1
            phase = .completed
            statusMessage = "Vídeo guardado correctamente."
        } catch {
            phase = .failed
            errorMessage = error.localizedDescription
            statusMessage = "La descarga ha fallado."
        }
    }

    func reset() {
        resetState()
        tiktokURL = ""
    }

    private func resetState() {
        phase = .idle
        progress = 0
        statusMessage = ""
        errorMessage = nil
        lastSavedVideo = nil
    }
}
