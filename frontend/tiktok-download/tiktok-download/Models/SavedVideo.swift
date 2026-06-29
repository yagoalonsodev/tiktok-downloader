import Foundation

struct SavedVideo: Codable, Identifiable, Hashable {
    let id: UUID
    let title: String
    let filename: String
    let uploader: String?
    let duration: Int?
    let size: Int?
    let savedAt: Date
    let localFilename: String

    var localURL: URL {
        LocalVideoStore.videosDirectory.appendingPathComponent(localFilename)
    }
}
