import AVKit
import SwiftUI

struct VideoPlayerView: View {
    let video: SavedVideo

    @State private var player: AVPlayer?

    var body: some View {
        VStack(spacing: 16) {
            if let player {
                VideoPlayer(player: player)
                    .frame(maxWidth: .infinity)
                    .aspectRatio(9 / 16, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            } else {
                ProgressView("Cargando vídeo...")
                    .frame(maxWidth: .infinity, minHeight: 280)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(video.title)
                    .font(.title3.bold())

                if let uploader = video.uploader {
                    Text("@\(uploader)")
                        .foregroundStyle(.secondary)
                }

                if let duration = video.duration {
                    Label("\(duration) segundos", systemImage: "clock")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer()
        }
        .padding()
        .navigationTitle("Reproducir")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            let player = AVPlayer(url: video.localURL)
            self.player = player
            player.play()
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
    }
}

#Preview {
    NavigationStack {
        VideoPlayerView(
            video: SavedVideo(
                id: UUID(),
                title: "Ejemplo",
                filename: "demo.mp4",
                uploader: "usuario",
                duration: 15,
                size: 2_000_000,
                savedAt: Date(),
                localFilename: "demo.mp4"
            )
        )
    }
}
