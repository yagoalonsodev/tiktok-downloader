//
//  ContentView.swift
//  tiktok-download-front
//
//  Created by Yago Alonso on 29/06/2026.
//
import SwiftUI
import UIKit
import AVFoundation
import AVKit
import Photos
import PhotosUI
import UniformTypeIdentifiers

struct ContentView: View {
    @StateObject private var viewModel = DownloadViewModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            DownloadScreen(viewModel: viewModel)
                .tabItem {
                    Label("Descargar", systemImage: "arrow.down.circle")
                }

            DownloadedVideosScreen(viewModel: viewModel)
                .tabItem {
                    Label("Guardados", systemImage: "tray.full")
                }
        }
        .task {
            // Si la app se cerró del todo en la sesión anterior, vacía el bucket ahora.
            await viewModel.cleanupIfPreviousSessionWasTerminated()
            await viewModel.checkConnection()
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                // Centro de control / volver de otra app: no borrar.
                viewModel.markSessionResumed()
            case .background:
                // Solo marca interrupción; no limpia (evita segundo plano y Control Center).
                viewModel.markSessionInterrupted()
            default:
                break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
            // Cierre ordenado del sistema (cuando iOS lo notifica).
            viewModel.clearBucketOnAppTerminate()
        }
    }
}

struct DownloadScreen: View {
    @ObservedObject var viewModel: DownloadViewModel

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    header
                    inputSection
                    downloadButton

                    if viewModel.isDownloading || viewModel.progress > 0 {
                        progressSection
                    }

                    if let errorMessage = viewModel.errorMessage {
                        Text(errorMessage)
                            .foregroundColor(.red)
                            .font(.footnote)
                            .multilineTextAlignment(.center)
                    }

                    statusCard
                }
                .padding()
            }
            .navigationTitle("DOWNLOADER TIKTOK")
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Text("DOWNLOADER TIKTOK")
                .font(.title2.bold())
            Text("Pega el enlace del TikTok para descargar y sigue el progreso")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var inputSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Enlace de TikTok")
                .font(.headline)
            TextField("https://www.tiktok.com/@user/video/123", text: $viewModel.urlText)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
        }
    }

    private var downloadButton: some View {
        Button(action: viewModel.downloadVideo) {
            HStack {
                if viewModel.isDownloading {
                    ProgressView()
                        .tint(.white)
                }
                Text(viewModel.isDownloading ? "Descargando..." : "Iniciar descarga")
                    .bold()
            }
            .frame(maxWidth: .infinity)
            .padding()
        }
        .buttonStyle(.borderedProminent)
        .disabled(viewModel.isDownloading)
    }

    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            ProgressView(value: viewModel.progress / 100)
                .progressViewStyle(.linear)
                .tint(.blue)
            HStack {
                Text(viewModel.statusMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(viewModel.progress)) %")
                    .font(.subheadline.bold())
            }
        }
        .padding()
        .background(Color.gray.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(viewModel.isConnected ? "Backend conectado" : "Sin conexión al backend")
                .font(.footnote.bold())
            Text(viewModel.isConnected ? "Puedes descargar desde el servidor." : "Comprueba tu backend o la red.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.gray.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

struct DownloadedVideosScreen: View {
    @ObservedObject var viewModel: DownloadViewModel

    var body: some View {
        NavigationStack {
            List {
                if viewModel.videos.isEmpty {
                    Section {
                        Text("No hay vídeos descargados todavía.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section("Mis TikToks descargados") {
                        ForEach(viewModel.videos) { video in
                            DownloadedVideoRow(video: video)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Descargados")
            .toolbar {
                Button("Actualizar") {
                    Task { await viewModel.refreshDownloads() }
                }
            }
            .task {
                await viewModel.refreshDownloads()
            }
            .refreshable {
                await viewModel.refreshDownloads()
            }
        }
    }
}

struct DownloadedVideoRow: View {
    let video: VideoInfo
    @State private var showingPlayer = false
    @State private var showingFileSaver = false
    @State private var isSavingToPhotos = false
    @State private var photosAlertTitle = ""
    @State private var photosAlertMessage = ""
    @State private var showingPhotosAlert = false

    var body: some View {
        HStack(spacing: 12) {
            // Thumbnail cuadrado
            VStack {
                if let thumbnail = video.thumbnail, !thumbnail.isEmpty {
                    AsyncImage(url: URL(string: thumbnail)) { phase in
                        switch phase {
                        case .empty:
                            Color.gray.opacity(0.3)
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                        case .failure:
                            Image(systemName: "video.fill")
                                .foregroundStyle(.gray)
                        @unknown default:
                            Color.gray
                        }
                    }
                } else {
                    Image(systemName: "video.fill")
                        .foregroundStyle(.gray)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.gray.opacity(0.2))
                }
            }
            .frame(width: 80, height: 80)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            // Información del video
            VStack(alignment: .leading, spacing: 6) {
                Text(video.title)
                    .font(.headline)
                    .lineLimit(2)
                Text(video.filename)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if let uploader = video.uploader {
                    Text("Por: \(uploader)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let duration = video.duration {
                    Text("Duración: \(duration) seg")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer()

            if isSavingToPhotos {
                ProgressView()
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .contextMenu {
            Button(action: { showingPlayer = true }) {
                Label("Reproducir", systemImage: "play.fill")
            }
            Button(action: saveToPhotos) {
                Label("Guardar en Fotos", systemImage: "photo")
            }
            Button(action: exportToFiles) {
                Label("Guardar en Archivos", systemImage: "folder")
            }
        }
        .sheet(isPresented: $showingPlayer) {
            VideoPlayerView(video: video)
        }
        .fileExporter(
            isPresented: $showingFileSaver,
            document: VideoDocument(filename: video.filename),
            contentType: .video,
            defaultFilename: video.filename
        ) { _ in }
        .alert(photosAlertTitle, isPresented: $showingPhotosAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(photosAlertMessage)
        }
    }

    private func saveToPhotos() {
        guard !isSavingToPhotos else { return }
        isSavingToPhotos = true

        Task {
            do {
                let fileURL = try await TikTokAPIClient.shared.downloadVideoFile(named: video.filename)
                guard FileManager.default.fileExists(atPath: fileURL.path) else {
                    throw NSError(
                        domain: "PhotosSave",
                        code: 1,
                        userInfo: [NSLocalizedDescriptionKey: "No se encontró el fichero descargado."]
                    )
                }

                let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                guard status == .authorized || status == .limited else {
                    await MainActor.run {
                        isSavingToPhotos = false
                        photosAlertTitle = "Sin permiso"
                        photosAlertMessage = "Activa el acceso a Fotos en Ajustes > DOWNLOADER TIKTOK para guardar vídeos."
                        showingPhotosAlert = true
                    }
                    return
                }

                // Recorta los primeros 10 ms; si falla, no se guarda nada.
                let urlToSave: URL
                do {
                    urlToSave = try await Self.trimLeadingMilliseconds(from: fileURL, milliseconds: 10)
                } catch {
                    await MainActor.run {
                        isSavingToPhotos = false
                        photosAlertTitle = "Error al recortar"
                        photosAlertMessage = "No se pudo preparar el vídeo para guardar: \(error.localizedDescription)"
                        showingPhotosAlert = true
                    }
                    return
                }

                try await Self.saveVideoToPhotoLibrary(at: urlToSave)

                if urlToSave != fileURL {
                    try? FileManager.default.removeItem(at: urlToSave)
                }

                await MainActor.run {
                    isSavingToPhotos = false
                    photosAlertTitle = "Guardado"
                    photosAlertMessage = "El vídeo se ha guardado en tu galería."
                    showingPhotosAlert = true
                }
            } catch {
                await MainActor.run {
                    isSavingToPhotos = false
                    photosAlertTitle = "Error"
                    photosAlertMessage = "No se pudo guardar en Fotos: \(error.localizedDescription)"
                    showingPhotosAlert = true
                }
            }
        }
    }

    private static func saveVideoToPhotoLibrary(at fileURL: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                guard PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL) != nil else {
                    return
                }
            }, completionHandler: { success, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if success {
                    continuation.resume()
                } else {
                    continuation.resume(
                        throwing: NSError(
                            domain: "PhotosSave",
                            code: 2,
                            userInfo: [NSLocalizedDescriptionKey: "Photos rechazó el vídeo (formato no compatible)."]
                        )
                    )
                }
            })
        }
    }

    /// Exporta una copia del vídeo sin los primeros `milliseconds` del inicio.
    private static func trimLeadingMilliseconds(from sourceURL: URL, milliseconds: Int) async throws -> URL {
        let asset = AVURLAsset(url: sourceURL)
        let duration = try await asset.load(.duration)
        let start = CMTime(value: CMTimeValue(milliseconds), timescale: 1000)
        let safeStart = CMTimeMinimum(start, CMTimeMaximum(CMTimeSubtract(duration, CMTime(value: 1, timescale: 600)), .zero))
        let trimDuration = CMTimeSubtract(duration, safeStart)

        guard CMTimeGetSeconds(trimDuration) > 0.05 else {
            return sourceURL
        }

        let timeRange = CMTimeRange(start: safeStart, duration: trimDuration)
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("trimmed-\(UUID().uuidString).mp4")

        let presets = [
            AVAssetExportPresetHighestQuality,
            AVAssetExportPreset1920x1080,
            AVAssetExportPreset1280x720,
            AVAssetExportPresetMediumQuality,
            AVAssetExportPresetPassthrough,
        ]

        var lastError: Error = URLError(.cannotWriteToFile)

        for preset in presets {
            guard let exportSession = AVAssetExportSession(asset: asset, presetName: preset) else {
                continue
            }

            let compatibleTypes = exportSession.supportedFileTypes
            let fileType: AVFileType = compatibleTypes.contains(.mp4)
                ? .mp4
                : (compatibleTypes.contains(.mov) ? .mov : (compatibleTypes.first ?? .mp4))

            if fileType == .mov {
                let movURL = outputURL.deletingPathExtension().appendingPathExtension("mov")
                try? FileManager.default.removeItem(at: movURL)
                exportSession.outputURL = movURL
            } else {
                try? FileManager.default.removeItem(at: outputURL)
                exportSession.outputURL = outputURL
            }

            exportSession.outputFileType = fileType
            exportSession.timeRange = timeRange
            exportSession.shouldOptimizeForNetworkUse = true

            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                exportSession.exportAsynchronously {
                    continuation.resume()
                }
            }

            switch exportSession.status {
            case .completed:
                if let url = exportSession.outputURL,
                   FileManager.default.fileExists(atPath: url.path) {
                    return url
                }
            case .failed:
                lastError = exportSession.error ?? lastError
            case .cancelled:
                lastError = URLError(.cancelled)
            default:
                break
            }
        }

        throw lastError
    }

    private func exportToFiles() {
        Task {
            do {
                _ = try await TikTokAPIClient.shared.downloadVideoFile(named: video.filename)
                await MainActor.run {
                    showingFileSaver = true
                }
            } catch {
                print("No se pudo preparar el vídeo para guardar en Archivos: \(error.localizedDescription)")
            }
        }
    }
}

struct VideoPlayerView: View {
    let video: VideoInfo
    @Environment(\.dismiss) var dismiss
    @State private var resolvedFileURL: URL?
    @State private var playbackError: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            VStack {
                HStack {
                    Text("Reproduciendo: \(video.title)")
                        .foregroundStyle(.white)
                        .font(.headline)
                    Spacer()
                    Button(action: { dismiss() }) {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.white)
                            .font(.title2)
                    }
                }
                .padding()

                Spacer()

                if let resolvedFileURL {
                    VideoPlayer(player: AVPlayer(url: resolvedFileURL))
                        .frame(height: 300)
                } else if let playbackError {
                    Text(playbackError)
                        .foregroundStyle(.white)
                } else {
                    ProgressView()
                        .tint(.white)
                }

                Spacer()
            }
        }
        .task {
            await prepareVideoFile()
        }
    }

    private func prepareVideoFile() async {
        let fileManager = FileManager.default
        let documentsPath = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
        let safeName = video.filename.split(separator: "/").last.map(String.init) ?? video.filename
        let filePath = documentsPath?.appendingPathComponent(safeName)

        if let filePath, fileManager.fileExists(atPath: filePath.path) {
            resolvedFileURL = filePath
            return
        }

        do {
            resolvedFileURL = try await TikTokAPIClient.shared.downloadVideoFile(named: video.filename)
        } catch {
            playbackError = "Video no disponible: \(error.localizedDescription)"
        }
    }
}

struct VideoDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.video] }
    
    var filename: String
    
    init(filename: String) {
        self.filename = filename
    }
    
    init(configuration: ReadConfiguration) throws {
        self.filename = "video.mp4"
    }
    
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let fileManager = FileManager.default
        if let documentsPath = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first {
            let filePath = documentsPath.appendingPathComponent(filename)
            if let data = try? Data(contentsOf: filePath) {
                return FileWrapper(regularFileWithContents: data)
            }
        }
        return FileWrapper(regularFileWithContents: Data())
    }
}

#Preview {
    ContentView()
}
