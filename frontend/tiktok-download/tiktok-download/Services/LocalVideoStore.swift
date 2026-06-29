import Foundation

enum LocalVideoStore {
    static let videosDirectory: URL = {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let directory = documents.appendingPathComponent("Downloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }()

    private static let manifestURL = videosDirectory.deletingLastPathComponent().appendingPathComponent("library.json")

    static func loadVideos() -> [SavedVideo] {
        guard let data = try? Data(contentsOf: manifestURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([SavedVideo].self, from: data)) ?? []
    }

    static func saveVideos(_ videos: [SavedVideo]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(videos) else { return }
        try? data.write(to: manifestURL, options: .atomic)
    }

    static func addVideo(from temporaryURL: URL, video: VideoInfo) throws -> SavedVideo {
        let localFilename = "\(UUID().uuidString).\(temporaryURL.pathExtension.isEmpty ? "mp4" : temporaryURL.pathExtension)"
        let destination = videosDirectory.appendingPathComponent(localFilename)

        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }

        try FileManager.default.copyItem(at: temporaryURL, to: destination)

        let saved = SavedVideo(
            id: UUID(),
            title: video.title,
            filename: video.filename,
            uploader: video.uploader,
            duration: video.duration,
            size: video.size,
            savedAt: Date(),
            localFilename: localFilename
        )

        var videos = loadVideos()
        videos.insert(saved, at: 0)
        saveVideos(videos)
        return saved
    }

    static func deleteVideo(_ video: SavedVideo) {
        try? FileManager.default.removeItem(at: video.localURL)
        var videos = loadVideos()
        videos.removeAll { $0.id == video.id }
        saveVideos(videos)
    }
}
