import SwiftUI

struct LibraryView: View {
    @Bindable var viewModel: LibraryViewModel
    @State private var selectedVideo: SavedVideo?

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.videos.isEmpty {
                    ContentUnavailableView(
                        "Sin vídeos",
                        systemImage: "film.stack",
                        description: Text("Los TikToks descargados aparecerán aquí.")
                    )
                } else {
                    List {
                        ForEach(viewModel.videos) { video in
                            Button {
                                selectedVideo = video
                            } label: {
                                VideoRowView(video: video)
                            }
                            .buttonStyle(.plain)
                        }
                        .onDelete { offsets in
                            viewModel.deleteVideos(at: offsets)
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Mis TikToks")
            .toolbar {
                if !viewModel.videos.isEmpty {
                    EditButton()
                }
            }
            .onAppear {
                viewModel.loadVideos()
            }
            .refreshable {
                viewModel.loadVideos()
            }
            .navigationDestination(item: $selectedVideo) { video in
                VideoPlayerView(video: video)
            }
        }
    }
}

private struct VideoRowView: View {
    let video: SavedVideo

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.pink.opacity(0.15))
                    .frame(width: 56, height: 56)

                Image(systemName: "play.rectangle.fill")
                    .foregroundStyle(.pink)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(video.title)
                    .font(.headline)
                    .lineLimit(2)

                HStack(spacing: 8) {
                    if let uploader = video.uploader {
                        Text("@\(uploader)")
                    }

                    if let duration = video.duration {
                        Text("\(duration)s")
                    }

                    if let size = video.size {
                        Text(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                Text(video.savedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    LibraryView(viewModel: LibraryViewModel())
}
