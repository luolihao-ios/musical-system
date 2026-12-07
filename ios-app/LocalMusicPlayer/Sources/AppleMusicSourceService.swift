import Foundation
import MusicKit
import Observation

struct AppleMusicCatalogItem: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let artistName: String
    let albumTitle: String
    let artworkURL: URL?
    let song: Song
}

@MainActor
@Observable
final class AppleMusicSourceService {
    static let shared = AppleMusicSourceService()

    private(set) var authorizationStatus: MusicAuthorization.Status = MusicAuthorization.currentStatus
    private(set) var hasActiveSubscription = false
    private(set) var results: [AppleMusicCatalogItem] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    func authorizeAndRefresh() async -> Bool {
        let status = await MusicAuthorization.request()
        authorizationStatus = status
        guard status == .authorized else {
            errorMessage = String(localized: "未获得 Apple Music 媒体库访问授权")
            return false
        }
        do {
            let subscription = try await MusicSubscription.current
            hasActiveSubscription = subscription.canPlayCatalogContent
        } catch {
            hasActiveSubscription = false
        }
        errorMessage = nil
        return true
    }

    func search(term: String) async {
        let keyword = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        if authorizationStatus != .authorized {
            let granted = await authorizeAndRefresh()
            guard granted else { return }
        }

        do {
            var request = MusicCatalogSearchRequest(term: keyword, types: [Song.self])
            request.limit = 25
            let response = try await request.response()
            results = response.songs.map { song in
                AppleMusicCatalogItem(
                    id: song.id.rawValue,
                    title: song.title,
                    artistName: song.artistName,
                    albumTitle: song.albumTitle ?? "",
                    artworkURL: song.artwork?.url(width: 300, height: 300),
                    song: song
                )
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func play(item: AppleMusicCatalogItem) async {
        do {
            let player = ApplicationMusicPlayer.shared
            player.queue = [item.song]
            try await player.play()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
