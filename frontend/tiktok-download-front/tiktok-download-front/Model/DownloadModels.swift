//
//  DownloadModels.swift
//  tiktok-download-front
//
//  Created by Yago Alonso on 29/06/2026.
//

import Foundation

struct HealthResponse: Decodable {
    let status: String
}

struct DownloadRequestBody: Encodable {
    let url: String
}

struct VideoInfo: Decodable, Identifiable, Equatable {
    let title: String
    let filename: String
    let duration: Int?
    let uploader: String?
    let size: Int?
    let thumbnail: String?

    var id: String { filename }

    private enum CodingKeys: String, CodingKey {
        case title, filename, duration, uploader, size, thumbnail
    }

    init(
        title: String,
        filename: String,
        duration: Int? = nil,
        uploader: String? = nil,
        size: Int? = nil,
        thumbnail: String? = nil
    ) {
        self.title = title
        self.filename = filename
        self.duration = duration
        self.uploader = uploader
        self.size = size
        self.thumbnail = thumbnail
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        filename = try container.decode(String.self, forKey: .filename)
        uploader = try container.decodeIfPresent(String.self, forKey: .uploader)
        thumbnail = try container.decodeIfPresent(String.self, forKey: .thumbnail)

        if let intDuration = try? container.decodeIfPresent(Int.self, forKey: .duration) {
            duration = intDuration
        } else if let doubleDuration = try? container.decodeIfPresent(Double.self, forKey: .duration) {
            duration = Int(doubleDuration.rounded())
        } else {
            duration = nil
        }

        if let intSize = try? container.decodeIfPresent(Int.self, forKey: .size) {
            size = intSize
        } else if let doubleSize = try? container.decodeIfPresent(Double.self, forKey: .size) {
            size = Int(doubleSize)
        } else {
            size = nil
        }
    }
}

struct DownloadResponse: Decodable {
    let success: Bool
    let message: String
    let video: VideoInfo?
}

struct DownloadProgressEvent: Decodable {
    let status: String
    let progress: Double
    let message: String
    let video: VideoInfo?
}

struct DownloadedVideosResponse: Decodable {
    let videos: [VideoInfo]
}
