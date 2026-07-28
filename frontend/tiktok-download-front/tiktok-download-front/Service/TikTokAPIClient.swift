//
//  TikTokAPIClient.swift
//  tiktok-download-front
//
//  Created by Yago Alonso on 29/06/2026.
//

import Foundation

final class TikTokAPIClient {
    static let shared = TikTokAPIClient()

    private let session: URLSession

    private init(session: URLSession = .shared) {
        self.session = session
    }

    func health() async throws -> HealthResponse {
        let url = BackendConfig.apiBaseURL.appendingPathComponent("health")
        let (data, _) = try await session.data(from: url)
        return try JSONDecoder().decode(HealthResponse.self, from: data)
    }

    func downloadVideoFile(named filename: String) async throws -> URL {
        let safeName = filename.split(separator: "/").last.map(String.init) ?? filename
        let url = BackendConfig.apiBaseURL
            .appendingPathComponent("api")
            .appendingPathComponent("videos")
            .appendingPathComponent("files")
            .appendingPathComponent(safeName)

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        // Follow redirects to the Supabase public/signed URL.
        request.cachePolicy = .reloadIgnoringLocalCacheData

        let (location, response) = try await session.download(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }

        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let destinationURL = documentsURL.appendingPathComponent(safeName)

        if FileManager.default.fileExists(atPath: destinationURL.path) {
            try? FileManager.default.removeItem(at: destinationURL)
        }

        try FileManager.default.moveItem(at: location, to: destinationURL)
        return destinationURL
    }

    func cleanupVideos() async throws {
        let url = BackendConfig.apiBaseURL
            .appendingPathComponent("api")
            .appendingPathComponent("videos")
            .appendingPathComponent("cleanup")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 30

        let (_, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            throw URLError(.badServerResponse)
        }
    }

    func listDownloads() async throws -> [VideoInfo] {
        let url = BackendConfig.apiBaseURL
            .appendingPathComponent("api")
            .appendingPathComponent("videos")
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "Error desconocido"
            throw NSError(
                domain: "TikTokAPIClient",
                code: httpResponse.statusCode,
                userInfo: [NSLocalizedDescriptionKey: message]
            )
        }

        let decoded = try JSONDecoder().decode(DownloadedVideosResponse.self, from: data)
        return decoded.videos
    }

    func downloadVideo(
        from urlString: String,
        progressHandler: @escaping (DownloadProgressEvent) -> Void
    ) async throws -> DownloadResponse {
        let url = BackendConfig.apiBaseURL.appendingPathComponent("api/videos/download/progress")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let body = DownloadRequestBody(url: urlString)
        request.httpBody = try JSONEncoder().encode(body)

        let (bytes, response) = try await session.bytes(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }

        if !(200...299).contains(httpResponse.statusCode) {
            var bodyData = Data()
            for try await byte in bytes {
                bodyData.append(byte)
            }

            let message = String(data: bodyData, encoding: .utf8) ?? "Error desconocido"
            throw NSError(
                domain: "TikTokAPIClient",
                code: httpResponse.statusCode,
                userInfo: [NSLocalizedDescriptionKey: message]
            )
        }

        var lineBuffer = Data()
        var currentEvent = ""

        for try await byte in bytes {
            if byte == 0x0A {
                let line = String(decoding: lineBuffer, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                lineBuffer.removeAll(keepingCapacity: true)

                if line.isEmpty {
                    if !currentEvent.isEmpty {
                        processEvent(currentEvent, progressHandler: progressHandler)
                        currentEvent = ""
                    }
                } else if line.hasPrefix("data:") {
                    let payload = String(line.dropFirst("data:".count))
                    currentEvent.append(payload)
                }
            } else {
                lineBuffer.append(byte)
            }
        }

        if !currentEvent.isEmpty {
            processEvent(currentEvent, progressHandler: progressHandler)
        }

        return DownloadResponse(success: true, message: "Descarga finalizada", video: nil)
    }

    private func processEvent(
        _ rawEvent: String,
        progressHandler: @escaping (DownloadProgressEvent) -> Void
    ) {
        let payload = rawEvent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = payload.data(using: .utf8) else { return }
        if let event = try? JSONDecoder().decode(DownloadProgressEvent.self, from: data) {
            progressHandler(event)
        }
    }
}
