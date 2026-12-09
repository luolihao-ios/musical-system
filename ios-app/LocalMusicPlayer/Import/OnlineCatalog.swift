import Foundation
import ImageIO
import StoreKit

enum CatalogLicense: Sendable, Equatable, Hashable, Codable {
    case publicDomain
    case creativeCommons(attribution: String)
    case unknown

    var allowsDownload: Bool {
        switch self { case .publicDomain, .creativeCommons: true; case .unknown: false }
    }
    var displayName: String {
        switch self { case .publicDomain: String(localized: "Public Domain"); case .creativeCommons(let value): value; case .unknown: String(localized: "License unknown") }
    }
}

struct CatalogTrack: Identifiable, Sendable, Equatable, Hashable, Codable {
    let id: String
    let title: String
    let artist: String
    let audioURL: URL
    let license: CatalogLicense
    let provider: String
    let previewURL: URL?
    let artworkURL: URL?
    let providerAllowsDownload: Bool?
    let isShortPreviewOverride: Bool?
    var allowsDownload: Bool { license.allowsDownload && (providerAllowsDownload ?? true) }
    var isShortPreview: Bool { isShortPreviewOverride ?? provider.hasPrefix("iTunes") }
    init(
        id: String,
        title: String,
        artist: String,
        audioURL: URL,
        license: CatalogLicense,
        provider: String = "",
        previewURL: URL? = nil,
        artworkURL: URL? = nil,
        providerAllowsDownload: Bool? = nil,
        isShortPreviewOverride: Bool? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.audioURL = audioURL
        self.license = license
        self.provider = provider
        self.previewURL = previewURL
        self.artworkURL = artworkURL
        self.providerAllowsDownload = providerAllowsDownload
        self.isShortPreviewOverride = isShortPreviewOverride
    }
    var previewID: String { "online-preview-\(id)" }
    func previewSnapshot(artworkPath: String? = nil) -> TrackSnapshot? {
        guard let previewURL else { return nil }
        let snapshotAlbum = (isShortPreview && !provider.hasPrefix("iTunes") && !provider.isEmpty)
            ? "\(provider) · 试听"
            : provider
        return TrackSnapshot(id: previewID, title: title, artist: artist, album: snapshotAlbum,
            duration: 0, sourceKind: .onlinePreview, sourceReference: previewURL.absoluteString,
            artworkReference: artworkPath)
    }
    var safeFilename: String {
        let clean = [title, artist].joined(separator: " - ").replacingOccurrences(of: "/", with: "-")
        return clean.trimmingCharacters(in: .whitespacesAndNewlines) + ".mp3"
    }
}

protocol CatalogDownloading: Sendable {
    func download(_ track: CatalogTrack, to directory: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL
    func downloadArtwork(_ track: CatalogTrack, to directory: URL) async throws -> URL?
}

actor OnlineCatalog: CatalogDownloading {
    static let shared = OnlineCatalog()
    private let session: URLSession
    private let iTunesStorefront: @Sendable () async -> String?
    private var netEaseCache: [String: (date: Date, tracks: [CatalogTrack])] = [:]
    init(session: URLSession = .shared, iTunesStorefront: @escaping @Sendable () async -> String? = {
        let storefront = await Storefront.current
        return storefront?.countryCode
    }) {
        self.session = session
        self.iTunesStorefront = iTunesStorefront
    }

    func recommendations(for market: DiscoveryMarket, isPro: Bool = ProEntitlementStore.cachedIsPro) async -> [CatalogTrack] {
        async let regional = try? searchNetEase(query: market.regionalQuery)
        async let archive = try? searchInternetArchive(query: market.openQuery, maxDocuments: 3)
        if isPro {
            async let audius = try? OpenStreamingCatalog.shared.trendingAudius(limit: 10)
            let (regionalTracks, audiusTracks, archiveTracks) = await (regional, audius, archive)
            let combined = (audiusTracks ?? []) + (regionalTracks ?? []) + (archiveTracks ?? [])
            return DiscoveryModel.playableTracks(Self.applySubscriptionTier(combined, isPro: true))
        } else {
            async let itunes = try? searchITunes(query: market.openQuery)
            let (regionalTracks, itunesTracks, archiveTracks) = await (regional, itunes, archive)
            let combined = (itunesTracks ?? []) + (regionalTracks ?? []) + (archiveTracks ?? [])
            return DiscoveryModel.playableTracks(Self.applySubscriptionTier(combined, isPro: false))
        }
    }

    private enum SearchSource: String, Sendable {
        case audius, archive, netease, qq, kugou, itunes
    }

    func suggest(query: String) async -> [String] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return [] }
        async let netease = try? suggestNetEase(query: keyword)
        async let itunes = try? suggestITunes(query: keyword)
        let (neList, itList) = await (netease, itunes)
        let combined = (neList ?? []) + (itList ?? [])
        return Array(combined.removingDuplicateStrings().prefix(8))
    }

    private func suggestNetEase(query: String) async throws -> [String] {
        var c = URLComponents(string: "https://music.163.com/api/search/suggest/web")!
        c.queryItems = [URLQueryItem(name: "s", value: query)]
        let data = try await requestData(c.url!, timeout: 5)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [String: Any] else { return [] }
        var list: [String] = []
        if let songs = result["songs"] as? [[String: Any]] {
            for song in songs {
                guard let name = song["name"] as? String, !name.isEmpty else { continue }
                if let artists = song["artists"] as? [[String: Any]],
                   let artist = artists.first?["name"] as? String, !artist.isEmpty {
                    list.append("\(name) \(artist)")
                } else {
                    list.append(name)
                }
            }
        }
        if let artists = result["artists"] as? [[String: Any]] {
            for artist in artists {
                if let name = artist["name"] as? String, !name.isEmpty {
                    list.append(name)
                }
            }
        }
        return list
    }

    private func suggestITunes(query: String) async throws -> [String] {
        let storefront = await iTunesStorefront()
        let primary = Self.iTunesRegion(storefront: storefront, locale: .current)
        let region = primary == "CN" ? "HK" : primary
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [
            .init(name: "term", value: query), .init(name: "country", value: region),
            .init(name: "media", value: "music"), .init(name: "entity", value: "song"),
            .init(name: "limit", value: "5")
        ]
        guard let url = c.url else { return [] }
        let tracks = try Self.decodeITunesTracks(try await requestData(url, timeout: 5), region: region)
        return tracks.map { "\($0.title) \($0.artist)" }
    }

    func search(
        query: String,
        isPro: Bool = ProEntitlementStore.cachedIsPro,
        onUpdate: (@MainActor @Sendable ([CatalogTrack]) -> Void)? = nil
    ) async throws -> [CatalogTrack] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return [] }
        let sources: [SearchSource] = isPro
            ? [.netease, .audius, .archive, .itunes, .qq, .kugou]
            : [.netease, .itunes, .archive, .qq, .kugou]
        let neteaseLimit = isPro ? 50 : 20
        let completed = await withTaskGroup(of: (SearchSource, [CatalogTrack]?).self) { group in
            for source in sources {
                group.addTask { (source, await self.searchSource(source, query: keyword, neteaseLimit: neteaseLimit)) }
            }
            var results: [SearchSource: [CatalogTrack]] = [:]
            for await (source, tracks) in group {
                guard !Task.isCancelled else { group.cancelAll(); break }
                guard let tracks else { continue }
                results[source] = tracks
                if let onUpdate {
                    let visible = Self.applySubscriptionTier(sources.flatMap { results[$0] ?? [] }, isPro: isPro)
                    await onUpdate(visible)
                }
            }
            return results
        }
        try Task.checkCancellation()
        guard !completed.isEmpty else { throw URLError(.cannotLoadFromNetwork) }
        return Self.applySubscriptionTier(sources.flatMap { completed[$0] ?? [] }, isPro: isPro)
    }

    func similarTracks(
        to track: TrackSnapshot,
        excluding existingIDs: Set<String>,
        taste: TasteSnapshot? = nil,
        isPro: Bool = ProEntitlementStore.cachedIsPro
    ) async -> [CatalogTrack] {
        let effectiveTaste = taste ?? TasteSnapshot.neutral()
        let queries = RecommendationEngine.continuationQueries(for: track, taste: effectiveTaste)
        let primaryQuery = queries.first ?? "热门华语"
        let secondaryQuery = queries.dropFirst().first
        let isPivot = TasteProfileStore.isGenericArtist(track.artist)
            || (effectiveTaste.artistAffinities[TasteProfileStore.normalizedKey(track.artist)] ?? 0) < -1.5

        async let primaryTask = try? searchNetEase(query: primaryQuery)
        async let secondaryTask: [CatalogTrack]? = secondaryQuery != nil ? (try? searchNetEase(query: secondaryQuery!)) : nil
        let (firstBatch, secondBatch) = await (primaryTask, secondaryTask)

        var candidates: [RecallCandidate] = (firstBatch ?? []).map {
            RecallCandidate(track: $0, channel: isPivot ? .coreArtist : .exploration)
        }
        candidates.append(contentsOf: (secondBatch ?? []).map {
            RecallCandidate(track: $0, channel: .exploration)
        })

        let playableUnseen = candidates.filter { candidate in
            candidate.track.previewURL != nil && !existingIDs.contains(candidate.track.previewID)
        }.count

        if playableUnseen < 5 {
            if isPro {
                async let audiusTask = try? OpenStreamingCatalog.shared.searchAudius(query: primaryQuery, limit: 10)
                async let archiveTask = try? searchInternetArchive(query: primaryQuery, maxDocuments: 3)
                let (audius, archive) = await (audiusTask, archiveTask)
                candidates.append(contentsOf: (audius ?? []).map {
                    RecallCandidate(track: $0, channel: .dailyFresh)
                })
                candidates.append(contentsOf: (archive ?? []).map {
                    RecallCandidate(track: $0, channel: .exploration)
                })
            } else {
                async let itunesTask = try? searchITunes(query: primaryQuery)
                let itunes = await itunesTask
                candidates.append(contentsOf: (itunes ?? []).map {
                    RecallCandidate(track: $0, channel: .dailyFresh)
                })
            }
        }

        let unseenCandidates = candidates.filter { candidate in
            guard !existingIDs.contains(candidate.track.previewID) else { return false }
            return isPro ? !candidate.track.isShortPreview : true
        }
        let ranked = RecommendationEngine.rankAndDiversify(unseenCandidates, taste: effectiveTaste, limit: 15)
        return Array(Self.applySubscriptionTier(ranked, isPro: isPro).prefix(10))
    }

    func resolveFreshPlayableTrack(title: String, artist: String) async -> CatalogTrack? {
        let keyword = [title, artist]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !keyword.isEmpty else { return nil }
        if let netease = try? await searchNetEase(query: keyword) {
            if let full = netease.first(where: { $0.previewURL != nil && !$0.isShortPreview }) {
                return full
            }
            if !ProEntitlementStore.cachedIsPro, let fallback = netease.first(where: { $0.previewURL != nil }) {
                return fallback
            }
        }
        if let audius = try? await OpenStreamingCatalog.shared.searchAudius(query: keyword, limit: 5),
           let fullAudius = audius.first(where: { $0.previewURL != nil }) {
            return fullAudius
        }
        if !ProEntitlementStore.cachedIsPro,
           let itunes = try? await searchITunes(query: keyword),
           let first = itunes.first(where: { $0.previewURL != nil }) {
            return first
        }
        return nil
    }

    private func searchSource(_ source: SearchSource, query: String, neteaseLimit: Int = 20) async -> [CatalogTrack]? {
        do {
            let tracks: [CatalogTrack]
            switch source {
            case .audius: tracks = try await OpenStreamingCatalog.shared.searchAudius(query: query)
            case .archive: tracks = try await searchInternetArchive(query: query)
            case .netease: tracks = try await searchNetEase(query: query, limit: neteaseLimit)
            case .qq: tracks = try await searchQQMusic(query: query)
            case .kugou: tracks = try await searchKugou(query: query)
            case .itunes: tracks = try await searchITunes(query: query)
            }
            PlayerInteractionDiagnostics.log("online-search source=\(source.rawValue) accepted=\(tracks.count) playable=\(tracks.filter { $0.previewURL != nil }.count)")
            return tracks
        } catch {
            if !Task.isCancelled {
                let nsError = error as NSError
                PlayerInteractionDiagnostics.log("online-search source=\(source.rawValue) error=\(nsError.domain):\(nsError.code)")
            }
            return nil
        }
    }

    nonisolated static func deduplicateByTitle(_ tracks: [CatalogTrack]) -> [CatalogTrack] {
        var seenTitles = Set<String>()
        var result: [CatalogTrack] = []
        result.reserveCapacity(tracks.count)
        for track in tracks {
            let cleaned = CoverQueryPolicy.foldingChinese(CoverQueryPolicy.cleanedTitle(track.title))
            let key = cleaned.isEmpty ? track.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() : cleaned
            if seenTitles.insert(key).inserted {
                result.append(track)
            }
        }
        return result
    }

    nonisolated static func applySubscriptionTier(_ tracks: [CatalogTrack], isPro: Bool) -> [CatalogTrack] {
        let ordered = prioritizePlayable(tracks)
        let fullPlayable = ordered.filter { $0.previewURL != nil && !$0.isShortPreview }
        let shortPlayable = ordered.filter { $0.previewURL != nil && $0.isShortPreview }
        let unplayable = ordered.filter { $0.previewURL == nil }

        if isPro {
            // 订阅用户：解锁全部完整曲目并置顶展示，同时保留官方试听作为兜底，确保订阅版可播曲目严格多于免费版。
            return fullPlayable + shortPlayable + unplayable
        }

        // 未订阅用户：80% 可播曲目为试听版，20% 可播曲目可听全曲。
        guard !shortPlayable.isEmpty else { return fullPlayable + unplayable }
        guard !fullPlayable.isEmpty else { return shortPlayable + unplayable }

        let targetFullCount = max(1, Int((Double(shortPlayable.count) / 4.0).rounded(.toNearestOrAwayFromZero)))
        let cappedFull = Array(fullPlayable.prefix(targetFullCount))

        var mixed: [CatalogTrack] = []
        mixed.reserveCapacity(shortPlayable.count + cappedFull.count)
        var shortIndex = 0
        var fullIndex = 0
        while shortIndex < shortPlayable.count {
            let chunkEnd = min(shortIndex + 4, shortPlayable.count)
            mixed.append(contentsOf: shortPlayable[shortIndex..<chunkEnd])
            shortIndex = chunkEnd
            if fullIndex < cappedFull.count {
                mixed.append(cappedFull[fullIndex])
                fullIndex += 1
            }
        }
        while fullIndex < cappedFull.count {
            mixed.append(cappedFull[fullIndex])
            fullIndex += 1
        }
        return mixed + unplayable
    }

    nonisolated static func prioritizePlayable(_ tracks: [CatalogTrack]) -> [CatalogTrack] {
        let unique = tracks.removingDuplicates()
        var artworkByTrackKey: [String: URL] = [:]
        func trackArtworkKey(_ track: CatalogTrack) -> String? {
            let t = OnlineMusicResources.normalized(track.title)
            let a = OnlineMusicResources.normalized(CoverQueryPolicy.primaryArtist(track.artist))
            guard !t.isEmpty, !a.isEmpty else { return nil }
            return "\(t)|\(a)"
        }
        for track in unique {
            if let art = track.artworkURL, let key = trackArtworkKey(track), artworkByTrackKey[key] == nil {
                artworkByTrackKey[key] = art
            }
        }
        let enriched = unique.map { track -> CatalogTrack in
            guard track.artworkURL == nil,
                  let key = trackArtworkKey(track),
                  let art = artworkByTrackKey[key] else { return track }
            return CatalogTrack(
                id: track.id, title: track.title, artist: track.artist,
                audioURL: track.audioURL, license: track.license, provider: track.provider,
                previewURL: track.previewURL, artworkURL: art,
                providerAllowsDownload: track.providerAllowsDownload,
                isShortPreviewOverride: track.isShortPreviewOverride
            )
        }
        let fullPlayable = enriched.filter { $0.previewURL != nil && !$0.isShortPreview }
        let shortPlayable = enriched.filter { $0.previewURL != nil && $0.isShortPreview }
        let unplayable = enriched.filter { $0.previewURL == nil }
        return fullPlayable + shortPlayable + unplayable
    }

    nonisolated static func iTunesRegion(storefront: String?, locale: Locale) -> String {
        let alpha2 = [
            "USA": "US", "CHN": "CN", "TWN": "TW", "HKG": "HK", "MAC": "MO",
            "GBR": "GB", "CAN": "CA", "AUS": "AU", "NZL": "NZ", "JPN": "JP",
            "KOR": "KR", "SGP": "SG", "MYS": "MY", "THA": "TH", "VNM": "VN",
            "IDN": "ID", "PHL": "PH", "IND": "IN", "FRA": "FR", "DEU": "DE",
            "ESP": "ES", "ITA": "IT", "NLD": "NL", "BEL": "BE", "CHE": "CH",
            "SWE": "SE", "NOR": "NO", "DNK": "DK", "FIN": "FI", "IRL": "IE",
            "BRA": "BR", "MEX": "MX", "ZAF": "ZA", "ARE": "AE", "SAU": "SA"
        ]
        for value in [storefront, locale.region?.identifier].compactMap({ $0?.uppercased() }) {
            if let mapped = alpha2[value] { return mapped }
            if value.utf8.count == 2 && value.utf8.allSatisfy({ (65...90).contains($0) }) { return value }
        }
        return "US"
    }

    private func searchITunes(query: String) async throws -> [CatalogTrack] {
        let storefront = await iTunesStorefront()
        let primary = Self.iTunesRegion(storefront: storefront, locale: .current)
        let regions: [String] = primary == "CN" ? ["CN", "HK", "US"] : [primary, "US"].removingDuplicateStrings()
        for region in regions {
            var components = URLComponents(string: "https://itunes.apple.com/search")!
            components.queryItems = [
                .init(name: "term", value: query), .init(name: "country", value: region),
                .init(name: "media", value: "music"), .init(name: "entity", value: "song"),
                .init(name: "limit", value: "20")
            ]
            guard let url = components.url else { continue }
            guard let data = try? await requestData(url, timeout: 8),
                  let results = try? Self.decodeITunesTracks(data, region: region),
                  !results.isEmpty else { continue }
            PlayerInteractionDiagnostics.log("online-search itunes region=\(region) tracks=\(results.count)")
            return results
        }
        return []
    }

    nonisolated static func decodeITunesTracks(_ data: Data, region: String) throws -> [CatalogTrack] {
        struct Response: Decodable {
            struct Item: Decodable {
                let kind: String?
                let trackId: Int?
                let trackName: String?
                let artistName: String?
                let artworkUrl100: String?
                let previewUrl: String?
            }
            let results: [Item]
        }
        return try JSONDecoder().decode(Response.self, from: data).results.compactMap { item in
            guard item.kind == "song", let id = item.trackId,
                  let title = item.trackName, !title.isEmpty,
                  let artist = item.artistName, !artist.isEmpty else { return nil }
            let preview = item.previewUrl.flatMap { value -> URL? in
                guard let url = URL(string: value), url.scheme?.lowercased() == "https" else { return nil }
                return url
            }
            let artwork = item.artworkUrl100.flatMap { raw -> URL? in
                let upgraded = raw.replacingOccurrences(of: "100x100", with: "600x600")
                return URL(string: upgraded)
            }
            return CatalogTrack(
                id: "itunes-\(region)-\(id)",
                title: title,
                artist: artist,
                audioURL: preview ?? URL(string: "https://example.invalid")!,
                license: .unknown,
                provider: "iTunes · \(region)",
                previewURL: preview,
                artworkURL: artwork,
                providerAllowsDownload: false
            )
        }
    }

    private struct ArchiveSearchResponse: Decodable {
        struct Response: Decodable { let docs: [ArchiveDocument] }
        let response: Response
    }

    struct ArchiveDocument: Decodable, Equatable {
        let identifier: String
        let title: String?
        let creator: String?
        let licenseurl: String?
    }

    private struct ArchiveMetadata: Decodable {
        struct Metadata: Decodable { let title: String?; let creator: String?; let licenseurl: String? }
        struct File: Decodable {
            let name: String?
            let format: String?
            let title: String?
            let source: String?
            let privateFile: String?
            enum CodingKeys: String, CodingKey { case name, format, title, source; case privateFile = "private" }
        }
        let metadata: Metadata?
        let files: [File]?
    }

    enum ArchiveOrder: Sendable { case relevance, popular, recent }

    nonisolated static func archiveQuery(query: String?, order: ArchiveOrder, limit: Int) -> [URLQueryItem] {
        let terms = (query ?? "").split { !$0.isLetter && !$0.isNumber }.prefix(8).joined(separator: " ")
        let match = terms.isEmpty ? "" : " AND (title:\"\(terms)\" OR creator:\"\(terms)\" OR description:\"\(terms)\" OR subject:\"\(terms)\")"
        let licensed = order == .relevance ? "" : " AND (licenseurl:*creativecommons.org* OR licenseurl:*publicdomain*)"
        var items = [URLQueryItem(name: "q", value: "collection:jamendo-albums" + licensed + match),
                     URLQueryItem(name: "rows", value: String(limit)), URLQueryItem(name: "output", value: "json")]
        items += ["identifier", "title", "creator", "licenseurl"].map { URLQueryItem(name: "fl[]", value: $0) }
        switch order {
        case .relevance: break
        case .popular: items.append(.init(name: "sort[]", value: "downloads desc"))
        case .recent: items.append(.init(name: "sort[]", value: "publicdate desc"))
        }
        return items
    }

    private func fetchNetEaseThrottled(_ queries: [String], maxConcurrent: Int = 3) async -> [String: [CatalogTrack]] {
        let unique = queries
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .removingDuplicateStrings()
        guard !unique.isEmpty else { return [:] }
        var result: [String: [CatalogTrack]] = [:]
        var index = 0
        while index < unique.count {
            let slice = Array(unique[index..<min(unique.count, index + max(1, maxConcurrent))])
            await withTaskGroup(of: (String, [CatalogTrack]).self) { group in
                for q in slice {
                    group.addTask { (q, (try? await self.searchNetEase(query: q)) ?? []) }
                }
                for await (q, tracks) in group {
                    result[q] = tracks
                }
            }
            index += max(1, maxConcurrent)
        }
        return result
    }

    private func fetchNetEaseBatch(_ queries: [String]) async -> [CatalogTrack] {
        guard !queries.isEmpty else { return [] }
        let map = await fetchNetEaseThrottled(queries, maxConcurrent: 2)
        return queries.flatMap { map[$0.trimmingCharacters(in: .whitespacesAndNewlines)] ?? [] }
    }

    private func fetchNetEaseOptional(_ query: String?) async -> [CatalogTrack] {
        guard let query, !query.isEmpty else { return [] }
        return (try? await searchNetEase(query: query)) ?? []
    }

    private func strictlyFullLength(_ tracks: [CatalogTrack]) -> [CatalogTrack] {
        DiscoveryModel.playableTracks(Self.deduplicateByTitle(tracks.filter { !$0.isShortPreview && $0.previewURL != nil }))
    }

    private func freeMixedTracks(_ tracks: [CatalogTrack]) -> [CatalogTrack] {
        let deduped = Self.deduplicateByTitle(tracks)
        return DiscoveryModel.playableTracks(Self.applySubscriptionTier(deduped, isPro: false))
    }

    private static func fallbackChineseCategoryQuery(for category: DiscoveryCategory) -> String? {
        switch category.id {
        case "pop": return "华语热歌"
        case "cantopop": return "粤语"
        case "folk": return "民谣"
        case "chill": return "钢琴轻音乐"
        case "rnb": return "R&B 华语"
        case "jazz": return "爵士"
        case "guofeng": return "国风"
        case "sleep": return "晚安纯音乐"
        case "workout": return "电音"
        default: return nil
        }
    }

    func tracks(forCategory category: DiscoveryCategory, isPro: Bool = ProEntitlementStore.cachedIsPro) async -> [CatalogTrack] {
        let hasCJK = TasteProfileStore.containsCJK(category.query)
        if isPro {
            if hasCJK {
                var collected = (try? await searchNetEase(query: category.query, limit: 30)) ?? []
                var full = strictlyFullLength(collected)
                if full.count < 6, let backupQuery = Self.fallbackChineseCategoryQuery(for: category) {
                    let backup = (try? await searchNetEase(query: backupQuery, limit: 30)) ?? []
                    collected += backup
                    full = strictlyFullLength(collected)
                }
                if category.id == "western" || category.id == "workout" {
                    let audiusQuery = category.id == "workout" ? "electronic" : "pop"
                    let aTracks = (try? await OpenStreamingCatalog.shared.searchAudius(query: audiusQuery, limit: 10)) ?? []
                    full = strictlyFullLength(collected + aTracks)
                }
                if !full.isEmpty { return full }
                // 极端网络下网易云不可达时，兜底返回官方试听避免空白页
                let fallbackITunes = (try? await searchITunes(query: category.query)) ?? []
                let playableFallback = DiscoveryModel.playableTracks(Self.deduplicateByTitle(fallbackITunes))
                if !playableFallback.isEmpty { return playableFallback }
            }
            async let audius = try? OpenStreamingCatalog.shared.searchAudius(query: category.query, limit: 12)
            async let archive = try? searchInternetArchive(query: category.query, maxDocuments: 4)
            let (audTracks, arcTracks) = await (audius, archive)
            let globalFull = strictlyFullLength((audTracks ?? []) + (arcTracks ?? []))
            if !globalFull.isEmpty { return globalFull }
            let itunesFallback = (try? await searchITunes(query: category.query)) ?? []
            return DiscoveryModel.playableTracks(Self.deduplicateByTitle(itunesFallback))
        }

        async let ne = try? searchNetEase(query: category.query)
        async let itunes = try? searchITunes(query: category.query)
        async let archive = try? searchInternetArchive(query: category.query, maxDocuments: 2)
        let (nTracks, iTracks, aTracks) = await (ne, itunes, archive)
        return freeMixedTracks((iTracks ?? []) + (nTracks ?? []) + (aTracks ?? []))
    }

    func discoveryFeed(
        for market: DiscoveryMarket,
        taste: TasteSnapshot? = nil,
        isPro: Bool = ProEntitlementStore.cachedIsPro
    ) async -> DiscoveryFeed {
        let effectiveTaste = taste ?? TasteSnapshot.neutral(prefersChineseBaseline: market.prefersChineseBaseline)
        let plan = RecommendationEngine.recallPlan(for: market, taste: effectiveTaste)
        let isChineseMarket = market.prefersChineseBaseline
            ? (effectiveTaste.chinesePreferenceRatio >= 0.35)
            : (effectiveTaste.chinesePreferenceRatio >= 0.60)

        if !isPro {
            return await freeDiscoveryFeed(for: market, plan: plan, taste: effectiveTaste, isChineseMarket: isChineseMarket)
        }

        if isChineseMarket {
            let fresh0Key = plan.freshQueries.first ?? "华语热歌"
            let fresh1Key = plan.freshQueries.count > 1 ? plan.freshQueries[1] : "钢琴曲"
            let neQueries = plan.coreQueries
                + (plan.tagQuery.map { [$0] } ?? [])
                + [
                    plan.contextQuery, fresh0Key, fresh1Key,
                    "华语热歌", "新歌速递", "经典怀旧金曲", "专注轻音乐",
                    "深夜治愈", "经典粤语", "都市R&B", "国风精选", "爵士微醺", "电子纯音乐"
                ]

            // 限流分批请求网易云（每批最多 3 个并发），避免瞬间并发过多触发 405 限流导致全盘空结果
            async let neMapTask = fetchNetEaseThrottled(neQueries, maxConcurrent: 3)
            async let audiusTask = try? OpenStreamingCatalog.shared.trendingAudius(limit: 12)
            async let radioChineseTask = try? OpenStreamingCatalog.shared.fetchRadioStations(tag: "chinese", countryCode: "CN", limit: 8)
            async let radioChillTask = try? OpenStreamingCatalog.shared.fetchRadioStations(tag: "chill", limit: 8)
            async let radioJazzTask = try? OpenStreamingCatalog.shared.fetchRadioStations(tag: "jazz", limit: 8)
            async let openFallback = try? archiveGroups(query: nil, order: .popular, limit: 6)

            let (neMap, audiusOpt, radioChineseOpt, radioChillOpt, radioJazzOpt, archiveAlbums) =
                await (neMapTask, audiusTask, radioChineseTask, radioChillTask, radioJazzTask, openFallback)

            let coreTracks = plan.coreQueries.flatMap { neMap[$0] ?? [] }
            let tagTracks = plan.tagQuery.flatMap { neMap[$0] } ?? []
            let contextTracks = neMap[plan.contextQuery] ?? []
            let fresh0Tracks = neMap[fresh0Key] ?? []
            let fresh1Tracks = neMap[fresh1Key] ?? []
            let hotChartRaw = neMap["华语热歌"]
            let newChartRaw = neMap["新歌速递"]
            let classicChartRaw = neMap["经典怀旧金曲"]
            let focusRaw = neMap["专注轻音乐"]
            let nightRaw = neMap["深夜治愈"]
            let cantopopRaw = neMap["经典粤语"]
            let rnbRaw = neMap["都市R&B"]
            let guofengRaw = neMap["国风精选"]
            let jazzRaw = neMap["爵士微醺"]
            let electroRaw = neMap["电子纯音乐"]
            let audiusTracks = audiusOpt ?? []
            let albums = archiveAlbums ?? []

            var candidates: [RecallCandidate] = []
            candidates.append(contentsOf: coreTracks.map { RecallCandidate(track: $0, channel: .coreArtist) })
            candidates.append(contentsOf: tagTracks.map { RecallCandidate(track: $0, channel: .searchOrTag) })
            candidates.append(contentsOf: contextTracks.map { RecallCandidate(track: $0, channel: .timeContext) })
            candidates.append(contentsOf: fresh0Tracks.map { RecallCandidate(track: $0, channel: .dailyFresh) })
            candidates.append(contentsOf: fresh1Tracks.map { RecallCandidate(track: $0, channel: .exploration) })
            candidates.append(contentsOf: (hotChartRaw ?? []).prefix(8).map { RecallCandidate(track: $0, channel: .dailyFresh) })
            // 仅将少量 Audius 曲目作为探索位注入中文「继续发现」，避免外语歌曲刷屏首页推荐
            let audiusExploreLimit = effectiveTaste.chinesePreferenceRatio >= 0.60 ? 2 : 6
            candidates.append(contentsOf: audiusTracks.prefix(audiusExploreLimit).map { RecallCandidate(track: $0, channel: .exploration) })

            let fullCandidates = candidates.filter { !$0.track.isShortPreview && $0.track.previewURL != nil }
            let rankedRecs = RecommendationEngine.rankAndDiversify(fullCandidates, taste: effectiveTaste, limit: 12)
            let hotChartList = strictlyFullLength(hotChartRaw ?? fresh0Tracks)
            let newChartList = strictlyFullLength((newChartRaw ?? tagTracks) + audiusTracks)
            let classicChartList = strictlyFullLength(classicChartRaw ?? fresh1Tracks)
            let calmList = strictlyFullLength(contextTracks)
            let focusList = strictlyFullLength(focusRaw ?? contextTracks)
            let nightList = strictlyFullLength(nightRaw ?? fresh1Tracks)
            let folkList = strictlyFullLength(fresh1Tracks)
            let pianoList = strictlyFullLength(tagTracks.isEmpty ? fresh0Tracks : tagTracks)
            let popList = hotChartList
            let cantopopList = strictlyFullLength(cantopopRaw ?? [])
            let rnbList = strictlyFullLength(rnbRaw ?? [])
            let guofengList = strictlyFullLength(guofengRaw ?? [])
            let jazzList = strictlyFullLength(jazzRaw ?? [])
            let electroList = strictlyFullLength((electroRaw ?? []) + audiusTracks)

            let charts: [DiscoveryGroup] = [
                .init(id: "popular", title: "华语热歌榜", tracks: hotChartList),
                .init(id: "chart-new", title: "新歌速递榜", tracks: newChartList),
                .init(id: "chart-classic", title: "经典怀旧榜", tracks: classicChartList),
                .init(id: "chart-pure", title: "治愈纯音乐榜", tracks: pianoList)
            ]
            let scenes: [DiscoveryGroup] = [
                .init(id: "calm", title: "轻松时刻", tracks: calmList),
                .init(id: "focus", title: "专注工作", tracks: focusList),
                .init(id: "night", title: "深夜治愈", tracks: nightList),
                .init(id: "folk", title: "民谣精选", tracks: folkList),
                .init(id: "piano", title: "钢琴漫游", tracks: pianoList),
                .init(id: "coffee", title: "咖啡馆午后", tracks: jazzList.isEmpty ? calmList : jazzList)
            ]
            let genres: [DiscoveryGroup] = [
                .init(id: "genre-pop", title: "华语流行", tracks: popList),
                .init(id: "genre-cantopop", title: "经典粤语", tracks: cantopopList),
                .init(id: "genre-rnb", title: "都市 R&B", tracks: rnbList),
                .init(id: "genre-guofeng", title: "国风精选", tracks: guofengList),
                .init(id: "genre-jazz", title: "爵士微醺", tracks: jazzList),
                .init(id: "genre-electro", title: "Audius 精选", tracks: electroList)
            ]
            let radios: [DiscoveryGroup] = [
                .init(id: "radio-live-cn", title: "华语实时电台", tracks: (radioChineseOpt ?? []).isEmpty ? hotChartList : (radioChineseOpt ?? [])),
                .init(id: "radio-live-chill", title: "全球轻松电台", tracks: (radioChillOpt ?? []).isEmpty ? (calmList + pianoList) : (radioChillOpt ?? [])),
                .init(id: "radio-live-jazz", title: "爵士实时电台", tracks: (radioJazzOpt ?? []).isEmpty ? jazzList : (radioJazzOpt ?? [])),
                .init(id: "radio-night", title: "深夜钢琴", tracks: nightList)
            ]
            if !rankedRecs.isEmpty {
                return DiscoveryFeed(recommendations: rankedRecs, shelves: [
                    .init(id: "chart", title: "热门榜单", groups: charts),
                    .init(id: "scenes", title: "场景歌单", groups: scenes),
                    .init(id: "genres", title: "曲风分类", groups: genres),
                    .init(id: "radio", title: "实时电台", groups: radios),
                    .init(id: "recent", title: "Audius 与新声", groups: [
                        .init(id: "audius-trending", title: "Audius 免费全曲", tracks: strictlyFullLength(audiusTracks)),
                        .init(id: "newest", title: "新声发现", tracks: newChartList),
                        .init(id: "pure-music", title: "轻音乐精选", tracks: pianoList)
                    ]),
                    .init(id: "albums", title: "热门专辑", groups: albums)
                ]).filtered()
            }
        }

        async let audiusOpen = try? OpenStreamingCatalog.shared.trendingAudius(limit: 12)
        async let audiusCalm = try? OpenStreamingCatalog.shared.searchAudius(query: plan.contextQuery, limit: 10)
        async let radioPop = try? OpenStreamingCatalog.shared.fetchRadioStations(tag: "pop", limit: 8)
        async let radioJazz = try? OpenStreamingCatalog.shared.fetchRadioStations(tag: "jazz", limit: 8)
        async let popular = try? archiveGroups(query: nil, order: .popular, limit: 8)
        async let recent = try? archiveGroups(query: nil, order: .recent, limit: 5)
        async let gentle = try? archiveGroups(query: plan.contextQuery, order: .popular, limit: 4)
        async let electronic = try? archiveGroups(query: "electronic", order: .popular, limit: 4)
        async let jazz = try? archiveGroups(query: "jazz", order: .popular, limit: 4)
        async let folk = try? archiveGroups(query: "folk", order: .popular, limit: 4)
        let (audiusResult, audiusCalmResult, radioPopResult, radioJazzResult, topResult, freshResult, calmResult, electroResult, swingResult, folkResult) =
            await (audiusOpen, audiusCalm, radioPop, radioJazz, popular, recent, gentle, electronic, jazz, folk)
        let audius = strictlyFullLength(audiusResult ?? [])
        let audiusCalmList = strictlyFullLength(audiusCalmResult ?? [])
        let top = topResult ?? [], fresh = freshResult ?? [], calm = calmResult ?? []
        let electro = electroResult ?? [], swing = swingResult ?? [], folkGroups = folkResult ?? []
        let chart = audius + top.compactMap { $0.tracks.first }
        let newest = fresh.compactMap { $0.tracks.first } + audiusCalmList
        let scenes: [DiscoveryGroup] = [
            .init(id: "calm", title: "轻松时刻", tracks: audiusCalmList + calm.compactMap { $0.tracks.first }),
            .init(id: "focus", title: "专注工作", tracks: calm.flatMap(\.tracks)),
            .init(id: "folk", title: "独立民谣", tracks: folkGroups.flatMap(\.tracks))
        ]
        let genres: [DiscoveryGroup] = [
            .init(id: "electronic", title: "电子节拍", tracks: electro.flatMap(\.tracks)),
            .init(id: "jazz", title: "爵士微醺", tracks: swing.flatMap(\.tracks)),
            .init(id: "audius", title: "Audius", tracks: audius)
        ]
        let radios: [DiscoveryGroup] = [
            .init(id: "radio-live-pop", title: "全球流行电台", tracks: (radioPopResult ?? []).isEmpty ? audius : (radioPopResult ?? [])),
            .init(id: "radio-live-jazz", title: "爵士实时电台", tracks: (radioJazzResult ?? []).isEmpty ? swing.flatMap(\.tracks) : (radioJazzResult ?? [])),
            .init(id: "radio-calm", title: "轻松时刻", tracks: audiusCalmList + calm.flatMap(\.tracks))
        ]
        var globalCandidates: [RecallCandidate] = []
        globalCandidates.append(contentsOf: audius.map { RecallCandidate(track: $0, channel: .dailyFresh) })
        globalCandidates.append(contentsOf: calm.compactMap { $0.tracks.first }.map { RecallCandidate(track: $0, channel: .timeContext) })
        globalCandidates.append(contentsOf: chart.map { RecallCandidate(track: $0, channel: .dailyFresh) })
        globalCandidates.append(contentsOf: newest.map { RecallCandidate(track: $0, channel: .exploration) })
        let rankedGlobal = RecommendationEngine.rankAndDiversify(globalCandidates, taste: effectiveTaste, limit: 12)
        let finalGlobal = rankedGlobal.isEmpty ? (Array(audius.prefix(6)) + Array(scenes.flatMap(\.tracks).prefix(8)) + chart + newest) : rankedGlobal
        return DiscoveryFeed(recommendations: finalGlobal, shelves: [
            .init(id: "chart", title: "热门榜单", groups: [.init(id: "audius-top", title: "Audius 热榜全曲", tracks: audius), .init(id: "popular", title: "档案馆热门", tracks: chart), .init(id: "newest-chart", title: "最近收录", tracks: newest)]),
            .init(id: "scenes", title: "场景歌单", groups: scenes),
            .init(id: "genres", title: "曲风分类", groups: genres),
            .init(id: "radio", title: "实时电台", groups: radios),
            .init(id: "recent", title: "Audius 与新声", groups: [.init(id: "audius-picks", title: "Audius 免费全曲", tracks: audius), .init(id: "newest", title: "最近收录", tracks: newest)]),
            .init(id: "albums", title: "热门专辑", groups: top)
        ]).filtered()
    }

    private func freeDiscoveryFeed(
        for market: DiscoveryMarket,
        plan: DiscoveryRecallPlan,
        taste: TasteSnapshot,
        isChineseMarket: Bool
    ) async -> DiscoveryFeed {
        async let neteaseMain = try? searchNetEase(query: isChineseMarket ? (plan.freshQueries.first ?? "华语热歌") : market.regionalQuery)
        async let neteaseChill = try? searchNetEase(query: plan.contextQuery)
        async let itunesMain = try? searchITunes(query: plan.itunesQuery)
        async let itunesAlt = try? searchITunes(query: isChineseMarket ? "华语流行" : market.openQuery)
        async let archiveAlbums = try? archiveGroups(query: nil, order: .popular, limit: 6)

        let (neMainOpt, neChillOpt, itMainOpt, itAltOpt, albumsOpt) =
            await (neteaseMain, neteaseChill, itunesMain, itunesAlt, archiveAlbums)

        let combinedRecs = (itMainOpt ?? []) + (itAltOpt ?? []) + (neMainOpt ?? []) + (neChillOpt ?? [])
        let rankedFreeCandidates = RecommendationEngine.rankAndDiversify(
            combinedRecs.map { RecallCandidate(track: $0, channel: .dailyFresh) },
            taste: taste,
            limit: 18
        )
        let recs = freeMixedTracks(rankedFreeCandidates.isEmpty ? combinedRecs : rankedFreeCandidates)

        let chartList = freeMixedTracks((itMainOpt ?? []) + (neMainOpt ?? []))
        let calmList = freeMixedTracks((itAltOpt ?? []) + (neChillOpt ?? []))
        let mixes: [DiscoveryGroup] = [
            .init(id: "popular", title: "每日精选", tracks: chartList),
            .init(id: "calm", title: "轻松时刻", tracks: calmList),
            .init(id: "recent", title: "试听合集", tracks: recs)
        ]
        let albums = (albumsOpt ?? []).compactMap { group -> DiscoveryGroup? in
            let trimmed = Array(group.tracks.prefix(6))
            return trimmed.isEmpty ? nil : .init(id: group.id, title: group.title, tracks: trimmed)
        }
        return DiscoveryFeed(recommendations: recs, shelves: [
            .init(id: "mixes", title: "精选歌单", groups: mixes),
            .init(id: "albums", title: "热门专辑", groups: albums)
        ]).filtered()
    }

    private func searchInternetArchive(query: String, maxDocuments: Int = 10) async throws -> [CatalogTrack] {
        let groups = try await archiveGroups(query: query, order: .relevance, limit: maxDocuments, trackLimit: nil)
        return Self.archiveSearchTracks(in: groups, query: query)
    }

    nonisolated static func archiveSearchTracks(in groups: [DiscoveryGroup], query: String) -> [CatalogTrack] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = groups.flatMap(\.tracks).filter { !term.isEmpty && $0.title.localizedStandardContains(term) }
        return Array((matches.isEmpty ? groups.compactMap { $0.tracks.first } : matches).prefix(20))
    }

    private func archiveGroups(query: String?, order: ArchiveOrder, limit: Int, trackLimit: Int? = 12) async throws -> [DiscoveryGroup] {
        var components = URLComponents(string: "https://archive.org/advancedsearch.php")!
        components.queryItems = Self.archiveQuery(query: query, order: order, limit: limit)
        guard let url = components.url else { throw URLError(.badURL) }
        let data = try await requestData(url)
        let search = try JSONDecoder().decode(ArchiveSearchResponse.self, from: data)
        return await withTaskGroup(of: (Int, DiscoveryGroup?).self) { tasks in
            for (index, document) in search.response.docs.prefix(limit).enumerated() {
                tasks.addTask { (index, await self.archiveGroup(document, trackLimit: trackLimit)) }
            }
            var results: [(Int, DiscoveryGroup)] = []
            for await (index, group) in tasks { if let group { results.append((index, group)) } }
            return results.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private func archiveGroup(_ document: ArchiveDocument, trackLimit: Int?) async -> DiscoveryGroup? {
        guard !Task.isCancelled,
              document.identifier.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil,
              let metadataURL = URL(string: "https://archive.org/metadata/\(document.identifier)"),
              let data = try? await requestData(metadataURL),
              let metadata = try? JSONDecoder().decode(ArchiveMetadata.self, from: data),
              let licenseValue = metadata.metadata?.licenseurl ?? document.licenseurl,
              let license = openLicense(from: licenseValue) else { return nil }
        let album = metadata.metadata?.title ?? document.title ?? document.identifier
        let artist = metadata.metadata?.creator ?? document.creator ?? "Internet Archive"
        let cover = URL(string: "https://archive.org/services/img/\(document.identifier)")
        let files = (metadata.files ?? []).filter(isDownloadableAudio)
        let originals = files.filter { $0.source == "original" }
        let candidates = originals.isEmpty ? files : originals
        let tracks = candidates.prefix(trackLimit ?? candidates.count).compactMap { file -> CatalogTrack? in
            guard let filename = file.name, let encoded = filename.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let audio = URL(string: "https://archive.org/download/\(document.identifier)/\(encoded)") else { return nil }
            let title = file.title ?? (filename as NSString).deletingPathExtension
            return CatalogTrack(id: "archive-\(document.identifier)-\(filename)", title: title, artist: artist,
                audioURL: audio, license: license, provider: "Internet Archive", previewURL: audio, artworkURL: cover)
        }
        return tracks.isEmpty ? nil : .init(id: document.identifier, title: album, tracks: tracks)
    }

    private func isDownloadableAudio(_ file: ArchiveMetadata.File) -> Bool {
        guard file.privateFile != "true", let format = file.format?.lowercased(), let name = file.name?.lowercased() else { return false }
        return (format.contains("mp3") || name.hasSuffix(".mp3")) && !name.contains("_files.xml")
    }

    private func openLicense(from value: String) -> CatalogLicense? {
        let normalized = value.lowercased()
        if normalized.contains("publicdomain") || normalized.contains("public-domain") { return .publicDomain }
        if normalized.contains("creativecommons.org") { return .creativeCommons(attribution: value) }
        return nil
    }

    private func httpsURL(_ value: String?) -> URL? {
        guard let value, let url = URL(string: value), url.scheme == "https", url.host != nil else { return nil }
        return url
    }

    private func requestData(_ url: URL, timeout: TimeInterval = 12) async throws -> Data {
        var request = URLRequest(url: url); request.timeoutInterval = timeout
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        return data
    }

    private func searchNetEase(query: String, limit: Int = 30) async throws -> [CatalogTrack] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let cacheKey = "\(trimmed.lowercased())#\(limit)"
        if let cached = netEaseCache[cacheKey], Date().timeIntervalSince(cached.date) < 300, !cached.tracks.isEmpty {
            return cached.tracks
        }

        let endpoints = [
            "https://music.163.com/api/cloudsearch/pc",
            "https://music.163.com/api/search/get"
        ]
        var songs: [[String: Any]] = []
        for base in endpoints {
            var c = URLComponents(string: base)!
            c.queryItems = [
                URLQueryItem(name: "s", value: trimmed),
                URLQueryItem(name: "type", value: "1"),
                URLQueryItem(name: "limit", value: String(limit))
            ]
            var request = URLRequest(url: c.url!)
            request.timeoutInterval = 12
            request.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
            request.setValue(
                "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148",
                forHTTPHeaderField: "User-Agent"
            )
            guard let (data, response) = try? await session.data(for: request),
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (object["code"] as? Int) == 200,
                  let list = (object["result"] as? [String: Any])?["songs"] as? [[String: Any]],
                  !list.isEmpty else {
                continue
            }
            songs = list
            break
        }
        guard !songs.isEmpty else { return [] }

        let parsed: [(id: Int, title: String, artist: String, fee: Int, picUrl: String?)] = songs.compactMap { song in
            guard let id = song["id"] as? Int,
                  let title = song["name"] as? String else { return nil }
            let artistList = (song["ar"] as? [[String: Any]]) ?? (song["artists"] as? [[String: Any]]) ?? []
            guard let artist = artistList.first?["name"] as? String else { return nil }
            let fee = song["fee"] as? Int ?? 0
            let albumDict = (song["al"] as? [String: Any]) ?? (song["album"] as? [String: Any])
            let picUrl = albumDict?["picUrl"] as? String
            return (id, title, artist, fee, picUrl)
        }
        // 只把网易云公开免费全曲 (fee == 0 或 8) 标为可播；VIP 曲目 (fee == 1) 外链会 404，不伪装为可播。
        let freeItems = parsed.filter { $0.fee == 0 || $0.fee == 8 }
        let lockedItems = parsed.filter { $0.fee != 0 && $0.fee != 8 }
        let ordered = Array(freeItems.prefix(25)) + Array(lockedItems.prefix(10))
        let missingArtworkIDs = ordered.filter { ($0.picUrl ?? "").isEmpty }.map(\.id)
        let artworkMap = missingArtworkIDs.isEmpty ? [:] : await fetchNetEaseArtworks(ids: missingArtworkIDs)
        let tracks = ordered.map { item in
            let isFreeFullTrack = (item.fee == 0 || item.fee == 8)
            let streamURL = isFreeFullTrack ? URL(string: "https://music.163.com/song/media/outer/url?id=\(item.id).mp3") : nil
            let rawArt = (item.picUrl?.isEmpty == false ? item.picUrl : nil) ?? artworkMap[item.id]
            let artwork = rawArt.flatMap { value -> URL? in
                let httpsValue = value.hasPrefix("http://") ? "https://" + value.dropFirst(7) : value
                let resized = httpsValue.contains("?") ? httpsValue : httpsValue + "?param=400y400"
                return URL(string: resized)
            }
            return CatalogTrack(
                id: "netease-\(item.id)",
                title: item.title,
                artist: item.artist,
                audioURL: streamURL ?? URL(string: "https://example.invalid")!,
                license: .unknown,
                provider: "网易云音乐",
                previewURL: streamURL,
                artworkURL: artwork,
                isShortPreviewOverride: false
            )
        }
        if !tracks.isEmpty {
            netEaseCache[cacheKey] = (Date(), tracks)
            if netEaseCache.count > 60 {
                let cutoff = Date().addingTimeInterval(-300)
                netEaseCache = netEaseCache.filter { $0.value.date > cutoff }
            }
        }
        return tracks
    }

    private func fetchNetEaseArtworks(ids: [Int]) async -> [Int: String] {
        guard !ids.isEmpty else { return [:] }
        var components = URLComponents(string: "https://music.163.com/api/song/detail")!
        let idList = "[" + ids.map(String.init).joined(separator: ",") + "]"
        components.queryItems = [URLQueryItem(name: "ids", value: idList)]
        guard let url = components.url,
              let data = try? await requestData(url, timeout: 8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let songs = root["songs"] as? [[String: Any]] else { return [:] }
        var map: [Int: String] = [:]
        for song in songs {
            guard let id = song["id"] as? Int,
                  let album = song["album"] as? [String: Any],
                  let pic = album["picUrl"] as? String, !pic.isEmpty else { continue }
            map[id] = pic
        }
        return map
    }

    private func searchQQMusic(query: String) async throws -> [CatalogTrack] {
        var c = URLComponents(string: "https://c.y.qq.com/soso/fcgi-bin/client_search_cp")!
        c.queryItems = [URLQueryItem(name: "w", value: query), URLQueryItem(name: "format", value: "json"), URLQueryItem(name: "p", value: "1"), URLQueryItem(name: "n", value: "20")]
        let data = try await requestData(c.url!)
        return try Self.decodeQQTracks(data)
    }

    nonisolated static func decodeQQTracks(_ data: Data) throws -> [CatalogTrack] {
        let object: [String: Any]
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            object = json
        } else {
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            let prefix = "MusicJsonCallback("
            let wrapper = text.hasSuffix(");") ? 2 : 1
            guard text.hasPrefix(prefix), text.hasSuffix(")") || text.hasSuffix(");"),
                  text.count >= prefix.count + wrapper,
                  let json = try JSONSerialization.jsonObject(with: Data(text.dropFirst(prefix.count).dropLast(wrapper).utf8)) as? [String: Any] else {
                throw URLError(.cannotParseResponse)
            }
            object = json
        }
        if let code = object["code"] as? Int, code != 0 { throw URLError(.badServerResponse) }
        let songs = (object["data"] as? [String: Any])?["song"] as? [String: Any]; let list = songs?["list"] as? [[String: Any]] ?? []
        return list.compactMap { song in
            guard let id = song["songmid"] as? String, let title = song["songname"] as? String, let singers = song["singer"] as? [[String: Any]], let artist = singers.first?["name"] as? String else { return nil }
            let artwork = (song["albummid"] as? String).flatMap { URL(string: "https://y.gtimg.cn/music/photo_new/T002R500x500M000\($0).jpg") }
            return CatalogTrack(id: "qq-\(id)", title: title, artist: artist, audioURL: URL(string: "https://example.invalid")!, license: .unknown, provider: "QQ音乐", artworkURL: artwork)
        }
    }

    private func searchKugou(query: String) async throws -> [CatalogTrack] {
        var c = URLComponents(string: "https://songsearch.kugou.com/song_search_v2")!
        c.queryItems = [
            URLQueryItem(name: "keyword", value: query),
            URLQueryItem(name: "pagesize", value: "20"),
            URLQueryItem(name: "page", value: "1")
        ]
        let object = try JSONSerialization.jsonObject(with: try await requestData(c.url!, timeout: 8)) as? [String: Any]
        let list = ((object?["data"] as? [String: Any])?["lists"] as? [[String: Any]]) ?? []
        return list.compactMap { song in
            guard let hash = song["FileHash"] as? String ?? song["HQFileHash"] as? String,
                  !hash.isEmpty,
                  let rawTitle = song["SongName"] as? String ?? song["FileName"] as? String else { return nil }
            let title = rawTitle.replacingOccurrences(of: "<em>", with: "").replacingOccurrences(of: "</em>", with: "")
            let rawArtist = song["SingerName"] as? String ?? "酷狗音乐"
            let artist = rawArtist.replacingOccurrences(of: "<em>", with: "").replacingOccurrences(of: "</em>", with: "")
            let artwork = (song["Image"] as? String)?.replacingOccurrences(of: "{size}", with: "400")
            return CatalogTrack(
                id: "kugou-\(hash)",
                title: title,
                artist: artist,
                audioURL: URL(string: "https://example.invalid")!,
                license: .unknown,
                provider: "酷狗音乐",
                artworkURL: artwork.flatMap(URL.init(string:))
            )
        }
    }

    func download(_ track: CatalogTrack, to directory: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        guard track.allowsDownload else { throw URLError(.userAuthenticationRequired) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(track.safeFilename)
        let (bytes, response) = try await session.bytes(for: URLRequest(url: track.audioURL))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        let expected = max(0, response.expectedContentLength)
        var data = Data()
        var lastReported = 0
        for try await byte in bytes {
            data.append(byte)
            if data.count - lastReported >= 64 * 1024 {
                try Task.checkCancellation()
                if expected > 0 { progress(min(Double(data.count) / Double(expected), 0.99)) }
                lastReported = data.count
            }
        }
        try Task.checkCancellation()
        guard !data.isEmpty else { throw URLError(.zeroByteResource) }
        try data.write(to: destination, options: .atomic); progress(1); return destination
    }

    func downloadArtwork(_ track: CatalogTrack, to directory: URL) async throws -> URL? {
        guard let url = track.artworkURL else { return nil }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              data.count <= 20 * 1024 * 1024,
              let image = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(image) > 0 else { throw URLError(.cannotDecodeContentData) }
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = directory.appendingPathComponent("provider-artwork")
        try data.write(to: target, options: .atomic)
        return target
    }
}

private extension Array where Element == CatalogTrack {
    func removingDuplicates() -> [CatalogTrack] {
        var seen = Set<String>(); return filter { seen.insert($0.id).inserted }
    }
}

private extension Array where Element == String {
    func removingDuplicateStrings() -> [String] {
        var seen = Set<String>(); return filter { seen.insert($0).inserted }
    }
}
