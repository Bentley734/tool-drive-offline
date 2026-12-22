import SwiftUI

@main
struct ToolDriveApp: App {
    @StateObject private var archive = ArchiveStore()

    var body: some Scene {
        WindowGroup { ArchiveRoot().environmentObject(archive) }
    }
}

private struct ArchiveRoot: View {
    @EnvironmentObject private var archive: ArchiveStore
    @StateObject private var audio = AudioPlayer()
    @StateObject private var reviews = MobileReviewWorkspace()
    @StateObject private var studioArtwork = StudioArtworkLibrary()
    @StateObject private var library = MobileLibrary()
    @StateObject private var plex = MobilePlex()
    @StateObject private var studioOffline = StudioOfflineLibrary()

    var body: some View {
        CatalogView()
            .scrollIndicators(.hidden, axes: .vertical)
            .archiveWindowCanvas()
            .environmentObject(archive)
            .environmentObject(audio)
            .environmentObject(reviews)
            .environmentObject(library)
            .environmentObject(plex)
            .environmentObject(studioOffline)
            .environmentObject(studioArtwork)
            .environment(\.mobileTheme, archive.theme)
            .environment(\.mobileGlassControls, archive.glassEnabled)
            .tint(archive.theme.accent)
            .preferredColorScheme(.dark)
            .task { await archive.load() }
    }
}

#if DEBUG
struct CatalogDevicePreviews: PreviewProvider {
    static var previews: some View {
        Group {
            ArchiveRoot().previewDevice("iPhone 16").previewDisplayName("iPhone")
            ArchiveRoot().previewDevice("iPad Pro 11-inch (M4)")
                .previewInterfaceOrientation(.landscapeLeft).previewDisplayName("iPad landscape")
        }
        .environmentObject(ArchiveStore())
    }
}
#endif
