import Foundation

@MainActor
@Observable
final class LibraryViewModel {
    var videos: [SavedVideo] = []
    var errorMessage: String?

    func loadVideos() {
        videos = LocalVideoStore.loadVideos()
    }

    func deleteVideos(at offsets: IndexSet) {
        for index in offsets {
            LocalVideoStore.deleteVideo(videos[index])
        }
        loadVideos()
    }

    func deleteVideo(_ video: SavedVideo) {
        LocalVideoStore.deleteVideo(video)
        loadVideos()
    }
}
