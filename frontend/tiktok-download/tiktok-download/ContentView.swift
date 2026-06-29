import SwiftUI

struct ContentView: View {
    @State private var downloadViewModel = DownloadViewModel()
    @State private var libraryViewModel = LibraryViewModel()
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            DownloadView(viewModel: downloadViewModel)
                .tabItem {
                    Label("Descargar", systemImage: "arrow.down.circle")
                }
                .tag(0)

            LibraryView(viewModel: libraryViewModel)
                .tabItem {
                    Label("Mis TikToks", systemImage: "film.stack")
                }
                .tag(1)
        }
        .onChange(of: downloadViewModel.phase) { _, newPhase in
            if newPhase == .completed {
                libraryViewModel.loadVideos()
                selectedTab = 1
            }
        }
    }
}

#Preview {
    ContentView()
}
