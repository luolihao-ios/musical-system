import Foundation
import Observation

struct DiscoveryGroup: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let title: String
    let tracks: [CatalogTrack]
}

struct DiscoveryShelf: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let title: String
    let groups: [DiscoveryGroup]
}

struct DiscoveryCategory: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let query: String
    let systemImage: String
    let accentHex: UInt32

    static func presets(for market: DiscoveryMarket) -> [DiscoveryCategory] {
        if market.prefersChineseBaseline {
            return [
                .init(id: "pop", title: String(localized: "华语流行"), query: "华语流行", systemImage: "music.mic", accentHex: 0x0EA5E9),
                .init(id: "cantopop", title: String(localized: "经典粤语"), query: "经典粤语", systemImage: "star.fill", accentHex: 0xF59E0B),
                .init(id: "folk", title: String(localized: "独立民谣"), query: "独立民谣", systemImage: "guitars.fill", accentHex: 0x10B981),
                .init(id: "chill", title: String(localized: "治愈轻音乐"), query: "治愈轻音乐", systemImage: "leaf.fill", accentHex: 0x14B8A6),
                .init(id: "rnb", title: String(localized: "都市 R&B"), query: "都市R&B", systemImage: "waveform", accentHex: 0x8B5CF6),
                .init(id: "jazz", title: String(localized: "爵士微醺"), query: "爵士钢琴", systemImage: "music.quarternote.3", accentHex: 0xEC4899),
                .init(id: "guofeng", title: String(localized: "国风古韵"), query: "国风精选", systemImage: "sparkles", accentHex: 0xEF4444),
                .init(id: "sleep", title: String(localized: "深夜助眠"), query: "晚安钢琴曲", systemImage: "moon.stars.fill", accentHex: 0x6366F1),
                .init(id: "workout", title: String(localized: "运动燃脂"), query: "运动电音", systemImage: "figure.run", accentHex: 0xF97316),
                .init(id: "western", title: String(localized: "欧美热歌"), query: "欧美热歌", systemImage: "globe", accentHex: 0x3B82F6)
            ]
        }
        return [
            .init(id: "acoustic", title: "Acoustic", query: "acoustic", systemImage: "guitars.fill", accentHex: 0x10B981),
            .init(id: "piano", title: "Piano", query: "piano", systemImage: "pianokeys", accentHex: 0x0EA5E9),
            .init(id: "folk", title: "Indie Folk", query: "indie folk", systemImage: "leaf.fill", accentHex: 0x14B8A6),
            .init(id: "electronic", title: "Electronic", query: "electronic", systemImage: "waveform", accentHex: 0x8B5CF6),
            .init(id: "jazz", title: "Jazz", query: "jazz", systemImage: "music.quarternote.3", accentHex: 0xEC4899),
            .init(id: "lofi", title: "Lo-Fi Chill", query: "chillout", systemImage: "headphones", accentHex: 0xF59E0B),
            .init(id: "classical", title: "Classical", query: "classical", systemImage: "sparkles", accentHex: 0xEF4444),
            .init(id: "sleep", title: "Sleep", query: "ambient", systemImage: "moon.stars.fill", accentHex: 0x6366F1)
        ]
    }
}

struct DiscoveryFeed: Codable, Sendable {
    let recommendations: [CatalogTrack]
    let shelves: [DiscoveryShelf]

    func filtered() -> Self {
        let cleanShelves = shelves.compactMap { shelf -> DiscoveryShelf? in
            let groups = shelf.groups.compactMap { group -> DiscoveryGroup? in
                let tracks = DiscoveryModel.playableTracks(group.tracks)
                return tracks.isEmpty ? nil : .init(id: group.id, title: group.title, tracks: tracks)
            }
            return groups.isEmpty ? nil : .init(id: shelf.id, title: shelf.title, groups: groups)
        }
        return .init(recommendations: DiscoveryModel.playableTracks(recommendations), shelves: cleanShelves)
    }
}

struct DiscoveryMarket: Sendable, Equatable {
    let region: String
    let languageCode: String
    let regionalQuery: String
    let openQuery: String

    var prefersChineseBaseline: Bool {
        ["CN", "TW", "HK", "MO"].contains(region.uppercased())
            || languageCode.lowercased().hasPrefix("zh")
    }

    init(locale: Locale, preferredLanguages: [String] = Locale.preferredLanguages) {
        let identifier = locale.region?.identifier ?? "001"
        let explicitLang = locale.language.languageCode?.identifier ?? ""
        let resolvedLang = !explicitLang.isEmpty
            ? explicitLang
            : (preferredLanguages.first ?? "en")
        let isChinese = ["CN", "TW", "HK", "MO"].contains(identifier.uppercased())
            || resolvedLang.lowercased().hasPrefix("zh")
        let queries: (regional: String, open: String)
        switch identifier {
        case "CN": queries = ("轻音乐", "piano")
        case "TW", "HK", "MO": queries = ("輕音樂", "acoustic")
        case "JP": queries = ("ピアノ", "piano")
        case "FR", "BE": queries = ("chanson", "chanson")
        default: queries = isChinese ? ("轻音乐", "piano") : ("acoustic", "acoustic")
        }
        region = identifier
        languageCode = resolvedLang
        regionalQuery = queries.regional
        openQuery = queries.open
    }
}

// 首页状态不依赖 LibraryModel 或音乐资料库。导入、收藏和删除不会替换推荐。
@MainActor
@Observable
final class DiscoveryModel {
    typealias Loader = @Sendable (DiscoveryMarket) async throws -> [CatalogTrack]
    private(set) var tracks: [CatalogTrack]
    private(set) var shelves: [DiscoveryShelf] = []
    private(set) var isLoading = false
    private(set) var isUnavailable = false
    private var didLoad = false
    private let market: DiscoveryMarket
    private let defaults: UserDefaults
    private let loader: Loader
    private let feedLoader: (@Sendable (DiscoveryMarket) async -> DiscoveryFeed)?
    private let isFixture: Bool
    private static func makeFeedCacheKey(market: DiscoveryMarket) -> String {
        let tier = ProEntitlementStore.cachedIsPro ? "pro" : "free"
        let localeTag = market.prefersChineseBaseline ? "zh-\(market.region)" : market.region
        return "discovery.feed.v5.\(tier).\(localeTag)"
    }
    private static func makeRecsCacheKey(market: DiscoveryMarket) -> String {
        let tier = ProEntitlementStore.cachedIsPro ? "pro" : "free"
        let localeTag = market.prefersChineseBaseline ? "zh-\(market.region)" : market.region
        return "discovery.recommendations.v3.\(tier).\(localeTag)"
    }
    private var feedCacheKey: String { Self.makeFeedCacheKey(market: market) }
    private var cacheKey: String { Self.makeRecsCacheKey(market: market) }

    init(
        market: DiscoveryMarket = .init(locale: .current),
        defaults: UserDefaults = .standard,
        fixtureTracks: [CatalogTrack]? = nil,
        feedLoader: (@Sendable (DiscoveryMarket) async -> DiscoveryFeed)? = nil,
        loader: @escaping Loader = { market in await OnlineCatalog.shared.recommendations(for: market) }
    ) {
        self.market = market
        self.defaults = defaults
        self.loader = loader
        self.feedLoader = feedLoader
        isFixture = fixtureTracks != nil
        if let fixtureTracks {
            tracks = fixtureTracks
        } else if feedLoader != nil,
                  let data = defaults.data(forKey: Self.makeFeedCacheKey(market: market)),
                  let cached = try? JSONDecoder().decode(DiscoveryFeed.self, from: data).filtered() {
            tracks = cached.recommendations
            shelves = cached.shelves
        } else if let data = defaults.data(forKey: Self.makeRecsCacheKey(market: market)),
                  let cached = try? JSONDecoder().decode([CatalogTrack].self, from: data) {
            tracks = Self.playableTracks(cached)
        } else {
            tracks = []
        }
    }

    nonisolated static func playableTracks(_ results: [CatalogTrack]) -> [CatalogTrack] {
        var seen = Set<String>()
        var selected: [CatalogTrack] = []
        for track in results {
            guard let preview = track.previewURL, preview.scheme?.lowercased() == "https",
                  let host = preview.host, !host.isEmpty, !host.lowercased().hasSuffix(".invalid"),
                  seen.insert(track.id).inserted else { continue }
            selected.append(track)
            if selected.count == 12 { break }
        }
        return selected
    }

    func loadIfNeeded() async {
        guard !didLoad else { return }
        await refresh()
    }

    func reloadForSubscriptionChange() async {
        guard !isFixture else { return }
        didLoad = false
        await refresh()
    }

    func refresh() async {
        guard !isLoading, !isFixture else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            if let feedLoader {
                let feed = await feedLoader(market).filtered()
                try Task.checkCancellation()
                didLoad = true
                isUnavailable = feed.recommendations.isEmpty
                guard !feed.recommendations.isEmpty else { return }
                tracks = feed.recommendations
                shelves = feed.shelves
                if let data = try? JSONEncoder().encode(feed) {
                    defaults.set(data, forKey: feedCacheKey)
                }
                return
            }
            let results = Self.playableTracks(try await loader(market))
            try Task.checkCancellation()
            didLoad = true
            isUnavailable = results.isEmpty
            // 失败或空响应不清掉上一批可用推荐。
            guard !results.isEmpty else { return }
            tracks = results
            if let data = try? JSONEncoder().encode(results) { defaults.set(data, forKey: cacheKey) }
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            didLoad = true
            isUnavailable = true
        }
    }
}
