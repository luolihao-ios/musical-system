import Foundation
import MusicKit
import Observation

struct AppleMusicCatalogItem: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let artistName: String
    let albumTitle: String
    let artworkURL: URL?
    let previewURL: URL?
    let song: Song

    var previewCatalogTrack: CatalogTrack? {
        AppleMusicSourceService.makePreviewCatalogTrack(
            id: id,
            title: title,
            artistName: artistName,
            artworkURL: artworkURL,
            previewURL: previewURL
        )
    }
}

@MainActor
@Observable
final class AppleMusicSourceService {
    static let shared = AppleMusicSourceService()

    private(set) var authorizationStatus: MusicAuthorization.Status = MusicAuthorization.currentStatus
    private(set) var hasActiveSubscription = false
    private(set) var hasCheckedSubscription = false
    private(set) var results: [AppleMusicCatalogItem] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    nonisolated static func makePreviewCatalogTrack(
        id: String,
        title: String,
        artistName: String,
        artworkURL: URL?,
        previewURL: URL?
    ) -> CatalogTrack? {
        guard let previewURL else { return nil }
        return CatalogTrack(
            id: "apple-music-\(id)",
            title: title,
            artist: artistName,
            audioURL: previewURL,
            license: .publicDomain,
            provider: "Apple Music",
            previewURL: previewURL,
            artworkURL: artworkURL,
            providerAllowsDownload: false,
            isShortPreviewOverride: true
        )
    }

    func refreshSubscriptionStatus() async {
        do {
            let subscription = try await MusicSubscription.current
            hasActiveSubscription = subscription.canPlayCatalogContent
        } catch {
            hasActiveSubscription = false
        }
        hasCheckedSubscription = true
    }

    func authorizeAndRefresh() async -> Bool {
        let status = await MusicAuthorization.request()
        authorizationStatus = status
        guard status == .authorized else {
            errorMessage = String(localized: "未获得 Apple Music 媒体库访问授权")
            return false
        }
        await refreshSubscriptionStatus()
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
        } else if !hasCheckedSubscription {
            await refreshSubscriptionStatus()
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
                    previewURL: song.previewAssets?.first?.url,
                    song: song
                )
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    func playFull(item: AppleMusicCatalogItem) async -> Bool {
        guard hasActiveSubscription else { return false }
        do {
            let player = ApplicationMusicPlayer.shared
            player.queue = [item.song]
            try await player.play()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func play(item: AppleMusicCatalogItem) async {
        _ = await playFull(item: item)
    }
}
