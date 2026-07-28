//
//  DownloadViewModel.swift
//  tiktok-download-front
//
//  Created by Yago Alonso on 29/06/2026.
//

import SwiftUI
import Combine
import UIKit

@MainActor
final class DownloadViewModel: ObservableObject {
    @Published var urlText = ""
    @Published var isDownloading = false
    @Published var progress: Double = 0
    @Published var statusMessage = "Pega un enlace de TikTok para empezar"
    @Published var errorMessage: String?
    @Published var videos: [VideoInfo] = []
    @Published var isConnected = false

    private var isCleaningBucket = false
    private let pendingCleanupKey = "pendingBucketCleanupAfterTerminate"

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

    /// La app volvió a primer plano (Control Center, otra app, etc.): no hay que limpiar.
    func markSessionResumed() {
        UserDefaults.standard.set(false, forKey: pendingCleanupKey)
    }

    /// La app pasó a background. Solo marca; no vacía el bucket.
    func markSessionInterrupted() {
        UserDefaults.standard.set(true, forKey: pendingCleanupKey)
    }

    /// Si la sesión anterior se cerró del todo (nunca volvió a active), vacía el bucket.
    func cleanupIfPreviousSessionWasTerminated() async {
        guard UserDefaults.standard.bool(forKey: pendingCleanupKey) else { return }
        UserDefaults.standard.set(false, forKey: pendingCleanupKey)
        await performBucketCleanup(clearLocalList: true)
    }

    /// Cierre notificado por iOS (`willTerminate`).
    func clearBucketOnAppTerminate() {
        UserDefaults.standard.set(false, forKey: pendingCleanupKey)
        videos = []
        performBucketCleanupDetached()
    }

    private func performBucketCleanup(clearLocalList: Bool) async {
        guard !isCleaningBucket else { return }
        isCleaningBucket = true
        defer { isCleaningBucket = false }

        if clearLocalList {
            videos = []
            statusMessage = "Almacenamiento limpiado"
        }

        do {
            try await TikTokAPIClient.shared.cleanupVideos()
        } catch {
            print("No se pudo vaciar el bucket: \(error.localizedDescription)")
        }
    }

    private func performBucketCleanupDetached() {
        guard !isCleaningBucket else { return }
        isCleaningBucket = true

        var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "cleanup-bucket-terminate") {
            if backgroundTaskID != .invalid {
                UIApplication.shared.endBackgroundTask(backgroundTaskID)
                backgroundTaskID = .invalid
            }
        }

        Task {
            defer {
                self.isCleaningBucket = false
                if backgroundTaskID != .invalid {
                    UIApplication.shared.endBackgroundTask(backgroundTaskID)
                    backgroundTaskID = .invalid
                }
            }
            do {
                try await TikTokAPIClient.shared.cleanupVideos()
            } catch {
                print("No se pudo vaciar el bucket al terminar: \(error.localizedDescription)")
            }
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
