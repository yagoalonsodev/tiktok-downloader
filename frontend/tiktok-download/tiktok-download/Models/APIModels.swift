import Foundation

struct DownloadRequest: Encodable {
    let url: String
}

struct VideoInfo: Codable, Identifiable, Hashable {
    let title: String
    let filename: String
    let duration: Int?
    let uploader: String?
    let size: Int?

    var id: String { filename }
}

struct DownloadResponse: Decodable {
    let success: Bool
    let message: String
    let video: VideoInfo?
}

struct ProgressEvent: Decodable {
    let status: String
    let progress: Double
    let message: String
    let video: VideoInfo?
}

struct DownloadedVideosResponse: Decodable {
    let videos: [VideoInfo]
}

struct APIErrorResponse: Decodable {
    let detail: String
}

enum APIError: LocalizedError {
    case invalidURL
    case invalidResponse
    case serverError(String)
    case decodingFailed

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "URL de la API no válida."
        case .invalidResponse:
            return "Respuesta del servidor no válida."
        case .serverError(let message):
            return message
        case .decodingFailed:
            return "No se pudo interpretar la respuesta del servidor."
        }
    }
}
