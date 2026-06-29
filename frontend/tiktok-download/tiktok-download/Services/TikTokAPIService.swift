import Foundation

@MainActor
final class TikTokAPIService {
    static let shared = TikTokAPIService()

    private let session: URLSession
    private let decoder = JSONDecoder()

    init(session: URLSession = .shared) {
        self.session = session
    }

    func healthCheck() async throws {
        let url = APIConfiguration.baseURL.appending(path: "health")
        let (_, response) = try await session.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            throw APIError.invalidResponse
        }
    }

    func fetchVideoInfo(tiktokURL: String) async throws -> VideoInfo {
        try await post(path: "api/videos/info", body: DownloadRequest(url: tiktokURL))
    }

    func listServerVideos() async throws -> [VideoInfo] {
        let url = APIConfiguration.baseURL.appending(path: "api/videos")
        let (data, response) = try await session.data(from: url)
        try validate(response: response, data: data)
        let decoded = try decoder.decode(DownloadedVideosResponse.self, from: data)
        return decoded.videos
    }

    func downloadWithProgress(tiktokURL: String) -> AsyncThrowingStream<ProgressEvent, Error> {
        AsyncThrowingStream { continuation in
            Task {
                do {
                    let endpoint = APIConfiguration.baseURL.appending(path: "api/videos/download/progress")
                    var request = URLRequest(url: endpoint)
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    request.httpBody = try JSONEncoder().encode(DownloadRequest(url: tiktokURL))

                    let (bytes, response) = try await session.bytes(for: request)
                    try validate(response: response)

                    for try await line in bytes.lines {
                        guard line.hasPrefix("data: ") else { continue }
                        let payload = String(line.dropFirst(6))
                        guard let data = payload.data(using: .utf8) else { continue }

                        let event = try decoder.decode(ProgressEvent.self, from: data)
                        continuation.yield(event)

                        if event.status == "complete" || event.status == "error" {
                            if event.status == "error" {
                                throw APIError.serverError(event.message)
                            }
                            continuation.finish()
                            return
                        }
                    }

                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    func downloadFile(
        filename: String,
        progressHandler: @escaping @Sendable (Double) -> Void
    ) async throws -> URL {
        let url = APIConfiguration.baseURL
            .appending(path: "api/videos/files")
            .appending(component: filename)

        return try await withCheckedThrowingContinuation { continuation in
            let delegate = FileDownloadDelegate(progressHandler: progressHandler) { result in
                continuation.resume(with: result)
            }

            let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
            delegate.session = session
            let task = session.downloadTask(with: url)
            delegate.task = task
            task.resume()
        }
    }

    private func post<T: Decodable, Body: Encodable>(path: String, body: Body) async throws -> T {
        let url = APIConfiguration.baseURL.appending(path: path)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await session.data(for: request)
        try validate(response: response, data: data)
        return try decoder.decode(T.self, from: data)
    }

    private func validate(response: URLResponse, data: Data? = nil) throws {
        guard let httpResponse = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            if let data,
               let apiError = try? decoder.decode(APIErrorResponse.self, from: data) {
                throw APIError.serverError(apiError.detail)
            }
            throw APIError.serverError("Error del servidor (\(httpResponse.statusCode)).")
        }
    }
}

private final class FileDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    var session: URLSession?
    var task: URLSessionDownloadTask?
    private let progressHandler: @Sendable (Double) -> Void
    private let completion: @Sendable (Result<URL, Error>) -> Void

    init(
        progressHandler: @escaping @Sendable (Double) -> Void,
        completion: @escaping @Sendable (Result<URL, Error>) -> Void
    ) {
        self.progressHandler = progressHandler
        self.completion = completion
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let progress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        progressHandler(min(progress, 1.0))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        completion(.success(location))
        session.finishTasksAndInvalidate()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            completion(.failure(error))
            session.finishTasksAndInvalidate()
        }
    }
}
