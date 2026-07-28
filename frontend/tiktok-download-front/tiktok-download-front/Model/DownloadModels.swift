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

struct VideoInfo: Decodable, Identifiable {
    let title: String
    let filename: String
    let duration: Int?
    let uploader: String?
    let size: Int?
    let thumbnail: String?

    var id: String { filename }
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
