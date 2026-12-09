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
    let song: Song?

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

private struct CachedAppleMusicItem: Codable {
    let id: String
    let title: String
    let artistName: String
    let albumTitle: String
    let artworkURL: URL?
    let previewURL: URL?
}

private struct AppleMusicDiskCache: Codable {
    var defaultTerm: String
    var items: [CachedAppleMusicItem]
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

    private var memoryCache: [String: [AppleMusicCatalogItem]] = [:]
    private let cacheFileURL: URL

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheFileURL = support.appendingPathComponent("AiYueAppleMusicCache.json")
        loadCacheFromDisk()
    }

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

    func search(term: String, forceRefresh: Bool = false) async {
        let keyword = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return }
        let cacheKey = keyword.lowercased()

        // 命中缓存时直接秒开展示，避免每次点进 Apple Music 都重复请求网络
        if !forceRefresh, let cached = memoryCache[cacheKey], !cached.isEmpty {
            results = cached
            errorMessage = nil
            if !hasCheckedSubscription && authorizationStatus == .authorized {
                Task { await refreshSubscriptionStatus() }
            }
            return
        }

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
            let mapped = response.songs.map { song in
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
            results = mapped
            if !mapped.isEmpty {
                memoryCache[cacheKey] = mapped
                if cacheKey == "pop" || memoryCache.count == 1 {
                    saveCacheToDisk(term: cacheKey, items: mapped)
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    func playFull(item: AppleMusicCatalogItem) async -> Bool {
        guard hasActiveSubscription else { return false }
        do {
            let resolvedSong: Song?
            if let existing = item.song {
                resolvedSong = existing
            } else {
                let req = MusicCatalogResourceRequest<Song>(matching: \.id, equalTo: MusicItemID(item.id))
                resolvedSong = try? await req.response().items.first
            }
            guard let song = resolvedSong else { return false }
            let player = ApplicationMusicPlayer.shared
            player.queue = [song]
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

    private func loadCacheFromDisk() {
        guard let data = try? Data(contentsOf: cacheFileURL),
              let decoded = try? JSONDecoder().decode(AppleMusicDiskCache.self, from: data),
              !decoded.items.isEmpty else { return }
        let restored = decoded.items.map { item in
            AppleMusicCatalogItem(
                id: item.id,
                title: item.title,
                artistName: item.artistName,
                albumTitle: item.albumTitle,
                artworkURL: item.artworkURL,
                previewURL: item.previewURL,
                song: nil
            )
        }
        memoryCache[decoded.defaultTerm.lowercased()] = restored
        results = restored
    }

    private func saveCacheToDisk(term: String, items: [AppleMusicCatalogItem]) {
        let payload = AppleMusicDiskCache(
            defaultTerm: term,
            items: items.map {
                CachedAppleMusicItem(
                    id: $0.id,
                    title: $0.title,
                    artistName: $0.artistName,
                    albumTitle: $0.albumTitle,
                    artworkURL: $0.artworkURL,
                    previewURL: $0.previewURL
                )
            }
        )
        try? FileManager.default.createDirectory(at: cacheFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: cacheFileURL, options: .atomic)
        }
    }
}
