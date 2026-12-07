import Foundation

/// Open, legal, App-Store-safe streaming APIs providing full-length tracks (Audius)
/// and live global/Chinese radio streams (Radio Browser) for subscribed Pro playback
/// and free-tier 20% full-track discovery.
actor OpenStreamingCatalog {
    static let shared = OpenStreamingCatalog()

    private let session: URLSession
    private var cachedAudiusHost: String?
    private var cachedHostFetchedAt: Date?

    init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: - Audius Open API

    private func resolveAudiusHost() async -> String {
        if let cachedAudiusHost,
           let cachedHostFetchedAt,
           Date().timeIntervalSince(cachedHostFetchedAt) < 1800 {
            return cachedAudiusHost
        }
        if let bootstrapURL = URL(string: "https://api.audius.co"),
           let data = try? await requestData(bootstrapURL, timeout: 6),
           let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let hosts = root["data"] as? [String],
           let first = hosts.first(where: { $0.hasPrefix("https://") }) {
            let normalized = first.hasSuffix("/") ? String(first.dropLast()) : first
            cachedAudiusHost = normalized
            cachedHostFetchedAt = Date()
            return normalized
        }
        return "https://discoveryprovider.audius.co"
    }

    func searchAudius(query: String, limit: Int = 15) async throws -> [CatalogTrack] {
        let host = await resolveAudiusHost()
        guard var components = URLComponents(string: "\(host)/v1/tracks/search") else { return [] }
        components.queryItems = [
            URLQueryItem(name: "query", value: query),
            URLQueryItem(name: "app_name", value: "AiYueCity"),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        guard let url = components.url else { return [] }
        let data = try await requestData(url, timeout: 10)
        return try Self.decodeAudiusTracks(data, host: host)
    }

    func trendingAudius(genre: String? = nil, limit: Int = 15) async throws -> [CatalogTrack] {
        let host = await resolveAudiusHost()
        guard var components = URLComponents(string: "\(host)/v1/tracks/trending") else { return [] }
        var items = [
            URLQueryItem(name: "app_name", value: "AiYueCity"),
            URLQueryItem(name: "limit", value: String(limit))
        ]
        if let genre, !genre.isEmpty {
            items.append(URLQueryItem(name: "genre", value: genre))
        }
        components.queryItems = items
        guard let url = components.url else { return [] }
        let data = try await requestData(url, timeout: 10)
        return try Self.decodeAudiusTracks(data, host: host)
    }

    nonisolated static func decodeAudiusTracks(_ data: Data, host: String) throws -> [CatalogTrack] {
        struct Response: Decodable {
            struct User: Decodable {
                let name: String?
            }
            struct Item: Decodable {
                let id: String
                let title: String?
                let user: User?
                let artwork: [String: String]?
                let is_streamable: Bool?
                let duration: Int?
            }
            let data: [Item]
        }

        let normalizedHost = host.hasSuffix("/") ? String(host.dropLast()) : host
        let response = try JSONDecoder().decode(Response.self, from: data)
        return response.data.compactMap { item in
            guard item.is_streamable ?? true,
                  let title = item.title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let streamURL = URL(string: "\(normalizedHost)/v1/tracks/\(item.id)/stream?app_name=AiYueCity"),
                  streamURL.scheme == "https" else {
                return nil
            }
            let artist = item.user?.name ?? "Audius"
            let rawArt = item.artwork?["480x480"] ?? item.artwork?["1000x1000"] ?? item.artwork?["150x150"]
            let artworkURL = rawArt.flatMap(URL.init(string:)).flatMap {
                $0.scheme == "https" ? $0 : nil
            }
            return CatalogTrack(
                id: "audius-\(item.id)",
                title: title,
                artist: artist,
                audioURL: streamURL,
                license: .creativeCommons(attribution: "Audius"),
                provider: "Audius",
                previewURL: streamURL,
                artworkURL: artworkURL,
                providerAllowsDownload: false,
                isShortPreviewOverride: false
            )
        }
    }

    // MARK: - Radio Browser Live Radio API

    func fetchRadioStations(tag: String, countryCode: String? = nil, limit: Int = 10) async throws -> [CatalogTrack] {
        let hosts = [
            "https://de1.api.radio-browser.info",
            "https://at1.api.radio-browser.info"
        ]
        var lastError: Error = URLError(.cannotLoadFromNetwork)
        for host in hosts {
            guard var components = URLComponents(string: "\(host)/json/stations/search") else { continue }
            var items = [
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "hidebroken", value: "true"),
                URLQueryItem(name: "order", value: "clickcount"),
                URLQueryItem(name: "reverse", value: "true")
            ]
            if !tag.isEmpty {
                items.append(URLQueryItem(name: "tag", value: tag))
            }
            if let countryCode, !countryCode.isEmpty {
                items.append(URLQueryItem(name: "countrycode", value: countryCode))
            }
            components.queryItems = items
            guard let url = components.url else { continue }
            do {
                let data = try await requestData(url, timeout: 8)
                let decoded = try Self.decodeRadioBrowserStations(data)
                if !decoded.isEmpty { return decoded }
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    nonisolated static func decodeRadioBrowserStations(_ data: Data) throws -> [CatalogTrack] {
        struct Station: Decodable {
            let stationuuid: String
            let name: String
            let url_resolved: String?
            let favicon: String?
            let country: String?
            let tags: String?
            let codec: String?
            let hls: Int?
            let lastcheckok: Int?
        }

        let stations = try JSONDecoder().decode([Station].self, from: data)
        return stations.compactMap { station in
            let title = station.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty,
                  (station.lastcheckok ?? 1) == 1,
                  (station.hls ?? 0) == 0,
                  let resolved = station.url_resolved,
                  let streamURL = URL(string: resolved),
                  streamURL.scheme?.lowercased() == "https",
                  let host = streamURL.host, !host.isEmpty else {
                return nil
            }
            let codec = (station.codec ?? "").uppercased()
            if !codec.isEmpty && !["MP3", "AAC", "AAC+", "MP4", "UNKNOWN"].contains(codec) {
                return nil
            }
            let artworkURL = station.favicon.flatMap { raw -> URL? in
                guard let url = URL(string: raw), url.scheme?.lowercased() == "https" else { return nil }
                return url
            }
            let subtitleParts = [station.country, station.tags?.split(separator: ",").prefix(2).map(String.init).joined(separator: " · ")]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            return CatalogTrack(
                id: "radio-\(station.stationuuid)",
                title: title,
                artist: subtitleParts.first ?? "Live Radio",
                audioURL: streamURL,
                license: .unknown,
                provider: "Radio Browser",
                previewURL: streamURL,
                artworkURL: artworkURL,
                providerAllowsDownload: false,
                isShortPreviewOverride: false
            )
        }
    }

    private func requestData(_ url: URL, timeout: TimeInterval) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.setValue("AiYueCity/0.2.4", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        return data
    }
}
