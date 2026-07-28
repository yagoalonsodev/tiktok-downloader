//
//  DownloadViewModel.swift
//  tiktok-download-front
//
//  Created by Yago Alonso on 29/06/2026.
//

import SwiftUI
import Combine

@MainActor
final class DownloadViewModel: ObservableObject {
    @Published var urlText = ""
    @Published var isDownloading = false
    @Published var progress: Double = 0
    @Published var statusMessage = "Pega un enlace de TikTok para empezar"
    @Published var errorMessage: String?
    @Published var videos: [VideoInfo] = []
    @Published var isConnected = false

    func checkConnection() async {
        do {
            let health = try await TikTokAPIClient.shared.health()
            isConnected = health.status == "ok"
            statusMessage = isConnected ? "Backend listo para descargar" : "El backend respondió, pero no está listo"
            await refreshDownloads()
        } catch {
            isConnected = false
            errorMessage = error.localizedDescription
            statusMessage = "No se pudo conectar con el backend"
        }
    }

    func refreshDownloads() async {
        do {
            let remoteVideos = try await TikTokAPIClient.shared.listDownloads()
            videos = remoteVideos
            if !remoteVideos.isEmpty {
                errorMessage = nil
            }
        } catch {
            errorMessage = error.localizedDescription
            statusMessage = "No se pudo cargar la lista de descargas"
        }
    }

    func downloadVideo() {
        let trimmedUrl = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUrl.isEmpty else {
            errorMessage = "Introduce una URL de TikTok"
            return
        }

        isDownloading = true
        progress = 0
        statusMessage = "Iniciando descarga..."
        errorMessage = nil

        Task {
            do {
                _ = try await TikTokAPIClient.shared.downloadVideo(from: trimmedUrl) { event in
                    Task { @MainActor in
                        self.progress = min(max(event.progress, 0), 100)
                        self.statusMessage = event.message

                        if event.status == "error" {
                            self.errorMessage = event.message
                            self.isDownloading = false
                        } else if event.status == "complete" {
                            self.isDownloading = false
                            self.statusMessage = event.message
                            if let video = event.video {
                                self.upsertLocalVideo(video)
                            }
                        }
                    }
                }

                await MainActor.run {
                    self.isDownloading = false
                }
                await refreshDownloads()
            } catch {
                await MainActor.run {
                    self.isDownloading = false
                    self.errorMessage = error.localizedDescription
                    self.statusMessage = "La descarga ha fallado"
                }
            }
        }
    }

    private func upsertLocalVideo(_ video: VideoInfo) {
        if let index = videos.firstIndex(where: { $0.filename == video.filename }) {
            videos[index] = video
        } else {
            videos.insert(video, at: 0)
        }
    }
}
